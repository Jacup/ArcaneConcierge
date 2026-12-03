-- Arcane Concierge: persistent log.
-- Lines are kept in the saved variables (ArcaneConciergeDB.log) (written to disk on /reload or logout).
local ADDON, AC = ...
local Log = { listeners = {} }
AC.LogMod = Log

local MAX = 4000
local pending = {}
local store

local function push(line)
  if store then
    store[#store + 1] = line
    if #store > MAX + 500 then
      local keep = {}
      for i = #store - MAX + 1, #store do keep[#keep + 1] = store[i] end
      for i = #store, 1, -1 do store[i] = nil end
      for i = 1, #keep do store[i] = keep[i] end
    end
  else
    pending[#pending + 1] = line
  end
end

-- AC.Log(category, format, ...)
-- categories: SYS, CHAT, MATCH, REQ, ACT, EVT, TRADE, PRICE, PORTAL, UI, ERR
function AC.Log(cat, fmt, ...)
  local n = select("#", ...)
  local msg
  if n > 0 then
    local args = { ... }
    for i = 1, n do
      local a = args[i]
      if AC.U.isSecret(a) then
        args[i] = "<secret>"
      elseif type(a) ~= "number" and type(a) ~= "string" then
        args[i] = tostring(a)
      end
    end
    local ok, s = pcall(string.format, fmt, unpack(args, 1, n))
    msg = ok and s or (tostring(fmt) .. " <format error: " .. tostring(s) .. ">")
  else
    msg = tostring(fmt)
  end
  local line = date("%Y-%m-%d %H:%M:%S") .. " [" .. cat .. "] " .. msg
  push(line)
  if cat == "ERR" and DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cffff5555[Arcane Concierge error]|r " .. msg)
  end
  for _, fn in ipairs(Log.listeners) do pcall(fn, line) end
end

function Log.init(db)
  store = db.log
  for _, line in ipairs(pending) do store[#store + 1] = line end
  pending = {}
end

-- returns the last `maxLines` lines (that pass `filter(line)`, when given) as one string, and how many were taken
function Log.text(maxLines, filter)
  local src = store or pending
  maxLines = maxLines or 500
  if not filter then
    local first = math.max(1, #src - maxLines + 1)
    local out = {}
    for i = first, #src do out[#out + 1] = src[i] end
    return table.concat(out, "\n"), #out
  end
  local rev = {}
  for i = #src, 1, -1 do
    if filter(src[i]) then
      rev[#rev + 1] = src[i]
      if #rev >= maxLines then break end
    end
  end
  local out = {}
  for i = #rev, 1, -1 do out[#out + 1] = rev[i] end
  return table.concat(out, "\n"), #out
end

-- category of a stored line ("2026-12-01 21:05:11 [REQ] ..." -> "REQ")
function Log.category(line)
  return type(line) == "string" and line:match("^%S+ %S+ %[(%u+)%]") or nil
end

function Log.countCategory(cat)
  local n = 0
  for _, line in ipairs(store or pending) do
    if Log.category(line) == cat then n = n + 1 end
  end
  return n
end

function Log.count()
  return #(store or pending)
end

function Log.clear()
  local src = store or pending
  for i = #src, 1, -1 do src[i] = nil end
  AC.Log("SYS", "log cleared by user")
end

function Log.listen(fn) table.insert(Log.listeners, fn) end
