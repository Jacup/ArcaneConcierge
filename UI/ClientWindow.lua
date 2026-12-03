-- Arcane Concierge: client window.
-- Header: title, Listening switch (on / paused), Auto-invite switch, close.
-- Card 1, "In progress": clients in my party (max 4), one row each, with three phase columns:
--   nick | zone | destination (button that cycles it, or [Ask] + pick when unknown) |
--   1. Transaction (state: in group / portal cast / tip) | 2. After (kick, done).
--   Below the rows: one secure Cast Portal button per destination (one portal serves the whole party).
--   The card grows with the number of clients; the queue card below takes the rest of the window.
-- Card 2, "Queue": everyone else, oldest first:  nick | from | to | wait | status | [Whisper] [Inv] skip cancel.
-- Every button is a user action; the only automatic action is the optional auto-invite (Session.lua).
local ADDON, AC = ...
local UI, U = AC.UI, AC.U
local R, S = AC.Requests, AC.Session
local C = UI.C
local Client = { progressChangedAt = 0, queueChangedAt = 0, queueVisible = 0 }
AC.UIClient = Client

local W, H = 660, 500
local MARGIN = 12            -- window edge to card, and card to card
local CARD_W = W - 2 * MARGIN
local ROW_Y0, ROW_H = -48, 28 -- first row inside a card, row pitch
local PROGRESS_ROWS = 4
local QUEUE_ROWS = 10
local CAST_BUTTONS = 3
local CAST_W, CAST_H = 200, 28
local CLICK_GUARD = 0.5 -- seconds: clicks right after a list changed are ignored (rows may have moved)
local pendingCast = false

-- column x positions inside a card
local PCOL = { name = 12, zone = 152, dest = 268, trans = 380, after = 536 }
local QCOL = { name = 12, from = 134, dest = 228, wait = 310, badge = 342, whisper = 412, inv = 470, skip = 530, cancel = 574 }

-- which phase a request is in (0 = none)
function Client.PhaseOf(r)
  if not r then return 0 end
  if r.status == "completed" then return 3 end
  if r.status == "joined" or r.status == "cast" or r.status == "paid" then return 2 end
  return 1
end

local function shortAgo(t)
  if not t then return "-" end
  local d = time() - t
  if d < 60 then return d .. "s" end
  if d < 3600 then return math.floor(d / 60) .. "m" end
  return math.floor(d / 3600) .. "h"
end

-- wait color: gray while there is time, orange in the last 30 s, red in the last 10 s before the request expires
function Client.WaitColor(r)
  if r.status == "invited" or r.inGroup then return C.dim end
  local limit = tonumber(AC.db.expireSeconds) or 60
  local left = limit - (time() - math.max(r.created or 0, r.lastSeen or 0, r.whisperedAt or 0))
  if left <= 10 then return C.danger end
  if left <= 30 then return C.orange end
  return C.muted
end

local function guarded(label, changedKey)
  local since = GetTime() - (Client[changedKey] or 0)
  if since < CLICK_GUARD then
    AC.Log("UI", "click [%s] ignored: the list changed %.1f s ago", label, since)
    return true
  end
  return false
end

------------------------------------------------------------------------
-- rows: a frame per row (hover highlight, separator); cells and buttons are its children, centered vertically
------------------------------------------------------------------------
local function hoverUpdate(row)
  if row.hl then row.hl:SetShown(row.frame:IsMouseOver() and true or false) end
end

local function trackHover(row, w)
  w:HookScript("OnEnter", function() hoverUpdate(row) end)
  w:HookScript("OnLeave", function() hoverUpdate(row) end)
end

