-- Arcane Concierge: who of my clients is in my party, in which zone; clients leaving; invite results from system
-- messages ("X declines your group invitation.", "X is already in a group.").
local ADDON, AC = ...
local S = AC.Session
local U = AC.U
local R = AC.Requests

-- every name form of a party member (Forever names can have a surname: "Name Surname")
local function unitNames(unit)
  local names = {}
  local function add(s) if U.str(s) then names[#names + 1] = s end end
  local n, r = UnitFullName(unit)
  if U.str(n) then
    add(n)
    if U.str(r) then add(n .. " " .. r); add(n .. "-" .. r) end
  end
  if GetUnitName then
    add(GetUnitName(unit, true))
    add(GetUnitName(unit, false))
  end
  return names
end

-- zone of a party unit from its map position (verified in the same city; may be nil on another continent)
local function mapZone(unit)
  if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
    local ok, id = pcall(C_Map.GetBestMapForUnit, unit)
    if ok and type(id) == "number" and not U.isSecret(id) then
      local ok2, info = pcall(C_Map.GetMapInfo, id)
      if ok2 and type(info) == "table" and U.str(info.name) then return info.name, id end
      return nil, id
    end
  end
  return nil
end

-- zone of a group member from the roster: the server sends it (the raid frames and the unit tooltip use it), so it may
-- work on another continent where the map position is unknown. GetRaidRosterInfo covers a party in the modern client.
-- Verified 2026-12-03: it follows a client through my portal to another continent (Orgrimmar -> Undercity). During
-- the loading screen the member is offline and the zone reads "Offline", which is not a zone.
local function rosterZone(sender)
  if type(GetRaidRosterInfo) ~= "function" or type(GetNumGroupMembers) ~= "function" then return nil end
  local okN, n = pcall(GetNumGroupMembers)
  if not okN or type(n) ~= "number" or U.isSecret(n) then return nil end
  for i = 1, math.min(n, 40) do
    local ok, name, _, _, _, _, _, zone, online = pcall(GetRaidRosterInfo, i)
    if ok and U.str(name) and AC.SameName(sender, name) then
      if online == false then return nil end
      return U.str(zone)
    end
  end
  return nil
end

local function unitVisible(unit)
  if type(UnitIsVisible) ~= "function" then return nil end
  local ok, v = pcall(UnitIsVisible, unit)
  if ok and not U.isSecret(v) then return v and true or false end
  return nil
end

-- every source at once: the zone shown (map first, it is verified; the roster when the map has none) and the raw values
local function unitZone(unit, sender)
  local mapName, mapID = mapZone(unit)
  local roster = rosterZone(sender)
  return mapName or roster, { map = mapName, mapID = mapID, roster = roster, visible = unitVisible(unit) }
end

-- PROBE (temporary, 2026-12-03): which zone source works after a client walks through my portal to another continent.
-- Logs every change of any source for a client in my group. Remove once the auto-remove feature knows its source.
local probeLast = {}
local function probeText(p)
  return string.format("map=%s (mapID %s) roster=%s visible=%s", tostring(p.map), tostring(p.mapID), tostring(p.roster),
    tostring(p.visible))
end
local function probe(req, unit, p)
  local text = probeText(p)
  if probeLast[req.id] == text then return end
  probeLast[req.id] = text
  AC.Log("EVT", "PROBE zone #%d <%s> %s: %s", req.id, req.sender, unit, text)
end

-- update the Zone column of a client in my group from the current sources
local function refreshZone(req, unit, why)
  local zone, p = unitZone(unit, req.sender)
  probe(req, unit, p)
  if zone and req.zone ~= zone then
    R.Update(req, { zone = zone, zoneAt = time() }, "client zone from " .. unit .. " (" .. why .. ")")
  end
  return zone, p
end

local function partyUnits()
  local units = {}
  for i = 1, 4 do
    local unit = "party" .. i
    if UnitExists(unit) then units[#units + 1] = { unit = unit, names = unitNames(unit) } end
  end
  return units
end

local function findUnit(units, sender)
  for _, u in ipairs(units) do
    for _, nm in ipairs(u.names) do
      if AC.SameName(sender, nm) then return u, nm end
    end
  end
  return nil
end

-- a client of mine is in my party: zone, guid, joined status, the join message
local function onInParty(req, found, match, lateJoin, reason)
  if not req.guid and UnitGUID then
    local ok, g = pcall(UnitGUID, found.unit)
    if ok and U.str(g) then req.guid = g end
  end
  if not req.classFile and UnitClass then
    local ok, localized, file = pcall(UnitClass, found.unit)
    if ok and U.str(file) then
      R.Update(req, { classFile = file, class = U.str(localized) }, "client class from " .. found.unit)
    end
  end
  local zone, p = refreshZone(req, found.unit, "group change")
  if not req.inGroup then
    R.Update(req, { inGroup = true }, "in my group as " .. found.unit .. " (" .. tostring(match) .. ")")
    S.AutoMessage(req, "join")
    AC.Log("EVT", "group: %s = request #%d <%s> zone=%s mapID=%s names=%s (%s)", found.unit, req.id, req.sender,
      tostring(zone), tostring(p.mapID), table.concat(found.names, "|"), tostring(reason))
  end
  if req.status == "detected" or req.status == "whispered" or req.status == "invited" or lateJoin then
    req.finished = nil
    R.Update(req, { joinedAt = time() })
    R.SetStatus(req, "joined", "in my group as " .. found.unit .. (lateJoin and " (joined after the invite timeout)" or ""))
  end
end

-- a client left my party: completed after the portal or the tip, otherwise cancelled
local function onLeft(req, reason)
  R.Update(req, { inGroup = false }, "not in my group any more (" .. tostring(reason) .. ")")
  if R.IsActive(req) and S.IN_PARTY[req.status] then
    if req.castAt or (req.earned or 0) > 0 then
      S.Finish(req, "completed", "left the group after the portal or the tip")
    else
      S.Finish(req, "cancelled", "left the group before the portal")
    end
  end
end

function S.RefreshGroup(reason)
  local units = partyUnits()
  local all = AC.db.requests
  for i = #all, math.max(1, #all - S.SCAN), -1 do
    local req = all[i]
    -- an invite accepted after the invite timeout still counts (if the player has no newer request)
    local lateJoin = req.status == "timeout" and req.timeoutReason == "invite" and req.finished
      and time() - req.finished < 120 and not R.FindActiveByName(req.sender)
    if R.IsActive(req) or req.inGroup or lateJoin then
      local found, match = findUnit(units, req.sender)
      if found then
        onInParty(req, found, match, lateJoin, reason)
      elseif req.inGroup then
        onLeft(req, reason)
      end
    end
  end
end

AC.On("GROUP_ROSTER_UPDATE", function()
  if AC.db then S.RefreshGroup("GROUP_ROSTER_UPDATE") end
end)

AC.OnLogin(function()
  C_Timer.After(3, function() S.RefreshGroup("login") end)
  if C_Timer.NewTicker then C_Timer.NewTicker(1, function() S.RefreshZones() end) end
end)

-- every second: the Zone column of my clients follows them (no roster event fires when a party member changes zone)
function S.RefreshZones()
  if not AC.db or (IsInGroup and not IsInGroup()) then return end
  local clients = S.InProgress()
  if #clients == 0 then return end
  local units = partyUnits()
  for _, req in ipairs(clients) do
    local found = findUnit(units, req.sender)
    if found then refreshZone(req, found.unit, "tick") end
  end
end

-- PROBE (temporary): /ac probe prints every zone source of each party member
function S.ProbeZones(say)
  local okN, n = pcall(GetNumGroupMembers or function() return 0 end)
  say(string.format("probe: in group %s, members %s", tostring(IsInGroup and IsInGroup()), U.S(okN and n)))
  for _, u in ipairs(partyUnits()) do
    -- the longest form is the full name ("Name Surname"); the roster lists full names
    local name = "?"
    for _, nm in ipairs(u.names) do if name == "?" or #nm > #name then name = nm end end
    local _, p = unitZone(u.unit, name)
    local line = string.format("%s <%s>: %s", u.unit, name, probeText(p))
    say(line)
    AC.Log("EVT", "PROBE /ac probe %s", line)
  end
end

------------------------------------------------------------------------
-- invite results
------------------------------------------------------------------------
-- the invite did not reach the player (e.g. "X is already in a group."): undo the invited status
function S.InviteFailed(req, reason)
  if req.status ~= "invited" then
    AC.Log("EVT", "request #%d <%s>: %s (status %s, nothing to undo)", req.id, req.sender, reason, req.status)
    return
  end
  R.Update(req, { invited = false, inviteFailed = reason })
  R.SetStatus(req, req.whispered and "whispered" or "detected", "invite failed: " .. reason)
end

AC.On("CHAT_MSG_SYSTEM", function(_, text)
  if not AC.db or not U.str(text) then return end
  local low = text:lower()
  local interesting = low:find("group", 1, true) or low:find("party", 1, true) or low:find("invit", 1, true)
    or low:find("no player named", 1, true) or low:find("not found", 1, true)
  if not interesting then return end
  AC.Log("EVT", "system: %s", text)
  -- these messages start with the player's name ("Bob declines..."); a plain search would also hit "Bobby declines..."
  for _, req in ipairs(R.ActiveList()) do
    local name = req.sender:lower() .. " "
    if low:sub(1, #name) == name then
      if low:find("declin", 1, true) then
        S.Finish(req, "declined", "invite declined")
      elseif low:find("already in a group", 1, true) then
        S.InviteFailed(req, "already in a group")
      end
    end
  end
end)

AC.On("UI_ERROR_MESSAGE", function(_, a, b)
  if AC.db and GetTime() - S.lastAction < 6 then
    AC.Log("EVT", "ui error right after my action: %s %s", U.S(a), U.S(b))
  end
end)
