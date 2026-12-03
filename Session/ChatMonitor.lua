-- Arcane Concierge: listens to chat and turns matching messages into requests.
-- It only reads. Nothing is ever sent from here.
local ADDON, AC = ...
local CM = { recent = {}, stats = { seen = 0, secret = 0, matched = 0, requests = 0, deduped = 0, ignored = 0 } }
AC.ChatMonitor = CM
local U = AC.U
local R = AC.Requests

local function monitoredChannel(cfg, ...)
  for i = 1, select("#", ...) do
    local name = select(i, ...)
    if U.str(name) then
      local low = name:lower()
      for _, want in ipairs(cfg.channels or {}) do
        if type(want) == "string" and want ~= "" and low:find(want:lower(), 1, true) then return true end
      end
    end
  end
  return false
end

-- a client we are already talking to answers in a whisper: the answer can carry the destination
local function handleReply(req, text, sender)
  AC.Log("CHAT", "reply from active client <%s> (request #%d): %s", sender, req.id, U.esc(text))
  if not req.destKey then
    local dest, alias = AC.Matcher.FindDest(text, AC.db.chat, AC.AllDestinations())
    if dest then
      R.SetDest(req, dest, "destination from reply '" .. tostring(alias) .. "'")
      AC.Session.RecheckAutoInvite(req, "the destination from a reply")
    end
  end
end

-- is this source switched on (and for channels: is it one of the monitored channels)?
local function sourceAllowed(cfg, source, channelFull, channelBase, sender)
  if not cfg.sources[source] then return false end
  if source == "channel" and not monitoredChannel(cfg, channelFull, channelBase) then
    if AC.db.debug then
      AC.Log("MATCH", "channel not monitored [%s | %s] <%s>", tostring(channelFull), tostring(channelBase), sender)
    end
    return false
  end
  return true
end

-- the same message on several channels (Trade + Trade Services) counts once
local function isDuplicate(cfg, sender, text)
  local key = sender:lower() .. "|" .. AC.Matcher.norm(text)
  local now = GetTime()
  local last = CM.recent[key]
  if last and now - last < (tonumber(cfg.dedupeSeconds) or 10) then return true end
  CM.recent[key] = now
  for k, t in pairs(CM.recent) do
    if now - t > 120 then CM.recent[k] = nil end
  end
  return false
end

-- where the client is: "from <city>" in the message, a zone channel ("General - Undercity"), or my zone for say / yell
local function clientLocation(res, source, channelFull)
  if res.from then return res.from.name end
  local ch = U.str(channelFull)
  local zone = ch and ch:match("^%d*%.?%s*General %- (.+)$")
  if zone then return U.trim(zone) end
  if (source == "say" or source == "yell") and GetRealZoneText then return U.str(GetRealZoneText()) end
  return nil
end

-- a player who wrote again while their request is still active: keeps it in the queue, may add the destination
local function onRepeat(existing, res, sender, text)
  existing.repeats = (existing.repeats or 0) + 1
  existing.lastSeen = time()
  AC.Log("MATCH", "<%s> wrote again, active request #%d exists (repeat %d): %s", sender, existing.id,
    existing.repeats, U.esc(text))
  if res.dest and not existing.destKey then
    R.SetDest(existing, res.dest, "destination from repeat message")
    AC.Session.RecheckAutoInvite(existing, "the destination from a repeat message")
  end
end

