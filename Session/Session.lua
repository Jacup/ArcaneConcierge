-- Arcane Concierge: session model and user actions.
-- Every game action here is started by a user click (UI buttons or slash commands), except the optional auto-invite
-- (off by default, see S.CanAutoInvite). Related files: Messages.lua (whisper texts, automatic whispers),
-- Group.lua (who is in my party), Casting.lua (portal casts).
-- Model: "in progress" = clients in my party (joined, cast, paid, completed and still in the group);
--        "queue" = every other active request (detected, whispered, invited).
local ADDON, AC = ...
local S = { lastAction = 0, autoTimes = {} }
AC.Session = S
local U = AC.U
local R = AC.Requests

-- remembered so that a UI error right after my action can be logged next to it (Group.lua)
function S.MarkAction() S.lastAction = GetTime() end

------------------------------------------------------------------------
-- thin wrappers around the game API (the callers log the result)
------------------------------------------------------------------------
local Api = {}
S.Api = Api

function Api.Whisper(name, msg)
  -- the game can lock chat messaging (Midnight rules, e.g. during encounters)
  if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
    local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
    if ok and locked then return false, "chat messaging lockdown" end
  end
  if C_ChatInfo and C_ChatInfo.SendChatMessage then
    return pcall(C_ChatInfo.SendChatMessage, msg, "WHISPER", nil, name)
  elseif SendChatMessage then
    return pcall(SendChatMessage, msg, "WHISPER", nil, name)
  end
  return false, "no whisper API"
end

function Api.Invite(name)
  if C_PartyInfo and C_PartyInfo.InviteUnit then return pcall(C_PartyInfo.InviteUnit, name) end
  return false, "no invite API"
end

function Api.Uninvite(name)
  if C_PartyInfo and C_PartyInfo.UninviteUnit then return pcall(C_PartyInfo.UninviteUnit, name) end
  if UninviteUnit then return pcall(UninviteUnit, name) end
  return false, "no uninvite API"
end

------------------------------------------------------------------------
-- in progress (clients in my party) and queue (everyone else)
------------------------------------------------------------------------
S.IN_PARTY = { joined = true, cast = true, paid = true, completed = true }
S.SCAN = 300 -- only the newest requests can be in my party

local function byCreated(a, b)
  if a.created ~= b.created then return a.created < b.created end
  return a.id < b.id
end

