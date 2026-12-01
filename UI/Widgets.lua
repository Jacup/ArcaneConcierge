-- Arcane Concierge: small UI helpers (windows, buttons, checkboxes, edit boxes, scrolling table).
-- Look: flat dark panels with a 1 px border and an arcane violet accent, built from BackdropTemplate only
-- (no libraries; the same technique as the Liminal Passage addon, which runs on Forever).
local ADDON, AC = ...
local UI = {}
AC.UI = UI
local U = AC.U

-- palette
local C = {
  bg = { 0.035, 0.04, 0.065, 0.98 }, panel = { 0.075, 0.085, 0.12, 1 }, hover = { 0.20, 0.18, 0.30, 1 },
  edge = { 0.20, 0.23, 0.31, 1 }, text = { 0.93, 0.94, 0.98 }, muted = { 0.61, 0.67, 0.77 },
  accent = { 0.68, 0.57, 1 }, primary = { 0.28, 0.20, 0.48, 1 }, gold = { 0.96, 0.77, 0.42 },
  green = { 0.45, 0.86, 0.67 }, card = { 0.055, 0.062, 0.095, 1 }, dim = { 0.78, 0.81, 0.88 },
  danger = { 1, 0.45, 0.45 }, orange = { 1, 0.67, 0.2 }, info = { 0.4, 0.8, 1 }, line = { 1, 1, 1, 0.06 },
}
UI.HEADER_H = 32 -- window header height (title, header controls, close)
UI.DOT = "  \194\183  " -- a middle dot between parts of one line of text
UI.C = C
local FLAT = "Interface\\Buttons\\WHITE8X8"

function UI.Backdrop(f, color, edge)
  if not f.SetBackdrop then return end
  f:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
  f:SetBackdropColor(unpack(color or C.panel))
  f:SetBackdropBorderColor(unpack(edge or C.edge))
end

-- a flat panel (a box behind a group of widgets)
function UI.Panel(parent, x, y, w, h, color)
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetPoint("TOPLEFT", x, y)
  p:SetSize(w, h)
  UI.Backdrop(p, color or C.bg)
  p:SetFrameLevel(math.max(0, parent:GetFrameLevel()))
  return p
end

function UI.SavePos(f)
  local name = f:GetName()
  if not name or not AC.db then return end
  local p, _, rp, x, y = f:GetPoint(1)
  if p then AC.db.ui.pos[name] = { p, rp, x, y } end
end

function UI.RestorePos(f)
  local pos = AC.db and AC.db.ui.pos[f:GetName()]
  if pos then
    f:ClearAllPoints()
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  end
end

-- a card: a section of a window (slightly lighter than the window, 1 px border)
function UI.Card(parent, x, y, w, h)
  return UI.Panel(parent, x, y, w, h, C.card)
end

-- a small pill with text (status chips, counters). b:Set(text, color) shows it, b:Set(nil) hides it
function UI.Badge(parent, w, h)
  local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  b:SetSize(w or 56, h or 16)
  UI.Backdrop(b, C.panel)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", 2, 0)
  fs:SetPoint("RIGHT", -2, 0)
  fs:SetJustifyH("CENTER")
  fs:SetWordWrap(false)
  b.label = fs
  function b:Set(text, color)
    if not text or text == "" then self:Hide() return end
    color = color or C.muted
    self.label:SetText(text)
    self.label:SetTextColor(color[1], color[2], color[3])
    if self.SetBackdropColor then
      self:SetBackdropColor(color[1], color[2], color[3], 0.14)
      self:SetBackdropBorderColor(color[1], color[2], color[3], 0.55)
    end
    self:Show()
  end
  b:Hide()
  return b
end

