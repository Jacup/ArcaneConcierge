-- Arcane Concierge: Requests tab: earnings tiles, filters and the searchable history of clients.
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local R = AC.Requests
local Config = AC.UIConfig
local H = Config.H
local db, PAGE_W = H.db, H.PAGE_W

local FAILED = { declined = true, timeout = true, cancelled = true, skipped = true }
local filter = { status = "all", period = "session", text = "" }

local function resultText(r)
  if r.status == "completed" then
    return (r.earned or 0) > 0 and "Paid" or "Done, no tip"
  end
  if R.IsActive(r) then return "Active (" .. r.status .. ")" end
  return r.status:sub(1, 1):upper() .. r.status:sub(2)
end

local function resultColor(r)
  if r.status == "completed" then return (r.earned or 0) > 0 and { 0.45, 0.86, 0.67 } or { 0.85, 0.88, 0.6 } end
  if FAILED[r.status] then return { 0.62, 0.62, 0.70 } end
  return { 1, 0.80, 0.40 }
end

local function passes(r)
  if filter.status == "completed" and r.status ~= "completed" then return false end
  if filter.status == "failed" and not FAILED[r.status] then return false end
  local age = time() - r.created
  -- the current work session, or the last one while listening is off (WorkSession.lua)
  if filter.period == "session" and not AC.WorkSession.Contains(r.created) then return false end
  if filter.period == "1h" and age > 3600 then return false end
  if filter.period == "24h" and age > 86400 then return false end
  if filter.period == "7d" and age > 7 * 86400 then return false end
  if filter.text ~= "" then
    local hay = ((r.sender or "") .. " " .. (r.destName or "") .. " " .. (r.zone or r.fromZone or "")):lower()
    if not hay:find(filter.text:lower(), 1, true) then return false end
  end
  return true
end

-- a stat tile: small title, big value, one line under it
local function statTile(parent, title, x, w, valueColor)
  local t = UI.Card(parent, x, 0, w, 66)
  UI.Label(t, title, 12, -10, "GameFontDisableSmall")
  t.value = UI.Label(t, "-", 12, -26, "GameFontNormalLarge", w - 24)
  t.value:SetTextColor(unpack(valueColor or UI.C.text))
  t.sub = UI.Label(t, "", 12, -48, "GameFontDisableSmall", w - 24)
  t.sub:SetWordWrap(false)
  return t
end

