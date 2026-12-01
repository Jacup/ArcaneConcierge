-- Arcane Concierge: trade tracking. Reads the tip from the trade window; confirmed by my money change.
-- A trade counts as completed when ANY of these is seen (verified in game: when I accept first and the partner
-- accepts second, the game closes the trade without a "both accepted" TRADE_ACCEPT_UPDATE):
--   1. the "Trade complete." info message (UI_INFO_MESSAGE / ERR_TRADE_COMPLETE)
--   2. TRADE_ACCEPT_UPDATE with both sides accepted
--   3. after the window closes, my money changed by exactly the amount offered in the window
local ADDON, AC = ...
local T = { final = nil, moneyBefore = nil, names = {}, offer = { target = 0, player = 0 } }
AC.Trade = T
local U = AC.U
local SETTLE = 1.5 -- seconds after TRADE_CLOSED before reading my money

local function money(fn)
  if not fn then return nil end
  local ok, v = pcall(fn)
  if ok and type(v) == "number" and not U.isSecret(v) then return v end
  return nil
end

local function myMoney() return money(GetMoney) end

local function partnerNames()
  local names = {}
  local function add(s)
    if U.str(s) then names[#names + 1] = s end
  end
  if UnitFullName then
    local ok, n, r = pcall(UnitFullName, "NPC")
    if ok and n then
      add(n)
      if U.str(r) and U.str(n) then add(n .. " " .. r); add(n .. "-" .. r) end
    end
  end
  if GetUnitName then
    local ok, a = pcall(GetUnitName, "NPC", true)
    if ok then add(a) end
  end
  if TradeFrameRecipientNameText and TradeFrameRecipientNameText.GetText then
    local ok, t = pcall(TradeFrameRecipientNameText.GetText, TradeFrameRecipientNameText)
    if ok then add(t) end
  end
  return names
end

-- remember the last amounts seen in the window (the window is empty again when TRADE_CLOSED fires)
local function readOffer()
  local target, player = money(GetTargetTradeMoney), money(GetPlayerTradeMoney)
  if target then T.offer.target = target end
  if player then T.offer.player = player end
  return target, player
end

AC.On("TRADE_SHOW", function()
  T.open = true
  T.final = nil
  T.completeSeen = false
  T.offer = { target = 0, player = 0 }
  T.moneyBefore = myMoney()
  T.names = partnerNames()
  AC.Log("TRADE", "window opened with %s (my money %s)", table.concat(T.names, "|"), U.formatMoney(T.moneyBefore))
end)

AC.On("TRADE_MONEY_CHANGED", function()
  local target, player = readOffer()
  AC.Log("TRADE", "money in window: they offer %s, I offer %s", U.formatMoney(target), U.formatMoney(player))
end)
AC.On("PLAYER_TRADE_MONEY", function()
  if not T.open then return end
  readOffer()
end)

AC.On("TRADE_ACCEPT_UPDATE", function(_, playerAccepted, targetAccepted)
  local target, player = readOffer()
  AC.Log("TRADE", "accept update: me=%s them=%s | they offer %s, I offer %s", U.S(playerAccepted), U.S(targetAccepted),
    U.formatMoney(target), U.formatMoney(player))
  local function yes(v) return v == 1 or v == true end
  if yes(playerAccepted) and yes(targetAccepted) then
    T.final = { target = target or T.offer.target, player = player or T.offer.player, at = GetTime() }
    AC.Log("TRADE", "both accepted, snapshot saved (net %s)", U.formatMoney(T.final.target - T.final.player))
  end
end)

-- "Trade complete." / "Trade cancelled." come as info messages
local function isMessage(text, global, fallback)
  if type(text) ~= "string" or U.isSecret(text) then return false end
  return text == (type(global) == "string" and global or fallback)
end

AC.On("UI_INFO_MESSAGE", function(_, _, text)
  if not (T.open or T.closing) then return end
  if isMessage(text, ERR_TRADE_COMPLETE, "Trade complete.") then
    T.completeSeen = true
    AC.Log("TRADE", "game says: trade complete")
  elseif isMessage(text, ERR_TRADE_CANCELLED, "Trade cancelled.") then
    AC.Log("TRADE", "game says: trade cancelled")
  else
    AC.Log("TRADE", "info message during the trade: %s", U.S(text))
  end
end)

-- decide after the money has settled
function T.Settle(names, before, offerNet, snap)
  T.closing = false
  local after = myMoney()
  local delta = (before and after) and (after - before) or nil
  local how
  if T.completeSeen then
    how = "'Trade complete' message"
  elseif snap then
    how = "both accepted"
  elseif delta and delta ~= 0 and delta == offerNet then
    how = "money changed by the offered amount"
  end
  if not how then
    AC.Log("TRADE", "window closed, no trade (cancelled): offer was %s, money change %s", U.formatMoney(offerNet),
      delta and U.formatMoney(delta) or "?")
    return
  end
  local net = delta or (snap and (snap.target - snap.player)) or offerNet
  local verified = delta ~= nil and delta == offerNet
  AC.Log("TRADE", "completed with %s (%s): offer %s, money change %s -> %s", table.concat(names, "|"), how,
    U.formatMoney(offerNet), delta and U.formatMoney(delta) or "?", verified and "VERIFIED" or "NOT identical")
  if AC.Session and AC.Session.OnTradeFinished then AC.Session.OnTradeFinished(names, net, verified) end
end

-- the game fires TRADE_CLOSED twice for one window (seen in game): only the first one counts
AC.On("TRADE_CLOSED", function()
  if not T.open then return end
  T.open = false
  T.closing = true
  local names, before, snap = T.names, T.moneyBefore, T.final
  local offerNet = (snap and (snap.target - snap.player)) or (T.offer.target - T.offer.player)
  T.final = nil
  C_Timer.After(SETTLE, function() T.Settle(names, before, offerNet, snap) end)
end)

AC.On("TRADE_REQUEST_CANCEL", function() AC.Log("TRADE", "trade request cancelled") end)
