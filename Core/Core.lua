-- Arcane Concierge: Core (namespace, utilities, saved variables, event dispatcher)
local ADDON, AC = ...

-- Two copies can be installed: the release (folder ArcaneConcierge, from CurseForge) and the development one
-- (folder ArcaneConcierge_Dev, a link to the git repo). Each keeps its own saved variables (<folder>DB). Both running
-- at once would fight over the same windows, /ac and the minimap button, so the copy that loads second stays off.
AC.isDev = ADDON ~= "ArcaneConcierge"
AC.SAVED_VARIABLES = ADDON .. "DB"
if _G.ArcaneConcierge then
  AC.duplicate = true
  local warn = CreateFrame("Frame")
  warn:RegisterEvent("PLAYER_LOGIN")
  warn:SetScript("OnEvent", function()
    if DEFAULT_CHAT_FRAME then
      DEFAULT_CHAT_FRAME:AddMessage("|cffff5555[Arcane Concierge]|r two copies are enabled (" .. ADDON .. " and the release). "
        .. "This one stays off: disable one of them in the AddOns list.")
    end
  end)
else
  _G.ArcaneConcierge = AC
end

AC.name = "Arcane Concierge"
-- the version comes from the TOC, where the release packager writes the tag (v1.2.3 -> 1.2.3); "dev" when unpackaged
local function tocVersion()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local ok, v = pcall(get or error, ADDON, "Version")
  if ok and type(v) == "string" and v ~= "" and not v:find("@", 1, true) then return (v:gsub("^v", "")) end
  return "dev"
end
AC.version = tocVersion()
AC.RUNE_PORTALS_ID = 17032 -- Rune of Portals (confirmed in game)
-- the addon's own icons (Media/, made by Tools/make_logo.py): the tile and the round one for the minimap button
AC.ICON = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Icon"
AC.ICON_ROUND = "Interface\\AddOns\\" .. ADDON .. "\\Media\\IconRound"

local U = {}
AC.U = U
local floor = math.floor

------------------------------------------------------------------------
-- utilities
------------------------------------------------------------------------
function U.isSecret(v)
  if issecretvalue then
    local ok, r = pcall(issecretvalue, v)
    return (ok and r) and true or false
  end
  return false
end

function U.S(v)
  if U.isSecret(v) then return "<secret>" end
  return tostring(v)
end

-- v when it is a readable non-empty string (not secret), otherwise nil.
-- The secret check must come before any comparison: even `v ~= ""` on a secret value is an error in the game
-- (verified 2026-12-02: system messages in a dungeon when the party died).
function U.str(v)
  if type(v) ~= "string" or U.isSecret(v) then return nil end
  if v == "" then return nil end
  return v
end

