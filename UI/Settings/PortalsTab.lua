-- Arcane Concierge: Portals tab: runes in bags, my faction's portals (learned, offered) and their chat words.
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local Config = AC.UIConfig
local H = Config.H
local db, PAGE_W = H.db, H.PAGE_W

local PORTAL_ROWS = 4 -- 3 per faction in Forever, +1 for a portal found in the spellbook that we do not know

local function buildPortals(page)
  local CW = PAGE_W

  -- Runes
  local rc = UI.SettingsCard(page, "Rune of Portals", 0, 0, CW, 70)
  page.runes = UI.Label(rc, "", 12, -38, "GameFontHighlight", 420)
  local rescan = UI.Button(rc, "Rescan spellbook", 120, 22, function() AC.Portals.Scan("button") end)
  rescan:SetPoint("TOPRIGHT", -12, -34)
  UI.Tooltip(rescan, "Rescan spellbook", { "Portals are read from your spellbook. Rescan after learning a new one." })

  -- Portals of my faction
  local faction = UnitFactionGroup and (UnitFactionGroup("player")) or "?"
  local pc = UI.SettingsCard(page, "Your portals", 0, -82, CW, 38 + PORTAL_ROWS * 82)
  page.factionLabel = UI.Label(pc, "", 132, -13, "GameFontDisableSmall", 300)
  page.rows = {}
  for i = 1, PORTAL_ROWS do
    local y = -38 - (i - 1) * 82
    local row = {}
    row.frame = CreateFrame("Frame", nil, pc)
    row.frame:SetPoint("TOPLEFT", 0, y)
    row.frame:SetSize(CW, 80)
    row.icon = row.frame:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("TOPLEFT", 12, -2)
    row.icon:SetSize(32, 32)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = UI.Label(row.frame, "", 54, -2, "GameFontHighlight", 300)
    row.status = UI.Label(row.frame, "", 54, -20, "GameFontDisableSmall", 300)
    -- offer switch: only for a learned portal
    row.cb = UI.Toggle(row.frame, "Offer", function() return row.cb.destKey and AC.Portals.CanOffer(row.cb.destKey) end,
      function(v)
        if row.cb.destKey then
          AC.Portals.SetOffer(row.cb.destKey, v)
          page.refreshRow(row)
        end
      end, 120, true)
    row.cb:SetPoint("TOPRIGHT", -12, -6)
    UI.Tooltip(row.cb, "Offer this portal", { "Off: requests for this city are ignored." })
    UI.Label(row.frame, "Chat words", 54, -46, "GameFontDisableSmall")
    row.alias = UI.Edit(row.frame, CW - 54 - 70 - 12, 124, -42, function()
      local d = row.cb.destKey and AC.DestByKey(row.cb.destKey)
      return d and table.concat(d.aliases, ", ") or ""
    end, function(text)
      if not row.cb.destKey then return end
      local list = {}
      for part in (text .. ","):gmatch("([^,]*),") do list[#list + 1] = part end
      local d = AC.DestByKey(row.cb.destKey)
      if d and table.concat(list, ","):gsub("%s", "") ~= table.concat(d.aliases, ","):gsub("%s", "") then
        AC.SetAliases(row.cb.destKey, list)
        return true
      end
    end, 200)
    UI.Tooltip(row.alias, "Chat words", { "Words people use for this city in chat, comma separated.",
      "They count for the destination and for where the client is (\"uc -> org\").", "Enter saves." })
    row.reset = UI.Button(row.frame, "Reset", 44, 18, function()
      if not row.cb.destKey then return end
      AC.SetAliases(row.cb.destKey, nil)
      row.alias.Refresh()
      row.alias.Flash()
    end, "quiet")
    row.reset:SetPoint("TOPRIGHT", -12, -44)
    UI.Tooltip(row.reset, "Reset", { "Put the default chat words back." })
    if i < PORTAL_ROWS then
      local sep = row.frame:CreateTexture(nil, "BORDER")
      sep:SetPoint("BOTTOMLEFT", 12, -1)
      sep:SetPoint("BOTTOMRIGHT", -12, -1)
      sep:SetHeight(1)
      sep:SetColorTexture(unpack(UI.C.line))
    end
    page.rows[i] = row
  end

  function page.refreshRow(row)
    local key = row.cb.destKey
    local d = key and AC.DestByKey(key)
    if not d then return end
    local e = AC.Portals.Entry(key)
    local learned = e and e.known
    local tex = d.icon
    if learned and C_Spell and C_Spell.GetSpellTexture then
      local ok, t = pcall(C_Spell.GetSpellTexture, e.spellID)
      if ok and t and not U.isSecret(t) then tex = t end
    end
    row.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.icon:SetDesaturated(not learned)
    row.name:SetText("Portal: " .. d.name)
    row.name:SetAlpha(learned and 1 or 0.6)
    if learned then
      local offered = AC.Portals.CanOffer(key)
      row.status:SetText(offered and "|cff73dcaaLearned  \194\183  offered|r" or "Learned  \194\183  |cffffaa33not offered|r")
    else
      local lvl = UnitLevel and UnitLevel("player")
      if d.level and type(lvl) == "number" and not U.isSecret(lvl) and lvl < d.level then
        row.status:SetText(string.format("Not learned  \194\183  available at level %d (you are %d)", d.level, lvl))
      elseif d.level then
        row.status:SetText(string.format("Not learned  \194\183  available now (level %d), visit a mage trainer", d.level))
      else
        row.status:SetText("Not learned")
      end
    end
    row.cb.Refresh()
    row.cb.SetDisabledLook(not learned)
    row.alias.Refresh()
  end

  page.refresh[#page.refresh + 1] = function()
    local runes = AC.Pricing.RuneCount()
    local cost, src = AC.Pricing.RuneCost()
    local rtxt = runes and tostring(runes) or "?"
    if db().pricing.noReagent then rtxt = rtxt .. " |cff9aabc4(not needed: no rune mode in Pricing)|r"
    elseif runes == 0 then rtxt = "|cffff7373none, buy some at a reagent vendor|r" end
    page.runes:SetText(string.format("In bags: %s    Cost: %s%s", rtxt, cost and U.formatMoney(cost) or "unknown",
      src and (" |cff9aabc4(" .. src .. ")|r") or ""))
    page.factionLabel:SetText(tostring(faction) .. "  \194\183  read from your spellbook")
    local list = AC.Portals.ListForUI()
    for i, row in ipairs(page.rows) do
      local item = list[i]
      if item then
        row.cb.destKey = item.dest.key
        row.frame:Show()
        page.refreshRow(row)
      else
        row.cb.destKey = nil
        row.frame:Hide()
      end
    end
  end
end

Config.RegisterTab("Portals", buildPortals)
