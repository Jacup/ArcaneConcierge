-- Arcane Concierge: Pricing tab: rune cost (vendor, by hand, none with the Legacy Tree), minimum price in the offer.
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local Config = AC.UIConfig
local H = Config.H
local db, refreshPage, PAGE_W = H.db, H.refreshPage, H.PAGE_W
local DOT = UI.DOT

-- runes in bags = portals I can open: red when none, orange below 5; their value when the rune price is known
local function runesText(p, runes, legacy)
  if legacy then return (runes and (runes .. " runes") or "?") .. DOT .. "not needed" end
  if not runes then return "unknown" end
  if runes == 0 then return "|cffff7373none" .. DOT .. "buy Rune of Portals at a reagent vendor|r" end
  local plural = runes == 1 and "" or "s"
  local col = runes < 5 and "|cffffaa33" or "|cff73dcaa"
  local worth = ""
  if p.vendorCopper or p.manualEnabled then
    worth = "  (worth " .. U.formatMoney(runes * (AC.Pricing.RuneCost() or 0)) .. ")"
  end
  return string.format("%s%d rune%s|r%s|cff9aabc4enough for %d portal%s%s|r", col, runes, plural, DOT, runes, plural,
    worth)
end

local function buildPricing(page)
  local pr = function() return db().pricing end
  local CW = PAGE_W

  local function moneyEdit(card, w, getC, setC)
    return UI.MoneyEdit(card, w, 0, 0, getC, function(c)
      setC(c)
      refreshPage(page)
    end)
  end

  -- Portal cost
  local cost = UI.SettingsCard(page, "Portal cost", 0, 0, CW, 174)
  page.noReagent = UI.Toggle(cost, "No rune needed", function() return pr().noReagent end, function(v)
    pr().noReagent = v
    AC.Log("PRICE", "no rune needed (Legacy Tree) = %s", tostring(v))
    refreshPage(page)
  end, CW - 24, true)
  page.noReagent:SetPoint("TOPLEFT", 12, -35)
  UI.Label(cost, "Legacy Tree: your portals cost no Rune of Portals, so the whole tip is profit. The addon cannot detect it.",
    12, -55, "GameFontDisableSmall", CW - 24)
  page.runeLabel = UI.Label(cost, "Rune of Portals", 28, -84, "GameFontHighlight")
  page.runeInfo = UI.Label(cost, "", 160, -85, "GameFontDisableSmall", CW - 172)
  page.bagsLabel = UI.Label(cost, "In bags", 28, -108, "GameFontHighlight")
  page.bagsInfo = UI.Label(cost, "", 160, -109, "GameFontHighlightSmall", CW - 172)
  page.manual = UI.Toggle(cost, "Set the cost by hand", function() return pr().manualEnabled end, function(v)
    pr().manualEnabled = v
    AC.Log("PRICE", "manual rune cost = %s", tostring(v))
    refreshPage(page)
  end, 230, "knobFirst")
  page.manual:SetPoint("TOPLEFT", 28, -136)
  page.manualEdit = moneyEdit(cost, 90, function() return pr().manualCopper end, function(c) pr().manualCopper = c end)
  page.manualEdit:SetPoint("TOPLEFT", 270, -134)
  UI.Label(cost, "overrides the vendor price", 370, -139, "GameFontDisableSmall")

  -- Minimum price
  local mp = UI.SettingsCard(page, "Minimum price", 0, -186, CW, 196)
  UI.Label(mp, "the {min_price} in the Offer whisper", 140, -13, "GameFontDisableSmall")
  page.mode = UI.Segmented(mp, { { "off", "Off" }, { "percent", "Rune cost + %" }, { "flat", "Fixed amount" } }, 360,
    function() return pr().mode end, function(v)
      pr().mode = v
      AC.Log("PRICE", "minimum price mode = %s", v)
      refreshPage(page)
    end)
  page.mode:SetPoint("TOPLEFT", 12, -36)

  -- one field, for the selected mode only
  page.pctLabel = UI.Label(mp, "Percent on top of the rune cost", 12, -76, "GameFontHighlight")
  page.pctEdit = UI.NumberEdit(mp, 60, 270, -72, function() return pr().percent end, function(n)
    if n < 0 or n > 1000 then return false end
    pr().percent = n
    refreshPage(page)
    return true
  end, 5)
  page.pctUnit = UI.Label(mp, "%", 338, -77, "GameFontDisableSmall")
  page.flatLabel = UI.Label(mp, "", 12, -76, "GameFontHighlight")
  page.flatEdit = moneyEdit(mp, 90, function() return pr().flat end, function(c) pr().flat = c end)
  page.flatEdit:SetPoint("TOPLEFT", 270, -72)
  page.offHint = UI.Label(mp, "No price is mentioned: the Offer whisper without a price is used (Messages tab).", 12, -77,
    "GameFontDisableSmall", CW - 24)

  UI.Separator(mp, -110)
  UI.Label(mp, "MINIMUM PRICE NOW", 12, -124, "GameFontDisableSmall")
  page.preview = UI.Label(mp, "", 12, -142, "GameFontNormalLarge", CW - 24)
  page.previewNote = UI.Label(mp, "", 12, -166, "GameFontDisableSmall", CW - 24)

  page.refresh[#page.refresh + 1] = function()
    local p = pr()
    local legacy = p.noReagent and true or false
    -- rune cost rows: not used with no rune
    local vend = p.vendorCopper and (U.formatMoney(p.vendorCopper) .. " at the vendor"
      .. (p.vendorSeen and (DOT .. "read " .. U.ago(p.vendorSeen) .. (p.vendorNpc and (" from " .. p.vendorNpc) or "")) or ""))
      or "unknown: open any vendor that sells it"
    page.runeInfo:SetText(legacy and "not needed" or vend)
    page.bagsInfo:SetText(runesText(p, AC.Pricing.RuneCount(), legacy))
    for _, w in ipairs({ page.runeLabel, page.runeInfo, page.bagsLabel, page.bagsInfo }) do w:SetAlpha(legacy and 0.4 or 1) end
    page.manual.Refresh()
    page.manual.SetDisabledLook(legacy)
    page.manualEdit:SetEnabled(not legacy and p.manualEnabled and true or false)
    page.manualEdit:SetAlpha((not legacy and p.manualEnabled) and 1 or 0.4)

    -- mode: "Rune cost + %" makes no sense without a rune
    local pctBtn = page.mode.buttons[2]
    pctBtn:SetEnabled(not legacy)
    pctBtn:SetAlpha(legacy and 0.4 or 1)
    if legacy and p.mode == "percent" then
      p.mode = "flat"
      AC.Log("PRICE", "no rune needed: minimum price mode percent -> flat")
    end
    page.mode.Refresh()
    local mode = p.mode
    for _, w in ipairs({ page.pctLabel, page.pctEdit, page.pctUnit }) do w:SetShown(mode == "percent") end
    for _, w in ipairs({ page.flatLabel, page.flatEdit }) do w:SetShown(mode == "flat") end
    page.offHint:SetShown(mode == "off")
    page.flatLabel:SetText(legacy and "Price" or "Amount on top of the rune cost")
    page.pctEdit.Refresh()
    page.flatEdit.Refresh()
    page.manualEdit.Refresh()

    local min = AC.Pricing.MinPrice()
    local rune, src = AC.Pricing.RuneCost()
    if min then
      page.preview:SetText(U.formatMoney(min))
      if legacy then
        page.previewNote:SetText("no rune cost" .. DOT .. "the whole tip is profit")
      elseif mode == "percent" then
        page.previewNote:SetText(string.format("rune %s + %s%%  (%s)", U.formatMoney(rune), tostring(p.percent), tostring(src)))
      else
        page.previewNote:SetText(string.format("rune %s + %s  (%s)", U.formatMoney(rune), U.formatMoney(p.flat), tostring(src)))
      end
    else
      page.preview:SetText("|cff9aabc4none|r")
      page.previewNote:SetText(mode == "off" and "not mentioned in whispers"
        or "the rune cost is unknown: open a reagent vendor or set the cost by hand")
    end
  end
end

Config.RegisterTab("Pricing", buildPricing)