-- tooltip on hover: lines = { "text", ... } or a function returning them
function UI.Tooltip(frame, title, lines)
  frame:HookScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 1, 1)
    local list = type(lines) == "function" and lines() or lines or {}
    for _, l in ipairs(list) do GameTooltip:AddLine(l, C.muted[1], C.muted[2], C.muted[3], true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- a movable window; escClose = close with the Escape key
function UI.NewWindow(name, title, w, h, escClose)
  local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  UI.Backdrop(f, C.bg)
  f:SetSize(w, h)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    UI.SavePos(self)
  end)
  local head = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  head:SetPoint("TOPLEFT", 1, -1)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(UI.HEADER_H - 1)
  head:SetColorTexture(C.card[1], C.card[2], C.card[3], 1)
  local line = f:CreateTexture(nil, "ARTWORK")
  line:SetPoint("TOPLEFT", 1, -UI.HEADER_H)
  line:SetPoint("TOPRIGHT", -1, -UI.HEADER_H)
  line:SetHeight(1)
  line:SetColorTexture(unpack(C.edge))
  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 10, -7)
  icon:SetSize(18, 18)
  icon:SetTexture(AC.ICON)
  local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("TOPLEFT", 34, -11)
  t:SetText(string.upper(title))
  t:SetTextColor(unpack(C.text))
  f.title = t
  local close = UI.Button(f, "\195\151", 22, 22, function() f:Hide() end, "quiet") -- multiplication sign (U+00D7)
  close:SetPoint("TOPRIGHT", -5, -5)
  close:GetFontString():SetFontObject(_G.GameFontHighlightHuge or _G.GameFontHighlightLarge or GameFontHighlight)
  UI.Tooltip(close, "Close")
  f.closeButton = close
  if escClose then table.insert(UISpecialFrames, name) end
  -- a new frame starts shown: hide it, otherwise the first Toggle closes the window it has just built
  f:Hide()
  f:SetScript("OnShow", function() AC.Log("UI", "window shown: %s", name) end)
  f:SetScript("OnHide", function() AC.Log("UI", "window hidden: %s", name) end)
  UI.RestorePos(f)
  return f
end

-- flat button look; also used for the secure Cast Portal buttons.
-- kind: true or "primary" = violet (the main action), "quiet" = no box, gray text that turns red on hover
-- (secondary or destructive actions such as Skip, Cancel, Kick), nil = normal
function UI.StyleButton(b, kind)
  local fs = b:GetFontString()
  if not fs then
    fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b:SetFontString(fs)
  end
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", 4, 0)
  fs:SetPoint("RIGHT", -4, 0)
  fs:SetWordWrap(false)
  if kind == "quiet" then
    b.quiet = true
    UI.Backdrop(b, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
    fs:SetTextColor(unpack(C.muted))
    b:HookScript("OnEnter", function(self)
      self:GetFontString():SetTextColor(unpack(C.danger))
      if self.SetBackdropColor then self:SetBackdropColor(C.danger[1], C.danger[2], C.danger[3], 0.10) end
    end)
    b:HookScript("OnLeave", function(self)
      self:GetFontString():SetTextColor(unpack(C.muted))
      if self.SetBackdropColor then self:SetBackdropColor(0, 0, 0, 0) end
    end)
    return
  end
  local primary = kind and true or false
  UI.Backdrop(b, primary and C.primary or C.panel, primary and C.accent or C.edge)
  b.primary = primary
  b:SetNormalFontObject("GameFontHighlightSmall")
  b:SetHighlightFontObject("GameFontHighlightSmall")
  b:SetDisabledFontObject("GameFontDisableSmall")
  b:HookScript("OnEnter", function(self)
    if self:IsEnabled() and self.SetBackdropColor then
      self:SetBackdropBorderColor(unpack(C.accent))
      if not self.active then self:SetBackdropColor(unpack(C.hover)) end
    end
  end)
  b:HookScript("OnLeave", function(self) UI.SetActive(self, self.active) end)
end

-- a tab or toggle that is "on": violet like a primary button
function UI.SetActive(b, on)
  b.active = on and true or false
  if not b.SetBackdropColor or b.quiet then return end
  local strong = b.active or b.primary
  b:SetBackdropColor(unpack(strong and C.primary or C.panel))
  b:SetBackdropBorderColor(unpack(strong and C.accent or C.edge))
end

function UI.Button(parent, text, w, h, onClick, kind)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w, h or 22)
  UI.StyleButton(b, kind)
  b:SetText(text)
  if onClick then
    b:SetScript("OnClick", function(self, ...)
      AC.Log("UI", "click [%s]", tostring(self:GetText()))
      local ok, err = pcall(onClick, self, ...)
      if not ok then AC.Log("ERR", "button '%s': %s", tostring(text), tostring(err)) end
    end)
  end
  return b
end

-- section headings (GameFontNormal*) get the accent color, hints (GameFontDisable*) the muted one
local HEADING = { GameFontNormal = true, GameFontNormalSmall = true, GameFontNormalLarge = true }
local MUTED = { GameFontDisable = true, GameFontDisableSmall = true }

