-- Arcane Concierge: message matcher. Pure logic (no game API), so it can be tested outside the game.
-- A message matches when it has an intent phrase AND a portal word and no negative phrase,
-- or when it contains one of the user's own phrases,
-- or when a singular portal word comes with "to <known city>" ("portal to org") and no seller hint.
local ADDON, AC = ...
local M = { version = 1 }
AC.Matcher = M

local cache = { key = nil, c = nil }
-- an arrow ("OG -> UC", "og->uc", "og > uc", "og => uc") becomes this token: from the city before it, to the one after
local ARROW = "zzarrowzz"
local TO_WORDS = { "to", "2", ARROW }
local FROM_WORDS = { "from", "frm" }

-- only used by the "portal word + to <city>" rule (no intent): phrases typical for mages advertising
local SELLER_HINTS = { "w me", "whisper me", "pst", "available", "on duty", "tips welcome" }

local function norm(s)
  s = s:lower()
  s = s:gsub("[^%w]+", " ")
  s = s:gsub("^%s+", "")
  s = s:gsub("%s+$", "")
  return s
end
M.norm = norm

-- normalized text padded with spaces, arrows replaced by the ARROW token
local function pad(text)
  local t = text:gsub("%s*[-=]*>%s*", " " .. ARROW .. " ")
  return " " .. norm(t) .. " "
end

