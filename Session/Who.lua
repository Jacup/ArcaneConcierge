-- Arcane Concierge: where is the client? A silent /who for one player.
-- SendWho needs a hardware event (verified in game: from a timer it is blocked), so W.LookUp is only called
-- from button clicks. With SetWhoToUi(true) the result fires WHO_LIST_UPDATE and shows no window and no chat line.
-- It also respects the server /who cooldown, gives the Who route back to whoever had it before, steps aside when
-- another /who replaces ours, filters by the exact name (n-"Name") and checks results with canaccesstable.
local ADDON, AC = ...
local W = { pending = nil, nextWho = 0, externalRoute = nil }
AC.Who = W
local U = AC.U
local R = AC.Requests
local TIMEOUT = 5 -- seconds to wait for the answer; one lookup at a time

function W.Available()
  return C_FriendList ~= nil and C_FriendList.SendWho ~= nil
end

local function setToUi(v)
  if C_FriendList and C_FriendList.SetWhoToUi then
    W.settingRoute = true
    local ok, err = pcall(C_FriendList.SetWhoToUi, v)
    W.settingRoute = false
    if not ok then AC.Log("ERR", "who: SetWhoToUi(%s) failed: %s", tostring(v), tostring(err)) end
  end
end

function W.IsPending(req)
  return W.pending ~= nil and req ~= nil and W.pending.id == req.id and GetTime() - W.pending.at < TIMEOUT
end

-- seconds left of a server /who cooldown (0 = free)
function W.CooldownLeft()
  return math.max(0, math.ceil(W.nextWho - GetTime()))
end

-- does this request need a lookup? (no location yet and not in my group)
function W.Wanted(req)
  return req ~= nil and not req.inGroup and not req.zone and not req.fromZone and not req.whoAt
end

-- end our lookup and give the Who route back to whoever had it before (another addon, the Who window)
local function finish()
  local p = W.pending
  W.pending = nil
  if p and p.ownsRoute then setToUi(p.previousRoute and true or false) end
end

-- exact name filter; quotes and backslashes would break the query
function W.Query(name)
  return 'n-"' .. tostring(name):gsub('["\\]', "") .. '"'
end

-- call only from a click (protected API). Returns true when the /who was sent.
function W.LookUp(req, why)
  if not req then return false end
  if not W.Available() then
    AC.Log("ERR", "who: C_FriendList.SendWho does not exist")
    return false
  end
  local now = GetTime()
  if W.pending and now - W.pending.at < TIMEOUT then
    AC.Log("ACT", "who for #%d <%s> skipped: still waiting for the answer about <%s>", req.id, req.sender,
      W.pending.name)
    return false
  end
  if now < W.nextWho then
    AC.Log("ACT", "who for #%d <%s> skipped: server /who cooldown, %d s left", req.id, req.sender, W.CooldownLeft())
    return false
  end
  local query = W.Query(req.sender)
  W.pending = { id = req.id, name = req.sender, at = now, ownsRoute = true,
    previousRoute = W.externalRoute or false }
  setToUi(true)
  W.sending = true
  local ok, err = pcall(C_FriendList.SendWho, query)
  W.sending = false
  AC.Log("ACT", "WHO #%d <%s> query=%s (%s) ok=%s err=%s", req.id, req.sender, query, why or "click", tostring(ok),
    tostring(err))
  if not ok then finish() end
  R.Notify()
  local sentAt = now
  C_Timer.After(TIMEOUT, function()
    if W.pending and W.pending.at == sentAt then
      AC.Log("EVT", "who: no answer about <%s> within %d s", W.pending.name, TIMEOUT)
      finish()
      R.Notify()
    end
  end)
  return ok
end

