-- Arcane Concierge: work sessions. Turning listening on starts a session, turning it off ends it; at the end a summary
-- goes to chat (only when the session earned something). The Requests tab can show only the current or last session.
-- A /reload keeps the session. When the addon was not running for longer than GAP (a logout, a crash), the open
-- session is closed at the last moment the addon was seen, and a new one starts if listening is on.
local ADDON, AC = ...
local WS = { GAP = 15 * 60, HEARTBEAT = 60 }
AC.WorkSession = WS
local U = AC.U

-- the open session ({ startedAt, lastSeen }) or nil
function WS.Current() return AC.db.session end

-- start / end of the session the "Session" filter shows: the open one (until now) or the last closed one
function WS.Bounds()
  local cur = AC.db.session
  if cur then return cur.startedAt, time() end
  local last = AC.db.lastSession
  if last then return last.startedAt, last.endedAt end
  return nil
end

function WS.Contains(t)
  local from, to = WS.Bounds()
  return from ~= nil and t ~= nil and t >= from and t <= to
end

-- numbers of the requests created between `from` and `to`
function WS.Stats(from, to)
  local st = { served = 0, earned = 0, profit = 0, casts = 0, requests = 0 }
  for _, r in ipairs(AC.db.requests) do
    if r.created and r.created >= from and r.created <= to then
      st.requests = st.requests + 1
      if r.status == "completed" then st.served = st.served + 1 end
      st.earned = st.earned + (r.earned or 0)
      st.profit = st.profit + (r.profit or 0)
      if r.castAt then st.casts = st.casts + 1 end
    end
  end
  return st
end

function WS.Start(why)
  if AC.db.session then return end
  AC.db.session = { startedAt = time(), lastSeen = time() }
  AC.Log("SYS", "work session started (%s)", why or "?")
end

-- close the open session at `endedAt` (default now) and print the summary when it earned something
function WS.End(why, endedAt)
  local cur = AC.db.session
  if not cur then return end
  endedAt = endedAt or time()
  AC.db.session = nil
  AC.db.lastSession = { startedAt = cur.startedAt, endedAt = endedAt }
  local st = WS.Stats(cur.startedAt, endedAt)
  local dur = U.formatDuration(endedAt - cur.startedAt)
  AC.Log("SYS", "work session ended (%s): %s, %d requests, %d served, %d portals, earned %s, profit %s", why or "?",
    dur, st.requests, st.served, st.casts, U.formatMoney(st.earned), U.formatMoney(st.profit))
  if st.earned <= 0 then return st end
  AC.Print(string.format("session summary: listening %s, %d client%s served, earned %s, profit |cff66ff66%s|r", dur,
    st.served, st.served == 1 and "" or "s", U.formatMoney(st.earned), U.formatMoney(st.profit)))
  return st
end

local function heartbeat()
  if AC.db and AC.db.session then AC.db.session.lastSeen = time() end
end

-- at load: close a session left open by a logout or a crash, start one if listening is on
function WS.Resume()
  local cur = AC.db.session
  if cur and time() - (cur.lastSeen or cur.startedAt) > WS.GAP then
    WS.End("the addon was not running for a while", cur.lastSeen or cur.startedAt)
  end
  if AC.db.enabled then WS.Start("listening is on at load") else WS.End("listening is off at load") end
  heartbeat()
end

AC.OnInit(function() WS.Resume() end)
AC.OnLogin(function()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(WS.HEARTBEAT, heartbeat) end
end)
AC.On("PLAYER_LOGOUT", heartbeat)
