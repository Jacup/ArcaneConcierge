-- Arcane Concierge: is a client my guild member or my friend? (read only, used for the green / blue row border)
-- Sources, in order: the player GUID from the chat event or the party unit (IsGuildMember, C_FriendList.IsFriend,
-- C_BattleNet.GetGameAccountInfoByGUID: the same checks Blizzard's chat uses), the guild roster and friend list by name,
-- and the guild name from a /who result.
local ADDON, AC = ...
local U = AC.U
local Soc = { guild = {}, friends = {}, version = 0, guildCount = 0, friendCount = 0 }
AC.Social = Soc

local cache = setmetatable({}, { __mode = "k" }) -- req -> { version, relation }

local function usable(v) return v ~= nil and not U.isSecret(v) end

local function addKeys(set, name)
  if not U.str(name) then return end
  for _, k in ipairs(AC.NameKeys(name)) do set[k] = true end
  -- roster names can carry a realm suffix ("Name-Realm"); keep the bare name too
  local bare = name:match("^([^%-]+)%-")
  if bare then
    for _, k in ipairs(AC.NameKeys(bare)) do set[k] = true end
  end
end

local function inSet(set, name)
  for _, k in ipairs(AC.NameKeys(name)) do
    if set[k] then return true end
  end
  return false
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok and usable(v) then return v end
  return nil
end

local function changed(what)
  Soc.version = Soc.version + 1
  if AC.UIClient and AC.UIClient.frame and AC.UIClient.frame:IsShown() then AC.UIClient.Refresh() end
end

function Soc.ScanGuild(reason)
  local set, n = {}, 0
  if call(IsInGuild) and type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
    local total = call(GetNumGuildMembers) or 0
    for i = 1, total do
      local ok, name = pcall(GetGuildRosterInfo, i)
      if ok and U.str(name) then
        addKeys(set, name)
        n = n + 1
      end
    end
  end
  Soc.guild = set
  if n ~= Soc.guildCount then
    AC.Log("SYS", "guild roster: %d members (%s)", n, tostring(reason))
    Soc.guildCount = n
  end
  changed("guild")
end

function Soc.ScanFriends(reason)
  local set, n = {}, 0
  local FL = C_FriendList
  if FL and type(FL.GetNumFriends) == "function" and type(FL.GetFriendInfoByIndex) == "function" then
    local total = call(FL.GetNumFriends) or 0
    for i = 1, total do
      local ok, info = pcall(FL.GetFriendInfoByIndex, i)
      if ok and type(info) == "table" and U.str(info.name) then
        addKeys(set, info.name)
        n = n + 1
      end
    end
  end
  Soc.friends = set
  if n ~= Soc.friendCount then
    AC.Log("SYS", "friend list: %d characters (%s)", n, tostring(reason))
    Soc.friendCount = n
  end
  changed("friends")
end

local function compute(req)
  local guid = U.str(req.guid)
  if guid and call(IsGuildMember, guid) == true then return "guild" end
  if inSet(Soc.guild, req.sender) then return "guild" end
  if req.whoGuild and call(IsInGuild) and type(GetGuildInfo) == "function" then
    local ok, myGuild = pcall(GetGuildInfo, "player")
    if ok and U.str(myGuild) and myGuild == req.whoGuild then return "guild" end
  end
  if guid then
    if C_FriendList and call(C_FriendList.IsFriend, guid) == true then return "friend" end
    if C_BattleNet and type(call(C_BattleNet.GetGameAccountInfoByGUID, guid)) == "table" then return "friend" end
  end
  if inSet(Soc.friends, req.sender) then return "friend" end
  return nil
end

-- "guild", "friend" or nil (cached per request until the roster / friend list changes)
function Soc.Of(req)
  if not req or not req.sender then return nil end
  local c = cache[req]
  if c and c[1] == Soc.version and c[3] == req.guid and c[4] == req.whoGuild then return c[2] end
  local rel = compute(req)
  cache[req] = { Soc.version, rel, req.guid, req.whoGuild }
  return rel
end

-- the class of a player from the GUID of their chat message: class file ("MAGE", the same in every locale) and the
-- localized name; nil when unknown (no GUID, secret, not known to the client yet)
function Soc.ClassOf(guid)
  guid = U.str(guid)
  if not guid or type(GetPlayerInfoByGUID) ~= "function" then return nil end
  local ok, localized, file = pcall(GetPlayerInfoByGUID, guid)
  if not ok then return nil end
  return U.str(file), U.str(localized)
end

function Soc.IsMage(req) return req ~= nil and req.classFile == "MAGE" end

AC.On("GUILD_ROSTER_UPDATE", function() Soc.ScanGuild("roster update") end)
AC.On("PLAYER_GUILD_UPDATE", function()
  if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
  Soc.ScanGuild("guild update")
end)
AC.On("FRIENDLIST_UPDATE", function() Soc.ScanFriends("friend list update") end)
AC.On("BN_FRIEND_INFO_CHANGED", function() changed("battle.net") end)

AC.OnLogin(function()
  -- ask the server for fresh lists; the *_UPDATE events fill the sets
  if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
  if C_FriendList and C_FriendList.ShowFriends then pcall(C_FriendList.ShowFriends) end
  Soc.ScanGuild("login")
  Soc.ScanFriends("login")
end)