function UI.Label(parent, text, x, y, template, w)
  template = template or "GameFontHighlight"
  local fs = parent:CreateFontString(nil, "OVERLAY", template)
  fs:SetPoint("TOPLEFT", x, y)
  fs:SetJustifyH("LEFT")
  if w then fs:SetWidth(w) end
  if HEADING[template] then fs:SetTextColor(unpack(C.accent))
  elseif MUTED[template] then fs:SetTextColor(unpack(C.muted))
  else fs:SetTextColor(unpack(C.text)) end
  fs:SetText(text or "")
  return fs
end

local function addRefresh(parent, fn)
  if parent.refresh then parent.refresh[#parent.refresh + 1] = fn end
end

-- a thin horizontal line across `parent` at `y` (inset 12 px from both sides)
function UI.Separator(parent, y, alpha)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetPoint("TOPLEFT", 12, y)
  t:SetPoint("TOPRIGHT", -12, y)
  t:SetHeight(1)
  t:SetColorTexture(1, 1, 1, alpha or 0.08)
  return t
end

-- a destructive action that needs two clicks within 5 s: the first one changes the text to "Click again"
function UI.ConfirmButton(parent, text, w, h, onConfirm)
  local b
  local armedAt
  b = UI.Button(parent, text, w, h, function()
    if armedAt and GetTime() - armedAt < 5 then
      armedAt = nil
      b:SetText(text)
      onConfirm()
      return
    end
    armedAt = GetTime()
    b:SetText("Click again")
    AC.Log("UI", "click '%s' again within 5 s to confirm", text)
    C_Timer.After(5, function()
      if armedAt and GetTime() - armedAt >= 5 then
        armedAt = nil
        b:SetText(text)
      end
    end)
  end, "quiet")
  return b
end

-- an on / off switch (pill with a knob) with a label. It is a CheckButton without a template, so the click flips
-- the checked state like a checkbox; b.Refresh() reads the value again.
-- labelLeft = settings row: the label starts at the left edge, only the switch on the right is clickable
function UI.Toggle(parent, text, get, set, w, labelLeft)
  local cb = CreateFrame("CheckButton", nil, parent)
  cb:SetSize(w or 110, 20)
  local fs = cb:CreateFontString(nil, "OVERLAY", labelLeft and "GameFontHighlight" or "GameFontHighlightSmall")
  local knobFirst = labelLeft == "knobFirst" -- compact: [switch] Label, for switches in a row
  if knobFirst then fs:SetPoint("LEFT", 36, 0)
  elseif labelLeft then fs:SetPoint("LEFT", 0, 0) else fs:SetPoint("RIGHT", -34, 0) end
  fs:SetText(text)
  fs:SetTextColor(unpack(C.dim))
  cb.label = fs
  local track = CreateFrame("Frame", nil, cb, "BackdropTemplate")
  track:SetSize(28, 14)
  if knobFirst then track:SetPoint("LEFT", 0, 0) else track:SetPoint("RIGHT", 0, 0) end
  track:EnableMouse(false)
  local knob = track:CreateTexture(nil, "OVERLAY")
  knob:SetSize(10, 10)
  cb.track, cb.knob = track, knob
  local function paint()
    local on = cb:GetChecked() and true or false
    UI.Backdrop(track, on and C.primary or C.panel, on and C.accent or C.edge)
    knob:ClearAllPoints()
    knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
    local k = on and C.text or C.muted
    knob:SetColorTexture(k[1], k[2], k[3], 1)
  end
  cb:SetScript("OnClick", function(self)
    local v = self:GetChecked() and true or false
    AC.Log("UI", "toggle [%s] = %s", text, tostring(v))
    paint()
    local ok, err = pcall(set, v)
    if not ok then AC.Log("ERR", "toggle '%s': %s", text, tostring(err)) end
  end)
  if labelLeft then
    -- only the switch reacts to the mouse, not the label
    fs:SetTextColor(unpack(C.text))
    if knobFirst then cb:SetHitRectInsets(0, (w or 110) - 32, 0, 0) else cb:SetHitRectInsets((w or 110) - 32, 0, 0, 0) end
    cb:SetScript("OnEnter", function() track:SetBackdropBorderColor(unpack(C.accent)) end)
    cb:SetScript("OnLeave", function() paint() end)
  else
    cb:SetScript("OnEnter", function() fs:SetTextColor(unpack(C.text)) end)
    cb:SetScript("OnLeave", function() fs:SetTextColor(unpack(C.dim)) end)
  end
  cb.Refresh = function()
    cb:SetChecked(get() and true or false)
    paint()
  end
  -- grayed out and not clickable (an option that depends on another one)
  function cb.SetDisabledLook(off)
    cb:SetEnabled(not off)
    cb:SetAlpha(off and 0.4 or 1)
  end
  addRefresh(parent, cb.Refresh)
  return cb
end

-- a segmented control: options = { {value, label}, ... }; the selected segment is violet
function UI.Segmented(parent, options, w, get, set)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 20)
  local bw = math.floor(w / #options)
  f.buttons = {}
  f.Refresh = function()
    local v = get()
    for _, b in ipairs(f.buttons) do UI.SetActive(b, b.value == v) end
  end
  for i, o in ipairs(options) do
    local b = UI.Button(f, o[2], bw + (i > 1 and 1 or 0), 20, function()
      local ok, err = pcall(set, o[1])
      if not ok then AC.Log("ERR", "segmented '%s': %s", tostring(o[2]), tostring(err)) end
      f.Refresh()
    end)
    b:SetPoint("LEFT", (i - 1) * bw - (i > 1 and 1 or 0), 0)
    b.value = o[1]
    f.buttons[i] = b
  end
  addRefresh(parent, f.Refresh)
  return f
end

-- a settings card: a Card with an accent title; widgets on it refresh with the page (card.refresh = page.refresh)
function UI.SettingsCard(parent, title, x, y, w, h)
  local card = UI.Card(parent, x, y, w, h)
  card.refresh = parent.refresh
  card.width = w
  UI.Label(card, string.upper(title), 12, -12, "GameFontNormal")
  return card
end

-- single line edit box; `set` receives the text on Enter or when focus is lost
function UI.Edit(parent, w, x, y, get, set, maxLetters)
  local eb = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  eb:SetSize(w, 22)
  eb:SetPoint("TOPLEFT", x, y)
  UI.Backdrop(eb, C.panel)
  eb:SetTextInsets(7, 7, 3, 3)
  eb:SetAutoFocus(false)
  eb:SetFontObject(GameFontHighlightSmall or ChatFontNormal or GameFontHighlight)
  eb:HookScript("OnEditFocusGained", function(self)
    self:SetBackdropBorderColor(unpack(C.accent))
    UI.lastEdit = self
  end)
  if maxLetters then eb:SetMaxLetters(maxLetters) end
  -- a short green (saved) or red (rejected) border
  function eb.Flash(color)
    eb:SetBackdropBorderColor(unpack(color or C.green))
    if C_Timer and C_Timer.After then
      C_Timer.After(0.9, function()
        if not eb:HasFocus() then eb:SetBackdropBorderColor(unpack(C.edge)) end
      end)
    end
  end
  -- `set` may return true (saved: green flash) or false (rejected: red flash, the old value comes back)
  local function apply(self)
    local text = self:GetText()
    if text == tostring(get() or "") then return end
    local ok, res = pcall(set, text)
    if not ok then
      AC.Log("ERR", "edit box: %s", tostring(res))
    elseif res == true then
      eb.Flash(C.green)
    elseif res == false then
      eb.Flash(C.danger)
      self:SetText(tostring(get() or ""))
    end
  end
  eb:SetScript("OnEnterPressed", function(self)
    apply(self)
    self:ClearFocus()
  end)
  eb:SetScript("OnEditFocusLost", function(self)
    self:SetBackdropBorderColor(unpack(C.edge))
    apply(self)
  end)
  eb:SetScript("OnEscapePressed", function(self)
    self:SetText(tostring(get() or ""))
    self:ClearFocus()
  end)
  eb.Refresh = function()
    eb:SetText(tostring(get() or ""))
    eb:SetCursorPosition(0)
  end
  addRefresh(parent, eb.Refresh)
  return eb
end

-- a number field: `apply(n)` stores a valid number and returns true; text that is not a number, or a number `apply`
-- refuses (returns false), flashes red and the old value comes back
function UI.NumberEdit(parent, w, x, y, get, apply, maxLetters)
  local eb = UI.Edit(parent, w, x, y, get, function(text)
    local n = tonumber(text)
    if not n then return false end
    return apply(n) and true or false
  end, maxLetters or 4)
  eb:SetJustifyH("CENTER")
  return eb
end

-- a money field ("25s", "1g 5s", "50c"); `apply(copper)` stores it
function UI.MoneyEdit(parent, w, x, y, get, apply)
  local eb = UI.Edit(parent, w, x, y, function() return U.formatMoney(get()) end, function(text)
    local c = U.parseMoney(text)
    if not c or c < 0 then return false end
    apply(c)
    return true
  end, 20)
  eb:SetJustifyH("CENTER")
  UI.Tooltip(eb, "Amount", { "For example 25s, 1g 5s or 50c. Enter saves." })
  return eb
end

-- multi-line scrolling edit box (also used as a read-only viewer)
function UI.MultiEdit(parent, w, h, x, y, onChange)
  local box = {}
  UI.Panel(parent, x - 3, y + 3, w + 6, h + 6, C.bg)
  local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", x, y)
  sf:SetSize(w - 24, h)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetFontObject(ChatFontNormal or GameFontHighlight)
  eb:SetWidth(w - 30)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  if onChange then
    eb:SetScript("OnEditFocusLost", function(self)
      local ok, err = pcall(onChange, self:GetText())
      if not ok then AC.Log("ERR", "multi edit: %s", tostring(err)) end
    end)
  end
  sf:SetScrollChild(eb)
  box.edit, box.scroll = eb, sf
  function box.SetText(t)
    eb:SetText(t or "")
    eb:SetCursorPosition(0)
  end
  function box.GetText() return eb:GetText() end
  function box.Focus()
    eb:SetFocus()
    eb:HighlightText()
  end
  return box
end

------------------------------------------------------------------------
-- table with a scrolling body (ScrollBox). Falls back to a plain text dump if the template is missing.
-- cols = { {title=, x=, w=}, ... }; rows = { {cells={...}, color={r,g,b}, data=...}, ... }
------------------------------------------------------------------------
function UI.CreateTable(parent, cols, x, y, w, h, onClick)
  local T = { cols = cols }
  for _, c in ipairs(cols) do
    UI.Label(parent, string.upper(c.title), x + c.x, y, "GameFontDisableSmall", c.w)
  end
  local bodyY = y - 16
  UI.Panel(parent, x - 2, bodyY + 2, w + 2, h - 12, C.bg)
  local ok, err = pcall(function()
    local sb = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    sb:SetPoint("TOPLEFT", x, bodyY)
    sb:SetSize(w - 18, h - 16)
    bar:SetPoint("TOPLEFT", sb, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", sb, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(20)
    view:SetElementInitializer("Frame", function(row, data)
      if not row.cells then
        row.cells = {}
        row:EnableMouse(true)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        for i, c in ipairs(cols) do
          local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
          fs:SetPoint("LEFT", row, "LEFT", c.x, 0)
          fs:SetWidth(c.w)
          fs:SetJustifyH("LEFT")
          fs:SetWordWrap(false)
          row.cells[i] = fs
        end
        row:SetScript("OnMouseUp", function(self)
          if onClick and self.rowData then onClick(self.rowData) end
        end)
      end
      row.rowData = data.data
      local col = data.color or { 1, 1, 1 }
      for i, fs in ipairs(row.cells) do
        fs:SetText(data.cells[i] or "")
        fs:SetTextColor(col[1], col[2], col[3])
      end
      row.bg:SetColorTexture(1, 1, 1, data.alt and 0.07 or 0)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(sb, bar, view)
    T.scrollBox = sb
  end)
  if not ok then
    AC.Log("ERR", "table: ScrollBox unavailable (%s), using a text fallback", tostring(err))
    T.fallback = UI.MultiEdit(parent, w, h - 16, x, bodyY)
  end
  function T.SetData(rows)
    if T.scrollBox then
      T.scrollBox:SetDataProvider(CreateDataProvider(rows))
    elseif T.fallback then
      local lines = {}
      for _, r in ipairs(rows) do lines[#lines + 1] = table.concat(r.cells, "  |  ") end
      T.fallback.SetText(table.concat(lines, "\n"))
    end
  end
  return T
end