-- true when the alias at `pos` (index of the space before it) is directly followed by the ARROW token
local function beforeArrow(padded, pos, alias)
  local tail = " " .. ARROW .. " "
  return padded:sub(pos + #alias + 1, pos + #alias + #tail) == tail
end


local function compileList(list, keepRaw)
  local out, raw = {}, {}
  for _, p in ipairs(list or {}) do
    if type(p) == "string" then
      local lp = p:lower()
      if keepRaw and lp:sub(1, 1) == "|" then
        raw[#raw + 1] = lp
      else
        local n = norm(p)
        if n ~= "" then out[#out + 1] = n end
      end
    end
  end
  return out, raw
end

local function compile(cfg)
  local key = tostring(cfg) .. ":" .. M.version
  if cache.key == key then return cache.c end
  local c = {}
  c.intent = compileList(cfg.intents)
  c.portal = compileList(cfg.portalWords)
  c.neg, c.negRaw = compileList(cfg.negatives, true)
  c.custom = compileList(cfg.custom)
  cache.key, cache.c = key, c
  return c
end

-- call after the phrase lists were edited
function M.Invalidate() M.version = M.version + 1 end

local function has(padded, phrase) return padded:find(" " .. phrase .. " ", 1, true) ~= nil end

local function firstHit(padded, list)
  for _, p in ipairs(list) do
    if has(padded, p) then return p end
  end
  return nil
end

local function lastIndex(padded, needle)
  local last, from = nil, 1
  while true do
    local i = padded:find(needle, from, true)
    if not i then break end
    last = i
    from = i + 1
  end
  return last
end

-- true when the words before position `pos` (index of the space that starts " alias ") end with one of `words`
local function precededBy(padded, pos, words)
  local before = padded:sub(1, pos)
  for _, w in ipairs(words) do
    local tail = " " .. w .. " "
    if before:sub(-#tail) == tail then return true end
  end
  return false
end

local function normAliases(d)
  if not d._na then
    d._na, d._nw = {}, {}
    for _, a in ipairs(d.aliases or {}) do
      local n = norm(a)
      if n ~= "" then d._na[#d._na + 1] = n end
    end
    for _, a in ipairs(d.weak or {}) do
      local n = norm(a)
      if n ~= "" then d._nw[#d._nw + 1] = n end
    end
  end
  return d._na, d._nw
end

local function findDest(padded, c, dests, reply)
  local best
  local function consider(d, alias, pos, to)
    local score = (to and 1000 or 0) + pos
    if not best or score > best.score then best = { dest = d, alias = alias, score = score, to = to } end
  end
  for _, d in ipairs(dests) do
    local strong, weak = normAliases(d)
    -- "from TB" is where the client stands, never the destination
    for _, a in ipairs(strong) do
      local pos = lastIndex(padded, " " .. a .. " ")
      if pos and not precededBy(padded, pos, FROM_WORDS) and not beforeArrow(padded, pos, a) then
        consider(d, a, pos, precededBy(padded, pos, TO_WORDS))
      end
    end
    for _, a in ipairs(weak) do
      local pos = lastIndex(padded, " " .. a .. " ")
      if pos and not precededBy(padded, pos, FROM_WORDS) and not beforeArrow(padded, pos, a) then
        local to = precededBy(padded, pos, TO_WORDS)
        if reply or to then consider(d, a, pos, to) end
      end
    end
  end
  return best
end

-- "<city> to <other city>" ("uc to orgri", "uc 2 org"): true when the alias at `pos` is followed by a TO word
-- and then by an alias of another destination (so "port uc to me" does not count)
local function beforeToCity(padded, pos, alias, d, dests)
  local rest = padded:sub(pos + #alias + 1) -- starts with the space after the alias
  local after
  for _, w in ipairs(TO_WORDS) do
    local head = " " .. w .. " "
    if rest:sub(1, #head) == head then after = rest:sub(#head); break end
  end
  if not after then return false end
  for _, other in ipairs(dests) do
    if other ~= d then
      local strong, weak = normAliases(other)
      for _, list in ipairs({ strong, weak }) do
        for _, a in ipairs(list) do
          local want = " " .. a .. " "
          if after:sub(1, #want) == want then return true end
        end
      end
    end
  end
  return false
end

-- "from <city>", "<city> -> <city>", "<city> to <city>": where the client says they are
local function findFrom(padded, dests)
  local best
  for _, d in ipairs(dests) do
    local strong, weak = normAliases(d)
    for _, list in ipairs({ strong, weak }) do
      for _, a in ipairs(list) do
        local pos = lastIndex(padded, " " .. a .. " ")
        if pos and (precededBy(padded, pos, FROM_WORDS) or beforeArrow(padded, pos, a)
          or beforeToCity(padded, pos, a, d, dests)) and (not best or pos > best.pos) then
          best = { dest = d, pos = pos }
        end
      end
    end
  end
  return best and best.dest or nil
end

local UNIT = { g = 10000, gold = 10000, s = 100, silver = 100, c = 1, copper = 1 }

local function findOffer(raw)
  local total, found = 0, false
  for num, word in raw:gmatch("(%d+[%.,]?%d*)%s*(%a+)") do
    local mult = UNIT[word]
    if mult then
      local n = tonumber((num:gsub(",", ".")))
      if n then
        total = total + n * mult
        found = true
      end
    end
  end
  if found then return math.floor(total + 0.5) end
  return nil
end
M.findOffer = findOffer

-- returns a table: { matched = bool, reason = string, dest = table|nil, offer = copper|nil, ... }
function M.Evaluate(text, cfg, dests, opts)
  opts = opts or {}
  local res = { matched = false }
  if type(text) ~= "string" or text == "" then
    res.reason = "empty"
    return res
  end
  local c = compile(cfg)
  local raw = text:lower()
  local padded = pad(text)

  for _, n in ipairs(c.negRaw) do
    if raw:find(n, 1, true) then
      res.reason = "negative: " .. n
      return res
    end
  end
  for _, n in ipairs(c.neg) do
    if has(padded, n) then
      res.reason = "negative: " .. n
      return res
    end
  end

  local via
  local custom = firstHit(padded, c.custom)
  if custom then
    via = "custom: " .. custom
  elseif opts.source == "whisper" and (has(padded, "inv") or has(padded, "invite")) then
    via = "whisper invite request"
  else
    local intent = firstHit(padded, c.intent)
    local portal = firstHit(padded, c.portal)
    if not intent and not portal then
      res.reason = "no intent and no portal word"
      return res
    elseif not intent then
      -- "portal to ogrimmar": a singular portal word + "to <known city>" is a request even without an intent
      local best = findDest(padded, c, dests, false)
      local seller = firstHit(padded, SELLER_HINTS)
      if best and best.to and not portal:find("s$") and not seller then
        res.portalWord = portal
        via = "portal word '" .. portal .. "' + 'to " .. best.alias .. "' (no intent)"
      else
        res.reason = "portal word '" .. portal .. "' but no intent phrase"
          .. (seller and (" (seller hint '" .. seller .. "')") or "")
        return res
      end
    elseif not portal then
      res.reason = "intent '" .. intent .. "' but no portal word"
      return res
    else
      res.intent, res.portalWord = intent, portal
      via = "intent '" .. intent .. "' + portal word '" .. portal .. "'"
    end
  end

  local best = findDest(padded, c, dests, false)
  if best then
    res.dest, res.alias = best.dest, best.alias
  elseif cfg.skipUnknownDest then
    for _, p in ipairs(c.portal) do
      local i = padded:find(" " .. p .. " ", 1, true)
      if i then
        local after = padded:sub(i)
        if after:find(" to %S") or after:find(" 2 %S") then
          res.reason = "destination not recognized (" .. via .. ")"
          res.unknownDest = true
          return res
        end
      end
    end
  end
  res.offer = findOffer(raw)
  res.from = findFrom(padded, dests)
  res.matched = true
  res.via = via
  return res
end

-- a client answers "where to?" in a whisper: look for a destination only
function M.FindDest(text, cfg, dests)
  if type(text) ~= "string" then return nil end
  local c = compile(cfg)
  local padded = pad(text)
  local best = findDest(padded, c, dests, true)
  if best then return best.dest, best.alias end
  return nil
end
