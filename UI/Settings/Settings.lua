-- Arcane Concierge: the settings window (tabs, pages) and the helpers every tab uses.
-- Each tab lives in its own file (UI/Settings/*Tab.lua) and registers itself with Config.RegisterTab.
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local R = AC.Requests
local Config = { builders = {} }
AC.UIConfig = Config

-- tab order in the window
local TABS = { "General", "Messages", "Portals", "Chat", "Pricing", "Requests", "Log" }
local PAGE_W, PAGE_H = 636, 566

-- a tab file calls this at load time; `build(page)` creates the widgets of its page
function Config.RegisterTab(name, build) Config.builders[name] = build end

------------------------------------------------------------------------
-- helpers shared by the tabs (Config.H)
------------------------------------------------------------------------
local function db() return AC.db end


-- redraw every widget of a settings page (each widget registers a refresh function in page.refresh)
local function refreshPage(page)
  for _, fn in ipairs(page.refresh) do fn() end
end

local function linesOf(text)
  local t = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    line = U.trim(line)
    if line ~= "" then t[#t + 1] = line end
  end
  return t
end

local function listOf(text)
  local t = {}
  for part in (text .. ","):gmatch("([^,\n]*)[,\n]") do
    part = U.trim(part)
    if part ~= "" then t[#t + 1] = part end
  end
  return t
end

local function textOf(list) return table.concat(list or {}, "\n") end

-- settings rows on a card: label (+ muted description under it) on the left, the control on the right
local DOT = UI.DOT

local function rowDesc(card, x, y, desc)
  if not desc then return nil end
  local d = UI.Label(card, desc, x, y - 17, "GameFontDisableSmall", card.width - x - 12)
  d:SetWordWrap(false)
  return d
end

local function toggleRow(card, y, label, desc, get, set, indent)
  local x = 12 + (indent and 16 or 0)
  local t = UI.Toggle(card, label, get, set, card.width - x - 12, true)
  t:SetPoint("TOPLEFT", x, y + 3)
  t.desc = rowDesc(card, x, y, desc)
  local base = t.SetDisabledLook
  function t.SetDisabledLook(off)
    base(off)
    if t.desc then t.desc:SetAlpha(off and 0.4 or 1) end
  end
  return t
end

-- number field: `apply(n)` stores a valid number and returns true; anything else is rejected (red flash)
local function numberRow(card, y, label, desc, unit, get, apply, indent)
  local x = 12 + (indent and 16 or 0)
  local l = UI.Label(card, label, x, y, "GameFontHighlight")
  local d = rowDesc(card, x, y, desc)
  local eb = UI.NumberEdit(card, 46, 0, 0, get, apply)
  eb:ClearAllPoints()
  eb:SetPoint("TOPRIGHT", -40, y + 4)
  local u = UI.Label(card, unit, 0, 0, "GameFontDisableSmall")
  u:ClearAllPoints()
  u:SetPoint("LEFT", eb, "RIGHT", 6, 0)
  local row = { label = l, desc = d, edit = eb, unit = u }
  function row.SetDisabledLook(off)
    for _, w in ipairs({ l, d, eb, u }) do if w then w:SetAlpha(off and 0.4 or 1) end end
    eb:SetEnabled(not off)
  end
  return row
end

Config.H = {
  PAGE_W = PAGE_W, PAGE_H = PAGE_H, db = db, refreshPage = refreshPage, linesOf = linesOf, listOf = listOf,
  textOf = textOf, rowDesc = rowDesc, toggleRow = toggleRow, numberRow = numberRow,
}

------------------------------------------------------------------------
-- window
------------------------------------------------------------------------
function Config.Select(name)
  local f = Config.frame
  if not f then return end
  for _, t in ipairs(TABS) do
    f.pages[t]:SetShown(t == name)
    UI.SetActive(f.tabs[t], t == name)
  end
  Config.current = name
  AC.Log("UI", "tab: %s", name)
  for _, fn in ipairs(f.pages[name].refresh) do
    local ok, err = pcall(fn)
    if not ok then AC.Log("ERR", "tab refresh (%s): %s", name, tostring(err)) end
  end
end

function Config.RefreshAll()
  local f = Config.frame
  if not f or not f:IsShown() then return end
  Config.Select(Config.current or "General")
end

function Config.Build()
  if Config.frame then return Config.frame end
  local f = UI.NewWindow("ArcaneConciergeConfig", "Arcane Concierge " .. AC.version, 664, 660, true)
  Config.frame = f
  f.pages, f.tabs = {}, {}
  for i, name in ipairs(TABS) do
    local b = UI.Button(f, name, 88, 24, function() Config.Select(name) end)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 91, -(UI.HEADER_H + 10))
    f.tabs[name] = b
    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", 12, -(UI.HEADER_H + 42))
    page:SetSize(PAGE_W, PAGE_H)
    page.refresh = {}
    page:Hide()
    f.pages[name] = page
    local ok, err = pcall(Config.builders[name], page)
    if not ok then AC.Log("ERR", "building tab %s failed: %s", name, tostring(err)) end
  end
  R.Listen(function()
    if Config.frame and Config.frame:IsShown() and Config.current == "Requests" then Config.RefreshRequests() end
  end)
  AC.Portals.Listen(function() Config.RefreshAll() end)
  return f
end

function Config.Show(tab)
  Config.Build()
  Config.frame:Show()
  Config.Select(tab or Config.current or "General")
end

function Config.Toggle()
  Config.Build()
  if Config.frame:IsShown() then
    Config.frame:Hide()
  else
    Config.Show()
  end
end