-- one chat message: filters -> matcher -> a new request (or an update of an existing one)
function CM.Process(source, text, sender, channelFull, channelBase, sim, guid)
  local st = CM.stats
  st.seen = st.seen + 1
  if not AC.db then return end
  if not U.str(text) or not U.str(sender) then
    st.secret = st.secret + 1
    if st.secret <= 3 or st.secret % 50 == 0 then
      AC.Log("CHAT", "skipped a secret/invalid message (%s), total skipped %d", source, st.secret)
    end
    return
  end
  if not sim and AC.IsSelf(sender) then return end
  local db, cfg = AC.db, AC.db.chat
  if db.logAllChat then
    AC.Log("CHAT", "%s [%s] <%s> %s", source, tostring(channelFull or ""), sender, U.esc(text))
  end
  if not db.enabled then return end

  if source == "whisper" then
    local req = R.FindActiveByName(sender)
    if req then return handleReply(req, text, sender) end
  end
  if not sourceAllowed(cfg, source, channelFull, channelBase, sender) then return end

  local function ignore(fmt, ...)
    st.ignored = st.ignored + 1
    AC.Log("MATCH", fmt, ...)
  end

  local res = AC.Matcher.Evaluate(text, cfg, AC.AllDestinations(), { source = source })
  if not res.matched then
    st.ignored = st.ignored + 1
    if db.debug or res.unknownDest then
      AC.Log("MATCH", "no (%s) <%s> %s", tostring(res.reason), sender, U.esc(text))
    end
    return
  end
  st.matched = st.matched + 1

  if res.dest and cfg.skipNotOffered and not AC.Portals.CanOffer(res.dest.key) then
    return ignore("ignored: %s is not offered <%s> %s", res.dest.name, sender, U.esc(text))
  end
  -- a portal to the city I am standing in is useless ("WTB Portal from TB -> UC" while I am in Undercity)
  local sameCity = res.dest ~= nil and R.IsSameCity(res.dest.key)
  if sameCity and cfg.sameCity == "hide" then
    return ignore("ignored: %s is my current city <%s> %s", res.dest.name, sender, U.esc(text))
  end
  local classFile, className = AC.Social.ClassOf(guid)
  if classFile == "MAGE" and cfg.mages == "ignore" then
    return ignore("ignored: <%s> is a mage: %s", sender, U.esc(text))
  end
  if isDuplicate(cfg, sender, text) then
    st.deduped = st.deduped + 1
    AC.Log("MATCH", "duplicate within %ds, skipped <%s> [%s]", tonumber(cfg.dedupeSeconds) or 10, sender,
      tostring(channelFull or source))
    return
  end
  local existing = R.FindActiveByName(sender)
  if existing then return onRepeat(existing, res, sender, text) end
  -- a player I skipped is ignored by the addon for a while (all sources, whispers too)
  local mins = tonumber(cfg.repeatMinutes) or 10
  local closed, age = R.RecentlyClosed(sender, mins * 60)
  if closed then
    return ignore("ignored: <%s> was skipped %d s ago (request #%d, ignore %d min): %s", sender, age, closed.id, mins,
      U.esc(text))
  end

  AC.Log("MATCH", "YES via %s: <%s> [%s] %s", tostring(res.via), sender, tostring(channelFull or source), U.esc(text))
  local req = R.New({
    sender = sender,
    source = source,
    channel = channelFull or channelBase,
    text = text,
    destKey = res.dest and res.dest.key or nil,
    destName = res.dest and res.dest.name or nil,
    offer = res.offer,
    sameCity = sameCity,
    fromZone = clientLocation(res, source, channelFull),
    guid = U.str(guid),
    classFile = classFile,
    class = className,
  })
  st.requests = st.requests + 1
  AC.Session.OnNewRequest(req)
end

-- chat event args: text, sender, language, channelName, target, flags, zoneChannelID, channelIndex, channelBaseName,
-- languageID, lineID, guid (the GUID tells guild members and friends apart, Social.lua)
AC.On("CHAT_MSG_CHANNEL", function(_, text, sender, _, channelName, _, _, _, _, channelBase, _, _, guid)
  CM.Process("channel", text, sender, channelName, channelBase, nil, guid)
end)
AC.On("CHAT_MSG_SAY", function(_, text, sender, ...) CM.Process("say", text, sender, nil, nil, nil, select(10, ...)) end)
AC.On("CHAT_MSG_YELL", function(_, text, sender, ...) CM.Process("yell", text, sender, nil, nil, nil, select(10, ...)) end)
AC.On("CHAT_MSG_WHISPER", function(_, text, sender, ...) CM.Process("whisper", text, sender, nil, nil, nil, select(10, ...)) end)
