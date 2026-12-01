-- Arcane Concierge: Rune of Portals cost (read at vendors, cached) and minimum price.
local ADDON, AC = ...
local P = {}
AC.Pricing = P
local U = AC.U

function P.RuneCount()
  if C_Item and C_Item.GetItemCount then
    local ok, c = pcall(C_Item.GetItemCount, AC.RUNE_PORTALS_ID)
    if ok and type(c) == "number" and not U.isSecret(c) then return c end
  end
  return nil
end

function P.ScanVendor(reason)
  if not (GetMerchantNumItems and GetMerchantItemLink) then return end
  local n = GetMerchantNumItems() or 0
  for i = 1, n do
    local link = GetMerchantItemLink(i)
    local id
    if type(link) == "string" and not U.isSecret(link) then id = tonumber(link:match("item:(%d+)")) end
    if id == AC.RUNE_PORTALS_ID then
      local price, qty
      if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
        if ok and type(info) == "table" then price, qty = info.price, info.stackCount end
      end
      if type(price) == "number" and not U.isSecret(price) then
        qty = (type(qty) == "number" and qty > 0) and qty or 1
        local unit = math.floor(price / qty + 0.5)
        local pr = AC.db.pricing
        local changed = pr.vendorCopper ~= unit
        pr.vendorCopper = unit
        pr.vendorSeen = time()
        pr.vendorNpc = UnitName and UnitName("npc") or nil
        AC.Log("PRICE", "vendor read (%s): Rune of Portals = %s (price %s, qty %s) at %s%s", reason or "?",
          U.formatMoney(unit), tostring(price), tostring(qty), U.S(pr.vendorNpc), changed and " [changed]" or "")
        AC.RefreshUI()
      else
        AC.Log("ERR", "vendor read: Rune of Portals found at slot %d but the price is unreadable (%s)", i, tostring(price))
      end
      return
    end
  end
end

-- returns copper, source ("legacy" / "manual" / "vendor") or nil
function P.RuneCost()
  local pr = AC.db.pricing
  if pr.noReagent then return 0, "legacy" end
  if pr.manualEnabled and type(pr.manualCopper) == "number" then return pr.manualCopper, "manual" end
  if pr.vendorCopper then return pr.vendorCopper, "vendor" end
  return nil, nil
end

-- minimum price for one portal, or nil when the mode is off or the rune cost is unknown
function P.MinPrice()
  local pr = AC.db.pricing
  if pr.mode == "off" then return nil end
  local rune = P.RuneCost()
  if not rune then return nil end
  if pr.mode == "percent" then
    if rune <= 0 then return nil end -- a percent of nothing: no price (the UI locks this mode with noReagent)
    return math.ceil(rune * (1 + (tonumber(pr.percent) or 0) / 100))
  elseif pr.mode == "flat" then
    return rune + (tonumber(pr.flat) or 0)
  end
  return nil
end

AC.On("MERCHANT_SHOW", function() if AC.db then P.ScanVendor("MERCHANT_SHOW") end end)
AC.On("MERCHANT_UPDATE", function() if AC.db then P.ScanVendor("MERCHANT_UPDATE") end end)
