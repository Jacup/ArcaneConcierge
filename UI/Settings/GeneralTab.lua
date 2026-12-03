-- Arcane Concierge: General tab: listening, auto-invite, timings, interface, diagnostics.
local ADDON, AC = ...
local UI = AC.UI
local Config = AC.UIConfig
local H = Config.H
local db, rowDesc, toggleRow, numberRow, PAGE_W = H.db, H.rowDesc, H.toggleRow, H.numberRow, H.PAGE_W
local DOT = UI.DOT

local function buildGeneral(page)
  local CW, GAP = 312, 12
  local RX = CW + GAP

  -- Listening
  local listen = UI.SettingsCard(page, "Listening", 0, 0, CW, 174)
  toggleRow(listen, -38, "Listen to chat", "Record portal requests (channels and keywords: Chat tab)",
    function() return db().enabled end, function(v) AC.SetEnabled(v, "General tab") end)
  UI.Label(listen, "My city requests", 12, -84, "GameFontHighlight")
  rowDesc(listen, 12, -84, "A portal to where you stand")
  local seg = UI.Segmented(listen, { { "gray", "Gray" }, { "hide", "Hide" } }, 110,
    function() return db().chat.sameCity == "hide" and "hide" or "gray" end,
    function(v)
      db().chat.sameCity = v
      AC.Log("UI", "same city requests = %s", v)
    end)
  seg:SetPoint("TOPRIGHT", -12, -82)
  page.sameCity = seg
  UI.Label(listen, "Mage requests", 12, -130, "GameFontHighlight")
  rowDesc(listen, 12, -130, "Portal requests posted by mages")
  local mages = UI.Segmented(listen, { { "normal", "Normal" }, { "noauto", "No auto" }, { "ignore", "Hide" } }, 170,
    function() return db().chat.mages or "noauto" end,
    function(v)
      db().chat.mages = v
      AC.Log("UI", "mage requests = %s", v)
    end)
  mages:SetPoint("TOPRIGHT", -12, -128)
  local tips = {
    { "Normal", "Mages are handled like any other client and can be auto-invited." },
    { "No auto", "Mages appear in the queue with a MAGE chip, but auto-invite never invites them.",
      "You can still invite one with Inv." },
    { "Hide", "Requests from mages do not appear in the queue at all." },
  }
  for i, btn in ipairs(mages.buttons) do UI.Tooltip(btn, tips[i][1], { unpack(tips[i], 2) }) end
  page.mages = mages

  -- Auto-invite (the main automation, so it lives here)
  local auto = UI.SettingsCard(page, "Auto-invite", 0, -186, CW, 172)
  local deps = {}
  page.autoToggle = toggleRow(auto, -38, "Auto-invite", "Invite new clients when the group has room",
    function() return db().autoInvite end, function(v) AC.Session.SetAutoInvite(v, "General tab") end)
  deps[1] = toggleRow(auto, -84, "Only clients in my zone", "Skip clients standing in another city",
    function() return db().autoInviteKnownOnly end,
    function(v)
      db().autoInviteKnownOnly = v
      AC.Log("ACT", "auto-invite known location only = %s", tostring(v))
    end, true)
  deps[2] = numberRow(auto, -130, "Max invites per minute", "Safety limit", "",
    function() return db().autoInviteMaxPerMinute end,
    function(n)
      if n < 1 or n > 40 then return false end
      db().autoInviteMaxPerMinute = math.floor(n)
      AC.Log("ACT", "auto-invite max per minute = %d", db().autoInviteMaxPerMinute)
      return true
    end, true)
  page.autoDeps = deps
  page.refresh[#page.refresh + 1] = function()
    for _, d in ipairs(deps) do d.SetDisabledLook(not db().autoInvite) end
  end

  -- Timings
  local tim = UI.SettingsCard(page, "Timings", RX, 0, CW, 358)
  local function seconds(key, min, max)
    return function() return db()[key] end, function(n)
      if n < min or n > max then return false end
      db()[key] = math.floor(n)
      AC.Log("ACT", "%s = %d", key, db()[key])
      return true
    end
  end
  local g, s1 = seconds("expireSeconds", 10, 3600)
  numberRow(tim, -38, "Queue expiry", "Remove a request after this long without activity", "s", g, s1)
  g, s1 = seconds("inviteTimeoutSeconds", 5, 300)
  numberRow(tim, -96, "Invite timeout", "Remove an invited client who has not joined", "s", g, s1)
  numberRow(tim, -154, "Skip ignores the player", "0 = Skip only removes from the queue", "min",
    function() return db().chat.repeatMinutes end,
    function(n)
      if n < 0 or n > 1440 then return false end
      db().chat.repeatMinutes = n
      AC.Log("ACT", "skip ignore minutes = %s", tostring(n))
      return true
    end)
  g, s1 = seconds("portalSeconds", 10, 600)
  numberRow(tim, -212, "Portal stays open", "Countdown in the client window after a cast", "s", g, s1)
  UI.Label(tim, "Enter saves. A green border means saved, red means the value was not accepted.", 12, -268,
    "GameFontDisableSmall", CW - 24)

  -- Interface
  local ui = UI.SettingsCard(page, "Interface", 0, -370, CW, 128)
  toggleRow(ui, -38, "Open clients on a new request", "Shows the client window when someone asks",
    function() return db().ui.autoOpenClient end, function(v) db().ui.autoOpenClient = v end)
  toggleRow(ui, -84, "Minimap button", "Left: listening" .. DOT .. "Shift: clients" .. DOT .. "Right: settings",
    function() return not db().ui.minimap.hide end, function(v)
      if (not db().ui.minimap.hide) ~= v then AC.Minimap.ToggleHidden() end
    end)

  -- Diagnostics
  local diag = UI.SettingsCard(page, "Diagnostics", RX, -370, CW, 128)
  toggleRow(diag, -38, "Debug log", "Also log messages that did not match",
    function() return db().debug end, function(v) db().debug = v end)
  toggleRow(diag, -84, "Log all chat", "Very noisy, for troubleshooting only",
    function() return db().logAllChat end, function(v) db().logAllChat = v end)

  UI.Label(page, "/ac client" .. DOT .. "/ac demo" .. DOT .. "/ac test <message>" .. DOT .. "/ac log" .. DOT .. "/ac help",
    2, -514, "GameFontDisableSmall", PAGE_W)
end

Config.RegisterTab("General", buildGeneral)