-- clients in my party I am serving, oldest first. A completed client stays until Done or until they leave.
function S.InProgress()
  local out, all = {}, AC.db.requests
  for i = #all, math.max(1, #all - S.SCAN), -1 do
    local r = all[i]
    if r.inGroup and not r.dismissed and S.IN_PARTY[r.status] then out[#out + 1] = r end
  end
  table.sort(out, byCreated)
  return out
end

-- active requests of people who are not in my party, oldest first
function S.Queue()
  local out = {}
  for _, r in ipairs(R.ActiveList()) do
    if not r.inGroup then out[#out + 1] = r end
  end
  return out
end

-- Done on a completed client: take it off the In progress list although it is still in my group
function S.Dismiss(req, why)
  if not req or req.dismissed then return end
  R.Update(req, { dismissed = true }, why or "dismissed")
end

function S.OnNewRequest(req)
  if req.sameCity then return end -- grayed: listed in the queue only, no chat line, no window popping up
  -- the invite goes out first: other mages with auto-invite race for the same client
  local can, why = S.CanAutoInvite(req)
  if can then
    S.Invite(req, true)
  elseif AC.db.autoInvite then
    AC.Log("ACT", "auto-invite skipped for #%d <%s>: %s", req.id, req.sender, why)
  end
  AC.Print(string.format("request #%d: %s -> %s", req.id, req.sender, req.destName or "?"))
  if AC.db.ui.autoOpenClient and AC.UIClient then AC.UIClient.Show() end
end

------------------------------------------------------------------------
-- switches (the one place that changes each, so every checkbox / button stays in sync)
------------------------------------------------------------------------
function AC.SetEnabled(v, where)
  AC.db.enabled = v and true or false
  AC.Log("ACT", "listening %s (%s)", AC.db.enabled and "ON" or "OFF", where or "?")
  AC.Print("listening " .. (AC.db.enabled and "|cff66ff66ON|r" or "|cffff5555OFF|r"))
  -- listening on / off opens / closes a work session (summary in chat at the end, WorkSession.lua)
  if AC.db.enabled then AC.WorkSession.Start(where) else AC.WorkSession.End(where) end
  AC.RefreshUI()
end

function S.SetAutoInvite(v, where)
  AC.db.autoInvite = v and true or false
  AC.Log("ACT", "auto-invite %s (%s)", AC.db.autoInvite and "ON" or "OFF", where or "?")
  AC.RefreshUI()
end

------------------------------------------------------------------------
-- auto-invite (optional, off by default)
------------------------------------------------------------------------
function S.CanAutoInvite(req)
  local db = AC.db
  if not db.autoInvite then return false, "auto-invite is off" end
  if req.sameCity then return false, "portal to my current city" end
  if AC.Social.IsMage(req) and db.chat.mages ~= "normal" then return false, "the client is a mage" end
  if not req.destKey and req.source ~= "whisper" then return false, "no destination yet" end
  if req.destKey and not AC.Portals.CanOffer(req.destKey) then return false, "destination not offered" end
  if db.autoInviteKnownOnly then
    local where = req.zone or req.fromZone
    if not where then return false, "location unknown (only clients in my zone)" end
    if not AC.IsHere(where) then
      return false, string.format("client is in %s, I am in %s (only clients in my zone)", where,
        tostring(GetRealZoneText and GetRealZoneText()))
    end
  end
  if req.invited then return false, "already invited" end
  if IsInRaid and IsInRaid() then return false, "I am in a raid" end
  if IsInGroup and IsInGroup() then
    if UnitIsGroupLeader and not UnitIsGroupLeader("player") then return false, "I am not the group leader" end
    if GetNumGroupMembers and GetNumGroupMembers() >= 5 then return false, "group is full" end
  end
  S.autoTimes = U.recent(S.autoTimes, 60)
  local max = tonumber(db.autoInviteMaxPerMinute) or 6
  if #S.autoTimes >= max then return false, "limit of " .. max .. " auto-invites per minute" end
  return true
end

-- something new is known about a queued client (the location from /who, the destination from a repeat message or a
-- reply): auto-invite them now if they qualify, instead of waiting for my click on Inv
function S.RecheckAutoInvite(req, why)
  if not AC.db.autoInvite or not R.IsActive(req) or req.inGroup or req.invited then return end
  local can, whyNot = S.CanAutoInvite(req)
  if can then
    AC.Log("ACT", "auto-invite after %s: #%d <%s>", why, req.id, req.sender)
    S.Invite(req, true)
  else
    AC.Log("ACT", "auto-invite after %s skipped for #%d <%s>: %s", why, req.id, req.sender, whyNot)
  end
end

------------------------------------------------------------------------
-- user actions
------------------------------------------------------------------------
-- kind: "portal" (the offer) or "ask" (where to?); without a destination the offer becomes the ask
function S.Whisper(req, kind)
  if not req then return false end
  if kind ~= "ask" and not req.destKey then
    AC.Log("ACT", "request #%d has no destination: using the 'ask' message", req.id)
    kind = "ask"
  end
  local msg = AC.FormatMessage(S.ManualText(kind), req)
  local ok, err = Api.Whisper(req.sender, msg)
  S.MarkAction()
  AC.Log("ACT", "WHISPER #%d to <%s> kind=%s ok=%s err=%s msg=%s", req.id, req.sender, kind, tostring(ok),
    tostring(err), U.esc(msg))
  if ok then
    R.Update(req, { whispered = true, whisperCount = (req.whisperCount or 0) + 1, whisperedAt = time(),
      askedAt = kind == "ask" and time() or req.askedAt })
    if req.status == "detected" then R.SetStatus(req, "whispered", "whisper sent") end
  end
  return ok
end

function S.Invite(req, auto)
  if not req then return false end
  local ok, err = Api.Invite(req.sender)
  S.MarkAction()
  if auto then S.autoTimes[#S.autoTimes + 1] = GetTime() end
  AC.Log("ACT", "%s #%d <%s> ok=%s err=%s", auto and "AUTO-INVITE" or "INVITE", req.id, req.sender, tostring(ok),
    tostring(err))
  if ok then
    R.Update(req, { invited = true, invitedAt = time(), inviteFailed = false, autoInvited = auto and true or false })
    if req.status == "detected" or req.status == "whispered" then R.SetStatus(req, "invited", "invite sent") end
    S.AutoMessage(req, "invite")
  end
  return ok
end

function S.Kick(req)
  if not req then return false end
  local ok, err = Api.Uninvite(req.sender)
  S.MarkAction()
  AC.Log("ACT", "REMOVE FROM GROUP #%d <%s> ok=%s err=%s", req.id, req.sender, tostring(ok), tostring(err))
  return ok
end

function S.SetDest(req, destKey)
  if not req then return end
  R.SetDest(req, destKey and AC.DestByKey(destKey) or nil, "destination set by user")
end

function S.Finish(req, status, why)
  if not req then return end
  AC.Log("ACT", "FINISH #%d <%s> as %s (%s)", req.id, req.sender, status, why or "user")
  R.SetStatus(req, status, why or "user")
end

-- completed = portal cast AND tip received; a completed client stays in In progress until Done or until they leave
function S.Evaluate(req)
  if not R.IsActive(req) then return end
  local tip = (req.earned or 0) > 0
  if req.castAt and tip then
    R.SetStatus(req, "completed", "portal cast and tip received")
  elseif tip and req.status ~= "paid" and req.status ~= "cast" then
    R.SetStatus(req, "paid", "tip received, waiting for the portal")
  elseif req.castAt and req.status ~= "cast" then
    R.SetStatus(req, "cast", "portal cast, waiting for the tip")
  end
end

------------------------------------------------------------------------
-- trade result (called from Trade.lua)
------------------------------------------------------------------------
-- the request of the trade partner; when the name does not match, the only active client in my group
local function tradeRequest(names)
  for _, nm in ipairs(names) do
    local req = R.FindActiveByName(nm)
    if req then return req end
  end
  local active = {}
  for _, r in ipairs(S.InProgress()) do
    if R.IsActive(r) then active[#active + 1] = r end
  end
  if #active == 1 then
    AC.Log("TRADE", "partner name did not match any request; assuming request #%d <%s> (the only client in my group)",
      active[1].id, active[1].sender)
    return active[1]
  end
  return nil
end

-- names: candidate names of the trade partner, net: copper I received (can be 0 or negative)
function S.OnTradeFinished(names, net, verified)
  local req = tradeRequest(names)
  if not req then
    AC.Log("TRADE", "trade finished (net %s) but no request matches: names=%s", U.formatMoney(net),
      table.concat(names, "|"))
    return
  end
  if net <= 0 then
    AC.Log("TRADE", "trade with <%s> gave me no money (net %s)", req.sender, U.formatMoney(net))
    return
  end
  R.Update(req, { earned = (req.earned or 0) + net, tipAt = time(), tipVerified = verified and true or false,
    runeCost = req.runeCost or AC.Pricing.RuneCost() }, "tip from trade")
  local cost = req.castAt and (req.runeCost or 0) or 0
  R.Update(req, { profit = req.earned - cost })
  S.Evaluate(req)
  S.AutoMessage(req, "tip", { tip = net })
end
