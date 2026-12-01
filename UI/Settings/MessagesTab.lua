-- Arcane Concierge: Messages tab: placeholder chips, the manual whispers (offer, ask) and the automatic whispers.
local ADDON, AC = ...
local UI = AC.UI
local Config = AC.UIConfig
local H = Config.H
local db, PAGE_W = H.db, H.PAGE_W

local PLACEHOLDERS = {
  { "{player}", "The client's name" },
  { "{destination}", "The city they want. Unknown: the Ask message is sent instead" },
  { "{min_price}", "Your minimum price (Pricing tab)" },
  { "{location}", "The zone you stand in" },
  { "{tip}", "The tip amount (only in the tip message)" },
}

local function buildMessages(page)
  local msgs = function() return db().messages end
  local auto = function() return db().autoMessages end
  local CW = PAGE_W
  local EW = CW - 24
  page.resets = {}

  -- placeholder chips: a click inserts the placeholder into the field you are editing
  UI.Label(page, "PLACEHOLDERS", 2, -6, "GameFontDisableSmall")
  local x = 92
  for _, p in ipairs(PLACEHOLDERS) do
    local w = 18 + #p[1] * 6
    local chip = UI.Button(page, p[1], w, 18, function()
      local eb = UI.lastEdit
      if eb and eb.page == page then
        eb:SetFocus()
        eb:Insert(p[1])
        AC.Log("UI", "placeholder %s inserted", p[1])
      else
        AC.Log("UI", "placeholder %s: click a message field first", p[1])
      end
    end)
    chip:SetPoint("TOPLEFT", x, -2)
    UI.Tooltip(chip, p[1], { p[2], "Click to insert it into the field you are editing." })
    x = x + w + 6
  end

  -- a message field on a card: label (+ muted note), Reset on the right, full width edit box under it
  local function resetButton(card, y, eb, label, def, store)
    local b = UI.Button(card, "Reset", 44, 18, function()
      store(def())
      eb.Refresh()
      eb.Flash()
      AC.Log("UI", "message '%s' reset to the default", label)
    end, "quiet")
    b:SetPoint("TOPRIGHT", -12, y + 3)
    UI.Tooltip(b, "Reset", { "Put the default text back." })
    page.resets[#page.resets + 1] = b
    return b
  end
  local function messageEdit(card, y, get, store)
    local eb = UI.Edit(card, EW, 12, y - 20, get, function(t)
      store(t)
      return true
    end, 255)
    eb.page = page
    return eb
  end

  -- Manual
  local man = UI.SettingsCard(page, "When you click", 0, -30, CW, 148)
  -- the offer text that is used now depends on the minimum price (Pricing tab)
  local offerKey = AC.Session.OfferKey
  UI.Label(man, "Offer", 12, -38, "GameFontHighlight")
  local offerNote = UI.Label(man, "", 56, -39, "GameFontDisableSmall", 440)
  local offer = messageEdit(man, -38, function() return msgs()[offerKey()] end, function(t) msgs()[offerKey()] = t end)
  resetButton(man, -38, offer, "offer", function() return AC.defaults.messages[offerKey()] end,
    function(t) msgs()[offerKey()] = t end)
  page.refresh[#page.refresh + 1] = function()
    offerNote:SetText(AC.Pricing.MinPrice() and "Whisper button  \194\183  minimum price is on (Pricing tab)"
      or "Whisper button  \194\183  no minimum price (Pricing tab)")
  end
  UI.Label(man, "Ask where to", 12, -92, "GameFontHighlight")
  UI.Label(man, "Ask button  \194\183  also sent automatically when the destination is unknown", 98, -93,
    "GameFontDisableSmall", 400)
  local ask = messageEdit(man, -92, function() return msgs().ask end, function(t) msgs().ask = t end)
  resetButton(man, -92, ask, "ask", function() return AC.defaults.messages.ask end, function(t) msgs().ask = t end)
  page.offerEdit, page.askEdit = offer, ask

  -- Automatic
  local am = UI.SettingsCard(page, "Automatic", 0, -190, CW, 300)
  UI.Label(am, "Off by default. Sent once per client, after a short random delay.", 104, -13, "GameFontDisableSmall", 400)
  page.autoRows = {}
  local function autoRow(kind, label, y)
    local eb
    local t = UI.Toggle(am, label, function() return auto()[kind].enabled end, function(v)
      auto()[kind].enabled = v
      AC.Log("ACT", "auto message '%s' %s", kind, v and "ON" or "OFF")
      if eb then eb:SetAlpha(v and 1 or 0.5) end
    end, EW - 60, true)
    t:SetPoint("TOPLEFT", 12, y + 3)
    eb = messageEdit(am, y, function() return auto()[kind].text end, function(v) auto()[kind].text = v end)
    resetButton(am, y, eb, "auto " .. kind, function() return AC.defaults.autoMessages[kind].text end,
      function(v) auto()[kind].text = v end)
    page.refresh[#page.refresh + 1] = function() eb:SetAlpha(auto()[kind].enabled and 1 or 0.5) end
    page.autoRows[kind] = { toggle = t, edit = eb }
  end
  autoRow("invite", "After my invite", -40)
  autoRow("join", "When the client joins", -96)
  autoRow("tip", "After a tip", -152)

  UI.Separator(am, -204)

  -- delay and limit on one line
  local function small(get, apply, xPos, yPos) return UI.NumberEdit(am, 40, xPos, yPos, get, apply, 3) end
  UI.Label(am, "Random delay", 12, -222, "GameFontHighlight")
  page.delayMin = small(function() return auto().delayMin end, function(n)
    if n < 0 or n > 30 or n > (tonumber(auto().delayMax) or 3) then return false end
    auto().delayMin = n
    return true
  end, 110, -218)
  UI.Label(am, "to", 156, -222, "GameFontDisableSmall")
  page.delayMax = small(function() return auto().delayMax end, function(n)
    if n < (tonumber(auto().delayMin) or 0) or n > 60 then return false end
    auto().delayMax = n
    return true
  end, 176, -218)
  UI.Label(am, "s", 222, -222, "GameFontDisableSmall")
  UI.Label(am, "Max per minute", 330, -222, "GameFontHighlight")
  page.maxPerMinute = small(function() return auto().maxPerMinute end, function(n)
    if n < 1 or n > 60 then return false end
    auto().maxPerMinute = math.floor(n)
    return true
  end, 440, -218)
  UI.Label(am, "Destination unknown? The Ask message is sent instead of the invite or join message, once per client.",
    12, -258, "GameFontDisableSmall", EW)
  UI.Label(am, "A tip message that uses {destination} is then skipped.", 12, -272, "GameFontDisableSmall", EW)
end

Config.RegisterTab("Messages", buildMessages)
