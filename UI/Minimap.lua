-- Arcane Concierge: minimap button (no libraries).
--   Left-click: listening on / off.  Shift + left-click: client window.  Right-click: settings.  Drag: move it.
-- Positioning idea from the Liminal Passage addon.
local ADDON, AC = ...
local M = {}
AC.Minimap = M

local function settings() return AC.db.ui.minimap end

function M.Position()
  local b = M.button
  if not b then return end
  local s = settings()
  local x, y = s.x, s.y
  local divisor = math.sqrt(x * x + y * y)
  if GetMinimapShape and GetMinimapShape() == "SQUARE" then divisor = math.max(math.abs(x), math.abs(y)) end
  if divisor == 0 then divisor = 1 end
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", x / divisor * (Minimap:GetWidth() / 2 + 5),
    y / divisor * (Minimap:GetHeight() / 2 + 5))
end

-- icon state: gray when listening is off
function M.Refresh()
  local b = M.button
  if not b then return end
  local on = AC.db.enabled
  b.icon:SetDesaturated(not on)
  b.icon:SetAlpha(on and 1 or 0.6)
  b:SetShown(not settings().hide)
end

local function tooltip(self)
  if not GameTooltip then return end
  local queue = AC.Session and #AC.Session.Queue() or 0
  local group = AC.Session and #AC.Session.InProgress() or 0
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("Arcane Concierge")
  GameTooltip:AddLine("Listening: " .. (AC.db.enabled and "|cff66ff66ON|r" or "|cffff5555OFF|r"), 1, 1, 1)
  GameTooltip:AddLine(string.format("Queue: %d   In my group: %d", queue, group), 0.9, 0.9, 0.9)
  GameTooltip:AddLine("Left-click: listening on / off", 0.7, 0.8, 1)
  GameTooltip:AddLine("Shift + left-click: client window", 0.7, 0.8, 1)
  GameTooltip:AddLine("Right-click: settings", 0.7, 0.8, 1)
  GameTooltip:AddLine("Drag: move,  /ac minimap: hide or show", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

function M.OnClick(self, button)
  if self.dragging or (self.ignoreClickUntil and GetTime() < self.ignoreClickUntil) then return end
  if button == "RightButton" then
    AC.Log("UI", "minimap: right-click (settings)")
    AC.UIConfig.Toggle()
  elseif IsShiftKeyDown and IsShiftKeyDown() then
    AC.Log("UI", "minimap: shift + left-click (client window)")
    AC.UIClient.Toggle()
  else
    AC.SetEnabled(not AC.db.enabled, "minimap")
  end
  if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(self) then tooltip(self) end
end

function M.Init()
  if M.button or not Minimap then return end
  local s = settings()
  local function valid(n) return type(n) == "number" and n == n and math.abs(n) <= 1 end
  if not valid(s.x) or not valid(s.y) or s.x * s.x + s.y * s.y < 0.01 then s.x, s.y = -0.94, -0.34 end

  local b = CreateFrame("Button", "ArcaneConciergeMinimapButton", Minimap)
  M.button = b
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  -- geometry of the LibDBIcon library for the modern client (Forever runs on it): a 50 x 50 border at the top left
  -- corner, the icon and its dark background centered. The classic client's numbers (53 x 53, icon at 7, -6) put the
  -- icon off the hole here (seen in game).
  b.background = b:CreateTexture(nil, "BACKGROUND")
  b.background:SetSize(24, 24)
  b.background:SetPoint("CENTER")
  b.background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("CENTER")
  b.icon:SetTexture(AC.ICON_ROUND)
  b.border = b:CreateTexture(nil, "OVERLAY")
  b.border:SetSize(50, 50)
  b.border:SetPoint("TOPLEFT", 0, 0)
  b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetScript("OnClick", M.OnClick)
  b:SetScript("OnEnter", tooltip)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  local function stopDrag(self)
    if self.dragging then
      self.ignoreClickUntil = GetTime() + 0.15
      AC.Log("UI", "minimap button moved to x=%.2f y=%.2f", s.x, s.y)
    end
    self.dragging = nil
    self:SetScript("OnUpdate", nil)
  end
  b:SetScript("OnDragStart", function(self)
    self.dragging = true
    if GameTooltip then GameTooltip:Hide() end
    self:SetScript("OnUpdate", function()
      local cx, cy = Minimap:GetCenter()
      if not cx or not cy then return end
      local px, py = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      local dx, dy = px / scale - cx, py / scale - cy
      local length = math.sqrt(dx * dx + dy * dy)
      if length > 0 then
        s.x, s.y = dx / length, dy / length
        M.Position()
      end
    end)
  end)
  b:SetScript("OnDragStop", stopDrag)
  b:SetScript("OnHide", stopDrag)

  M.Position()
  M.Refresh()
end

function M.ToggleHidden()
  local s = settings()
  s.hide = not s.hide
  M.Init()
  M.Refresh()
  AC.Log("ACT", "minimap button %s", s.hide and "hidden" or "shown")
  AC.Print(s.hide and "minimap button hidden, /ac minimap shows it again" or "minimap button shown")
end

AC.OnLogin(function() M.Init() end)
