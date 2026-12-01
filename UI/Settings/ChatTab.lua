-- Arcane Concierge: Chat tab: sources and channels, keyword lists, filters, a message tester.
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local Config = AC.UIConfig
local H = Config.H
local db, linesOf, listOf, textOf, PAGE_W = H.db, H.linesOf, H.listOf, H.textOf, H.PAGE_W
local DOT = UI.DOT

local KEYWORD_LISTS = {
  { key = "intents", label = "Intent", desc = "Words that mean someone wants a portal: wtb, lf, need, anyone..." },
  { key = "portalWords", label = "Portal words", desc = "How people say portal: port, portal, tp..." },
  { key = "negatives", label = "Ignore", desc = "A message with one of these is never a request: wts, lfm, selling..." },
  { key = "custom", label = "Always match", desc = "Your own phrases: a message with one of these always counts as a request." },
}

local function buildChat(page)
  local cfg = function() return db().chat end
  local CW = PAGE_W

  -- Sources
  local src = UI.SettingsCard(page, "Sources", 0, 0, CW, 142)
  local function sourceToggle(key, label, x, y)
    local t = UI.Toggle(src, label, function() return cfg().sources[key] end, function(v)
      cfg().sources[key] = v
      AC.Log("UI", "chat source %s = %s", key, tostring(v))
      if key == "channel" and page.channelsLook then page.channelsLook() end
    end, 118, "knobFirst")
    t:SetPoint("TOPLEFT", x, y)
    return t
  end
  local G = "|cff7f8899"
  sourceToggle("say", "Say  " .. G .. "/s|r", 12, -35)
  sourceToggle("yell", "Yell  " .. G .. "/y|r", 142, -35)
  sourceToggle("whisper", "Whispers  " .. G .. "/w|r", 272, -35)
  -- numbered channels (/1 General, /2 Trade ...): which ones is set by the names next to the switch
  local chToggle = sourceToggle("channel", "Channels", 12, -65)
  UI.Label(src, "numbered channels: /1 General, /2 Trade, ...", 136, -69, "GameFontDisableSmall")
  -- dependent on the Channels switch: indented under it, grayed out and locked when it is off
  page.chLabel = UI.Label(src, "Names", 48, -94, "GameFontHighlight")
  UI.Tooltip(chToggle, "Channels", { "Numbered chat channels: /1 General, /2 Trade, LocalDefense...",
    "Only the ones whose name contains a word from the field on the right are read." })
  local chEdit = UI.Edit(src, CW - 100 - 12, 100, -90, function() return table.concat(cfg().channels, ", ") end, function(t)
    cfg().channels = listOf(t)
    AC.Log("UI", "monitored channels = %s", table.concat(cfg().channels, ", "))
    page.refreshJoined()
    return true
  end, 200)
  page.chEdit = chEdit
  function page.channelsLook()
    local on = cfg().sources.channel and true or false
    chEdit:SetEnabled(on)
    if not on then chEdit:ClearFocus() end
    for _, w in ipairs({ chEdit, page.chLabel, page.joined }) do if w then w:SetAlpha(on and 1 or 0.4) end end
  end
  page.refresh[#page.refresh + 1] = function() page.channelsLook() end
  UI.Tooltip(chEdit, "Channel names", { "Comma separated. A channel counts when its name contains one of these.",
    "\"Trade\" covers \"Trade - City\" and \"Trade (Services)\". Enter saves." })
  page.joined = UI.Label(src, "", 48, -120, "GameFontDisableSmall", CW - 60)
  page.joined:SetWordWrap(false)

  -- Keywords: one editor, a segmented control picks the list
  local kw = UI.SettingsCard(page, "Keywords", 0, -154, CW, 172)
  local current = "intents"
  local box
  local desc = UI.Label(kw, "", 12, -62, "GameFontDisableSmall", CW - 24)
  local count = UI.Label(kw, "", 0, 0, "GameFontDisableSmall")
  count:ClearAllPoints()
  count:SetPoint("TOPRIGHT", -12, -40)
  local function save()
    if not box then return end
    local list = linesOf(box.GetText())
    local old = textOf(cfg()[current])
    if textOf(list) ~= old then
      cfg()[current] = list
      AC.Matcher.Invalidate()
      AC.Log("UI", "phrase list '%s' changed (%d entries)", current, #list)
    end
  end
  local function show()
    for _, l in ipairs(KEYWORD_LISTS) do
      if l.key == current then desc:SetText(l.desc .. DOT .. "one per line") end
    end
    box.SetText(textOf(cfg()[current]))
    count:SetText(#cfg()[current] .. " entries")
  end
  local opts = {}
  for _, l in ipairs(KEYWORD_LISTS) do opts[#opts + 1] = { l.key, l.label } end
  page.keywordTabs = UI.Segmented(kw, opts, 440, function() return current end, function(v)
    save()
    current = v
    show()
  end)
  page.keywordTabs:SetPoint("TOPLEFT", 12, -36)
  box = UI.MultiEdit(kw, CW - 24, 74, 12, -82, function()
    save()
    count:SetText(#cfg()[current] .. " entries")
  end)
  page.keywordBox = box
  local reset = UI.Button(kw, "Reset list", 70, 18, function()
    cfg()[current] = U.deepcopy(AC.defaults.chat[current] or {})
    AC.Matcher.Invalidate()
    AC.Log("UI", "phrase list '%s' reset to the defaults", current)
    show()
  end, "quiet")
  reset:SetPoint("TOPRIGHT", -12, -9)
  UI.Tooltip(reset, "Reset list", { "Put the default words back in the list you are looking at." })
  page.refresh[#page.refresh + 1] = show
  page.keywordCurrent = function() return current end

  -- Filters
  local fl = UI.SettingsCard(page, "Filters", 0, -338, CW, 108)
  local half = math.floor((CW - 36) / 2)
  local t1 = UI.Toggle(fl, "Ignore unknown places", function() return cfg().skipUnknownDest end,
    function(v) cfg().skipUnknownDest = v end, half, true)
  t1:SetPoint("TOPLEFT", 12, -35)
  UI.Label(fl, "\"tp to <a place I do not know>\"", 12, -55, "GameFontDisableSmall", half)
  local t2 = UI.Toggle(fl, "Ignore portals I do not offer", function() return cfg().skipNotOffered end,
    function(v) cfg().skipNotOffered = v end, half, true)
  t2:SetPoint("TOPLEFT", 24 + half, -35)
  UI.Label(fl, "Not learned, or switched off in Portals", 24 + half, -55, "GameFontDisableSmall", half)
  UI.Label(fl, "Ignore repeats within", 12, -82, "GameFontHighlight")
  UI.NumberEdit(fl, 46, 160, -78, function() return cfg().dedupeSeconds end, function(n)
    if n < 0 or n > 600 then return false end
    cfg().dedupeSeconds = n
    return true
  end)
  UI.Label(fl, "s" .. DOT .. "the same message from the same player", 212, -83, "GameFontDisableSmall")

  -- Test
  local ts = UI.SettingsCard(page, "Test a message", 0, -458, CW, 100)
  UI.Label(ts, "nothing is sent or recorded", 136, -13, "GameFontDisableSmall")
  -- the result starts after the badge, or at the left edge when there is no badge (the hint)
  local function placeResult(withBadge)
    page.testResult:ClearAllPoints()
    page.testResult:SetPoint("TOPLEFT", withBadge and 92 or 12, -73)
  end
  local function runTest()
    local text = page.testText or ""
    if U.trim(text) == "" then
      page.testBadge:Hide()
      placeResult(false)
      page.testResult:SetText("Type a chat message, e.g. \"wtb port uc -> org\"")
      return
    end
    placeResult(true)
    local res = AC.Matcher.Evaluate(text, cfg(), AC.AllDestinations(), { source = "channel" })
    if res.matched then
      local offered = res.dest and AC.Portals.CanOffer(res.dest.key)
      page.testBadge:Set("MATCH", UI.C.green)
      page.testResult:SetText(string.format("From %s%sto %s%s%sprice %s%svia %s",
        res.from and res.from.name or "?", "  ->  ",
        res.dest and res.dest.name or "? (the addon would ask)",
        (res.dest and not offered) and " |cffffaa33(not offered, ignored)|r" or "", DOT,
        res.offer and U.formatMoney(res.offer) or "-", DOT, tostring(res.via)))
    else
      page.testBadge:Set("NO MATCH", UI.C.danger)
      page.testResult:SetText(tostring(res.reason))
    end
    AC.Log("UI", "chat tab test '%s' -> %s", U.esc(text), res.matched and "MATCH" or ("no match: " .. tostring(res.reason)))
  end
  page.testEdit = UI.Edit(ts, CW - 24 - 90, 12, -36, function() return page.testText or "" end, function(t)
    page.testText = t
    runTest()
  end, 200)
  local test = UI.Button(ts, "Test", 80, 22, function()
    page.testText = page.testEdit:GetText()
    runTest()
  end, "primary")
  test:SetPoint("TOPRIGHT", -12, -36)
  page.testBadge = UI.Badge(ts, 72, 18)
  page.testBadge:SetPoint("TOPLEFT", 12, -70)
  page.testResult = UI.Label(ts, "Type a chat message, e.g. \"wtb port uc -> org\"", 92, -73, "GameFontHighlightSmall",
    CW - 104)
  page.testResult:SetWordWrap(false)
  page.testResult:SetJustifyH("LEFT")
  placeResult(false)
  page.runTest = runTest

  -- joined channels: green = monitored, gray = not
  function page.refreshJoined()
    local parts = {}
    if GetChannelList then
      local info = { GetChannelList() }
      for i = 1, #info, 3 do
        local name = info[i + 1]
        if type(name) == "string" and not U.isSecret(name) then
          local watched = false
          for _, c in ipairs(cfg().channels) do
            if name:lower():find(c:lower(), 1, true) then watched = true end
          end
          parts[#parts + 1] = (watched and "|cff73dcaa" or "|cff7f8899") .. name .. "|r"
        end
      end
    end
    page.joined:SetText("Joined now:  " .. (#parts > 0 and table.concat(parts, DOT) or "none")
      .. "    |cff7f8899(green = monitored)|r")
  end
  page.refresh[#page.refresh + 1] = page.refreshJoined
end

Config.RegisterTab("Chat", buildChat)
