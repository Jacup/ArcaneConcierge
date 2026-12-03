-- Arcane Concierge: portal casts. One portal serves every client in my party going to that city; the rune cost is
-- split between them. Open portals are counted down for db.portalSeconds (a portal lasts 1 minute).
local ADDON, AC = ...
local S = AC.Session
local U = AC.U
local R = AC.Requests

S.portals = {} -- destKey -> { at = time(), name = }

local function portalSeconds() return tonumber(AC.db.portalSeconds) or 60 end

-- portals still open, the longest remaining first: { {destKey, destName, left}, ... }
function S.OpenPortals()
  local out = {}
  for key, p in pairs(S.portals) do
    local left = portalSeconds() - (time() - p.at)
    if left > 0 then out[#out + 1] = { destKey = key, destName = p.name, left = left } end
  end
  table.sort(out, function(a, b) return a.left > b.left end)
  return out
end

-- seconds the portal to `destKey` stays open, or nil
function S.PortalLeft(destKey)
  local p = destKey and S.portals[destKey]
  if not p then return nil end
  local left = portalSeconds() - (time() - p.at)
  return left > 0 and left or nil
end

function S.OnPortalCast(spellID)
  local e = AC.Portals.bySpell[spellID]
  local destKey = e and e.destKey
  if destKey then
    S.portals[destKey] = { at = time(), name = e.destName }
    AC.Log("PORTAL", "portal to %s open for about %ds", tostring(e.destName), portalSeconds())
  end
  local served = {}
  for _, r in ipairs(S.InProgress()) do
    if r.destKey == destKey and R.IsActive(r) then served[#served + 1] = r end
  end
  if #served == 0 then
    AC.Log("EVT", "portal spell %s (%s) cast, but no client in my group goes there", tostring(spellID), tostring(destKey))
    return
  end
  local cost = AC.Pricing.RuneCost()
  local share = cost and math.floor(cost / #served + 0.5) or nil
  for _, r in ipairs(served) do
    R.Update(r, { castAt = time(), runeCost = share },
      string.format("portal cast succeeded (%d client(s) to %s)", #served, tostring(e and e.destName)))
    if (r.earned or 0) > 0 then R.Update(r, { profit = r.earned - (share or 0) }) end
    S.Evaluate(r)
  end
end

-- a client who joins (or gets the destination) while my portal there is still open uses that portal: count it as
-- their cast (no rune cost, the clients at the cast paid it). Only for a client standing in my city, who can reach it.
function S.AttachOpenPortal(req)
  if req.castAt or not req.destKey or not req.inGroup or not R.IsActive(req) then return end
  local p = S.portals[req.destKey]
  if not p or not S.PortalLeft(req.destKey) then return end
  if not AC.IsHere(req.zone) then return end
  R.Update(req, { castAt = p.at, runeCost = 0, lateForPortal = true },
    string.format("joined while my portal to %s is open (%d s left): served by it", tostring(p.name),
      S.PortalLeft(req.destKey)))
  if (req.earned or 0) > 0 then R.Update(req, { profit = req.earned }) end
  S.Evaluate(req)
end

local function spellEvent(event, unit, a, b, c)
  if not AC.db then return end
  local spellID = (event == "UNIT_SPELLCAST_SENT") and c or b
  if type(spellID) ~= "number" or U.isSecret(spellID) then return end
  if not AC.Portals.IsPortalSpell(spellID) then return end
  AC.Log("EVT", "%s spell=%d", event, spellID)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then S.OnPortalCast(spellID) end
end

for _, ev in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
  "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
  AC.On(ev, spellEvent, "player")
end