-- the GetTime() stamps of `times` that are younger than `window` seconds (for "at most N per minute" limits)
function U.recent(times, window)
  local now, out = GetTime(), {}
  for _, t in ipairs(times or {}) do
    if now - t < window then out[#out + 1] = t end
  end
  return out
end

-- escape "|" so chat text shows literally in logs and edit boxes
function U.esc(s)
  if type(s) ~= "string" then return tostring(s) end
  s = s:gsub("|", "||")
  return s
end

function U.trim(s)
  s = s:gsub("^%s+", "")
  s = s:gsub("%s+$", "")
  return s
end

function U.deepcopy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = U.deepcopy(v) end
  return c
end

local function isArray(t) return t[1] ~= nil end

function U.mergeDefaults(db, defaults)
  for k, v in pairs(defaults) do
    if db[k] == nil then
      db[k] = U.deepcopy(v)
    elseif type(v) == "table" and type(db[k]) == "table" and not isArray(v) then
      U.mergeDefaults(db[k], v)
    end
  end
end

function U.formatMoney(c)
  if type(c) ~= "number" then return "-" end
  local neg = c < 0
  if neg then c = -c end
  c = floor(c + 0.5)
  local g = floor(c / 10000)
  local s = floor((c % 10000) / 100)
  local cc = c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if cc > 0 or #parts == 0 then parts[#parts + 1] = cc .. "c" end
  return (neg and "-" or "") .. table.concat(parts, " ")
end

-- "1g 20s 5c", "20s", "1.5g" -> copper. A plain number is read as copper.
function U.parseMoney(str)
  if type(str) ~= "string" then return nil end
  str = str:lower()
  local total, found = 0, false
  for num, unit in str:gmatch("(%d+%.?%d*)%s*([gsc])") do
    local n = tonumber(num)
    if n then
      found = true
      if unit == "g" then total = total + n * 10000
      elseif unit == "s" then total = total + n * 100
      else total = total + n end
    end
  end
  if found then return floor(total + 0.5) end
  local plain = str:match("^%s*(%d+)%s*$")
  if plain then return tonumber(plain) end
  return nil
end

-- "1h 05m", "12m", "40s"
function U.formatDuration(sec)
  sec = math.max(0, floor(sec or 0))
  local h, m = floor(sec / 3600), floor((sec % 3600) / 60)
  if h > 0 then return string.format("%dh %02dm", h, m) end
  if m > 0 then return m .. "m" end
  return sec .. "s"
end

function U.ago(t)
  if not t then return "never" end
  local d = time() - t
  if d < 60 then return d .. "s ago" end
  if d < 3600 then return floor(d / 60) .. "m ago" end
  if d < 86400 then return floor(d / 3600) .. "h ago" end
  return floor(d / 86400) .. "d ago"
end

------------------------------------------------------------------------
-- names (Forever characters can have a surname, so a full name has a space)
------------------------------------------------------------------------
local nameKeyCache, nameKeyCount = {}, 0

function AC.NameKeys(name)
  if type(name) ~= "string" or U.isSecret(name) then return {} end
  local cached = nameKeyCache[name]
  if cached then return cached end
  local keys = {}
  local low = U.trim(name:lower())
  if low ~= "" then keys[#keys + 1] = low end
  if Ambiguate then
    local ok, amb = pcall(Ambiguate, name, "none")
    if ok and type(amb) == "string" and amb ~= "" then
      amb = U.trim(amb:lower())
      if amb ~= low then keys[#keys + 1] = amb end
    end
  end
  if nameKeyCount > 5000 then nameKeyCache, nameKeyCount = {}, 0 end
  nameKeyCache[name] = keys
  nameKeyCount = nameKeyCount + 1
  return keys
end

function AC.SameName(a, b)
  local ka, kb = AC.NameKeys(a), AC.NameKeys(b)
  for _, x in ipairs(ka) do
    for _, y in ipairs(kb) do
      if x == y then return true end
    end
  end
  return false
end

function AC.IsSelf(name)
  local me = AC.me
  if not me then return false end
  for _, k in ipairs(AC.NameKeys(name)) do
    if me.keys[k] then return true end
  end
  return false
end

------------------------------------------------------------------------
-- defaults
------------------------------------------------------------------------
AC.defaults = {
  version = 5,
  enabled = true,      -- master switch: read chat and record requests
  debug = false,       -- log every match decision (also non-matches)
  logAllChat = false,  -- log every chat message seen (very noisy)
  expireSeconds = 60,         -- a queued request (detected / whispered) disappears after this long without activity
  inviteTimeoutSeconds = 15,  -- an invited client who has not joined my group disappears after this long
  portalSeconds = 60,         -- how long a portal stays open after the cast (countdown in the client window)
  autoInvite = false,  -- invite a new client right away (only offered destinations, not my city, group not full)
  autoInviteKnownOnly = false, -- auto-invite only clients known to be in my zone (General channel, say / yell, "from X", "X -> Y")
  autoInviteMaxPerMinute = 6,
  ui = { autoOpenClient = true, pos = {}, minimap = { hide = false } }, -- minimap.x / .y: position around the minimap
  chat = {
    sources = { channel = true, say = true, yell = true, whisper = true },
    channels = { "Trade", "General" }, -- a channel is monitored if its name contains one of these
    intents = { "wtb", "wtbuy", "buy", "buying", "lf", "lf1", "need", "needs", "looking for", "anyone", "any1", "anybody",
      "any mage", "can someone", "can anyone", "who can", "pls", "plz", "please" },
    portalWords = { "port", "ports", "portal", "portals", "tp", "teleport", "teleports" },
    negatives = { "wts", "wtt", "selling", "sell", "sells", "lfm", "lfg", "recruiting", "recruit", "boosting",
      "boost", "mage here", "mage available", "offering", "ports available", "portals available",
      "|hitem", "|hspell" },
    custom = {},
    skipUnknownDest = true, -- ignore "tp to <place we do not know>"
    skipNotOffered = true,  -- ignore requests for destinations I do not offer
    sameCity = "gray",      -- portal to the city I am in: "gray" (in the queue, grayed out, never auto-selected) or "hide"
    -- a request from a mage (class from the sender's GUID; mages rarely buy portals, their odd messages hit the filter):
    -- "normal", "noauto" (listed, never auto-invited) or "ignore" (no request)
    mages = "noauto",
    dedupeSeconds = 10,
    repeatMinutes = 10,     -- Skip ignores that player in the addon this long (Cancel does not; 0 = off)
  },
  portals = { offer = {}, aliases = {} }, -- offer: destKey -> false when switched off; aliases: destKey -> chat words
  -- noReagent: my portals need no Rune of Portals (a Legacy Tree talent in Forever; the addon cannot detect it), so the
  -- rune cost is 0 and the whole tip is profit. mode: minimum price in the Offer whisper ("off", "percent", "flat").
  pricing = { mode = "off", percent = 20, flat = 1000, manualEnabled = false, manualCopper = 2000, noReagent = false },
  messages = {
    portal = "Hi! Portal to {destination}, I'm in {location}. Min tip {min_price}. Sending you an invite!",
    portalNoPrice = "Hi! Portal to {destination}, I'm in {location}. Tips welcome! Sending you an invite!",
    ask = "Hi! Which city do you need a portal to?",
  },
  -- automatic whispers to the client (each one off by default), sent after a random delay so it does not feel like a bot.
  -- When the destination is unknown, the invite / join message is replaced by messages.ask (once per client).
  autoMessages = {
    delayMin = 1, delayMax = 3, maxPerMinute = 10,
    invite = { enabled = false, text = "Invite sent, portal to {destination} in a moment!" },
    join = { enabled = false, text = "Hi! Opening {destination} now, give me a few seconds. Tips appreciated :)" },
    tip = { enabled = false, text = "Thank you for the {tip} tip, safe travels!" },
  },
  requests = {},
  counters = { request = 0 },
  log = {},
}

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}
AC.inits, AC.logins = {}, {}

function AC.OnInit(fn) table.insert(AC.inits, fn) end   -- after the saved variables are loaded
function AC.OnLogin(fn) table.insert(AC.logins, fn) end -- at PLAYER_LOGIN

-- a line in my chat frame, with the addon prefix
function AC.Print(msg)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff33ccff[Arcane Concierge]|r " .. msg) end
end

-- a setting changed: redraw everything that shows settings (each module may not be loaded or built yet)
function AC.RefreshUI()
  if AC.Minimap and AC.Minimap.Refresh then AC.Minimap.Refresh() end
  if AC.UIClient and AC.UIClient.frame then AC.UIClient.Refresh() end
  if AC.UIConfig and AC.UIConfig.RefreshAll then AC.UIConfig.RefreshAll() end
end

function AC.On(event, fn, unit)
  if AC.duplicate then return end -- the second copy registers nothing, so nothing of it ever runs
  local list = handlers[event]
  if not list then
    list = {}
    handlers[event] = list
    local ok, err
    if unit then
      ok, err = pcall(frame.RegisterUnitEvent, frame, event, unit)
    else
      ok, err = pcall(frame.RegisterEvent, frame, event)
    end
    if not ok then AC.Log("ERR", "cannot register event %s: %s", event, tostring(err)) end
  end
  list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok then AC.Log("ERR", "handler for %s failed: %s", event, tostring(err)) end
  end
end)

local function buildMe()
  local me = { keys = {} }
  local function add(s)
    if U.str(s) then me.keys[U.trim(s:lower())] = true end
  end
  local n, r = UnitFullName("player")
  me.name = n
  add(n)
  if n and r and r ~= "" then add(n .. " " .. r); add(n .. "-" .. r) end
  if GetUnitName then add(GetUnitName("player", true)); add(GetUnitName("player", false)) end
  AC.me = me
end

------------------------------------------------------------------------
-- saved settings migrations (defaults of existing lists are not merged automatically)
------------------------------------------------------------------------
local function addMissing(list, value)
  for _, v in ipairs(list) do
    if type(v) == "string" and v:lower() == value:lower() then return false end
  end
  list[#list + 1] = value
  return true
end

local function migrate(db)
  local v = tonumber(db.version) or 1
  if v < 2 then
    local added = {}
    if addMissing(db.chat.channels, "General") then added[#added + 1] = "channel General" end
    if addMissing(db.chat.intents, "buy") then added[#added + 1] = "intent buy" end
    if addMissing(db.chat.intents, "buying") then added[#added + 1] = "intent buying" end
    AC.Log("SYS", "settings migrated from version %d to 2: added %s", v,
      #added > 0 and table.concat(added, ", ") or "nothing (already present)")
  end
  if v < 5 and db.autoMessages then
    -- version 4 had up to 3 variants per auto message (`texts`); version 5 has one `text`: the first non-empty variant
    for _, kind in ipairs({ "invite", "join", "tip" }) do
      local m = db.autoMessages[kind]
      if type(m) == "table" and type(m.texts) == "table" then
        for _, t in ipairs(m.texts) do
          if type(t) == "string" and U.trim(t) ~= "" then m.text = t; break end
        end
        m.texts = nil
      end
    end
    AC.Log("SYS", "settings migrated to version 5: one text per auto message")
  end
  if v < 3 then
    -- expiry moved from minutes to seconds (expireSeconds, inviteTimeoutSeconds come from the defaults)
    db.expireMinutes = nil
    AC.Log("SYS", "settings migrated to version 3: queue expiry %d s, invite timeout %d s",
      tonumber(db.expireSeconds) or 60, tonumber(db.inviteTimeoutSeconds) or 15)
  end
  db.version = AC.defaults.version
end
AC.Migrate = migrate

AC.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON then return end
  local db = _G[AC.SAVED_VARIABLES] or {}
  _G[AC.SAVED_VARIABLES] = db
  U.mergeDefaults(db, AC.defaults)
  AC.db = db
  AC.LogMod.init(AC.db)
  local ok, err = pcall(migrate, AC.db)
  if not ok then AC.Log("ERR", "settings migration failed: %s", tostring(err)) end
  for _, fn in ipairs(AC.inits) do
    local ok, err = pcall(fn)
    if not ok then AC.Log("ERR", "init failed: %s", tostring(err)) end
  end
end)

AC.On("PLAYER_LOGIN", function()
  buildMe()
  local ver, build = GetBuildInfo()
  AC.Log("SYS", "=== session start: %s, %s %s lvl %s, client %s (%s), addon %s ===", U.S(AC.me.name),
    U.S((UnitFactionGroup("player"))), U.S((UnitClass("player"))), U.S(UnitLevel("player")),
    U.S(ver), U.S(build), AC.version)
  for _, fn in ipairs(AC.logins) do
    local ok, err = pcall(fn)
    if not ok then AC.Log("ERR", "login step failed: %s", tostring(err)) end
  end
  AC.Print("loaded. /ac opens settings, /ac client opens the client window.")
end)