AC.On("WHO_LIST_UPDATE", function()
  local p = W.pending
  if not p then return end
  local num = 0
  if C_FriendList.GetNumWhoResults then
    local n = C_FriendList.GetNumWhoResults()
    if type(n) == "number" and not U.isSecret(n) then num = n end
  end
  local found
  for i = 1, math.min(num, 50) do
    local ok, info = pcall(C_FriendList.GetWhoInfo, i)
    if ok and type(info) == "table" and (not canaccesstable or canaccesstable(info))
      and U.str(info.fullName) and AC.SameName(info.fullName, p.name) then
      found = info
      break
    end
  end
  finish()
  local req = R.Get(p.id)
  if not req then return end
  if found and U.str(found.area) then
    R.Update(req, { fromZone = found.area, whoAt = time(), level = U.isSecret(found.level) and nil or found.level,
      class = U.str(found.classStr), classFile = U.str(found.filename) or req.classFile,
      whoGuild = U.str(found.fullGuildName) },
      string.format("who: level %s %s in %s", U.S(found.level), U.S(found.classStr), found.area))
    AC.Session.RecheckAutoInvite(req, "the who result")
  else
    AC.Log("EVT", "who: <%s> not in the %d result(s): offline or the name did not match", p.name, num)
    R.Update(req, { whoAt = time(), whoMissing = true }, "who: not found")
  end
end)

------------------------------------------------------------------------
-- server /who cooldown ("You must wait 5 seconds before using /who again.")
------------------------------------------------------------------------
local function escapePattern(text) return (text:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end

-- returns seconds or nil; matches only the client's exact (localized) message
function W.ParseCooldown(message)
  if type(message) ~= "string" or U.isSecret(message) then return nil end
  local timed = type(WHO_COOLDOWN) == "string" and WHO_COOLDOWN or "You must wait %d seconds before using /who again."
  local short = type(WHO_COOLDOWN_SHORT) == "string" and WHO_COOLDOWN_SHORT
    or "You must wait a moment longer before using /who again."
  if message == short then return 10 end
  local first, last = timed:find("%d", 1, true)
  if not first then first, last = timed:find("%1$d", 1, true) end
  if not first then return nil end
  local pattern = "^" .. escapePattern(timed:sub(1, first - 1)) .. "(%d+)" .. escapePattern(timed:sub(last + 1)) .. "$"
  return tonumber(message:match(pattern))
end

local function onCooldownMessage(message)
  local seconds = W.ParseCooldown(message)
  if not seconds then return end
  -- keep the longer deadline; one extra second for the server's rounding
  W.nextWho = math.max(W.nextWho, GetTime() + seconds + 1)
  AC.Log("EVT", "who: server cooldown %d s", seconds)
  if W.pending then
    finish()
    R.Notify()
  end
end

AC.On("CHAT_MSG_SYSTEM", function(_, text) onCooldownMessage(text) end)
AC.On("UI_ERROR_MESSAGE", function(_, _, message) onCooldownMessage(message) end)

------------------------------------------------------------------------
-- other code using /who (the player, another addon)
------------------------------------------------------------------------
AC.OnLogin(function()
  if not (hooksecurefunc and C_FriendList) then return end
  if C_FriendList.SetWhoToUi then
    hooksecurefunc(C_FriendList, "SetWhoToUi", function(value)
      if W.settingRoute then return end
      W.externalRoute = value
      -- somebody else now owns the route: do not reset it when our lookup ends
      if W.pending then W.pending.ownsRoute = false end
    end)
  end
  if C_FriendList.SendWho then
    hooksecurefunc(C_FriendList, "SendWho", function()
      if W.sending then return end
      if W.pending then
        AC.Log("EVT", "who: another /who replaced the lookup about <%s>", W.pending.name)
        W.pending.ownsRoute = false
        finish()
        R.Notify()
      end
    end)
  end
end)

-- Blizzard reports blocked protected calls with these events (useful for every protected call, not only /who)
for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
  AC.On(ev, function(event, addon, func)
    if addon == ADDON then AC.Log("ERR", "%s: %s (protected call from code)", event, U.S(func)) end
  end)
end
