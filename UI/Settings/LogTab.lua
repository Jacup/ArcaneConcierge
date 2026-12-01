-- Arcane Concierge: Log tab: filtered, read-only view of the log, ready to copy.
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local Config = AC.UIConfig
local H = Config.H
local PAGE_W = H.PAGE_W

local LOG_SHOWN = 600
local LOG_GROUPS = {
  all = nil,
  requests = { REQ = true, MATCH = true, ACT = true, EVT = true, TRADE = true, PORTAL = true, PRICE = true },
  errors = { ERR = true },
}
local logFilter = { group = "all", text = "" }

local function buildLog(page)
  local CW = PAGE_W

  -- filters
  page.group = UI.Segmented(page, { { "all", "All" }, { "requests", "Requests" }, { "errors", "Errors" } }, 240,
    function() return logFilter.group end, function(v)
      logFilter.group = v
      Config.RefreshLog()
    end)
  page.group:SetPoint("TOPLEFT", 0, 0)
  UI.Tooltip(page.group.buttons[2], "Requests", { "Chat matches, requests, your actions, group, trade and portal events." })
  UI.Label(page, "Search", CW - 170 - 52, -4, "GameFontDisableSmall")
  page.search = UI.Edit(page, 170, 0, 0, function() return logFilter.text end, function(t)
    logFilter.text = t
    Config.RefreshLog()
  end, 40)
  page.search:ClearAllPoints()
  page.search:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)

  page.info = UI.Label(page, "", 2, -32, "GameFontDisableSmall", 440)
  page.errBadge = UI.Badge(page, 76, 16)
  page.errBadge:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -30)

  -- the log itself: read only (typing is undone), select and copy work
  page.box = UI.MultiEdit(page, CW - 6, 450, 3, -56)
  page.box.edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and page.shownText then self:SetText(page.shownText) end
  end)

  -- actions
  local select = UI.Button(page, "Select all", 100, 22, function() page.box.Focus() end, "primary")
  select:SetPoint("TOPLEFT", 0, -522)
  UI.Tooltip(select, "Select all", { "Selects the whole text. Then press Ctrl+C and paste it where you need it." })
  UI.Label(page, "then Ctrl+C to copy", 110, -527, "GameFontDisableSmall")
  local refresh = UI.Button(page, "Refresh", 80, 22, function() Config.RefreshLog() end)
  refresh:SetPoint("TOPRIGHT", page, "TOPRIGHT", -96, -522)
  page.clearBtn = UI.ConfirmButton(page, "Clear log", 84, 22, function()
    AC.LogMod.clear()
    Config.RefreshLog()
  end)
  page.clearBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -522)
  UI.Tooltip(page.clearBtn, "Clear log", { "Deletes every stored log line. Click twice to confirm." })
  page.refresh[#page.refresh + 1] = function() Config.RefreshLog() end
end

function Config.RefreshLog()
  local f = Config.frame
  if not f then return end
  local page = f.pages.Log
  page.group.Refresh()
  local cats = LOG_GROUPS[logFilter.group]
  local needle = U.trim(logFilter.text or ""):lower()
  local filter
  if cats or needle ~= "" then
    filter = function(line)
      if cats and not cats[AC.LogMod.category(line) or ""] then return false end
      if needle ~= "" and not line:lower():find(needle, 1, true) then return false end
      return true
    end
  end
  local text, n = AC.LogMod.text(LOG_SHOWN, filter)
  page.shownText = text
  page.box.SetText(text)
  local total = AC.LogMod.count()
  page.info:SetText(string.format("%d lines stored  \194\183  showing %s%d%s", total,
    n >= LOG_SHOWN and "the last " or "", n, filter and " that match" or ""))
  local errs = AC.LogMod.countCategory("ERR")
  if errs > 0 then
    page.errBadge:Set(errs == 1 and "1 error" or (errs .. " errors"), UI.C.danger)
  else
    page.errBadge:Set("no errors", UI.C.green)
  end
end

Config.RegisterTab("Log", buildLog)
