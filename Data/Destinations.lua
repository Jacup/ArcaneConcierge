-- Arcane Concierge: destination data (names and chat aliases).
-- Spell IDs are NOT stored here: portals are discovered from the spellbook (see Portals.lua).
-- "weak" aliases are common English words and only count after "to", "2" or a portal word.
local ADDON, AC = ...

-- WoW Forever has 3 portals per faction (level: when the spell can be learned; Alliance data from Wowhead, not
-- checked in game). Duration 1 minute, 10 s cast, Rune of Portals.
local ICON = "Interface\\Icons\\Spell_Arcane_Portal"
AC.destinations = {
  { key = "orgrimmar",   name = "Orgrimmar",     faction = "Horde",    level = 40, icon = ICON .. "Orgrimmar",
    aliases = { "org", "orgrimmar", "ogrimmar", "ogri", "og" } },
  { key = "undercity",   name = "Undercity",     faction = "Horde",    level = 40, icon = ICON .. "Undercity",
    aliases = { "uc", "undercity", "under city" } },
  { key = "thunderbluff", name = "Thunder Bluff", faction = "Horde",   level = 50, icon = ICON .. "ThunderBluff",
    aliases = { "tb", "thunder bluff", "thunderbluff" } },
  { key = "stormwind",   name = "Stormwind",     faction = "Alliance", level = 40, icon = ICON .. "Stormwind",
    aliases = { "sw", "stormwind", "storm wind" } },
  { key = "ironforge",   name = "Ironforge",     faction = "Alliance", level = 40, icon = ICON .. "IronForge",
    aliases = { "ironforge", "iron forge" }, weak = { "if" } },
  { key = "darnassus",   name = "Darnassus",     faction = "Alliance", level = 50, icon = ICON .. "Darnassus",
    aliases = { "darn", "darnassus", "darnasus" } },
}

-- Destinations discovered at runtime (a "Portal: X" spell we know nothing about yet).
AC.extraDestinations = {}

local function byKey(key)
  for _, d in ipairs(AC.destinations) do if d.key == key then return d end end
  for _, d in ipairs(AC.extraDestinations) do if d.key == key then return d end end
end

function AC.DestByKey(key) return byKey(key) end

function AC.DestByName(name)
  if type(name) ~= "string" then return nil end
  local low = name:lower():gsub("^%s+", ""):gsub("%s+$", "")
  for _, d in ipairs(AC.destinations) do
    if d.name:lower() == low then return d end
  end
  for _, d in ipairs(AC.extraDestinations) do
    if d.name:lower() == low then return d end
  end
end

-- user aliases (Portals tab) replace the default list of a destination; weak aliases ("if") stay as they are
function AC.ApplyAliases()
  local over = (AC.db and AC.db.portals and AC.db.portals.aliases) or {}
  for _, d in ipairs(AC.AllDestinations()) do
    d.defaultAliases = d.defaultAliases or AC.U.deepcopy(d.aliases)
    d.aliases = AC.U.deepcopy(over[d.key] or d.defaultAliases)
    d._na, d._nw = nil, nil -- matcher cache
  end
end

local function sameList(a, b)
  if #a ~= #b then return false end
  local set = {}
  for _, v in ipairs(a) do set[v:lower()] = true end
  for _, v in ipairs(b) do if not set[v:lower()] then return false end end
  return true
end

-- list = new aliases (strings) or nil to restore the defaults
function AC.SetAliases(key, list)
  local d = AC.DestByKey(key)
  if not d or not AC.db then return end
  local over = AC.db.portals.aliases
  local clean = {}
  for _, a in ipairs(list or {}) do
    a = AC.U.trim(a:lower())
    if a ~= "" then clean[#clean + 1] = a end
  end
  if list == nil or #clean == 0 or sameList(clean, d.defaultAliases or d.aliases) then
    over[key] = nil
  else
    over[key] = clean
  end
  AC.ApplyAliases()
  AC.Log("UI", "aliases of %s = %s%s", d.name, table.concat(d.aliases, ", "), over[key] and "" or " (defaults)")
end

AC.OnInit(function() AC.ApplyAliases() end)

-- zone text -> destination ("Stormwind City" = Stormwind, "The Exodar" = Exodar)
local function zoneKey(s)
  s = s:lower():gsub("^%s+", ""):gsub("%s+$", "")
  s = s:gsub("^the%s+", ""):gsub("%s+city$", "")
  return s
end

function AC.DestByZone(zone)
  if not AC.U.str(zone) then return nil end
  local z = zoneKey(zone)
  for _, d in ipairs(AC.AllDestinations()) do
    if zoneKey(d.name) == z then return d end
  end
  return nil
end

-- is a zone name the zone I am standing in? ("General - Thunder Bluff" -> "Thunder Bluff", "Stormwind City" = Stormwind)
function AC.IsHere(zone)
  if not AC.U.str(zone) then return false end
  local mine = GetRealZoneText and GetRealZoneText()
  if not AC.U.str(mine) then return false end
  local a, b = AC.DestByZone(zone), AC.DestByZone(mine)
  if a and b then return a.key == b.key end
  return AC.U.trim(zone:lower()) == AC.U.trim(mine:lower())
end

-- the city I am standing in (a destination), or nil
function AC.CurrentCity()
  local zone = GetRealZoneText and GetRealZoneText()
  local d = AC.DestByZone(zone)
  if d then return d, zone end
  if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
    local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and id then
      local info = C_Map.GetMapInfo(id)
      if info then
        d = AC.DestByZone(info.name)
        if d then return d, info.name end
      end
    end
  end
  return nil, zone
end

-- register a destination found in the spellbook that is not in the list above
function AC.RegisterDestination(name)
  local low = name:lower():gsub("^%s+", ""):gsub("%s+$", "")
  local d = AC.DestByName(low)
  if d then return d end
  d = { key = "x:" .. low, name = name, faction = "?", aliases = { low }, extra = true }
  table.insert(AC.extraDestinations, d)
  if AC.db then AC.ApplyAliases() end
  AC.Log("PORTAL", "new destination discovered in spellbook: %s", name)
  return d
end

function AC.AllDestinations()
  local all = {}
  for _, d in ipairs(AC.destinations) do all[#all + 1] = d end
  for _, d in ipairs(AC.extraDestinations) do all[#all + 1] = d end
  return all
end
