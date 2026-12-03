-- Offline harness: runs the whole addon in plain Lua 5.1 against a stubbed WoW API.
-- Globals ROOT (addon folder) is set by the caller.
local fails, passes = {}, 0
local function check(name, cond, detail)
  if cond then passes = passes + 1
  else fails[#fails + 1] = name .. (detail and (" :: " .. tostring(detail)) or "") end
end

------------------------------------------------------------------------
-- stubs
------------------------------------------------------------------------
local now = 1000
function GetTime() return now end
time = os.time
date = os.date
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
ChatFontNormal, GameFontHighlight = "font", "font"
UISpecialFrames = {}
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local timers = {}
C_Timer = {
  After = function(sec, fn) timers[#timers + 1] = fn end,
  NewTicker = function(sec, fn) return {} end,
}
local function flushTimers()
  local t = timers
  timers = {}
  for _, fn in ipairs(t) do fn() end
end

local METHOD = "^[A-Z]"
local firstFrame, coreFrame
local function newFrame(ftype, name)
  local f = { _type = ftype, _name = name, _scripts = {}, _shown = true, _text = "", _attrs = {}, _checked = false }
  setmetatable(f, { __index = function(t, k)
    if k == "TitleText" or k == "TitleContainer" then return nil end
    if type(k) == "string" and k:match(METHOD) then return function(self) return self end end
    return nil
  end })
  function f:SetScript(n, fn) self._scripts[n] = fn end
  function f:HookScript(n, fn) self._scripts["hook_" .. n] = fn end
  function f:GetScript(n) return self._scripts[n] end
  function f:SetText(t) self._text = t end
  function f:GetText() return self._text end
  function f:GetName() return self._name end
  function f:Show() self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end end
  function f:Hide() self._shown = false; if self._scripts.OnHide then self._scripts.OnHide(self) end end
  function f:SetShown(v) if v then self:Show() else self:Hide() end end
  function f:IsShown() return self._shown end
  function f:SetChecked(v) self._checked = v end
  function f:GetChecked() return self._checked end
  function f:SetAttribute(k, v) self._attrs[k] = v end
  function f:GetAttribute(k) return self._attrs[k] end
  function f:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
  function f:CreateFontString() return newFrame("FontString") end
  function f:CreateTexture() return newFrame("Texture") end
  function f:SetDataProvider(dp) self._provider = dp end
  function f:GetCursorPosition() return 0 end
  function f:SetDesaturated(v) self._desat = v end
  function f:GetFrameLevel() return 1 end
  function f:IsEnabled() return self._enabled ~= false end
  function f:SetEnabled(v) self._enabled = v and true or false end
  function f:SetAlpha(v) self._alpha = v end
  return f
end

createdButtons = {}
function CreateFrame(ftype, name, parent, template)
  local f = newFrame(ftype, name)
  if ftype == "Button" then createdButtons[#createdButtons + 1] = f end
  f._template = template
  if name then _G[name] = f end
  if not firstFrame then firstFrame = f; coreFrame = f end
  return f
end
UIParent = newFrame("Frame", "UIParent")
Minimap = newFrame("Frame", "Minimap")
function Minimap:GetWidth() return 140 end
function Minimap:GetHeight() return 140 end
function Minimap:GetCenter() return 1000, 600 end
function Minimap:GetEffectiveScale() return 1 end
function Minimap:GetFrameLevel() return 2 end
GetCursorPosition = function() return 1100, 600 end
local shiftDown = false
IsShiftKeyDown = function() return shiftDown end

local capturedInit
function CreateScrollBoxListLinearView()
  local v = newFrame("View")
  function v:SetElementInitializer(_, fn) capturedInit = fn end
  return v
end
ScrollUtil = { InitScrollBoxListWithScrollBar = function() end }
function CreateDataProvider(t) return { data = t } end

local function fire(event, ...)
  local fn = coreFrame._scripts.OnEvent
  assert(fn, "core frame has no OnEvent")
  fn(coreFrame, event, ...)
end

-- game state used by the stubs
local S = {
  me = { "Testmage", "Arcanist" }, money = 100000, partyUnit = false, partyName = { "Lumi", "Ödmark" }, partyZone = "Undercity",
  tradePartner = { "Lumi", "Ödmark" }, targetTrade = 0, playerTrade = 0, combat = false,
}
local calls = { whisper = {}, invite = {}, uninvite = {} }

UnitFullName = function(u)
  if u == "player" then return S.me[1], S.me[2] end
  if u == "NPC" then return S.tradePartner[1], S.tradePartner[2] end
  local i = tonumber(u:match("^party(%d)$"))
  if i and S.party then local p = S.party[i]; if p then return p[1], p[2] end return nil end
  if u:match("^party") then return S.partyName[1], S.partyName[2] end
end
UnitName = function(u) if u == "player" then return S.me[1] end return "Mira Testwood" end
GetUnitName = function(u, full) return (UnitFullName(u)) end
UnitFactionGroup = function() return "Horde" end
UnitClass = function(u) if u == "player" then return "Mage", "MAGE" end return "Rogue", "ROGUE" end
RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 }, ROGUE = { r = 1, g = 0.96, b = 0.41 } }
UnitLevel = function() return 42 end
GetBuildInfo = function() return "1.60.1", "71139", "Nov 24 2026", 16001 end
UnitExists = function(u)
  if S.party then
    local i = tonumber(u:match("^party(%d)$"))
    return i ~= nil and S.party[i] ~= nil
  end
  return u == "party1" and S.partyUnit
end
GetRealZoneText = function() return "Undercity" end
Ambiguate = function(n) return n end
issecretvalue = function(v) return false end
InCombatLockdown = function() return S.combat end
GetMoney = function() return S.money end
GetTargetTradeMoney = function() return S.targetTrade end
GetPlayerTradeMoney = function() return S.playerTrade end
GetChannelList = function() return 1, "General - Undercity", false, 2, "Trade - City", false end

C_Item = { GetItemCount = function(id) return 10 end }
Enum = { SpellBookSpellBank = { Player = 0 } }
local book = { { 249, "Portal" }, { 11417, "Portal: Orgrimmar" }, { 11418, "Portal: Undercity" }, { 3567, "Teleport: Orgrimmar" } }
C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 1 end,
  GetSpellBookSkillLineInfo = function() return { name = "Arcane", itemIndexOffset = 0, numSpellBookItems = #book } end,
  GetSpellBookItemInfo = function(i) local b = book[i]; return b and { spellID = b[1], name = b[2] } or nil end,
  IsSpellKnown = function(id) return id ~= 249 end,
}
C_Spell = { GetSpellName = function(id) return nil end }
GetMerchantNumItems = function() return 2 end
GetMerchantItemLink = function(i)
  return i == 2 and "|cffffffff|Hitem:17032::::::::|h[Rune of Portals]|h|r" or "|cffffffff|Hitem:17031::::::::|h[Rune of Teleportation]|h|r"
end
C_MerchantFrame = { GetItemInfo = function(i) return { name = "x", price = (i == 2) and 2000 or 1000, stackCount = 1 } end }
C_ChatInfo = { SendChatMessage = function(msg, kind, _, target) calls.whisper[#calls.whisper + 1] = { msg = msg, kind = kind, target = target } end }
C_PartyInfo = {
  InviteUnit = function(n) calls.invite[#calls.invite + 1] = n end,
  UninviteUnit = function(n) calls.uninvite[#calls.uninvite + 1] = n end,
}
C_Map = { GetBestMapForUnit = function() return 90 end, GetMapInfo = function() return { name = S.partyZone } end }
SlashCmdList = {}
function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...)
    local r = { orig(...) }
    fn(...)
    return unpack(r)
  end
end
local who = { sent = {}, toUi = {}, results = {} }
C_FriendList = {
  SendWho = function(filter) who.sent[#who.sent + 1] = filter end,
  SetWhoToUi = function(v) who.toUi[#who.toUi + 1] = v end,
  GetNumWhoResults = function() return #who.results, #who.results end,
  GetWhoInfo = function(i) return who.results[i] end,
}

------------------------------------------------------------------------
-- load the addon in TOC order
------------------------------------------------------------------------
local AC = {}
-- every global the addon files create (only the ones below are allowed: saved variables, slash command, compartment)
local ALLOWED_GLOBALS = { ArcaneConcierge = true, ArcaneConciergeDB = true, SLASH_ARCANECONCIERGE1 = true,
  SLASH_ARCANECONCIERGE2 = true, ArcaneConcierge_OnCompartmentClick = true }
local leakedGlobals = {}
setmetatable(_G, { __newindex = function(t, k, v)
  local info = debug.getinfo(2, "S")
  local src = info and info.source or ""
  if src:sub(1, 1) == "@" and not src:find("harness", 1, true) and not ALLOWED_GLOBALS[k] then
    leakedGlobals[#leakedGlobals + 1] = tostring(k) .. " (" .. src:sub(2) .. ")"
  end
  rawset(t, k, v)
end })
local toc = io.open(ROOT .. "/ArcaneConcierge.toc"):read("*a")
for line in toc:gmatch("[^\r\n]+") do
  if line:match("%.lua%s*$") then
    local file = line:gsub("%s+$", ""):gsub("\\", "/") -- the TOC uses Windows separators
    local src = io.open(ROOT .. "/" .. file):read("*a")
    local fn, err = loadstring(src, "@" .. file)
    assert(fn, err)
    fn("ArcaneConcierge", AC)
  end
end
check("global ArcaneConcierge", _G.ArcaneConcierge == AC)

fire("ADDON_LOADED", "ArcaneConcierge")
check("db created", AC.db ~= nil and AC.db.chat ~= nil)
fire("PLAYER_LOGIN")
flushTimers()
check("portals scanned", AC.Portals.IsLearned("orgrimmar") and AC.Portals.IsLearned("undercity"))
check("stub 249 not a destination", AC.Portals.byDest["249"] == nil)
check("stormwind not offered", not AC.Portals.CanOffer("stormwind"))
check("orgrimmar offered", AC.Portals.CanOffer("orgrimmar"))
check("me keys", AC.IsSelf("Testmage Arcanist") and AC.IsSelf("testmage"))

------------------------------------------------------------------------
-- utilities
------------------------------------------------------------------------
local U = AC.U
check("parseMoney 1g 20s", U.parseMoney("1g 20s") == 12000)
check("parseMoney 25s", U.parseMoney("25s") == 2500)
check("parseMoney 1.5g", U.parseMoney("1.5g") == 15000)
check("parseMoney plain", U.parseMoney("77") == 77)
check("parseMoney junk", U.parseMoney("abc") == nil)
check("formatMoney", U.formatMoney(12345) == "1g 23s 45c", U.formatMoney(12345))
check("formatMoney zero", U.formatMoney(0) == "0c")

------------------------------------------------------------------------
-- matcher cases
------------------------------------------------------------------------
local cfg = AC.db.chat
local function ev(text, source)
  return AC.Matcher.Evaluate(text, cfg, AC.AllDestinations(), { source = source or "channel" })
end
local cases = {
  { "WTB port to org pls", true, "orgrimmar" },
  { "LF Portal UC 5g", true, "undercity", 50000 },
  { "wtb port", true, nil },
  { "WTB Tp to Moonglade", false },
  { "wtb summon to sleeping bag. wme pls", false },
  { "lf blacksmith", false },
  { "WTS portals to org 5g", false },
  { "LFM ubrs need port", false },
  { "need portal to IF", true, "ironforge" },
  { "anyone port to tb?", true, "thunderbluff" },
  { "selling portal to org", false },
  { "Mage here, ports to org", false },
  { "lf import", false },
  { "wtb teleport org", true, "orgrimmar" },
  { "wtb port from uc to org pls", true, "orgrimmar" },
  { "WTB |cff1eff00|Hitem:17032::::::::|h[Rune of Portals]|h|r", false },
  { "wtb portal to undercity 1g 50s", true, "undercity", 15000 },
  { "need a port sw", true, "stormwind" },
  { "wtb port if", false }, -- weak alias "if" without "to" is not a destination, and no unknown "to X" either
  -- real chat from Undercity, 2026-12-01
  { "wtb orgrimmar portal", true, "orgrimmar" },
  { "WTB port to OG", true, "orgrimmar" },
  { "WTB portal Org", true, "orgrimmar" },
  { "WTB portal to OG", true, "orgrimmar" },
  { "BUY OG PORTAL ", true, "orgrimmar" },
  { "buying port to ORG from UC 50s", true, "orgrimmar", 5000 },
  { "portal to ogrimmar", true, "orgrimmar" },
  { "port to org", true, "orgrimmar" },
  { "tp 2 uc", true, "undercity" },
  { "WTB portal UC -> TB", true, "thunderbluff" },
  { "WTB Portal from TB -> UC", true, "undercity" },
  { "WTB TB Port", true, "thunderbluff" },
  { "WTS UC PORTAL TIP YOUR MAGE FOR HIS MOUNT :D", false },
  { "selling a UC portal in UC ainnt the best way to get your mount mate :D", false },
  { "Mage Taxi ON DUTY! Portals UC / TB / Org + Lvl 55 Water. No zeppelin, no goblin pilots! Want your weapon on fire too? Enchanter 300 (Fiery Weapon & more), your mats. /w me!", false },
  { "Portals to Org and UC, /w me", false },
  { "Portal to Org available, tips welcome", false },
  { "WTB SLEEPING BAG SUMMONS", false },
  { "WTB 40 lvl mage water and food 50s each one 4 stack", false },
  { "Rogue LFW picklocking, can picklock all. Opening for free, but Tips are welcome! /w or inv @ orgrimmar bank", false },
  { "LF someone who can craft |cnIQ4:|Hitem:22383::::::::60:1482:::::::::|h[Sageblade]|h|r", false },
  { "Lf arcanum of rapidty", false },
  { "Hillsbrad", false },
}
for _, c in ipairs(cases) do
  local r = ev(c[1])
  local got = r.matched
  local gotDest = r.dest and r.dest.key or nil
  local ok = (got == c[2])
  if ok and c[2] then ok = (gotDest == c[3]) end
  if ok and c[4] then ok = (r.offer == c[4]) end
  if c[1] == "wtb port if" then ok = r.matched and r.dest == nil end
  check("matcher: " .. c[1], ok, string.format("matched=%s dest=%s offer=%s reason=%s", tostring(got), tostring(gotDest),
    tostring(r.offer), tostring(r.reason)))
end
check("whisper inv matches", ev("inv", "whisper").matched == true)
check("channel inv does not", ev("inv", "channel").matched == false)
local d = AC.Matcher.FindDest("uc please", cfg, AC.AllDestinations())
check("reply dest uc", d and d.key == "undercity")
local d2 = AC.Matcher.FindDest("if", cfg, AC.AllDestinations())
check("reply weak alias if", d2 and d2.key == "ironforge")
cfg.custom = { "mage pls" }
AC.Matcher.Invalidate()
check("custom phrase", ev("hey mage pls").matched == true)
cfg.custom = {}
AC.Matcher.Invalidate()

------------------------------------------------------------------------
-- chat pipeline (must never send anything)
------------------------------------------------------------------------
local nReq = #AC.db.requests
fire("CHAT_MSG_CHANNEL", "WTB port to org pls 5g", "Lumi Ödmark", "", "Trade - French 16", "", "", 0, 0, "Trade")
check("request created", #AC.db.requests == nReq + 1)
local req = AC.db.requests[#AC.db.requests]
check("request fields", req.sender == "Lumi Ödmark" and req.destKey == "orgrimmar" and req.offer == 50000 and req.status == "detected")
check("new request is first in the queue", AC.Session.Queue()[1] == req and #AC.Session.InProgress() == 0)
fire("CHAT_MSG_CHANNEL", "WTB port to org pls 5g", "Lumi Ödmark", "", "Trade (Services) - French 16", "", "", 0, 0, "Trade (Services)")
check("duplicate on 2nd channel", #AC.db.requests == nReq + 1)
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port again to org", "Lumi Ödmark", "", "Trade - French 16", "", "", 0, 0, "Trade")
check("repeat does not create a 2nd request", #AC.db.requests == nReq + 1 and req.repeats == 1)
fire("CHAT_MSG_CHANNEL", "wtb port to sw", "Someone Else", "", "Trade - French 16", "", "", 0, 0, "Trade")
check("not offered destination ignored", #AC.db.requests == nReq + 1)
fire("CHAT_MSG_CHANNEL", "wtb tp to moonglade", "Leoria Cutie", "", "Trade - French 16", "", "", 0, 0, "Trade")
check("unknown destination ignored", #AC.db.requests == nReq + 1)
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Testmage Arcanist", "", "Trade - French 16", "", "", 0, 0, "Trade")
check("own message ignored", #AC.db.requests == nReq + 1)
fire("CHAT_MSG_CHANNEL", "wtb port to uc", "Other Player", "", "4. LookingForGroup", "", "", 0, 0, "LookingForGroup")
check("unmonitored channel ignored", #AC.db.requests == nReq + 1)
fire("CHAT_MSG_SAY", "lf port to uc", "Say Guy")
check("say creates request", #AC.db.requests == nReq + 2)
AC.Session.Finish(AC.db.requests[#AC.db.requests], "cancelled", "test")
check("nothing sent automatically", #calls.whisper == 0 and #calls.invite == 0 and #calls.uninvite == 0,
  #calls.whisper .. "/" .. #calls.invite)

------------------------------------------------------------------------
-- user actions: whisper, invite, join, cast, trade
------------------------------------------------------------------------
check("min price off", AC.Pricing.MinPrice() == nil)
AC.Session.Whisper(req, "portal")
check("whisper sent once", #calls.whisper == 1 and calls.whisper[1].target == "Lumi Ödmark" and calls.whisper[1].kind == "WHISPER")
check("whisper text (no price)", calls.whisper[1].msg:find("Orgrimmar", 1, true) and calls.whisper[1].msg:find("Tips welcome", 1, true),
  calls.whisper[1].msg)
check("status whispered", req.status == "whispered")
fire("MERCHANT_SHOW")
check("vendor price read", AC.db.pricing.vendorCopper == 2000)
AC.db.pricing.mode = "percent"
check("min price percent", AC.Pricing.MinPrice() == 2400, tostring(AC.Pricing.MinPrice()))
AC.db.pricing.mode = "flat"
AC.db.pricing.flat = 1000
check("min price flat", AC.Pricing.MinPrice() == 3000)
AC.db.pricing.noReagent = true
check("no rune needed: rune cost 0, flat = the price", select(1, AC.Pricing.RuneCost()) == 0
  and select(2, AC.Pricing.RuneCost()) == "legacy" and AC.Pricing.MinPrice() == 1000)
AC.db.pricing.mode = "percent"
check("no rune needed: percent gives no price", AC.Pricing.MinPrice() == nil)
AC.db.pricing.noReagent = false
AC.db.pricing.mode = "percent"
AC.Session.Whisper(req, "portal")
check("whisper text (price)", calls.whisper[2].msg:find("24s", 1, true) ~= nil, calls.whisper[2].msg)
AC.Session.Whisper(req, "ask")
check("ask text", calls.whisper[3].msg:find("Which city", 1, true) ~= nil)
AC.Session.Invite(req)
check("invite called", #calls.invite == 1 and calls.invite[1] == "Lumi Ödmark")
check("status invited", req.status == "invited" and req.invited == true)

S.partyUnit = true
fire("GROUP_ROSTER_UPDATE")
check("joined detected", req.status == "joined", req.status)
check("zone recorded", req.zone == "Undercity", tostring(req.zone))
-- the Zone column follows the client every second; the roster zone helps where the map position is unknown
do
  local realMap, logBefore = C_Map.GetBestMapForUnit, #AC.db.log
  GetNumGroupMembers = function() return 2 end
  GetRaidRosterInfo = function(i)
    if i == 1 then return "Testmage", 2, 1, 42, "Mage", "MAGE", "Undercity", true end
    return "Lumi Ödmark", 0, 1, 30, "Rogue", "ROGUE", "Orgrimmar", true
  end
  C_Map.GetBestMapForUnit = function() return nil end
  AC.Session.RefreshZones()
  check("zone tick: roster zone when the map has none", req.zone == "Orgrimmar", tostring(req.zone))
  check("zone tick: no arrival before the portal", req.arrivedAt == nil)
  C_Map.GetBestMapForUnit = realMap
  AC.Session.RefreshZones()
  check("zone tick: the map zone wins when known", req.zone == "Undercity", tostring(req.zone))
  -- during the loading screen the roster says "Offline": not a zone
  GetRaidRosterInfo = function(i)
    if i == 1 then return "Testmage", 2, 1, 42, "Mage", "MAGE", "Undercity", true end
    return "Lumi Ödmark", 0, 1, 30, "Rogue", "ROGUE", "Offline", false
  end
  C_Map.GetBestMapForUnit = function() return nil end
  AC.Session.RefreshZones()
  check("zone tick: an offline roster entry is not a zone", req.zone == "Undercity", tostring(req.zone))
  C_Map.GetBestMapForUnit = realMap
  GetNumGroupMembers, GetRaidRosterInfo = nil, nil
end
check("class of a party member recorded", req.classFile == "ROGUE" and req.class == "Rogue", tostring(req.classFile))

check("joined client is in progress, not in the queue", AC.Session.InProgress()[1] == req and req.inGroup == true
  and #AC.Session.Queue() == 0)
AC.UIClient.Show()
local btn = _G.ArcaneConciergeCastButton1
check("cast button exists", btn ~= nil)
check("in progress: nick in its class color", AC.UIClient.progress[1].name._text == "|cfffff569" .. req.sender .. "|r",
  AC.UIClient.progress[1].name._text)
check("cast button armed", btn and btn._attrs.type == "spell" and btn._attrs.spell == 11417,
  btn and (tostring(btn._attrs.type) .. "/" .. tostring(btn._attrs.spell)))
check("cast button names the destination and count", btn._text == "Cast Portal: Orgrimmar (1)", btn._text)
check("second cast button hidden", _G.ArcaneConciergeCastButton2._shown == false)
check("cast button clicks", btn and btn.RegisterForClicks ~= nil)
S.combat = true
AC.UIClient.Refresh()
check("no attribute change in combat", btn._attrs.spell == 11417)
S.combat = false
fire("PLAYER_REGEN_ENABLED")

fire("UNIT_SPELLCAST_SENT", "player", "Lumi Ödmark", "guid", 11417)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 11417)
check("cast recorded", req.castAt ~= nil and req.status == "cast", tostring(req.status))

-- the client walks through the portal: the Zone column follows, the row says "arrived" and suggests Kick
AC.Session.RefreshZones()
check("arrival: not yet while still in my city", req.arrivedAt == nil)
do
  local n = #calls.uninvite
  S.partyZone = "Orgrimmar"
  AC.Session.RefreshZones()
  AC.UIClient.Refresh()
  local row = AC.UIClient.progress[1]
  check("arrival: zone is the destination, arrivedAt set", req.zone == "Orgrimmar" and req.arrivedAt ~= nil)
  check("arrival: Transaction column says arrived", row.state._text:find("arrived", 1, true) ~= nil, row.state._text)
  check("arrival: highlighted Kick replaces the quiet one", row.kickNow._shown == true and row.kick._shown == false)
  check("arrival: nothing removed without a click", #calls.uninvite == n)
  S.partyZone = "Undercity"
  AC.Session.RefreshZones()
  check("arrival: kept when the client walks on", req.arrivedAt ~= nil and req.zone == "Undercity")
end

-- trade: they give 3g
S.money = 100000
fire("TRADE_SHOW")
S.targetTrade = 30000
fire("TRADE_MONEY_CHANGED")
fire("TRADE_ACCEPT_UPDATE", 1, 0)
fire("TRADE_ACCEPT_UPDATE", 1, 1)
S.money = 130000
fire("TRADE_CLOSED")
flushTimers()
check("tip recorded", req.earned == 30000, tostring(req.earned))
check("tip verified", req.tipVerified == true)
check("profit = tip - rune", req.profit == 28000, tostring(req.profit))
check("request completed", req.status == "completed", req.status)
check("completed client stays in progress (phase 3)", AC.Session.InProgress()[1] == req and AC.UIClient.PhaseOf(req) == 3)
AC.UIClient.Refresh()
check("progress row shows the tip", AC.UIClient.progress[1].state._text:find("tip 3g", 1, true) ~= nil,
  AC.UIClient.progress[1].state._text)
check("no cast button after the portal", btn._shown == false)
S.partyUnit = false
fire("GROUP_ROSTER_UPDATE")
check("client left the group -> off the list", #AC.Session.InProgress() == 0 and req.inGroup == false
  and req.status == "completed")

-- trade that gets cancelled records nothing
fire("TRADE_SHOW")
fire("TRADE_CLOSED")
flushTimers()

-- the game fires TRADE_CLOSED twice: the second one must not log "cancelled" after a completed trade
local function countLog(needle)
  local n = 0
  for _, l in ipairs(AC.db.log) do if l:find(needle, 1, true) then n = n + 1 end end
  return n
end
local cancelledBefore = countLog("no trade (cancelled)")
fire("TRADE_SHOW")
S.targetTrade = 100
fire("TRADE_ACCEPT_UPDATE", 1, 1)
fire("TRADE_CLOSED")
fire("TRADE_CLOSED")
flushTimers()
S.targetTrade = 0
check("double TRADE_CLOSED not logged as cancelled", countLog("no trade (cancelled)") == cancelledBefore)
check("the plain cancelled trade above was logged as cancelled", cancelledBefore >= 1)

-- decline path through system message
fire("CHAT_MSG_CHANNEL", "lf portal uc", "Decliner Dan", "", "Trade - French 16", "", "", 0, 0, "Trade")
local dec = AC.Requests.FindActiveByName("Decliner Dan")
check("decliner request", dec ~= nil)
fire("CHAT_MSG_SYSTEM", "Decliner Dan declines your group invitation.")
check("declined detected", dec.status == "declined", dec.status)

-- expiry
fire("CHAT_MSG_CHANNEL", "lf portal uc", "Slow Sam", "", "Trade - French 16", "", "", 0, 0, "Trade")
local slow = AC.Requests.FindActiveByName("Slow Sam")
slow.created = time() - 3600
AC.Requests.Sweep()
check("old request expires", slow.status == "timeout", slow.status)

-- secret values are skipped, not crashed on
local realSecret = issecretvalue
issecretvalue = function(v) return v == "SECRETTEXT" end
local before = #AC.db.requests
fire("CHAT_MSG_CHANNEL", "SECRETTEXT", "Sneaky Pete", "", "Trade - French 16", "", "", 0, 0, "Trade")
issecretvalue = realSecret
check("secret message skipped", #AC.db.requests == before and AC.ChatMonitor.stats.secret == 1)

-- a secret string as the game gives it (a dungeon wipe sent secret system messages, 2026-12-02): type() says
-- "string", issecretvalue() says true, and any string operation on it fails. Lua 5.1 cannot make `secret ~= ""`
-- fail (no __eq across types), so the order of the checks in U.str is checked on its source below.
do
  local SECRET = newproxy(true)
  local mt = getmetatable(SECRET)
  local function boom() error("attempt to use a secret string value", 2) end
  mt.__index, mt.__len, mt.__concat, mt.__lt, mt.__le, mt.__call, mt.__tostring = boom, boom, boom, boom, boom, boom, boom
  local realType, savedSecret, savedParty, savedUnit = type, issecretvalue, S.partyName, S.partyUnit
  type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
  issecretvalue = function(v) return rawequal(v, SECRET) end
  local logBefore, reqBefore = #AC.db.log, #AC.db.requests
  check("U.str rejects a secret string", AC.U.str(SECRET) == nil)
  check("U.S hides a secret string", AC.U.S(SECRET) == "<secret>")
  fire("CHAT_MSG_SYSTEM", SECRET)
  fire("UI_ERROR_MESSAGE", 0, SECRET)
  fire("CHAT_MSG_CHANNEL", SECRET, SECRET, "", SECRET, "", "", 0, 0, SECRET, 0, 0, SECRET)
  fire("CHAT_MSG_CHANNEL", "wtb port to org", SECRET, "", "Trade - French 16", "", "", 0, 0, "Trade")
  fire("CHAT_MSG_SAY", SECRET, "Lumi Ödmark")
  fire("CHAT_MSG_WHISPER", "inv", SECRET)
  S.partyName, S.partyUnit = { SECRET, SECRET }, true
  fire("GROUP_ROSTER_UPDATE")
  fire("TRADE_SHOW")
  fire("UI_INFO_MESSAGE", 0, SECRET)
  fire("TRADE_CLOSED")
  fire("TRADE_CLOSED")
  flushTimers()
  type, issecretvalue, S.partyName, S.partyUnit = realType, savedSecret, savedParty, savedUnit
  local errs = {}
  for i = logBefore + 1, #AC.db.log do
    if AC.db.log[i]:find("%[ERR%]") then errs[#errs + 1] = AC.db.log[i] end
  end
  check("secret strings in events log no ERR", #errs == 0, table.concat(errs, " || "))
  check("secret strings create no request", #AC.db.requests == reqBefore, #AC.db.requests - reqBefore)
  local src = io.open(ROOT .. "/Core/Core.lua"):read("*a")
  local body = src:match("function U%.str%(v%)(.-)\nend")
  check("U.str checks for a secret before comparing", body and body:find("isSecret", 1, true)
    and body:find("isSecret", 1, true) < (body:find('""', 1, true) or 0), body)
end

------------------------------------------------------------------------
-- UI: build every window and tab, run row initializer, run slash commands
------------------------------------------------------------------------
AC.UIConfig.Show("General")
do
  AC.UIConfig.Show("Chat")
  local cp = AC.UIConfig.frame.pages.Chat
  check("Chat: joined channels, monitored in green", cp.joined._text:find("|cff73dcaaGeneral - Undercity", 1, true) ~= nil,
    cp.joined._text)
  AC.db.chat.sources.channel = false
  cp.channelsLook()
  check("Chat: Channels off locks the names field", cp.chEdit._enabled == false)
  AC.db.chat.sources.channel = true
  cp.channelsLook()
  check("Chat: Channels on unlocks it", cp.chEdit._enabled == true)
  check("Chat: keyword editor starts on Intent", cp.keywordCurrent() == "intents"
    and cp.keywordBox.GetText():find("wtb", 1, true) ~= nil)
  cp.keywordTabs.buttons[4]._scripts.OnClick(cp.keywordTabs.buttons[4])
  check("Chat: switch to Always match", cp.keywordCurrent() == "custom" and cp.keywordBox.GetText() == "")
  cp.keywordBox.SetText("teleport me pls")
  cp.keywordTabs.buttons[1]._scripts.OnClick(cp.keywordTabs.buttons[1])
  check("Chat: switching lists saves the edited one", AC.db.chat.custom[1] == "teleport me pls")
  AC.db.chat.custom = {}
  AC.Matcher.Invalidate()
  cp.testText = "wtb port uc -> org"
  cp.runTest()
  check("Chat: tester shows MATCH with from and to", cp.testBadge.label._text == "MATCH"
    and cp.testResult._text:find("Undercity", 1, true) and cp.testResult._text:find("Orgrimmar", 1, true), cp.testResult._text)
  cp.testText = "WTS portals"
  cp.runTest()
  check("Chat: tester shows NO MATCH", cp.testBadge.label._text == "NO MATCH")
end
do
  AC.UIConfig.Show("Pricing")
  local pp = AC.UIConfig.frame.pages.Pricing
  local saved = AC.U.deepcopy(AC.db.pricing)
  AC.UIConfig.Select("Pricing")
  check("Pricing: runes in bags summary", pp.bagsInfo._text:find("enough for", 1, true) ~= nil
    or pp.bagsInfo._text:find("none", 1, true) ~= nil, pp.bagsInfo._text)
  AC.db.pricing.mode = "percent"
  pp.noReagent:SetChecked(true); pp.noReagent._scripts.OnClick(pp.noReagent)
  check("Pricing: no rune locks percent and switches to a fixed price", AC.db.pricing.noReagent == true
    and AC.db.pricing.mode == "flat" and pp.mode.buttons[2]._enabled == false and pp.flatLabel._text == "Price")
  check("Pricing: rune rows grayed out", pp.manualEdit._enabled == false and pp.runeInfo._text == "not needed")
  pp.flatEdit:SetText("15s"); pp.flatEdit._scripts.OnEnterPressed(pp.flatEdit)
  check("Pricing: fixed price saved, preview shows it", AC.db.pricing.flat == 1500 and pp.preview._text == "15s",
    pp.preview._text)
  pp.flatEdit:SetText("abc"); pp.flatEdit._scripts.OnEnterPressed(pp.flatEdit)
  check("Pricing: invalid amount rejected", AC.db.pricing.flat == 1500)
  pp.mode.buttons[1]._scripts.OnClick(pp.mode.buttons[1])
  check("Pricing: Off hides the fields", AC.db.pricing.mode == "off" and pp.offHint._shown and not pp.flatEdit._shown
    and AC.Pricing.MinPrice() == nil)
  AC.db.pricing = saved
end
do
  AC.UIConfig.Show("Log")
  local lp = AC.UIConfig.frame.pages.Log
  check("Log: shows lines and a 'no errors' badge", lp.box.GetText() ~= "" and lp.errBadge.label._text == "no errors")
  lp.group.buttons[3]._scripts.OnClick(lp.group.buttons[3])
  check("Log: Errors filter shows nothing when there are none", lp.box.GetText() == "")
  lp.group.buttons[2]._scripts.OnClick(lp.group.buttons[2])
  local onlyReq = true
  for line in (lp.box.GetText() .. "\n"):gmatch("(.-)\n") do
    if line ~= "" and not ({ REQ = 1, MATCH = 1, ACT = 1, EVT = 1, TRADE = 1, PORTAL = 1, PRICE = 1 })[AC.LogMod.category(line)] then
      onlyReq = false
    end
  end
  check("Log: Requests filter keeps request categories only", onlyReq and lp.box.GetText() ~= "")
  lp.group.buttons[1]._scripts.OnClick(lp.group.buttons[1])
  lp.search:SetText("NEW <"); lp.search._scripts.OnEnterPressed(lp.search)
  check("Log: search", lp.box.GetText():find("NEW <", 1, true) ~= nil and not lp.box.GetText():find("[UI]", 1, true))
  lp.search:SetText(""); lp.search._scripts.OnEnterPressed(lp.search)
  local before = lp.shownText
  lp.box.edit._scripts.OnTextChanged(lp.box.edit, true)
  check("Log: read only", lp.box.GetText() == before)
end
for _, tab in ipairs({ "Messages", "Portals", "Chat", "Pricing", "Requests", "Log", "General" }) do
  AC.UIConfig.Select(tab)
end
check("config window built", AC.UIConfig.frame ~= nil)
local reqPage = AC.UIConfig.frame.pages.Requests
check("requests table has data", reqPage.table.scrollBox and reqPage.table.scrollBox._provider and #reqPage.table.scrollBox._provider.data >= 3)
check("row initializer captured", capturedInit ~= nil)
if capturedInit then
  local rowStub = newFrame("Frame")
  local data = reqPage.table.scrollBox._provider.data
  capturedInit(rowStub, data[1])
  capturedInit(rowStub, data[2])
  check("row cells filled", rowStub.cells and #rowStub.cells == 6 and rowStub.cells[2]._text ~= "")
end
-- summary numbers
check("earned tile shows the tips", reqPage.tiles.earned.value._text:find("3g", 1, true) ~= nil, reqPage.tiles.earned.value._text)
check("counts line", reqPage.counts._text:find("shown", 1, true) ~= nil)
reqPage.fStatus.buttons[3]._scripts.OnClick(reqPage.fStatus.buttons[3])
local failedRows = #reqPage.table.scrollBox._provider.data
reqPage.fStatus.buttons[1]._scripts.OnClick(reqPage.fStatus.buttons[1])
check("status filter Failed shows fewer rows", failedRows < #reqPage.table.scrollBox._provider.data)
do
  reqPage.fPeriod.buttons[5]._scripts.OnClick(reqPage.fPeriod.buttons[5])
  local allRows = #reqPage.table.scrollBox._provider.data
  local old = AC.db.requests[1].created
  AC.db.requests[1].created = time() - 7200
  reqPage.fPeriod.buttons[2]._scripts.OnClick(reqPage.fPeriod.buttons[2])
  check("period filter 1 h hides a 2 h old request", #reqPage.table.scrollBox._provider.data == allRows - 1)
  AC.db.requests[1].created = old
  reqPage.fPeriod.buttons[5]._scripts.OnClick(reqPage.fPeriod.buttons[5])
end
reqPage.search:SetText("zzz nobody"); reqPage.search._scripts.OnEnterPressed(reqPage.search)
check("search with no hit: empty list, tiles at zero", #reqPage.table.scrollBox._provider.data == 0
  and reqPage.tiles.earned.value._text == "0")
reqPage.search:SetText(""); reqPage.search._scripts.OnEnterPressed(reqPage.search)
AC.UIClient.Refresh()
check("client window refreshes", AC.UIClient.queueTitle._text:find("QUEUE", 1, true) ~= nil)

local cmd = SlashCmdList.ARCANECONCIERGE
for _, c in ipairs({ "", "client", "log", "requests", "help", "stats", "status", "scan", "debug on", "debug off", "on", "off", "on",
  "test wtb port to org", "test wtb tp to moonglade", "sim Foo Bar wtb port uc", "bogus" }) do
  cmd(c)
end
check("sim request created", AC.Requests.FindActiveByName("Foo") ~= nil)
check("slash sent nothing", #calls.whisper == 3 and #calls.invite == 1)

------------------------------------------------------------------------
-- fixes after the first real session (2026-12-01)
------------------------------------------------------------------------
-- General is monitored by default
now = now + 30
fire("CHAT_MSG_CHANNEL", "WTB portal to OG", "Kelvar Ironvale", "", "1. General - Undercity", "", "", 0, 0, "General - Undercity")
local gen = AC.Requests.FindActiveByName("Kelvar Ironvale")
check("General channel creates a request", gen ~= nil and gen.destKey == "orgrimmar")

-- "X is already in a group." undoes the invited status
AC.Session.Invite(gen)
check("invited before system message", gen.status == "invited")
fire("CHAT_MSG_SYSTEM", "Kelvar Ironvale is already in a group.")
check("already in a group -> back to detected", gen.status == "detected" and gen.invited == false
  and gen.inviteFailed == "already in a group", gen.status)
check("client from General is in Undercity", gen.fromZone == "Undercity", tostring(gen.fromZone))
AC.UIClient.Refresh()
local function queueRowOf(r)
  for _, row in ipairs(AC.UIClient.queue) do if row.reqId == r.id then return row end end
end
local grow = queueRowOf(gen)
check("queue row shows invite failure badge", grow and grow.badge._shown and grow.badge.label._text == "IN GROUP"
  and not grow.dest._text:find("(", 1, true), grow and grow.badge.label._text)
AC.Session.Invite(gen)
check("invite again clears the failure", gen.status == "invited" and gen.inviteFailed == false)
fire("CHAT_MSG_SYSTEM", "Kelvar Ironvaleson declines your group invitation.")
check("a longer name in a system message does not hit this client", gen.status == "invited")

-- after Skip the same player is ignored for repeatMinutes; a direct whisper still counts
fire("CHAT_MSG_YELL", "WTB portal Org", "Rook Tanner")
local tr = AC.Requests.FindActiveByName("Rook Tanner")
check("yell request", tr ~= nil)
AC.Session.Finish(tr, "skipped", "test")
local nBefore = #AC.db.requests
now = now + 30
fire("CHAT_MSG_YELL", "WTB portal Org", "Rook Tanner")
check("skipped player ignored", #AC.db.requests == nBefore)
tr.finished = time() - 11 * 60
now = now + 30
fire("CHAT_MSG_YELL", "WTB portal Org", "Rook Tanner")
check("ignored only for repeatMinutes", #AC.db.requests == nBefore + 1)
local tr2 = AC.Requests.FindActiveByName("Rook Tanner")
check("yell request has my zone as source", tr2.fromZone == "Undercity", tostring(tr2.fromZone))
AC.Session.Finish(tr2, "skipped", "test")
now = now + 30
fire("CHAT_MSG_WHISPER", "inv pls, port to org", "Rook Tanner")
check("whisper from a skipped player is ignored too", #AC.db.requests == nBefore + 1)
local tr3 = AC.db.requests[#AC.db.requests]
tr3.finished = time() - 11 * 60
now = now + 30
fire("CHAT_MSG_YELL", "WTB portal Org", "Rook Tanner")
local tr4 = AC.Requests.FindActiveByName("Rook Tanner")
AC.Session.Finish(tr4, "cancelled", "test")
now = now + 30
fire("CHAT_MSG_YELL", "WTB portal Org", "Rook Tanner")
check("Cancel does not ignore the player", AC.Requests.FindActiveByName("Rook Tanner") ~= nil)
AC.Session.Finish(AC.Requests.FindActiveByName("Rook Tanner"), "cancelled", "test")

-- migration of old saved settings adds the new defaults once
local old = { version = 1, expireMinutes = 10, chat = { channels = { "Trade" }, intents = { "wtb", "BUY" } } }
AC.Migrate(old)
check("migration adds General and buying", old.version == 5 and old.expireMinutes == nil and #old.chat.channels == 2
  and old.chat.channels[2] == "General" and #old.chat.intents == 3 and old.chat.intents[3] == "buying")
AC.Migrate(old)
check("migration runs once", #old.chat.channels == 2)
check("fresh db is version 5", AC.db.version == 5 and AC.db.expireSeconds == 60 and AC.db.inviteTimeoutSeconds == 15)

-- portal to the city I am standing in (stub zone: Undercity)
check("zone Undercity", AC.CurrentCity() and AC.CurrentCity().key == "undercity")
check("zone Stormwind City", AC.DestByZone("Stormwind City").key == "stormwind")
check("only the 6 Forever cities", #AC.destinations == 6 and AC.DestByKey("dalaran") == nil)
check("Horde list shows 3 portals", #AC.Portals.ListForUI() == 3)
check("zone Tirisfal is not a city", AC.DestByZone("Tirisfal Glades") == nil)
check("same city default is gray", AC.db.chat.sameCity == "gray")
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
check("queue empty after cleanup", #AC.Session.Queue() == 0)
now = now + 30
fire("CHAT_MSG_CHANNEL", "WTB Portal from TB -> UC", "Dinerya Lolsen", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local dn = AC.Requests.FindActiveByName("Dinerya Lolsen")
check("same city request is created, grayed", dn ~= nil and dn.sameCity == true)
check("from TB is the client location", dn.fromZone == "Thunder Bluff", tostring(dn.fromZone))
AC.UIClient.Refresh()
check("queue row is gray", AC.UIClient.queue[1].name._text:find("|cff808080", 1, true) == 1, AC.UIClient.queue[1].name._text)
check("queue row shows where the client is", AC.UIClient.queue[1].from._text:find("Thunder Bluff", 1, true) ~= nil)
AC.Session.SetDest(dn, "orgrimmar")
check("destination changed -> no longer grayed", dn.sameCity == false and dn.destKey == "orgrimmar")
AC.Session.SetDest(dn, nil)
check("destination cleared", dn.destKey == nil and dn.destName == nil and dn.sameCity == false)
AC.db.chat.sameCity = "hide"
local nHide = #AC.db.requests
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to uc", "Hidden Guy", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
check("same city hidden", #AC.db.requests == nHide)
AC.db.chat.sameCity = "gray"
AC.UIConfig.Select("General")

------------------------------------------------------------------------
-- client window: phases, queue [Inv], misclick guard, Done / Next
------------------------------------------------------------------------
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
local function click(b) b._scripts.OnClick(b) end
local P = AC.UIClient.PhaseOf
check("phases", P(nil) == 0 and P({ status = "detected" }) == 1 and P({ status = "invited" }) == 1
  and P({ status = "joined" }) == 2 and P({ status = "cast" }) == 2 and P({ status = "completed" }) == 3)
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to org", "First Client", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Second Client", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local c1, c2 = AC.Requests.FindActiveByName("First Client"), AC.Requests.FindActiveByName("Second Client")
AC.UIClient.Refresh()
check("oldest first in the queue", AC.UIClient.queue[1].reqId == c1.id and AC.UIClient.queue[2].reqId == c2.id
  and not AC.UIClient.queue[3].name._shown)
check("no one in progress", #AC.Session.InProgress() == 0 and AC.UIClient.progressEmpty._shown)
check("empty progress card: no column headers, small card, 10 queue rows fit",
  AC.UIClient.progressHeads[1]._shown == false and AC.UIClient.queueVisible == 10, tostring(AC.UIClient.queueVisible))
check("header shows listening", AC.UIClient.listenButton.text._text == "Listening")
do
  local orig = C_Item.GetItemCount
  local rf = AC.UIClient.runes
  AC.UIClient.RefreshRunes()
  check("header: 10 runes, normal color", rf.text._text == "10 runes" and rf.color == AC.UI.C.dim)
  C_Item.GetItemCount = function() return 4 end
  fire("BAG_UPDATE_DELAYED")
  check("header: 4 runes yellow", rf.count == 4 and rf.color[1] == 1 and rf.color[2] == 0.85)
  C_Item.GetItemCount = function() return 2 end
  AC.UIClient.RefreshRunes()
  check("header: 2 runes red", rf.color == AC.UI.C.danger)
  AC.db.pricing.noReagent = true
  AC.UIClient.RefreshRunes()
  check("header: runes hidden when no rune is needed", rf._shown == false)
  AC.db.pricing.noReagent = false
  C_Item.GetItemCount = orig
  AC.UIClient.RefreshRunes()
end
check("Inv is the primary button, Skip and Cancel are quiet", AC.UIClient.queue[1].inv.primary == true
  and AC.UIClient.queue[1].skip.quiet == true and AC.UIClient.queue[1].cancel.quiet == true)
do
  local C = AC.UI.C
  local base = { status = "detected", created = time() }
  check("wait color: fresh is gray", AC.UIClient.WaitColor(base) == C.muted)
  check("wait color: 40 s old is orange", AC.UIClient.WaitColor({ status = "detected", created = time() - 40 }) == C.orange)
  check("wait color: 55 s old is red", AC.UIClient.WaitColor({ status = "detected", created = time() - 55 }) == C.danger)
  check("wait color: a repeat message resets it", AC.UIClient.WaitColor({ status = "detected", created = time() - 55, lastSeen = time() }) == C.muted)
end
local nInv, nWh = #calls.invite, #calls.whisper
click(AC.UIClient.queue[2].inv)
check("Inv right after the queue changed is ignored", #calls.invite == nInv)
now = now + 1
click(AC.UIClient.queue[2].inv)
check("Inv in a queue row invites that client", #calls.invite == nInv + 1 and calls.invite[#calls.invite] == "Second Client"
  and c2.status == "invited")
check("invited client stays in the queue until they join", AC.Session.Queue()[2] == c2)
AC.UIClient.Refresh()
check("manually invited row shows 'inv' countdown", AC.UIClient.queue[2].invState.label._text:find("inv ", 1, true) ~= nil
  and AC.UIClient.queue[2].inv._shown == false and AC.UIClient.queue[1].inv._shown == true)
click(AC.UIClient.queue[1].whisper)
check("Whisper in a queue row", #calls.whisper == nWh + 1 and calls.whisper[#calls.whisper].target == "First Client")
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Third Client", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local c3 = AC.Requests.FindActiveByName("Third Client")

-- Second and Third join my group: both move to In progress, one cast button for Orgrimmar (2)
AC.Session.portals.orgrimmar = nil -- the portal of the first flow is closed by now
S.party = { { "Second", "Client" }, { "Third", "Client" } }
fire("GROUP_ROSTER_UPDATE")
check("joined clients in progress", #AC.Session.InProgress() == 2 and c2.status == "joined" and c3.status == "joined")
check("queue keeps only First", #AC.Session.Queue() == 1 and AC.Session.Queue()[1] == c1)
now = now + 1
AC.UIClient.Refresh()
local b1 = _G.ArcaneConciergeCastButton1
check("one cast button for two clients", b1._text == "Cast Portal: Orgrimmar (2)" and b1._attrs.spell == 11417, b1._text)
local function plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
check("progress rows", plain(AC.UIClient.progress[1].name._text) == "Second Client"
  and plain(AC.UIClient.progress[2].name._text) == "Third Client", AC.UIClient.progress[1].name._text)
check("progress card grows, queue shows fewer rows", AC.UIClient.progressHeads[1]._shown == true
  and AC.UIClient.queueVisible < 10 and AC.UIClient.queueVisible >= 5, tostring(AC.UIClient.queueVisible))
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 11417)
check("one portal serves both", c2.castAt ~= nil and c3.castAt ~= nil and c2.status == "cast" and c3.status == "cast")
check("rune cost split between them", c2.runeCost == 1000 and c3.runeCost == 1000, tostring(c2.runeCost))
check("portal countdown starts", AC.db.portalSeconds == 60 and AC.Session.PortalLeft("orgrimmar") ~= nil
  and #AC.Session.OpenPortals() == 1)
-- a client who joins while the portal is open uses it: served by that cast, no rune cost, arrival detected
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Late Client", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local c4 = AC.Requests.FindActiveByName("Late Client")
S.party = { { "Second", "Client" }, { "Third", "Client" }, { "Late", "Client" } }
fire("GROUP_ROSTER_UPDATE")
check("late joiner: served by the open portal", c4.castAt == AC.Session.portals.orgrimmar.at and c4.status == "cast"
  and c4.runeCost == 0 and c4.lateForPortal == true, tostring(c4.status))
check("late joiner: the others keep their rune share", c2.runeCost == 1000 and c3.runeCost == 1000)
S.partyZone = "Orgrimmar"
AC.Session.RefreshZones()
check("late joiner: arrival detected", c4.arrivedAt ~= nil and c4.zone == "Orgrimmar")
S.partyZone = "Undercity"
c2.arrivedAt, c3.arrivedAt = nil, nil
S.party = { { "Second", "Client" }, { "Third", "Client" } }
fire("GROUP_ROSTER_UPDATE")
check("late joiner who leaves after the portal -> completed", c4.status == "completed", c4.status)
AC.UIClient.Refresh()
check("progress row shows the portal countdown", AC.UIClient.progress[1].state._text:find("portal open", 1, true) ~= nil,
  AC.UIClient.progress[1].state._text)
check("open portal badge next to the cast buttons", AC.UIClient.portalBadges[1]._shown
  and AC.UIClient.portalBadges[1].label._text:find("Orgrimmar portal open", 1, true) ~= nil)
AC.Session.portals.orgrimmar.at = AC.Session.portals.orgrimmar.at - 61
check("portal closes after portalSeconds", AC.Session.PortalLeft("orgrimmar") == nil and #AC.Session.OpenPortals() == 0)
AC.UIClient.UpdateTimes()
check("portal badge hides when it closes", AC.UIClient.portalBadges[1]._shown == false)
AC.Session.OnTradeFinished({ "Second Client" }, 5000, true)
check("tip after shared portal", c2.status == "completed" and c2.profit == 4000, tostring(c2.profit))
AC.UIClient.Refresh()
check("completed row offers Next", AC.UIClient.progress[1].done._text == "Next")
now = now + 1
click(AC.UIClient.progress[1].done)
check("Next takes a completed client off the list", c2.dismissed == true and #AC.Session.InProgress() == 1)
-- Third leaves after the portal without a tip
S.party = { { "Second", "Client" } }
fire("GROUP_ROSTER_UPDATE")
check("left after portal, no tip -> completed", c3.status == "completed" and (c3.earned or 0) == 0, c3.status)
-- First joins and leaves before the portal
S.party = { { "Second", "Client" }, { "First", "Client" } }
fire("GROUP_ROSTER_UPDATE")
check("First joined", c1.status == "joined")
S.party = { { "Second", "Client" } }
fire("GROUP_ROSTER_UPDATE")
check("left before the portal -> cancelled", c1.status == "cancelled", c1.status)
S.party = {}
fire("GROUP_ROSTER_UPDATE")
check("nobody in progress", #AC.Session.InProgress() == 0)
S.party = nil

-- Skip and Cancel from queue rows
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Skip Me", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
now = now + 1
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Cancel Me", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
AC.UIClient.Refresh()
now = now + 1
click(AC.UIClient.queue[1].skip)
check("Skip in a queue row", AC.Requests.FindActiveByName("Skip Me") == nil)
AC.UIClient.Refresh()
now = now + 1
click(AC.UIClient.queue[1].cancel)
check("Cancel in a queue row", AC.Requests.FindActiveByName("Cancel Me") == nil)
AC.UIClient.UpdateTimes()
check("time column ticks", AC.UIClient.frame._scripts.OnUpdate ~= nil)
check("matcher: from is not the destination", (function()
  local r = AC.Matcher.Evaluate("WTB portal UC from TB", AC.db.chat, AC.AllDestinations(), { source = "channel" })
  return r.matched and r.dest.key == "undercity" and r.from and r.from.key == "thunderbluff"
end)())

------------------------------------------------------------------------
-- silent /who on click: where is the client?
------------------------------------------------------------------------
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Silent Fox", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local sb = AC.Requests.FindActiveByName("Silent Fox")
check("trade request has no location", sb.fromZone == nil and AC.Who.Wanted(sb))
AC.UIClient.Refresh()
check("From shows click hint", AC.UIClient.queue[1].from._text:find("click", 1, true) ~= nil, AC.UIClient.queue[1].from._text)
now = now + 1
local nW = #who.sent
click(AC.UIClient.queue[1].whisper)
check("Whisper also sends a who", #who.sent == nW + 1 and who.sent[#who.sent] == 'n-"Silent Fox"' and who.toUi[#who.toUi] == true)
AC.UIClient.Refresh()
check("From shows checking", AC.UIClient.queue[1].from._text:find("checking", 1, true) ~= nil)
check("second who while waiting is skipped", AC.Who.LookUp(sb, "test") == false and #who.sent == nW + 1)
who.results = { { fullName = "Silent Fox", area = "Grom'gol Base Camp", level = 37, classStr = "Rogue" } }
fire("WHO_LIST_UPDATE")
check("who result sets the location", sb.fromZone == "Grom'gol Base Camp" and sb.level == 37 and sb.class == "Rogue",
  tostring(sb.fromZone))
check("who back to chat mode", who.toUi[#who.toUi] == false and AC.Who.pending == nil)
AC.UIClient.Refresh()
check("From shows the who zone, orange (not my zone)", AC.UIClient.queue[1].from._text == "|cffffaa33Grom'gol Base Camp|r",
  AC.UIClient.queue[1].from._text)
now = now + 1
click(AC.UIClient.queue[1].inv)
check("Inv does not repeat a who once the location is known", #who.sent == nW + 1)
click(AC.UIClient.queue[1].fromBtn)
check("clicking From asks again", #who.sent == nW + 2)
who.results = {}
fire("WHO_LIST_UPDATE")
check("not found is recorded", sb.whoMissing == true)
-- no answer at all: the timeout restores the chat mode
now = now + 10
AC.Who.LookUp(sb, "test timeout")
flushTimers()
check("who timeout clears the pending lookup", AC.Who.pending == nil and who.toUi[#who.toUi] == false)
-- server cooldown: the pending lookup ends at once and new lookups wait
check("cooldown parser", AC.Who.ParseCooldown("You must wait 5 seconds before using /who again.") == 5
  and AC.Who.ParseCooldown("You must wait a moment longer before using /who again.") == 10
  and AC.Who.ParseCooldown("wait 5 seconds") == nil)
now = now + 10
AC.Who.LookUp(sb, "test cooldown")
fire("CHAT_MSG_SYSTEM", "You must wait 5 seconds before using /who again.")
check("cooldown ends the pending lookup", AC.Who.pending == nil and who.toUi[#who.toUi] == false)
local nCd = #who.sent
check("lookup during the cooldown is skipped", AC.Who.LookUp(sb, "test") == false and #who.sent == nCd
  and AC.Who.CooldownLeft() > 0)
AC.UIClient.Refresh()
now = now + 7
check("cooldown is over", AC.Who.CooldownLeft() == 0)
-- another /who (the player or another addon) replaces ours
AC.Who.LookUp(sb, "test foreign")
C_FriendList.SendWho("someone else")
check("foreign /who cancels our lookup", AC.Who.pending == nil)
-- the route set by another addon is given back after our lookup
now = now + 10
C_FriendList.SetWhoToUi(true) -- another addon wants Who results in the UI
AC.Who.LookUp(sb, "test route")
who.results = {}
fire("WHO_LIST_UPDATE")
check("previous Who route restored", who.toUi[#who.toUi] == true)
C_FriendList.SetWhoToUi(false)
-- WHO_LIST_UPDATE without our lookup (manual /who) is ignored
who.results = { { fullName = "Silent Fox", area = "Orgrimmar" } }
fire("WHO_LIST_UPDATE")
check("manual who does not change requests", sb.fromZone == "Grom'gol Base Camp")
AC.Session.Finish(sb, "cancelled", "test cleanup")

------------------------------------------------------------------------
-- expiry: queue after 60 s without activity, invited after 15 s without joining
------------------------------------------------------------------------
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
local function newReq(name)
  now = now + 30
  fire("CHAT_MSG_CHANNEL", "wtb port to org", name, "", "2. Trade - French 16", "", "", 0, 0, "Trade")
  return AC.Requests.FindActiveByName(name)
end
local e1, e2, e3, e4 = newReq("Old Detected"), newReq("Old But Repeated"), newReq("Slow Invitee"), newReq("Fresh One")
e1.created = time() - 61
e2.created = time() - 200
e2.lastSeen = time() - 10
AC.Session.Invite(e3)
e3.invitedAt = time() - 16
AC.Requests.Sweep()
check("queued request expires after 60 s", e1.status == "timeout", e1.status)
check("a repeat message keeps it in the queue", e2.status == "detected", e2.status)
check("invited, not joined in 15 s -> gone", e3.status == "timeout" and e3.timeoutReason == "invite", e3.status)
check("fresh request stays", e4.status == "detected")
AC.Session.Whisper(e4, "portal")
e4.created = time() - 100
AC.Requests.Sweep()
check("my whisper keeps it in the queue", e4.status == "whispered", e4.status)
-- the late invitee accepts after all
S.party = { { "Slow", "Invitee" } }
fire("GROUP_ROSTER_UPDATE")
check("late join revives the request", e3.status == "joined" and e3.inGroup == true and e3.finished == nil, e3.status)
S.party = {}
fire("GROUP_ROSTER_UPDATE")
S.party = nil
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end

-- auto-invite only with a known location
AC.db.autoInvite, AC.db.autoInviteKnownOnly = true, true
AC.Session.autoTimes = {}
local nK = #calls.invite
newReq("Unknown Place")
check("known-only: Trade request without location is not auto-invited", #calls.invite == nK)
do
  local up = AC.Requests.FindActiveByName("Unknown Place")
  AC.Who.pending, AC.Who.nextWho = nil, 0
  AC.Who.LookUp(up, "test")
  who.results = { { fullName = "Unknown Place", area = "Undercity", level = 30, classStr = "Warrior" } }
  fire("WHO_LIST_UPDATE")
  check("known-only: /who finds the client in my zone -> auto-invited now", up.fromZone == "Undercity"
    and #calls.invite == nK + 1 and calls.invite[#calls.invite] == "Unknown Place" and up.autoInvited == true)
  AC.Session.Finish(up, "cancelled", "test cleanup")
  nK = #calls.invite
  newReq("Other City Guy")
  local oc = AC.Requests.FindActiveByName("Other City Guy")
  now = now + 10
  AC.Who.pending, AC.Who.nextWho = nil, 0
  AC.Who.LookUp(oc, "test")
  who.results = { { fullName = "Other City Guy", area = "Thunder Bluff" } }
  fire("WHO_LIST_UPDATE")
  check("known-only: /who finds the client elsewhere -> not invited", oc.fromZone == "Thunder Bluff" and #calls.invite == nK)
  AC.Session.Finish(oc, "cancelled", "test cleanup")
end
do
  AC.db.autoInviteKnownOnly = false
  local n0 = #calls.invite
  now = now + 30
  fire("CHAT_MSG_CHANNEL", "wtb portal pls", "Later Dest", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
  local ld = AC.Requests.FindActiveByName("Later Dest")
  check("no destination yet: not auto-invited", ld and not ld.destKey and #calls.invite == n0)
  now = now + 30
  fire("CHAT_MSG_CHANNEL", "wtb portal to org pls", "Later Dest", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
  check("destination from a repeat message -> auto-invited now", ld.destKey == "orgrimmar" and #calls.invite == n0 + 1)
  AC.Session.Finish(ld, "cancelled", "test cleanup")
  AC.db.autoInviteKnownOnly = true
  nK = #calls.invite
end
now = now + 30
fire("CHAT_MSG_CHANNEL", "WTB portal to OG", "Known Place", "", "1. General - Undercity", "", "", 0, 0, "General - Undercity")
check("known-only: General request is auto-invited", #calls.invite == nK + 1 and calls.invite[#calls.invite] == "Known Place")
newReq("Elsewhere Guy")
local eg = AC.Requests.FindActiveByName("Elsewhere Guy")
AC.Session.Finish(eg, "cancelled", "test cleanup")
now = now + 30
fire("CHAT_MSG_CHANNEL", "WTB portal TB -> Org", "Far Away", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local fa = AC.Requests.FindActiveByName("Far Away")
check("known-only: client known to be in another city is not auto-invited", fa and fa.fromZone == "Thunder Bluff"
  and #calls.invite == nK + 1)
check("IsHere", AC.IsHere("Undercity") and AC.IsHere("undercity") and not AC.IsHere("Thunder Bluff") and not AC.IsHere(nil))
AC.UIClient.Refresh()
local farRow
for _, row in ipairs(AC.UIClient.queue) do if row.reqId == fa.id then farRow = row end end
check("From is orange for a client elsewhere", farRow and farRow.from._text:find("|cffffaa33", 1, true) == 1)
AC.db.autoInvite, AC.db.autoInviteKnownOnly = false, false
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end

------------------------------------------------------------------------
-- "X -> Y" = from X to Y; configurable aliases
------------------------------------------------------------------------
local function fromTo(text)
  local r = AC.Matcher.Evaluate(text, AC.db.chat, AC.AllDestinations(), { source = "channel" })
  return r.matched, r.dest and r.dest.key, r.from and r.from.key
end
for _, c in ipairs({
  { "WTB portal OG -> UC", "undercity", "orgrimmar" },
  { "wtb port og->uc", "undercity", "orgrimmar" },
  { "WTB portal UC > TB", "thunderbluff", "undercity" },
  { "wtb portal org => uc 1g", "undercity", "orgrimmar" },
  { "WTB Portal from TB -> UC", "undercity", "thunderbluff" },
  { "WTB portal to org", "orgrimmar", nil },
  { "lf mage portal uc to ogri", "orgrimmar", "undercity" },
  { "wtb port tb 2 org", "orgrimmar", "thunderbluff" },
  { "need portal from tb to uc", "undercity", "thunderbluff" },
  { "wtb port uc to me", "undercity", nil },
}) do
  local m, dest, from = fromTo(c[1])
  check("arrow: " .. c[1], m and dest == c[2] and from == c[3],
    string.format("matched=%s dest=%s from=%s", tostring(m), tostring(dest), tostring(from)))
end
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
now = now + 30
fire("CHAT_MSG_CHANNEL", "WTB portal OG -> UC", "Gio Cuzinski", "", "4. Trade (Services) - French 16", "", "", 0, 0, "Trade (Services)")
local gio = AC.Requests.FindActiveByName("Gio Cuzinski")
check("arrow request: client location is Orgrimmar", gio and gio.fromZone == "Orgrimmar" and gio.destKey == "undercity",
  gio and tostring(gio.fromZone))
check("arrow request: my city -> grayed", gio and gio.sameCity == true)
AC.Session.Finish(gio, "cancelled", "test cleanup")

local m0 = fromTo("wtb portal to om")
check("unknown alias om does not match", not m0)
AC.SetAliases("orgrimmar", { "org", "og", "orgrimmar", " OM " })
check("user aliases stored", #AC.db.portals.aliases.orgrimmar == 4 and AC.db.portals.aliases.orgrimmar[4] == "om")
local m1, d1 = fromTo("wtb portal to om")
check("user alias om matches Orgrimmar", m1 and d1 == "orgrimmar")
local m2, d2, f2 = fromTo("wtb portal om -> uc")
check("user alias works as the source too", m2 and d2 == "undercity" and f2 == "orgrimmar")
check("removed alias ogri no longer matches", not fromTo("wtb portal to ogri"))
local m3, d3, f3 = fromTo("lf mage portal uc to om")
check("user alias after 'X to': from UC, to Orgrimmar", m3 and d3 == "orgrimmar" and f3 == "undercity")
AC.UIConfig.Select("Portals")
local prow
for _, row in ipairs(AC.UIConfig.frame.pages.Portals.rows) do
  if row.cb.destKey == "orgrimmar" then prow = row end
end
check("Portals tab shows the aliases", prow and prow.alias._text:find("om", 1, true) ~= nil, prow and prow.alias._text)
do
  local pp = AC.UIConfig.frame.pages.Portals
  local tbRow
  for _, row in ipairs(pp.rows) do if row.cb.destKey == "thunderbluff" then tbRow = row end end
  check("Portals tab: 3 Horde rows, 4th hidden", pp.rows[3].frame._shown and not pp.rows[4].frame._shown)
  check("unlearned portal: switch disabled, level hint", tbRow and tbRow.cb._enabled == false
    and tbRow.status._text:find("level 50 (you are 42)", 1, true) ~= nil, tbRow and tbRow.status._text)
  prow.cb:SetChecked(false); prow.cb._scripts.OnClick(prow.cb)
  check("Offer off: Orgrimmar not offered", AC.Portals.CanOffer("orgrimmar") == false
    and prow.status._text:find("not offered", 1, true) ~= nil)
  prow.cb:SetChecked(true); prow.cb._scripts.OnClick(prow.cb)
  check("Offer on again", AC.Portals.CanOffer("orgrimmar") == true)
  AC.Portals.SetOffer("thunderbluff", true)
  check("an unlearned portal is never offered", AC.Portals.CanOffer("thunderbluff") == false)
  AC.db.portals.offer.thunderbluff = nil
end
AC.SetAliases("orgrimmar", nil)
check("reset restores the default aliases", AC.db.portals.aliases.orgrimmar == nil and fromTo("wtb portal to ogri")
  and not fromTo("wtb portal to om"))
AC.SetAliases("orgrimmar", { "orgrimmar", "org", "ogrimmar", "ogri", "og" })
check("setting the defaults again stores nothing", AC.db.portals.aliases.orgrimmar == nil)

------------------------------------------------------------------------
-- automatic messages: after my invite, when the client joins, after a tip (each off by default)
------------------------------------------------------------------------
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
flushTimers()
local am = AC.db.autoMessages
check("auto messages off by default", not am.invite.enabled and not am.join.enabled and not am.tip.enabled)
local function lastWhisper() return calls.whisper[#calls.whisper] end
local w0 = #calls.whisper
local q1 = newReq("Quiet Client")
AC.Session.Invite(q1)
flushTimers()
check("no auto message when switched off", #calls.whisper == w0)
AC.Session.Finish(q1, "cancelled", "test cleanup")

am.invite.enabled, am.join.enabled, am.tip.enabled = true, true, true
local savedTexts = { invite = am.invite.text, join = am.join.text, tip = am.tip.text }
local a1 = newReq("Auto Msg")
AC.Session.Invite(a1)
check("invite message waits for the delay", #calls.whisper == w0)
flushTimers()
check("invite message sent", #calls.whisper == w0 + 1 and lastWhisper().target == "Auto Msg"
  and lastWhisper().msg:find("Invite sent", 1, true) ~= nil, lastWhisper() and lastWhisper().msg)
AC.Session.Invite(a1)
flushTimers()
check("invite message only once per client", #calls.whisper == w0 + 1)
S.party = { { "Auto", "Msg" } }
fire("GROUP_ROSTER_UPDATE")
flushTimers()
check("join message sent", #calls.whisper == w0 + 2 and lastWhisper().msg:find("Opening Orgrimmar", 1, true) ~= nil, lastWhisper().msg)
AC.Session.OnTradeFinished({ "Auto Msg" }, 12500, true)
flushTimers()
check("tip message with the amount", #calls.whisper == w0 + 3 and lastWhisper().msg:find("1g 25s", 1, true) ~= nil,
  lastWhisper().msg)
S.party = {}
fire("GROUP_ROSTER_UPDATE")
S.party = nil

-- invite that fails ("already in a group") cancels the invite message
local a2 = newReq("Busy Guy")
AC.Session.Invite(a2)
fire("CHAT_MSG_SYSTEM", "Busy Guy is already in a group.")
flushTimers()
check("failed invite: no invite message", #calls.whisper == w0 + 3)
-- client joins before the delay ends: the invite message is skipped, the join message is sent
local a3 = newReq("Fast Joiner")
AC.Session.Invite(a3)
S.party = { { "Fast", "Joiner" } }
fire("GROUP_ROSTER_UPDATE")
flushTimers()
check("fast join: only the join message", #calls.whisper == w0 + 4 and lastWhisper().msg:find("Opening", 1, true) ~= nil)
S.party = {}
fire("GROUP_ROSTER_UPDATE")
S.party = nil
-- empty text is not sent
am.invite.text = "   "
local a4 = newReq("Empty Text")
AC.Session.Invite(a4)
flushTimers()
check("empty auto message not sent", #calls.whisper == w0 + 4)
am.invite.text = savedTexts.invite
-- rate limit
am.maxPerMinute = 1
AC.Session.autoMsgTimes = { GetTime() }
local a5 = newReq("Limited Guy")
AC.Session.Invite(a5)
flushTimers()
check("auto messages per minute limit", #calls.whisper == w0 + 4)
am.maxPerMinute = 10
AC.Session.autoMsgTimes = {}
-- destination unknown: the invite message becomes the Ask message (once), the join message is then skipped
do
  local nd = newReq("No Dest")
  nd.destKey, nd.destName = nil, nil
  local before = #calls.whisper
  AC.Session.Invite(nd)
  flushTimers()
  check("unknown destination: Ask instead of the invite message", #calls.whisper == before + 1
    and lastWhisper().msg == AC.db.messages.ask and nd.askedAt ~= nil, lastWhisper().msg)
  S.party = { { "No", "Dest" } }
  fire("GROUP_ROSTER_UPDATE")
  flushTimers()
  check("unknown destination: no second ask on join", #calls.whisper == before + 1)
  AC.Session.OnTradeFinished({ "No Dest" }, 5000, true)
  flushTimers()
  check("tip message without {destination} is still sent", #calls.whisper == before + 2
    and lastWhisper().msg:find("50s", 1, true) ~= nil, lastWhisper().msg)
  local _, why = AC.Session.AutoText({ sender = "X", destName = nil }, "tip")
  am.tip.text = "Enjoy {destination}!"
  local t2, why2 = AC.Session.AutoText({ sender = "X", destName = nil }, "tip")
  check("tip text that needs the destination is skipped when it is unknown", t2 == nil and why2:find("unknown", 1, true))
  am.tip.text = savedTexts.tip
  for _, m in ipairs(calls.whisper) do
    check("never sends a '?' destination", not m.msg:find(" ? ", 1, true), m.msg)
  end
  S.party = {}
  fire("GROUP_ROSTER_UPDATE")
  S.party = nil
end
am.invite.enabled, am.join.enabled, am.tip.enabled = false, false, false
am.invite.text, am.join.text, am.tip.text = savedTexts.invite, savedTexts.join, savedTexts.tip
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end

-- migration v5: the first non-empty variant becomes the one text
local old5 = { version = 4, chat = { channels = {}, intents = {} }, autoMessages = {
  invite = { text = "default from merge", texts = { "", "my own invite text", "other" } },
  join = { text = "default from merge", texts = { "", "", "" } },
} }
AC.Migrate(old5)
check("migration v5 keeps my first variant", old5.autoMessages.invite.text == "my own invite text"
  and old5.autoMessages.invite.texts == nil)
check("migration v5 all empty -> the default stays", old5.autoMessages.join.text == "default from merge"
  and old5.autoMessages.join.texts == nil and old5.version == 5)
-- chat lockdown: no whisper, logged
C_ChatInfo.InChatMessagingLockdown = function() return true end
local okL, errL = AC.Session.Api.Whisper("Somebody", "hi")
C_ChatInfo.InChatMessagingLockdown = nil
check("chat lockdown blocks whispers", okL == false and errL == "chat messaging lockdown")
AC.UIConfig.Select("Messages")
-- "Reset" buttons put the default text back (offer, ask, 3 automatic messages)
AC.db.messages.ask = "changed"
local offerKey = AC.Pricing.MinPrice() and "portal" or "portalNoPrice"
AC.db.messages[offerKey] = "changed offer"
AC.db.autoMessages.tip.text = "changed too"
local mpage = AC.UIConfig.frame.pages.Messages
for _, b in ipairs(mpage.resets) do b._scripts.OnClick(b) end
check("five Reset buttons", #mpage.resets == 5, #mpage.resets)
check("Reset restores the manual messages", AC.db.messages.ask == AC.defaults.messages.ask
  and AC.db.messages[offerKey] == AC.defaults.messages[offerKey])
check("Reset restores the auto message", AC.db.autoMessages.tip.text == AC.defaults.autoMessages.tip.text)
-- placeholder chip inserts into the field being edited
local inserted
mpage.askEdit.Insert = function(self, t) inserted = t end
mpage.askEdit._scripts.hook_OnEditFocusGained(mpage.askEdit)
for _, b in ipairs(createdButtons) do
  if b._text == "{player}" and b._scripts.OnClick then b._scripts.OnClick(b) end
end
check("placeholder chip inserts into the focused message", inserted == "{player}")
local dm = mpage.delayMin
dm:SetText("9"); dm._scripts.OnEnterPressed(dm)
check("delay from cannot be above delay to", AC.db.autoMessages.delayMin == 1)

------------------------------------------------------------------------
-- trade detection: I accept first, the partner second -> no "both accepted" event (seen in game 2026-12-01)
------------------------------------------------------------------------
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
local function tradeClient(first, last)
  local r = newReq(first .. " " .. last)
  S.party = { { first, last } }
  fire("GROUP_ROSTER_UPDATE")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 11417)
  S.tradePartner = { first, last }
  return r
end
-- case 1: money changed by the offered amount, no other evidence
local tz = tradeClient("Zy", "Rc")
check("trade client ready", tz.status == "cast", tz.status)
S.money = 831541
fire("TRADE_SHOW")
S.targetTrade = 4000
fire("TRADE_MONEY_CHANGED")
fire("TRADE_ACCEPT_UPDATE", 1, 0)
S.targetTrade = 0 -- the window is empty when it closes
S.money = 831541 + 4000
fire("TRADE_CLOSED")
fire("TRADE_CLOSED")
flushTimers()
check("I accepted first: tip found by the money change", tz.earned == 4000 and tz.status == "completed" and tz.tipVerified == true,
  tostring(tz.earned) .. " " .. tz.status)
S.party = {}
fire("GROUP_ROSTER_UPDATE")
-- case 2: the "Trade complete." message, money not readable
local tj = tradeClient("Tomo", "Riverbend")
local realGetMoney = GetMoney
GetMoney = function() return nil end
fire("TRADE_SHOW")
S.targetTrade = 5000
fire("TRADE_MONEY_CHANGED")
fire("TRADE_ACCEPT_UPDATE", 1, 0)
fire("TRADE_CLOSED")
fire("UI_INFO_MESSAGE", 0, "Trade complete.")
flushTimers()
GetMoney = realGetMoney
check("'Trade complete' message counts, amount from the window", tj.earned == 5000 and tj.status == "completed"
  and tj.tipVerified == false, tostring(tj.earned))
S.party = {}
fire("GROUP_ROSTER_UPDATE")
-- case 3: cancelled trade while my money changed for another reason -> no tip
local tc = tradeClient("Cancel", "Trader")
S.money = 500000
fire("TRADE_SHOW")
S.targetTrade = 3000
fire("TRADE_MONEY_CHANGED")
S.money = 500000 + 123 -- looted something meanwhile
fire("TRADE_CLOSED")
fire("UI_INFO_MESSAGE", 0, "Trade cancelled.")
flushTimers()
check("cancelled trade with an unrelated money change is not a tip", (tc.earned or 0) == 0 and tc.status == "cast")
S.party = {}
fire("GROUP_ROSTER_UPDATE")
S.party = nil
S.targetTrade = 0
S.tradePartner = { "Lumi", "Ödmark" }
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end

------------------------------------------------------------------------
-- guild members and friends (green / blue border)
------------------------------------------------------------------------
do
  local guildGuids, friendGuids = { ["Player-1-GUILD"] = true }, { ["Player-1-FRIEND"] = true }
  IsGuildMember = function(g) return guildGuids[g] == true end
  C_FriendList.IsFriend = function(g) return friendGuids[g] == true end
  IsInGuild = function() return true end
  GetNumGuildMembers = function() return 1 end
  GetGuildRosterInfo = function(i) return "Roster Mate" end
  AC.Social.ScanGuild("test")
  local function chan(name, guid)
    now = now + 5
    fire("CHAT_MSG_CHANNEL", "wtb port to org", name, "", "2. Trade - French 16", "", "", 0, 0, "Trade", 0, 0, guid)
    return AC.Requests.FindActiveByName(name)
  end
  local g, f, rm, x = chan("Guild Guy", "Player-1-GUILD"), chan("Friend Gal", "Player-1-FRIEND"), chan("Roster Mate", nil),
    chan("Stranger Danger", "Player-1-OTHER")
  check("guid stored from the chat event", g and g.guid == "Player-1-GUILD")
  check("guild member by guid", AC.Social.Of(g) == "guild")
  check("friend by guid", AC.Social.Of(f) == "friend")
  check("guild member by roster name", AC.Social.Of(rm) == "guild")
  check("stranger has no relation", AC.Social.Of(x) == nil)
  AC.UIClient.Refresh()
  local rel = {}
  for _, row in ipairs(AC.UIClient.queue) do
    if row.reqId then rel[AC.Requests.Get(row.reqId).sender] = { row.relation, row.ring._shown } end
  end
  check("queue rows: green ring for guild, blue for friend, none for a stranger",
    rel["Guild Guy"][1] == "guild" and rel["Guild Guy"][2] and rel["Friend Gal"][1] == "friend"
    and rel["Stranger Danger"][2] == false)
  IsGuildMember, IsInGuild, GetNumGuildMembers, GetGuildRosterInfo = nil, nil, nil, nil
  C_FriendList.IsFriend = nil
  AC.Social.ScanGuild("test cleanup")
  for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end
end

------------------------------------------------------------------------
-- auto-invite (off by default)
------------------------------------------------------------------------
check("auto-invite off by default", AC.db.autoInvite == false)
AC.UIConfig.Show("General")
AC.Session.SetAutoInvite(true, "test")
check("auto-invite toggle syncs to the client window", AC.UIClient.autoCheck._checked == true)
AC.Session.SetAutoInvite(false, "test")
check("auto-invite toggle off syncs too", AC.UIClient.autoCheck._checked == false)
do
  local page = AC.UIConfig.frame.pages.General
  check("General: auto-invite off grays out its sub-options", page.autoDeps[1]._enabled == false
    and page.autoDeps[2].edit._enabled == false)
  AC.Session.SetAutoInvite(true, "test")
  check("General: auto-invite on enables them", page.autoDeps[1]._enabled == true and page.autoDeps[2].edit._enabled == true)
  AC.Session.SetAutoInvite(false, "test")
  local eb = page.autoDeps[2].edit
  eb:SetText("abc"); eb._scripts.OnEnterPressed(eb)
  check("General: invalid number rejected and restored", AC.db.autoInviteMaxPerMinute == 6 and eb._text == "6", eb._text)
  eb:SetText("99"); eb._scripts.OnEnterPressed(eb)
  check("General: out of range rejected", AC.db.autoInviteMaxPerMinute == 6)
  eb:SetText("4"); eb._scripts.OnEnterPressed(eb)
  check("General: valid number saved", AC.db.autoInviteMaxPerMinute == 4)
  AC.db.autoInviteMaxPerMinute = 6
  page.sameCity.buttons[2]._scripts.OnClick(page.sameCity.buttons[2])
  check("General: segmented Hide", AC.db.chat.sameCity == "hide" and page.sameCity.buttons[2].active == true
    and page.sameCity.buttons[1].active == false)
  page.sameCity.buttons[1]._scripts.OnClick(page.sameCity.buttons[1])
  check("General: segmented Gray", AC.db.chat.sameCity == "gray")
  page.mages.buttons[3]._scripts.OnClick(page.mages.buttons[3])
  check("General: mage requests Hide", AC.db.chat.mages == "ignore" and page.mages.buttons[3].active == true)
  page.mages.buttons[2]._scripts.OnClick(page.mages.buttons[2])
  check("General: mage requests No auto", AC.db.chat.mages == "noauto")
end
AC.db.autoInvite = true
AC.Session.autoTimes = {}
local function autoCase(name, text, event, expect, label)
  local n = #calls.invite
  now = now + 30
  if event == "whisper" then
    fire("CHAT_MSG_WHISPER", text, name)
  else
    fire("CHAT_MSG_CHANNEL", text, name, "", "2. Trade - French 16", "", "", 0, 0, "Trade")
  end
  check(label, (#calls.invite == n + 1) == expect, tostring(#calls.invite - n))
end
autoCase("Auto One", "wtb port to org", "channel", true, "auto-invite a new client")
check("auto-invited status", AC.Requests.FindActiveByName("Auto One").status == "invited")
do
  -- the invite goes out before any window work (speed: other mages race for the same client)
  local order = {}
  local origInvite, origShow, origListeners = AC.Session.Api.Invite, AC.UIClient.Show, AC.Requests.listeners
  AC.Session.Api.Invite = function(name) order[#order + 1] = "invite"; return true end
  AC.UIClient.Show = function() order[#order + 1] = "show" end
  AC.Requests.listeners = { function() order[#order + 1] = "redraw" end }
  AC.Session.autoTimes = {}
  now = now + 30
  fire("CHAT_MSG_CHANNEL", "wtb port to org", "Speedy Client", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
  check("auto-invite: invite first, no redraw during the chat event", order[1] == "invite" and order[2] == "show"
    and #order == 2, table.concat(order, ","))
  flushTimers()
  check("auto-invite: one redraw on the next frame", order[3] == "redraw" and #order == 3, table.concat(order, ","))
  AC.Session.Api.Invite, AC.UIClient.Show, AC.Requests.listeners = origInvite, origShow, origListeners
  AC.Session.Finish(AC.Requests.FindActiveByName("Speedy Client"), "cancelled", "test cleanup")
end
AC.UIClient.Refresh()
local aoRow
for _, row in ipairs(AC.UIClient.queue) do
  if row.reqId == AC.Requests.FindActiveByName("Auto One").id then aoRow = row end
end
check("auto-invited row: no Inv button, shows 'auto' countdown", aoRow and aoRow.inv._shown == false
  and aoRow.invState._shown == true and aoRow.invState.label._text:find("auto 1", 1, true) ~= nil, aoRow and aoRow.invState.label._text)
autoCase("Auto Uc", "wtb port to uc", "channel", false, "no auto-invite for my current city")
autoCase("Auto Nodest", "wtb port pls", "channel", false, "no auto-invite without destination")
autoCase("Auto Whisper", "inv pls", "whisper", true, "auto-invite a whisper 'inv'")
IsInGroup, UnitIsGroupLeader, GetNumGroupMembers = function() return true end, function() return true end, function() return 5 end
autoCase("Auto Full", "wtb port to org", "channel", false, "no auto-invite when the group is full")
UnitIsGroupLeader, GetNumGroupMembers = function() return false end, function() return 2 end
autoCase("Auto Notlead", "wtb port to org", "channel", false, "no auto-invite when I am not the leader")
IsInGroup, UnitIsGroupLeader, GetNumGroupMembers = nil, nil, nil
AC.db.autoInviteMaxPerMinute = 1
autoCase("Auto Three", "wtb port to org", "channel", true, "first auto-invite within the limit")
autoCase("Auto Four", "wtb port to org", "channel", false, "auto-invite rate limit")
AC.db.autoInviteMaxPerMinute = 6

-- mages: the class comes from the GUID of the chat message (GetPlayerInfoByGUID returns the class file second)
GetPlayerInfoByGUID = function(guid)
  if guid == "Player-1-MAGE" then return "Mage", "MAGE", "Undead", "Scourge", 2, "x", "" end
  if guid == "Player-1-ROGUE" then return "Rogue", "ROGUE", "Orc", "Orc", 2, "x", "" end
  return nil
end
local function mageCase(name, guid, mode, expectReq, expectInvite, label)
  AC.db.chat.mages = mode
  local n, nr = #calls.invite, #AC.db.requests
  now = now + 30
  fire("CHAT_MSG_CHANNEL", "wtb port to org", name, "", "2. Trade - French 16", "", "", 0, 0, "Trade", 0, 0, guid)
  local req = AC.Requests.FindActiveByName(name)
  check(label, (req ~= nil) == expectReq and (#AC.db.requests > nr) == expectReq
    and (#calls.invite == n + 1) == expectInvite, string.format("req=%s invites=%d", tostring(req ~= nil), #calls.invite - n))
  return req
end
check("mages: default mode is no auto-invite", AC.db.chat.mages == "noauto")
local mreq = mageCase("Mage Noauto", "Player-1-MAGE", "noauto", true, false, "mages noauto: listed, not auto-invited")
check("mages: class stored on the request", mreq and mreq.classFile == "MAGE" and mreq.class == "Mage")
check("mages: skip reason logged", (function()
  for i = #AC.db.log, math.max(1, #AC.db.log - 10), -1 do
    if AC.db.log[i]:find("auto-invite skipped for #" .. mreq.id .. " <Mage Noauto>: the client is a mage", 1, true) then return true end
  end
end)())
AC.UIClient.Refresh()
local mageRow
for _, row in ipairs(AC.UIClient.queue) do if row.reqId == mreq.id then mageRow = row end end
check("mages: MAGE chip in the queue", mageRow and mageRow.badge.label._text == "MAGE" and mageRow.badge._shown == true,
  mageRow and mageRow.badge.label._text)
check("mages: nick in the mage class color", mageRow and mageRow.name._text == "|cff40c7eb" .. mreq.sender .. "|r",
  mageRow and mageRow.name._text)
check("mages: manual Inv still invites", AC.Session.Invite(mreq) == true and mreq.status == "invited")
mageCase("Mage Hidden", "Player-1-MAGE", "ignore", false, false, "mages ignore: no request")
mageCase("Mage Normal", "Player-1-MAGE", "normal", true, true, "mages normal: auto-invited like anyone")
mageCase("Rogue Client", "Player-1-ROGUE", "ignore", true, true, "another class is not affected by the mage filter")
mageCase("Nobody Known", "Player-1-UNKNOWN", "noauto", true, true, "unknown class: treated as a normal client")
check("mages: unknown class stays nil", AC.Requests.FindActiveByName("Nobody Known").classFile == nil)
AC.db.chat.mages = "noauto"
GetPlayerInfoByGUID = nil

AC.db.autoInvite = false
autoCase("Auto Off", "wtb port to org", "channel", false, "no auto-invite when switched off")
for _, r in ipairs(AC.Requests.ActiveList()) do AC.Session.Finish(r, "cancelled", "test cleanup") end

-- filters
AC.UIConfig.Select("Requests")
AC.UIConfig.RefreshRequests()

------------------------------------------------------------------------
-- minimap button
------------------------------------------------------------------------
local mm = _G.ArcaneConciergeMinimapButton
check("minimap button exists", mm ~= nil and AC.Minimap.button == mm)
check("icons point to the addon's Media folder", AC.ICON == "Interface\\AddOns\\ArcaneConcierge\\Media\\Icon"
  and io.open(ROOT .. "/Media/Icon.tga", "rb") ~= nil and io.open(ROOT .. "/Media/IconRound.tga", "rb") ~= nil)
local function mmClick(button) mm._scripts.OnClick(mm, button) end
AC.db.enabled = true
AC.Minimap.Refresh()
check("icon in color while listening", mm.icon._desat == false)
mmClick("LeftButton")
check("left-click turns listening off", AC.db.enabled == false and mm.icon._desat == true)
local nOff = #AC.db.requests
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Ignored While Off", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
check("no requests while listening is off", #AC.db.requests == nOff)
mmClick("LeftButton")
check("left-click turns listening on again", AC.db.enabled == true and mm.icon._desat == false)
AC.UIClient.frame:Hide()
shiftDown = true
mmClick("LeftButton")
shiftDown = false
check("shift + left-click opens the client window", AC.UIClient.frame:IsShown() and AC.db.enabled == true)
AC.UIConfig.frame:Hide()
mmClick("RightButton")
check("right-click opens the settings", AC.UIConfig.frame:IsShown())
mmClick("RightButton")
check("right-click again closes the settings", not AC.UIConfig.frame:IsShown())
-- drag around the minimap: the position is saved
mm._scripts.OnDragStart(mm)
mm._scripts.OnUpdate(mm)
mm._scripts.OnDragStop(mm)
check("drag saves the position", math.abs(AC.db.ui.minimap.x - 1) < 0.001 and math.abs(AC.db.ui.minimap.y) < 0.001)
mmClick("LeftButton")
check("click right after a drag is ignored", AC.db.enabled == true)
SlashCmdList.ARCANECONCIERGE("minimap")
check("/ac minimap hides the button", AC.db.ui.minimap.hide == true and mm._shown == false)
SlashCmdList.ARCANECONCIERGE("minimap")
check("/ac minimap shows it again", AC.db.ui.minimap.hide == false and mm._shown == true)
SlashCmdList.ARCANECONCIERGE("off")
check("client window: paused state in header and empty queue", AC.UIClient.listenButton.text._text == "Paused")
SlashCmdList.ARCANECONCIERGE("demo")
check("demo fills the client window", AC.UIClient.progress[4].name._shown and AC.UIClient.progress[4].name._text:find("Averylongdemoname", 1, true)
  and AC.UIClient.queue[2].badge.label._text == "IN GROUP" and AC.UIClient.queue[3].invState.label._text:find("auto", 1, true))
check("demo cast buttons have no spell", _G.ArcaneConciergeCastButton1._attrs.spell == nil and _G.ArcaneConciergeCastButton1._shown)
local nW = #calls.whisper
click(AC.UIClient.queue[1].whisper)
click(AC.UIClient.progress[4].ask)
check("in progress: unknown destination shows Ask + pick, known shows the destination button",
  AC.UIClient.progress[4].ask._shown and AC.UIClient.progress[4].pick._shown and not AC.UIClient.progress[4].dest._shown
  and AC.UIClient.progress[1].dest._shown and not AC.UIClient.progress[1].ask._shown)
check("demo rows do nothing", #calls.whisper == nW)
SlashCmdList.ARCANECONCIERGE("demo")
check("demo off", AC.UIClient.demo == false)
check("/ac off syncs the icon", mm.icon._desat == true)
SlashCmdList.ARCANECONCIERGE("on")
-- the client window cannot be opened or closed in combat
AC.UIClient.frame:Hide()
S.combat = true
AC.UIClient.Toggle()
check("client window not toggled in combat", not AC.UIClient.frame:IsShown())
S.combat = false

-- Requests tab: Clear list (two clicks) removes finished requests, keeps active ones
AC.UIConfig.Show("Requests")
now = now + 30
fire("CHAT_MSG_CHANNEL", "wtb port to org", "Stays Active", "", "2. Trade - French 16", "", "", 0, 0, "Trade")
local finishedBefore, activeBefore = 0, #AC.Requests.ActiveList()
for _, r in ipairs(AC.db.requests) do if AC.Requests.FINAL[r.status] then finishedBefore = finishedBefore + 1 end end
local cb = AC.UIConfig.frame.pages.Requests.clearBtn
cb._scripts.OnClick(cb)
check("first click only asks", #AC.db.requests == finishedBefore + activeBefore and cb._text == "Click again")
cb._scripts.OnClick(cb)
check("second click clears finished requests", finishedBefore > 0 and #AC.db.requests == activeBefore
  and AC.Requests.FindActiveByName("Stays Active") ~= nil and cb._text == "Clear list")
check("table refreshed after clearing", #AC.UIConfig.frame.pages.Requests.table.scrollBox._provider.data == activeBefore)
flushTimers()

-- a new window starts hidden, so the first toggle opens it (bug: needed two clicks after /reload)
local tw = AC.UI.NewWindow("ArcaneConciergeTestWindow", "Test", 100, 100, false)
check("new window starts hidden", tw:IsShown() == false)

------------------------------------------------------------------------
-- work sessions: listening on / off, summary in chat, the Session filter
------------------------------------------------------------------------
do
  local WS = AC.WorkSession
  local realTime = time
  local T = realTime() + 10 -- later than every request made so far
  time = function() return T end
  AC.SetEnabled(false, "test")
  AC.SetEnabled(true, "test")
  check("session: listening on opens a work session", WS.Current() ~= nil and WS.Current().startedAt == T)
  AC.SetEnabled(true, "test again")
  check("session: listening on twice keeps the session", WS.Current().startedAt == T)

  -- a session with a paid client
  local paid = AC.Requests.New({ sender = "Session Client", source = "say", text = "wtb port to org",
    destKey = "orgrimmar", destName = "Orgrimmar" })
  paid.castAt = T
  AC.Requests.Update(paid, { earned = 5000, profit = 3000 }, "test tip")
  AC.Requests.SetStatus(paid, "completed", "test")
  T = T + 3720
  local chatBefore = #chat
  AC.SetEnabled(false, "test")
  local summary = chat[#chat] or ""
  check("session: listening off closes the session", WS.Current() == nil and AC.db.lastSession
    and AC.db.lastSession.endedAt == T)
  check("session: summary in chat", #chat > chatBefore and summary:find("listening 1h 02m", 1, true) ~= nil
    and summary:find("1 client served", 1, true) ~= nil and summary:find("earned 50s", 1, true) ~= nil
    and summary:find("30s", 1, true) ~= nil, summary)

  -- the Session filter shows the last session while listening is off
  AC.UIConfig.Select("Requests")
  local rp = AC.UIConfig.frame.pages.Requests
  rp.fPeriod.buttons[1]._scripts.OnClick(rp.fPeriod.buttons[1])
  local rows = rp.table.scrollBox._provider.data
  check("session filter: the last session's request", #rows == 1 and rows[1].data == paid, #rows)
  check("session filter: tiles follow it", rp.tiles.earned.value._text == "50s", rp.tiles.earned.value._text)

  -- a session without earnings: no summary
  T = T + 600
  AC.SetEnabled(true, "test")
  check("session filter: a new session starts empty", (function()
    AC.UIConfig.RefreshRequests(); return #rp.table.scrollBox._provider.data == 0 end)())
  T = T + 600
  chatBefore = #chat
  AC.SetEnabled(false, "test")
  local printed = false
  for i = chatBefore + 1, #chat do if chat[i]:find("session summary", 1, true) then printed = true end end
  check("session: no summary without earnings", not printed)

  -- a /reload keeps the session, a long absence closes it where the addon was last seen
  AC.db.enabled = true
  AC.db.session = { startedAt = T - 600, lastSeen = T - 60 }
  WS.Resume()
  check("session: a reload keeps the open session", WS.Current().startedAt == T - 600)
  AC.db.session = { startedAt = T - 7200, lastSeen = T - 3600 }
  WS.Resume()
  check("session: a long absence closes it at the last heartbeat", AC.db.lastSession.endedAt == T - 3600
    and WS.Current() and WS.Current().startedAt == T)
  AC.db.enabled = false
  WS.Resume()
  check("session: listening off at load closes the open session", WS.Current() == nil)
  check("formatDuration", AC.U.formatDuration(40) == "40s" and AC.U.formatDuration(720) == "12m"
    and AC.U.formatDuration(3900) == "1h 05m")
  rp.fPeriod.buttons[5]._scripts.OnClick(rp.fPeriod.buttons[5])
  time = realTime
  AC.db.enabled = true
end

-- persistence of the log
check("log has lines", AC.LogMod.count() > 50, AC.LogMod.count())
local errLines = {}
for _, l in ipairs(AC.db.log) do
  if l:find("%[ERR%]") then errLines[#errLines + 1] = l end
end
check("no ERR lines in log", #errLines == 0, table.concat(errLines, " || "))

check("no global variables leaked by the addon", #leakedGlobals == 0, table.concat(leakedGlobals, ", "))
-- the development TOC (Tools/make_dev_toc.py) lists the same files and has its own saved variables
do
  local function tocFiles(name)
    local fh = io.open(ROOT .. "/" .. name)
    if not fh then return nil end
    local text, files = fh:read("*a"), {}
    fh:close()
    for line in text:gmatch("[^\r\n]+") do
      if line:match("%.lua%s*$") then files[#files + 1] = line end
    end
    return table.concat(files, ","), text
  end
  local main = tocFiles("ArcaneConcierge.toc")
  local dev, devText = tocFiles("ArcaneConcierge_Dev.toc")
  check("dev TOC lists the same files (run python Tools/make_dev_toc.py)", dev ~= nil and dev == main)
  check("dev TOC has its own saved variables and compartment function", devText
    and devText:find("## SavedVariables: ArcaneConcierge_DevDB", 1, true)
    and devText:find("## AddonCompartmentFunc: ArcaneConcierge_Dev_OnCompartmentClick", 1, true) ~= nil)
end

-- a second copy of the addon (the dev one next to the release) stays off and touches nothing of the first
do
  local AC2, registered = {}, 0
  local src = io.open(ROOT .. "/Core/Core.lua"):read("*a")
  local fn = assert(loadstring(src, "@Core/Core.lua"))
  fn("ArcaneConcierge_Dev", AC2)
  check("second copy: marked duplicate, the namespace stays the first one's",
    AC2.duplicate == true and _G.ArcaneConcierge == AC and AC2.SAVED_VARIABLES == "ArcaneConcierge_DevDB")
  local before = #AC2.inits
  AC2.On("CHAT_MSG_SAY", function() registered = registered + 1 end)
  fire("CHAT_MSG_SAY", "wtb port to org", "Someone Else")
  check("second copy: registers no events", registered == 0 and #AC2.inits == before)
end

LOG_DUMP = AC.LogMod.text(100000)
return { passes = passes, fails = fails }