local function buildRequests(page)
  local CW = PAGE_W
  local TW = math.floor((CW - 36) / 4)

  -- what I earned in the shown period (follows the filters)
  page.tiles = {
    earned = statTile(page, "EARNED", 0, TW, UI.C.gold),
    profit = statTile(page, "PROFIT", TW + 12, TW, UI.C.green),
    portals = statTile(page, "PORTALS CAST", 2 * (TW + 12), TW),
    avg = statTile(page, "AVERAGE TIP", 3 * (TW + 12), CW - 3 * (TW + 12)),
  }

  -- filters
  local statuses = { { "all", "All" }, { "completed", "Done" }, { "failed", "Failed" } }
  page.fStatus = UI.Segmented(page, statuses, 174, function() return filter.status end, function(v)
      filter.status = v
      Config.RefreshRequests()
    end)
  page.fStatus:SetPoint("TOPLEFT", 0, -80)
  local periods = { { "session", "Session" }, { "1h", "1 h" }, { "24h", "24 h" }, { "7d", "7 days" }, { "all", "All time" } }
  page.fPeriod = UI.Segmented(page, periods, 320, function() return filter.period end, function(v)
      filter.period = v
      Config.RefreshRequests()
    end)
  page.fPeriod:SetPoint("TOPLEFT", 186, -80)
  UI.Tooltip(page.fPeriod.buttons[1], "Session", { "Requests since you turned listening on.",
    "While listening is off: your last session." })

  page.clearBtn = UI.ConfirmButton(page, "Clear list", 90, 20, function()
    local removed, kept = R.ClearHistory()
    AC.Print(string.format("request list cleared: %d removed, %d active kept", removed, kept))
    Config.RefreshRequests()
  end)
  page.clearBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -80)
  UI.Tooltip(page.clearBtn, "Clear list", { "Removes finished requests (the history and the numbers above).",
    "Clients still active stay. Click twice to confirm." })

  -- list
  local card = UI.SettingsCard(page, "Clients", 0, -112, CW, 442)
  page.counts = UI.Label(card, "", 82, -13, "GameFontDisableSmall", 330)
  page.counts:SetWordWrap(false)
  UI.Label(card, "Search", 400, -13, "GameFontDisableSmall")
  page.search = UI.Edit(card, 170, 0, 0, function() return filter.text end, function(t)
    filter.text = t
    Config.RefreshRequests()
  end, 40)
  page.search:ClearAllPoints() -- UI.Edit anchored it at TOPLEFT already; two anchors stretched it over the card
  page.search:SetPoint("TOPRIGHT", -12, -8)
  UI.Tooltip(page.search, "Search", { "Nick, destination or location. Enter applies." })

  local cols = {
    { title = "When", x = 4, w = 70 }, { title = "Nick", x = 78, w = 140 }, { title = "From", x = 222, w = 108 },
    { title = "To", x = 334, w = 96 }, { title = "Result", x = 434, w = 104 }, { title = "Tip", x = 542, w = 66 },
  }
  page.table = UI.CreateTable(card, cols, 12, -40, CW - 24, 394, function(req)
    if req and R.IsActive(req) then
      AC.UIClient.Show()
    end
  end)
  page.refresh[#page.refresh + 1] = function() Config.RefreshRequests() end
end

function Config.RefreshRequests()
  local f = Config.frame
  if not f then return end
  local page = f.pages.Requests
  page.fStatus.Refresh()
  page.fPeriod.Refresh()
  local rows = {}
  local all = R.All()
  local paid, nontip, failed, active, earned, profit, casts = 0, 0, 0, 0, 0, 0, 0
  for i = #all, 1, -1 do
    local r = all[i]
    if passes(r) then
      local when = date("%Y%m%d", r.created) == date("%Y%m%d") and date("%H:%M", r.created) or date("%m-%d %H:%M", r.created)
      rows[#rows + 1] = {
        cells = {
          when, r.sender, r.zone or r.fromZone or "-", r.destName or "?", resultText(r),
          (r.earned or 0) > 0 and U.formatMoney(r.earned) or "-",
        },
        color = resultColor(r), alt = (#rows % 2 == 1), data = r,
      }
      if r.status == "completed" then
        if (r.earned or 0) > 0 then paid = paid + 1 else nontip = nontip + 1 end
      elseif FAILED[r.status] then
        failed = failed + 1
      else
        active = active + 1
      end
      earned = earned + (r.earned or 0)
      profit = profit + (r.profit or 0)
      if r.castAt then casts = casts + 1 end
    end
  end
  page.table.SetData(rows)
  local t = page.tiles
  t.earned.value:SetText(earned > 0 and U.formatMoney(earned) or "0")
  t.earned.sub:SetText(paid == 1 and "from 1 tip" or ("from " .. paid .. " tips"))
  t.profit.value:SetText(profit ~= 0 and U.formatMoney(profit) or "0")
  t.profit.sub:SetText(db().pricing.noReagent and "no rune cost" or "after runes")
  t.portals.value:SetText(tostring(casts))
  t.portals.sub:SetText(string.format("%d client%s done", paid + nontip, paid + nontip == 1 and "" or "s"))
  t.avg.value:SetText(paid > 0 and U.formatMoney(math.floor(earned / paid)) or "-")
  t.avg.sub:SetText("per paying client")
  page.counts:SetText(string.format("%d shown  \194\183  %d paid  \194\183  %d no tip  \194\183  %d failed  \194\183  %d active",
    #rows, paid, nontip, failed, active))
end

Config.RegisterTab("Requests", buildRequests)