local function newRow(card, i)
  local rf = CreateFrame("Frame", nil, card)
  rf:SetPoint("TOPLEFT", 0, ROW_Y0 - (i - 1) * ROW_H)
  rf:SetSize(CARD_W, ROW_H)
  rf:EnableMouse(true)
  local row = { frame = rf }
  local hl = rf:CreateTexture(nil, "BACKGROUND")
  hl:SetPoint("TOPLEFT", 4, -1)
  hl:SetPoint("BOTTOMRIGHT", -4, 1)
  hl:SetColorTexture(1, 1, 1, 0.04)
  hl:Hide()
  row.hl = hl
  local sep = rf:CreateTexture(nil, "BORDER")
  sep:SetPoint("BOTTOMLEFT", 10, 0)
  sep:SetPoint("BOTTOMRIGHT", -10, 0)
  sep:SetHeight(1)
  sep:SetColorTexture(unpack(C.line))
  rf:SetScript("OnEnter", function() hoverUpdate(row) end)
  rf:SetScript("OnLeave", function() hoverUpdate(row) end)
  -- guild member: green border, friend: blue border (Social.lua)
  local ring = CreateFrame("Frame", nil, rf, "BackdropTemplate")
  ring:SetPoint("TOPLEFT", 4, -1)
  ring:SetPoint("BOTTOMRIGHT", -4, 1)
  ring:EnableMouse(false)
  UI.Backdrop(ring, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
  ring:Hide()
  row.ring = ring
  return row
end

local REL_COLOR = { guild = { 0.25, 1, 0.35 }, friend = { 0.35, 0.75, 1 } }

local function setRelation(row, r)
  local rel = r and (r.relation or (AC.Social and AC.Social.Of(r)))
  local c = rel and REL_COLOR[rel]
  if c and row.ring.SetBackdropColor then
    row.ring:SetBackdropColor(c[1], c[2], c[3], 0.06)
    row.ring:SetBackdropBorderColor(c[1], c[2], c[3], 0.9)
  end
  row.ring:SetShown(c and true or false)
  row.relation = rel
end

-- a row button: acts on the request shown in that row
local function rowButton(row, text, w, x, list, fn, kind)
  local b
  b = UI.Button(row.frame, text, w, 20, function()
    if not b.reqId or guarded(text, list) then return end
    local r = R.Get(b.reqId)
    if r then fn(r) end
  end, kind)
  b:SetPoint("LEFT", x, 0)
  trackHover(row, b)
  return b
end

local function cell(row, x, w, color)
  local fs = row.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", x, 0)
  fs:SetWidth(w)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false) -- long names are cut with "..."
  fs:SetTextColor(unpack(color or C.dim))
  return fs
end

-- r, g, b of a class ("MAGE") as Blizzard's chat colors names; nil when the class is unknown
local function classColor(file)
  if not file then return nil end
  local c
  if C_ClassColor and C_ClassColor.GetClassColor then
    local ok, v = pcall(C_ClassColor.GetClassColor, file)
    if ok then c = v end
  end
  c = c or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[file])
  if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b end
  return nil
end
Client.ClassColor = classColor

-- the nick in its class color (plain when the class is unknown)
local function coloredName(r)
  local cr, cg, cb = classColor(r.classFile)
  if not cr then return r.sender end
  return string.format("|cff%02x%02x%02x%s|r", math.floor(cr * 255 + 0.5), math.floor(cg * 255 + 0.5),
    math.floor(cb * 255 + 0.5), r.sender)
end

