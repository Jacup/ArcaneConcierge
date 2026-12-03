-- Arcane Concierge: request registry (the data behind the Requests table and the client window).
local ADDON, AC = ...
local R = { listeners = {} }
AC.Requests = R
local U = AC.U

-- statuses: detected, whispered, invited, joined, paid, cast (in progress)
--           completed, declined, timeout, cancelled, skipped (final)
local FINAL = { completed = true, declined = true, timeout = true, cancelled = true, skipped = true }
R.FINAL = FINAL
local MAXKEEP = 5000

function R.IsActive(req) return req ~= nil and not FINAL[req.status] end
function R.All() return AC.db.requests end

function R.Get(id)
  if not id then return nil end
  local all = AC.db.requests
  for i = #all, 1, -1 do
    if all[i].id == id then return all[i] end
  end
  return nil
end

function R.Listen(fn) table.insert(R.listeners, fn) end

-- the listeners redraw the windows. A change only marks the data dirty: the redraw runs once, on the next frame, after
-- the current event is fully handled. A chat message can change a request several times (new, invited, status), and
-- redrawing the windows in between would delay the invite (measured: up to ~170 ms with the Requests tab open).
local notifyPending = false

function R.NotifyNow()
  notifyPending = false
  for _, fn in ipairs(R.listeners) do
    local ok, err = pcall(fn)
    if not ok then AC.Log("ERR", "request listener: %s", tostring(err)) end
  end
end

function R.Notify()
  if notifyPending then return end
  notifyPending = true
  if C_Timer and C_Timer.After then C_Timer.After(0, R.NotifyNow) else R.NotifyNow() end
end

function R.ActiveList()
  local out = {}
  for _, r in ipairs(AC.db.requests) do
    if not FINAL[r.status] then out[#out + 1] = r end
  end
  table.sort(out, function(a, b)
    if a.created ~= b.created then return a.created < b.created end
    return a.id < b.id
  end)
  return out
end

function R.FindActiveByName(name)
  if type(name) ~= "string" or U.isSecret(name) then return nil end
  local all = AC.db.requests
  for i = #all, 1, -1 do
    local r = all[i]
    if not FINAL[r.status] and AC.SameName(r.sender, name) then return r end
  end
  return nil
end

-- latest request of `name` that I skipped (Skip = ignore the player in the addon for a while; Cancel does not)
-- less than `seconds` ago; returns the request and its age in seconds
local CLOSED_BY_CHOICE = { skipped = true }
function R.RecentlyClosed(name, seconds)
  if not U.str(name) or not seconds or seconds <= 0 then return nil end
  local all, t = AC.db.requests, time()
  -- requests are stored oldest first; a request lives at most ~30 min before it is finished, so anything created
  -- longer ago than that plus the ignore time cannot have been skipped recently
  local oldest = t - seconds - 3600
  for i = #all, 1, -1 do
    local r = all[i]
    if (r.created or 0) < oldest then return nil end
    if CLOSED_BY_CHOICE[r.status] and r.finished and AC.SameName(r.sender, name) then
      local age = t - r.finished
      if age < seconds then return r, age end
      return nil
    end
  end
  return nil
end

function R.New(f)
  local db = AC.db
  db.counters.request = db.counters.request + 1
  local req = {
    id = db.counters.request,
    created = time(),
    sender = f.sender,
    source = f.source,
    channel = f.channel,
    text = f.text,
    destKey = f.destKey,
    destName = f.destName,
    offer = f.offer,
    sameCity = f.sameCity or false,
    fromZone = f.fromZone,
    guid = f.guid,
    classFile = f.classFile,
    class = f.class,
    status = "detected",
    invited = false,
    whispered = false,
    earned = 0,
  }
  table.insert(db.requests, req)
  while #db.requests > MAXKEEP do table.remove(db.requests, 1) end
  AC.Log("REQ", "#%d NEW <%s> src=%s channel=%s dest=%s%s offer=%s class=%s text=%s", req.id, req.sender,
    tostring(req.source), tostring(req.channel), tostring(req.destName or "?"),
    req.sameCity and " (my current city, grayed)" or "", req.offer and U.formatMoney(req.offer) or "-",
    tostring(req.classFile or "?"), U.esc(req.text or ""))
  R.Notify()
  return req
end

-- is a portal to `destKey` pointless because I am standing in that city?
function R.IsSameCity(destKey)
  if not destKey then return false end
  local here = AC.CurrentCity()
  return here ~= nil and here.key == destKey
end

-- set or clear the destination; keeps the "my current city" flag in sync
function R.SetDest(req, d, why)
  R.Update(req, { destKey = d and d.key or false, destName = d and d.name or false,
    sameCity = d and R.IsSameCity(d.key) or false }, why)
  if not d then req.destKey, req.destName = nil, nil end
end

-- Clear list (Requests tab): removes finished requests; active ones (queue, clients in my group) stay
function R.ClearHistory()
  local all, keep, removed = AC.db.requests, {}, 0
  for _, r in ipairs(all) do
    if FINAL[r.status] and not r.inGroup then removed = removed + 1 else keep[#keep + 1] = r end
  end
  for i = #all, 1, -1 do all[i] = nil end
  for i, r in ipairs(keep) do all[i] = r end
  AC.Log("ACT", "request list cleared: %d finished removed, %d active kept", removed, #keep)
  R.Notify()
  return removed, #keep
end

function R.SetStatus(req, status, why)
  if req.status == status then return end
  AC.Log("REQ", "#%d <%s> %s -> %s%s", req.id, req.sender, req.status, status, why and (" (" .. why .. ")") or "")
  req.status = status
  if FINAL[status] then req.finished = time() end
  R.Notify()
end

function R.Update(req, fields, why)
  local parts = {}
  for k, v in pairs(fields) do
    req[k] = v
    parts[#parts + 1] = k .. "=" .. tostring(v)
  end
  table.sort(parts)
  AC.Log("REQ", "#%d <%s> update %s%s", req.id, req.sender, table.concat(parts, " "), why and (" (" .. why .. ")") or "")
  R.Notify()
end

-- requests that are not in my group expire on their own:
--   invited: after inviteTimeoutSeconds (15 s) without joining; detected / whispered: after expireSeconds (60 s)
--   since the last activity (the message, a repeat message, my whisper). Clients in my group never expire here.
function R.Sweep(full)
  if not AC.db then return end
  local t = time()
  local queueLimit = tonumber(AC.db.expireSeconds) or 60
  local inviteLimit = tonumber(AC.db.inviteTimeoutSeconds) or 15
  local all = AC.db.requests
  local changed = false
  for i = (full and 1 or math.max(1, #all - 300)), #all do
    local r = all[i]
    if not FINAL[r.status] and not r.inGroup then
      local why
      if r.status == "invited" then
        local age = t - (r.invitedAt or r.created)
        if age > inviteLimit then
          why = string.format("invited %d s ago and did not join", age)
          r.timeoutReason = "invite"
        end
      elseif r.status == "detected" or r.status == "whispered" then
        local age = t - math.max(r.created or 0, r.lastSeen or 0, r.whisperedAt or 0)
        if age > queueLimit then why = string.format("no activity for %d s", age) end
      elseif t - r.created > 1800 then
        why = "stale (" .. tostring(r.status) .. " but not in my group)"
      end
      if why then
        r.status = "timeout"
        r.finished = t
        changed = true
        AC.Log("REQ", "#%d <%s> expired: %s", r.id, r.sender, why)
      end
    end
  end
  if changed then R.Notify() end
end

AC.OnLogin(function()
  R.Sweep(true)
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() R.Sweep() end) end
end)
