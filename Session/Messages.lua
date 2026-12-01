-- Arcane Concierge: whisper texts. Placeholders, the manual texts (Whisper / Ask buttons) and the automatic whispers
-- (each one switched on by the user): after my invite, when the client joins, after a tip. An automatic whisper is
-- sent once per request after a random delay and re-checked before sending (the invite may have failed meanwhile).
local ADDON, AC = ...
local S = AC.Session
local U = AC.U
local R = AC.Requests

S.autoMsgTimes = {}
local AUTO_KINDS = { invite = true, join = true, tip = true }

-- fills {player} {destination} {min_price} {location} {tip}; a whisper is at most 255 characters
function AC.FormatMessage(tpl, req, extra)
  local min = AC.Pricing.MinPrice()
  local map = {
    player = req.sender or "",
    destination = req.destName or "",
    min_price = min and U.formatMoney(min) or "",
    location = (GetRealZoneText and GetRealZoneText()) or "",
    tip = (extra and extra.tip) and U.formatMoney(extra.tip) or "",
  }
  local msg = tpl:gsub("{([%w_]+)}", function(k) return map[k] end)
  if #msg > 255 then msg = msg:sub(1, 255) end
  return msg
end

-- which offer text is used now: with a minimum price ("portal") or without ("portalNoPrice")
function S.OfferKey()
  return AC.Pricing.MinPrice() and "portal" or "portalNoPrice"
end

-- the template of a manual whisper: kind "ask" or "portal"
function S.ManualText(kind)
  local m = AC.db.messages
  if kind == "ask" then return m.ask end
  return m[S.OfferKey()]
end

-- the text of an automatic whisper, or nil + why. A text with {destination} for a client whose destination is unknown
-- would read "Opening  now": the invite / join message becomes the Ask message (once per client), the tip message is
-- skipped. The third result is true when the Ask message is used.
function S.AutoText(req, kind)
  local m = AC.db.autoMessages[kind]
  local text = m and m.text
  if type(text) ~= "string" or U.trim(text) == "" then return nil, "the text is empty" end
  if text:find("{destination}", 1, true) and not req.destName then
    if kind == "tip" then return nil, "the destination is unknown and the text needs it" end
    if req.askedAt then return nil, "the destination is unknown and I already asked" end
    local ask = AC.db.messages.ask
    if type(ask) ~= "string" or U.trim(ask) == "" then return nil, "the destination is unknown and the Ask text is empty" end
    return ask, nil, true
  end
  return text
end

local function stillValid(req, kind)
  if kind == "invite" then
    if req.inGroup then return false, "the client already joined (the join message covers it)" end
    if req.status ~= "invited" then return false, "the invite did not go through (status " .. tostring(req.status) .. ")" end
  elseif kind == "join" then
    if not req.inGroup then return false, "the client is not in my group any more" end
  end
  return true
end

local function sendAuto(req, kind, extra)
  local function skip(why)
    AC.Log("ACT", "auto message '%s' for #%d <%s> not sent: %s", kind, req.id, req.sender, why)
  end
  local ok, why = stillValid(req, kind)
  if not ok then return skip(why) end
  S.autoMsgTimes = U.recent(S.autoMsgTimes, 60)
  local max = tonumber(AC.db.autoMessages.maxPerMinute) or 10
  if #S.autoMsgTimes >= max then return skip("limit of " .. max .. " auto messages per minute") end
  local text, whyNot, asking = S.AutoText(req, kind)
  if not text then return skip(whyNot) end
  local msg = AC.FormatMessage(text, req, extra)
  S.autoMsgTimes[#S.autoMsgTimes + 1] = GetTime()
  local sent, err = S.Api.Whisper(req.sender, msg)
  S.MarkAction()
  if asking and sent then R.Update(req, { askedAt = time() }) end
  AC.Log("ACT", "AUTO WHISPER '%s'%s #%d to <%s> ok=%s err=%s msg=%s", kind,
    asking and " (destination unknown: Ask message)" or "", req.id, req.sender, tostring(sent), tostring(err), U.esc(msg))
end

-- schedules the automatic whisper `kind` for this request (once per request, also when the event repeats)
function S.AutoMessage(req, kind, extra)
  local cfg = AC.db.autoMessages
  local m = cfg and cfg[kind]
  if not req or not AUTO_KINDS[kind] or not m or not m.enabled then return end
  local flag = "autoMsg_" .. kind
  if req[flag] then return end
  req[flag] = true
  local lo, hi = tonumber(cfg.delayMin) or 1, tonumber(cfg.delayMax) or 3
  if hi < lo then hi = lo end
  local delay = lo + math.random() * (hi - lo)
  AC.Log("ACT", "auto message '%s' for #%d <%s> scheduled in %.1f s", kind, req.id, req.sender, delay)
  C_Timer.After(delay, function() sendAuto(req, kind, extra) end)
end