-- an invisible frame over the nick: full name and the original message in a tooltip
local function nameHover(row, x, w)
  local h = CreateFrame("Frame", nil, row.frame)
  h:SetPoint("LEFT", x, 0)
  h:SetSize(w, 20)
  h:EnableMouse(true)
  h:SetScript("OnEnter", function(self)
    hoverUpdate(row)
    local r = self.reqId and R.Get(self.reqId)
    if not r or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local cr, cg, cb = classColor(r.classFile)
    GameTooltip:AddLine(r.sender, cr or 1, cg or 1, cb or 1)
    if r.level or r.class then
      GameTooltip:AddLine(string.format("level %s %s", tostring(r.level or "?"), tostring(r.class or "")), 0.7, 0.9, 1)
    end
    local where = r.zone or r.fromZone
    if where then GameTooltip:AddLine("in " .. where, 0.7, 0.9, 1) end
    local rel = AC.Social and AC.Social.Of(r)
    if rel == "guild" then GameTooltip:AddLine("Guild member", 0.25, 1, 0.35)
    elseif rel == "friend" then GameTooltip:AddLine("Friend", 0.35, 0.75, 1) end
    GameTooltip:AddLine(U.esc(r.text or ""), 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(string.format("%s, %s, %s", r.status, tostring(r.channel or r.source), U.ago(r.created)), 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  h:SetScript("OnLeave", function()
    hoverUpdate(row)
    if GameTooltip then GameTooltip:Hide() end
  end)
  return h
end

------------------------------------------------------------------------
-- card parts: title + counter, column headers, centered empty state
------------------------------------------------------------------------
local function cardTitle(card, text)
  local t = UI.Label(card, text, 12, -12, "GameFontNormal")
  local badge = UI.Badge(card, 34, 16)
  badge:SetPoint("LEFT", t, "RIGHT", 8, 0)
  local extra = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  extra:SetPoint("LEFT", badge, "RIGHT", 8, 0)
  extra:SetTextColor(unpack(C.muted))
  return t, badge, extra
end

local function headers(card, list)
  local out = {}
  for _, h in ipairs(list) do
    local fs = UI.Label(card, h[1], h[2], -34, "GameFontDisableSmall", h[3])
    fs:SetWordWrap(false)
    out[#out + 1] = fs
  end
  return out
end

local function emptyState(card, title)
  local a = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  a:SetPoint("CENTER", card, "CENTER", 0, 2)
  a:SetJustifyH("CENTER")
  a:SetTextColor(unpack(C.dim))
  a:SetText(title)
  local b = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b:SetPoint("TOP", a, "BOTTOM", 0, -5)
  b:SetJustifyH("CENTER")
  b:SetTextColor(unpack(C.muted))
  return a, b
end

local function phaseState(r)
  local cast, tip = r.castAt ~= nil, (r.earned or 0) > 0
  -- arrived: the client stands in the destination city (Group.lua), my part is done
  if r.arrivedAt then return "|cff66ff66arrived|r, " .. (tip and ("|cff66ff66tip " .. U.formatMoney(r.earned) .. "|r") or "no tip") end
  if cast and tip then return "|cff66ff66cast, tip " .. U.formatMoney(r.earned) .. "|r" end
  local left = cast and S.PortalLeft(r.destKey)
  if left then return string.format("|cff66ff66portal open %ds|r, no tip", left) end
  if cast then return "|cff66ff66cast|r, portal closed, no tip"
  end
  if tip then return "|cff66ff66tip " .. U.formatMoney(r.earned) .. "|r, no portal" end
  return "in group, ready"
end

local function zoneText(where)
  if not where then return nil end
  -- green: the client stands where I am (can reach my portal); orange: somewhere else
  return (AC.IsHere(where) and "|cff66ff66" or "|cffffaa33") .. where .. "|r"
end

------------------------------------------------------------------------
-- header controls
------------------------------------------------------------------------
local function buildHeader(f)
  -- Listening: dot + text, click switches it (same as the minimap button)
  local lb = CreateFrame("Button", nil, f)
  lb:SetSize(84, 20)
  lb:SetPoint("TOPRIGHT", -156, -6)
  local dot = lb:CreateTexture(nil, "OVERLAY")
  dot:SetSize(7, 7)
  dot:SetPoint("LEFT", 4, 0)
  local txt = lb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  txt:SetPoint("LEFT", dot, "RIGHT", 6, 0)
  lb.dot, lb.text = dot, txt
  lb:SetScript("OnClick", function()
    AC.Log("UI", "click [Listening] in the client window")
    AC.SetEnabled(not AC.db.enabled, "client window")
  end)
  lb:SetScript("OnEnter", function(self) self.text:SetTextColor(unpack(C.text)) end)
  lb:SetScript("OnLeave", function(self) Client.RefreshHeader() end)
  UI.Tooltip(lb, "Listening to chat", { "Click to pause or resume. While paused, no new requests are recorded." })
  Client.listenButton = lb

  -- Rune of Portals in bags: yellow below 5, red below 3 (hidden when no rune is needed, Pricing tab)
  local rf = CreateFrame("Frame", nil, f)
  rf:SetSize(80, 20)
  rf:SetPoint("TOPRIGHT", -248, -6)
  rf:EnableMouse(true)
  local ri = rf:CreateTexture(nil, "OVERLAY")
  ri:SetSize(16, 16)
  ri:SetPoint("LEFT", 0, 0)
  ri:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local icon = C_Item and C_Item.GetItemIconByID and select(2, pcall(C_Item.GetItemIconByID, AC.RUNE_PORTALS_ID))
  ri:SetTexture((type(icon) == "number" or type(icon) == "string") and icon or "Interface\Icons\INV_Misc_Rune_08")
  local rt = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  rt:SetPoint("LEFT", ri, "RIGHT", 6, 0)
  rf.text = rt
  UI.Tooltip(rf, "Rune of Portals", function()
    local n = AC.Pricing.RuneCount()
    return { string.format("%s in your bags: enough for %s portal(s).", tostring(n or "?"), tostring(n or "?")) }
  end)
  Client.runes = rf

  Client.autoCheck = UI.Toggle(f, "Auto-invite", function() return AC.db.autoInvite end,
    function(v) S.SetAutoInvite(v, "client window") end, 112)
  Client.autoCheck:SetPoint("TOPRIGHT", -36, -6)
  UI.Tooltip(Client.autoCheck, "Auto-invite", {
    "Invites a new client automatically: an offered destination that is not your city, when the group has room.",
    "Settings: General tab." })
end

function Client.RefreshHeader()
  local lb = Client.listenButton
  if not lb then return end
  local on = AC.db.enabled
  local c = on and C.green or C.muted
  lb.dot:SetColorTexture(c[1], c[2], c[3], 1)
  lb.text:SetText(on and "Listening" or "Paused")
  lb.text:SetTextColor(unpack(on and C.dim or C.muted))
  Client.autoCheck.Refresh()
  Client.RefreshRunes()
end

function Client.RefreshRunes()
  local rf = Client.runes
  if not rf then return end
  if AC.db.pricing.noReagent then rf:Hide() return end
  local n = AC.Pricing.RuneCount()
  local c = C.dim
  if type(n) == "number" then
    if n < 3 then c = C.danger elseif n < 5 then c = { 1, 0.85, 0.3 } end
  end
  rf.text:SetText(type(n) == "number" and (n == 1 and "1 rune" or (n .. " runes")) or "? runes")
  rf.text:SetTextColor(c[1], c[2], c[3])
  rf.count, rf.color = n, c
  rf:Show()
end

-- the count changes after a cast or a vendor visit
AC.On("BAG_UPDATE_DELAYED", function()
  if Client.frame and Client.frame:IsShown() then Client.RefreshRunes() end
end)

------------------------------------------------------------------------
-- build
------------------------------------------------------------------------
function Client.Build()
  if Client.frame then return Client.frame end
  local f = UI.NewWindow("ArcaneConciergeClient", "Arcane Concierge  \194\183  Clients", W, H, false)
  Client.frame = f
  buildHeader(f)

  ----------------------------------------------------------------------
  -- In progress
  ----------------------------------------------------------------------
  local pc = UI.Card(f, MARGIN, -(UI.HEADER_H + MARGIN), CARD_W, 96)
  Client.progressCard = pc
  Client.progressTitle, Client.progressCount = cardTitle(pc, "IN PROGRESS")
  Client.progressHeads = headers(pc, {
    { "NICK", PCOL.name, 130 }, { "ZONE", PCOL.zone, 110 }, { "TO", PCOL.dest, 100 },
    { "1. TRANSACTION", PCOL.trans, 140 }, { "2. AFTER", PCOL.after, 88 },
  })
  Client.progress = {}
  for i = 1, PROGRESS_ROWS do
    local row = newRow(pc, i)
    row.bg = {}
    for p, span in ipairs({ { PCOL.trans - 4, 150 }, { PCOL.after - 4, 96 } }) do
      local t = row.frame:CreateTexture(nil, "ARTWORK")
      t:SetPoint("TOPLEFT", span[1], -2)
      t:SetSize(span[2], ROW_H - 4)
      t:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0)
      row.bg[p] = t
    end
    row.name = cell(row, PCOL.name, 134, C.text)
    row.hover = nameHover(row, PCOL.name, 134)
    row.zone = cell(row, PCOL.zone, 110)
    -- destination known: a button that cycles it. Unknown: [Ask] (whisper "where to?") and a small "pick" to cycle.
    row.dest = rowButton(row, "", 100, PCOL.dest, "progressChangedAt", function(r) Client.CycleDestination(r) end)
    UI.Tooltip(row.dest, "Destination", { "Click to change it: cycles through the portals you offer." })
    row.ask = rowButton(row, "Ask", 62, PCOL.dest, "progressChangedAt", function(r) S.Whisper(r, "ask") end, "primary")
    UI.Tooltip(row.ask, "Ask where to", { "Whispers the Ask message. The reply sets the destination." })
    row.pick = rowButton(row, "pick", 34, PCOL.dest + 66, "progressChangedAt", function(r) Client.CycleDestination(r) end, "quiet")
    UI.Tooltip(row.pick, "Pick the destination", { "Cycles through the portals you offer." })
    row.state = cell(row, PCOL.trans, 146)
    row.kick = rowButton(row, "Kick", 36, PCOL.after, "progressChangedAt", function(r) S.Kick(r) end, "quiet")
    -- the same action, highlighted once the client arrived: a suggestion to free the slot (removing needs my click)
    row.kickNow = rowButton(row, "Kick", 36, PCOL.after, "progressChangedAt", function(r) S.Kick(r) end, "primary")
    UI.Tooltip(row.kickNow, "Arrived", function()
      local r = row.reqId and R.Get(row.reqId)
      return { "The client is in " .. tostring(r and r.zone or "the destination") .. ".",
        "Remove them from the group to make room for the next client." }
    end)
    row.done = rowButton(row, "Done", 48, PCOL.after + 40, "progressChangedAt", function(r)
      if R.IsActive(r) then S.Finish(r, "completed", "marked done by user") end
      S.Dismiss(r, "Done clicked")
    end)
    Client.progress[i] = row
  end
  Client.progressEmpty, Client.progressHint = emptyState(pc, "No clients in your group")
  Client.progressHint:SetText("Invite someone from the queue below")

  -- one secure Cast Portal button per destination. Registered for down and up (ActionButtonUseKeyDown is on in Forever).
  -- Positioned by Client.Layout, out of combat only.
  Client.cast = {}
  for i = 1, CAST_BUTTONS do
    local b = CreateFrame("Button", "ArcaneConciergeCastButton" .. i, pc, "SecureActionButtonTemplate,BackdropTemplate")
    b:SetSize(CAST_W, CAST_H)
    UI.StyleButton(b, true)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * (CAST_W + 6), ROW_Y0 - ROW_H - 6)
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:HookScript("PostClick", function(self, button, down)
      AC.Log("UI", "click [%s] button=%s down=%s", tostring(self:GetText()), tostring(button), tostring(down))
    end)
    b:Hide()
    Client.cast[i] = b
  end
  -- open portals: a countdown in the same row as the Cast buttons (slots after the visible buttons)
  Client.portalBadges = {}
  for i = 1, CAST_BUTTONS do
    local pb = UI.Badge(pc, CAST_W, CAST_H)
    pb.label:SetFontObject("GameFontHighlight")
    Client.portalBadges[i] = pb
  end

  ----------------------------------------------------------------------
  -- Queue (anchored under the progress card, fills the rest of the window)
  ----------------------------------------------------------------------
  local qc = UI.Card(f, MARGIN, 0, CARD_W, 300)
  qc:ClearAllPoints()
  qc:SetPoint("TOPLEFT", pc, "BOTTOMLEFT", 0, -10)
  Client.queueCard = qc
  Client.queueTitle, Client.queueCount, Client.queueMore = cardTitle(qc, "QUEUE")
  Client.queueHeads = headers(qc, {
    { "NICK", QCOL.name, 110 }, { "FROM", QCOL.from, 90 }, { "TO", QCOL.dest, 78 }, { "WAIT", QCOL.wait, 30 },
  })
  -- the From header explains its colors
  local fromHelp = CreateFrame("Frame", nil, qc)
  fromHelp:SetPoint("TOPLEFT", QCOL.from, -30)
  fromHelp:SetSize(60, 16)
  fromHelp:EnableMouse(true)
  UI.Tooltip(fromHelp, "Where the client stands", {
    "|cff66ff66green|r - in your zone, can take your portal",
    "|cffffaa33orange|r - somewhere else",
    "|cff66ccff? (click)|r - unknown, click to check with /who" })
  Client.fromHelp = fromHelp

  Client.queue = {}
  for i = 1, QUEUE_ROWS do
    local row = newRow(qc, i)
    row.name = cell(row, QCOL.name, 118, C.text)
    row.hover = nameHover(row, QCOL.name, 118)
    row.from = cell(row, QCOL.from, 90)
    -- clicking the From cell runs a silent /who for that client (needs a click: SendWho is protected)
    row.fromBtn = CreateFrame("Button", nil, row.frame)
    row.fromBtn:SetPoint("LEFT", QCOL.from, 0)
    row.fromBtn:SetSize(90, 20)
    row.fromBtn:SetScript("OnClick", function(self)
      local r = self.reqId and R.Get(self.reqId)
      if not r or guarded("From (who)", "queueChangedAt") then return end
      AC.Log("UI", "click [From] of #%d <%s>", r.id, r.sender)
      AC.Who.LookUp(r, "From clicked")
    end)
    trackHover(row, row.fromBtn)
    row.dest = cell(row, QCOL.dest, 78)
    row.time = cell(row, QCOL.wait, 30)
    row.badge = UI.Badge(row.frame, 64, 16)
    row.badge:SetPoint("LEFT", QCOL.badge, 0)
    -- Whisper and Inv also look the client up when the location is unknown (the click allows one /who)
    row.whisper = rowButton(row, "Whisper", 54, QCOL.whisper, "queueChangedAt", function(r)
      S.Whisper(r, "portal")
      if AC.Who.Wanted(r) then AC.Who.LookUp(r, "with Whisper") end
    end)
    row.inv = rowButton(row, "Inv", 56, QCOL.inv, "queueChangedAt", function(r)
      S.Invite(r)
      if AC.Who.Wanted(r) then AC.Who.LookUp(r, "with Inv") end
    end, "primary")
    -- shown instead of [Inv] while the invite is pending: nothing to click, just wait for the accept
    row.invState = UI.Badge(row.frame, 56, 18)
    row.invState:SetPoint("LEFT", QCOL.inv, 0)
    row.skip = rowButton(row, "Skip", 40, QCOL.skip, "queueChangedAt", function(r)
      if R.IsActive(r) then S.Finish(r, "skipped", "skipped by user (ignored for a while)") end
    end, "quiet")
    UI.Tooltip(row.skip, "Skip", { "Remove and ignore this player for a while (Settings > General)." })
    row.cancel = rowButton(row, "Cancel", 50, QCOL.cancel, "queueChangedAt", function(r)
      if R.IsActive(r) then S.Finish(r, "cancelled", "cancelled by user") end
    end, "quiet")
    UI.Tooltip(row.cancel, "Cancel", { "Remove from the queue, without ignoring." })
    Client.queue[i] = row
  end
  Client.queueEmpty, Client.queueHint = emptyState(qc, "Waiting for requests")

  -- "wait" keeps counting while the window is open
  local acc = 0
  f:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + (elapsed or 0)
    if acc >= 1 then
      acc = 0
      Client.UpdateTimes()
    end
  end)

  R.Listen(function() Client.Refresh() end)
  return f
end

function Client.CycleDestination(req)
  if not req then return end
  local list = AC.Portals.OfferedList()
  if #list == 0 then
    AC.Log("UI", "no offered destinations to choose from")
    return
  end
  local nextIdx = 1
  for i, d in ipairs(list) do
    if d.key == req.destKey then nextIdx = i + 1 end
  end
  local d = list[nextIdx] -- past the last one = no destination
  S.SetDest(req, d and d.key or nil)
end

-- destinations of clients in my group still waiting for a portal: { {destKey, destName, count}, ... }
function Client.CastTargets(progress)
  local out, byKey = {}, {}
  for _, r in ipairs(progress) do
    if R.IsActive(r) and r.destKey and not r.castAt then
      local t = byKey[r.destKey]
      if not t then
        t = { destKey = r.destKey, destName = r.destName, count = 0 }
        byKey[r.destKey] = t
        out[#out + 1] = t
      end
      t.count = t.count + 1
    end
  end
  return out
end

-- secure buttons: attributes, Show and Hide only out of combat. Returns how many buttons are shown (nil in combat).
function Client.ApplyCast(progress)
  if not Client.cast then return end
  if InCombatLockdown() then
    pendingCast = true
    for _, b in ipairs(Client.cast) do
      if b:IsShown() then b:SetText("Locked in combat") end
    end
    return nil
  end
  pendingCast = false
  local targets = Client.CastTargets(progress)
  local shown = 0
  for i, b in ipairs(Client.cast) do
    local t = targets[i]
    local spellID = t and not Client.demo and AC.Portals.SpellFor(t.destKey)
    if t then
      if spellID then
        b:SetAttribute("type", "spell")
        b:SetAttribute("spell", spellID)
        b:SetText(string.format("Cast Portal: %s (%d)", tostring(t.destName), t.count))
        b:SetEnabled(true)
      else
        b:SetAttribute("type", nil)
        b:SetAttribute("spell", nil)
        b:SetText(tostring(t.destName) .. (Client.demo and " (demo)" or ": not learned"))
        b:SetEnabled(false)
      end
      b:Show()
      shown = shown + 1
    else
      b:SetAttribute("type", nil)
      b:SetAttribute("spell", nil)
      b:Hide()
    end
  end
  if #targets > CAST_BUTTONS then
    AC.Log("UI", "%d destinations in my group, only %d cast buttons", #targets, CAST_BUTTONS)
  end
  return shown
end

-- card sizes: the progress card fits its rows (+ cast buttons), the queue card gets the rest.
-- The progress card holds the secure buttons, so it is resized only out of combat.
-- open portal countdowns in the slots after the Cast buttons; returns how many are shown
function Client.ShowPortals(nProgress, nCast, y)
  local portals = (nProgress > 0) and S.OpenPortals() or {}
  if Client.demo and nProgress > 0 then portals = Client.DemoPortals() end
  local shown = 0
  for i, pb in ipairs(Client.portalBadges or {}) do
    local p = portals[i]
    local slot = nCast + i
    if p and slot <= CAST_BUTTONS then
      if y then
        pb:ClearAllPoints()
        pb:SetPoint("TOPLEFT", 12 + (slot - 1) * (CAST_W + 6), y)
      end
      pb:Set(string.format("%s portal open  %ds", tostring(p.destName), p.left), p.left <= 10 and C.orange or C.green)
      shown = shown + 1
    else
      pb:Hide()
    end
  end
  Client.portalsShown = shown
  return shown
end

function Client.Layout(nProgress, nCast)
  if InCombatLockdown() then
    pendingCast = true
    return
  end
  local ph
  if nProgress == 0 then
    ph = 96
    Client.ShowPortals(0, 0)
  else
    local bottom = -ROW_Y0 + nProgress * ROW_H
    local y = -(bottom + 8)
    local nPortals = Client.ShowPortals(nProgress, nCast, y)
    if nCast > 0 then
      for i, b in ipairs(Client.cast) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 12 + (i - 1) * (CAST_W + 6), y)
      end
    end
    if nCast + nPortals > 0 then bottom = bottom + 8 + CAST_H end
    ph = bottom + 12
  end
  Client.layoutCast, Client.layoutProgress = nCast, nProgress
  Client.progressCard:SetHeight(ph)
  local qh = H - UI.HEADER_H - MARGIN - ph - 10 - MARGIN
  Client.queueCard:SetHeight(qh)
  Client.queueVisible = math.max(1, math.min(QUEUE_ROWS, math.floor((qh + ROW_Y0 - 6) / ROW_H)))
end

local function signature(list, n)
  local ids = {}
  for i = 1, math.min(#list, n) do ids[i] = tostring(list[i].id) end
  return table.concat(ids, ",")
end

-- invited: hide [Inv], show "AUTO 12s" (auto-invite) or "INV 12s" (my click), counting down to the invite timeout
function Client.ShowInviteState(row, r)
  if r.status == "invited" then
    local limit = tonumber(AC.db.inviteTimeoutSeconds) or 15
    local left = math.max(0, limit - (time() - (r.invitedAt or time())))
    row.invState:Set(string.format("%s %ds", r.autoInvited and "auto" or "inv", left), C.info)
    row.inv:Hide()
  else
    row.invState:Hide()
    row.inv:Show()
  end
end

local function setWait(row, r)
  row.time:SetText(shortAgo(r.created))
  row.time:SetTextColor(unpack(Client.WaitColor(r)))
end

function Client.UpdateTimes()
  if not Client.frame then return end
  -- portal countdowns; when one closes (or a new one opens) the card changes size: full refresh
  if not Client.demo then
    local n = math.min(#S.OpenPortals(), CAST_BUTTONS - (Client.layoutCast or 0))
    if (Client.layoutProgress or 0) > 0 and n ~= (Client.portalsShown or 0) then
      Client.Refresh()
      return
    end
    if (Client.portalsShown or 0) > 0 then Client.ShowPortals(Client.layoutProgress or 0, Client.layoutCast or 0) end
    for _, row in ipairs(Client.progress) do
      local r = row.reqId and R.Get(row.reqId)
      if r then row.state:SetText(phaseState(r)) end
    end
  end
  for _, row in ipairs(Client.queue) do
    local r = row.reqId and not Client.demo and R.Get(row.reqId)
    if r then
      setWait(row, r)
      Client.ShowInviteState(row, r)
    end
  end
end

local function setRowShown(row, shown)
  row.frame:SetShown(shown)
  for _, k in ipairs({ "name", "hover", "zone", "from", "fromBtn", "dest", "time", "whisper", "ask", "pick", "inv", "skip",
    "cancel", "state", "kick", "kickNow", "done" }) do
    local w = row[k]
    if w then w:SetShown(shown) end
  end
  if not shown then
    if row.ring then row.ring:Hide() end
    if row.badge then row.badge:Hide() end
    if row.invState then row.invState:Hide() end
  end
end

local function setRowReq(row, id)
  row.reqId = id
  for _, k in ipairs({ "hover", "fromBtn", "dest", "whisper", "ask", "pick", "inv", "skip", "cancel", "kick", "kickNow", "done" }) do
    if row[k] then row[k].reqId = id end
  end
end

local function setShownAll(list, shown)
  for _, w in ipairs(list) do w:SetShown(shown) end
end

function Client.Refresh()
  local f = Client.frame
  if not f or not f:IsShown() then return end
  local progress, queue
  if Client.demo then progress, queue = Client.DemoData() else progress, queue = S.InProgress(), S.Queue() end
  Client.RefreshHeader()
  if f.title then
    f.title:SetText("ARCANE CONCIERGE  \194\183  CLIENTS" .. (Client.demo and "  |cffffaa33DEMO (/ac demo to exit)|r" or ""))
  end

  -- In progress
  local sig = signature(progress, PROGRESS_ROWS)
  if sig ~= Client.progressSig then
    Client.progressSig = sig
    Client.progressChangedAt = GetTime()
  end
  local nProgress = math.min(#progress, PROGRESS_ROWS)
  Client.progressCount:Set(string.format("%d/4", #progress), #progress > 0 and C.accent or C.muted)
  Client.progressEmpty:SetShown(#progress == 0)
  Client.progressHint:SetShown(#progress == 0)
  setShownAll(Client.progressHeads, #progress > 0)
  for i, row in ipairs(Client.progress) do
    local r = progress[i]
    if r then
      setRowReq(row, r.id)
      row.name:SetText(coloredName(r))
      row.zone:SetText(zoneText(r.zone) or "?")
      row.dest:SetText(r.destName or "")
      row.state:SetText(phaseState(r))
      row.done:SetText(R.IsActive(r) and "Done" or "Next")
      setRelation(row, r)
      local phase = Client.PhaseOf(r)
      local a = C.accent
      for p, t in ipairs(row.bg) do t:SetColorTexture(a[1], a[2], a[3], p + 1 == phase and 0.16 or 0) end
      setRowShown(row, true)
      local arrived = r.arrivedAt ~= nil
      row.kick:SetShown(not arrived)
      row.kickNow:SetShown(arrived)
      local known = r.destKey ~= nil
      row.dest:SetShown(known)
      row.ask:SetShown(not known)
      row.pick:SetShown(not known)
    else
      setRowReq(row, nil)
      setRowShown(row, false)
    end
  end
  local nCast = Client.ApplyCast(progress)
  if nCast then Client.Layout(nProgress, nCast) end

  -- Queue
  local visible = Client.queueVisible > 0 and Client.queueVisible or QUEUE_ROWS
  sig = signature(queue, visible)
  if sig ~= Client.queueSig then
    Client.queueSig = sig
    Client.queueChangedAt = GetTime()
  end
  local more = #queue - visible
  Client.queueCount:Set(tostring(#queue), #queue > 0 and C.accent or C.muted)
  Client.queueMore:SetText(more > 0 and ("+" .. more .. " more below the window") or "")
  Client.queueEmpty:SetShown(#queue == 0)
  Client.queueHint:SetShown(#queue == 0)
  if AC.db.enabled then
    Client.queueEmpty:SetText("Waiting for requests")
    local ch = AC.db.chat.channels or {}
    Client.queueHint:SetText("Listening to " .. (#ch > 0 and (table.concat(ch, ", ") .. ", ") or "") .. "say, yell and whispers")
  else
    Client.queueEmpty:SetText("Listening is paused")
    Client.queueHint:SetText("Turn it on with the switch at the top of this window")
  end
  setShownAll(Client.queueHeads, #queue > 0)
  Client.fromHelp:SetShown(#queue > 0)
  for i, row in ipairs(Client.queue) do
    local r = i <= visible and queue[i]
    if r then
      setRowReq(row, r.id)
      local gray = r.sameCity
      local c = gray and "|cff808080" or ""
      row.name:SetText(gray and (c .. r.sender .. "|r") or coloredName(r)) -- my-city requests stay gray
      local where = r.zone or r.fromZone
      if where and not gray then
        where = zoneText(where)
      elseif not where then
        if AC.Who.IsPending(r) then
          where = "|cff66ccffchecking...|r"
        elseif AC.Who.CooldownLeft() > 0 then
          where = "|cffaaaaaa? (wait " .. AC.Who.CooldownLeft() .. "s)|r"
        elseif r.whoMissing then
          where = "|cffff8888offline?|r"
        else
          where = "|cff66ccff? (click)|r"
        end
      end
      row.from:SetText(c .. where .. (gray and "|r" or ""))
      row.dest:SetText(c .. (r.destName or "?") .. (gray and "|r" or ""))
      setWait(row, r)
      setRowShown(row, true)
      setRelation(row, r)
      if r.inviteFailed and not r.invited then
        row.badge:Set("IN GROUP", C.danger)
      elseif gray then
        row.badge:Set("MY CITY", C.muted)
      elseif AC.Social.IsMage(r) then
        row.badge:Set("MAGE", C.info)
      else
        row.badge:Hide()
      end
      Client.ShowInviteState(row, r)
    else
      setRowReq(row, nil)
      setRowShown(row, false)
    end
  end
end

-- the window holds protected Cast buttons, so the game does not allow showing or hiding it in combat
local function combatBlocked(what)
  if InCombatLockdown() then
    AC.Log("UI", "client window: cannot %s it in combat", what)
    AC.Print("the client window cannot be opened or closed in combat")
    return true
  end
  return false
end

function Client.Show()
  if Client.frame and Client.frame:IsShown() then
    Client.Refresh()
    return
  end
  if combatBlocked("show") then return end
  Client.Build()
  Client.frame:Show()
  Client.Refresh()
end

function Client.Toggle()
  if combatBlocked("toggle") then return end
  Client.Build()
  if Client.frame:IsShown() then
    Client.frame:Hide()
  else
    Client.Show()
  end
end

AC.On("PLAYER_REGEN_ENABLED", function()
  if pendingCast and Client.frame then Client.Refresh() end
end)

AC.Portals.Listen(function()
  if Client.frame then Client.Refresh() end
end)
