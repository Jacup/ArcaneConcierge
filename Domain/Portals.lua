-- Arcane Concierge: portals known by the character (read from the spellbook) and offer settings.
local ADDON, AC = ...
local P = { list = {}, byDest = {}, bySpell = {}, listeners = {} }
AC.Portals = P
local U = AC.U

local function isKnown(id)
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, r = pcall(C_SpellBook.IsSpellKnown, id)
    if ok then return r and true or false end
  end
  if IsSpellKnown then
    local ok, r = pcall(IsSpellKnown, id)
    if ok then return r and true or false end
  end
  return false
end

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and n then return n end
  end
  return nil
end

local function eachSpell(cb)
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookSkillLineInfo
    and C_SpellBook.GetSpellBookItemInfo) then
    return false
  end
  local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
  for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
    local li = C_SpellBook.GetSpellBookSkillLineInfo(line)
    if li then
      local first = (li.itemIndexOffset or 0) + 1
      local last = (li.itemIndexOffset or 0) + (li.numSpellBookItems or 0)
      for i = first, last do
        local info = C_SpellBook.GetSpellBookItemInfo(i, bank)
        if info then cb(info) end
      end
    end
  end
  return true
end

function P.Listen(fn) table.insert(P.listeners, fn) end

function P.Scan(reason)
  local list, byDest, bySpell = {}, {}, {}
  local okScan = eachSpell(function(info)
    local id = info.spellID or info.actionID
    local name = info.name
    if not name and id then name = spellName(id) end
    if type(name) == "string" and not U.isSecret(name) and id then
      local destName = name:match("^Portal:%s*(.+)$")
      if destName then
        local d = AC.DestByName(destName) or AC.RegisterDestination(destName)
        local entry = { destKey = d.key, destName = d.name, spellID = id, spellName = name, known = isKnown(id) }
        local old = byDest[d.key]
        if not old or (entry.known and not old.known) then byDest[d.key] = entry end
        list[#list + 1] = entry
        bySpell[id] = entry
      end
    end
  end)
  if not okScan then
    AC.Log("ERR", "portal scan: spellbook API not available")
    return
  end
  P.list, P.byDest, P.bySpell = list, byDest, bySpell
  local parts = {}
  for _, e in ipairs(list) do
    parts[#parts + 1] = string.format("%s(%d,%s)", e.destName, e.spellID, e.known and "known" or "not known")
  end
  AC.Log("PORTAL", "spellbook scan (%s): %d portal spells: %s", reason or "?", #list, table.concat(parts, ", "))
  for _, fn in ipairs(P.listeners) do pcall(fn) end
end

function P.Entry(destKey) return P.byDest[destKey] end
function P.IsPortalSpell(spellID) return P.bySpell[spellID] ~= nil end

function P.IsLearned(destKey)
  local e = P.byDest[destKey]
  return e ~= nil and e.known
end

-- offered = I know the spell and did not switch the destination off
function P.CanOffer(destKey)
  if not P.IsLearned(destKey) then return false end
  return AC.db.portals.offer[destKey] ~= false
end

function P.SetOffer(destKey, value)
  AC.db.portals.offer[destKey] = value and true or false
  AC.Log("UI", "portal offer %s = %s", destKey, tostring(value and true or false))
end

-- spell to cast for a destination (nil when not learned)
function P.SpellFor(destKey)
  local e = P.byDest[destKey]
  if e and e.known then return e.spellID, e.spellName end
  return nil
end

-- destinations shown in the UI: my faction + anything learned / discovered
function P.ListForUI()
  local faction = UnitFactionGroup and (UnitFactionGroup("player")) or nil
  local out = {}
  for _, d in ipairs(AC.AllDestinations()) do
    local e = P.byDest[d.key]
    if d.faction == faction or d.faction == "?" or (e and e.known) then
      out[#out + 1] = { dest = d, entry = e }
    end
  end
  return out
end

-- destinations that can be picked for a request (offered ones)
function P.OfferedList()
  local out = {}
  for _, row in ipairs(P.ListForUI()) do
    if P.CanOffer(row.dest.key) then out[#out + 1] = row.dest end
  end
  return out
end

AC.OnLogin(function()
  C_Timer.After(2, function() P.Scan("login") end)
end)
AC.On("SPELLS_CHANGED", function()
  if AC.db then P.Scan("SPELLS_CHANGED") end
end)
