-- Arcane Concierge: slash commands and addon compartment entry.
local ADDON, AC = ...
local U = AC.U

local say = AC.Print

local function help()
  say("/ac - settings    /ac client - client window    /ac log - log tab    /ac requests - requests tab")
  say("/ac on | off - listening    /ac debug on|off    /ac scan - read portals from the spellbook    /ac minimap")
  say("/ac test <message> - check a message with the matcher (no side effects)")
  say("/ac sim <name> <message> - fake chat message from <name>, creates a request like a real one")
  say("/ac stats - counters since login    /ac status - current settings    /ac demo - fake clients in the client window")
end

local function onOff(arg, current)
  arg = (arg or ""):lower()
  if arg == "on" then return true end
  if arg == "off" then return false end
  return not current
end

local commands = {}

commands[""] = function() AC.UIConfig.Toggle() end
commands.config = commands[""]
commands.settings = commands[""]
commands.client = function() AC.UIClient.Toggle() end
commands.log = function() AC.UIConfig.Show("Log") end
commands.requests = function() AC.UIConfig.Show("Requests") end
commands.help = help

commands.on = function() AC.SetEnabled(true, "slash") end
commands.off = function() AC.SetEnabled(false, "slash") end
commands.minimap = function() AC.Minimap.ToggleHidden() end
commands.demo = function() AC.UIClient.SetDemo(not AC.UIClient.demo) end

commands.debug = function(arg)
  AC.db.debug = onOff(arg, AC.db.debug)
  AC.Log("ACT", "debug = %s (slash)", tostring(AC.db.debug))
  say("debug " .. (AC.db.debug and "ON" or "OFF"))
end

commands.scan = function()
  AC.Portals.Scan("slash")
  say("portal scan done, see /ac log")
end

commands.test = function(arg)
  if arg == "" then say("usage: /ac test <message>") return end
  local res = AC.Matcher.Evaluate(arg, AC.db.chat, AC.AllDestinations(), { source = "channel" })
  if res.matched then
    local offered = res.dest and AC.Portals.CanOffer(res.dest.key)
    say(string.format("MATCH via %s | from: %s | destination: %s%s | offered price: %s", tostring(res.via),
      res.from and res.from.name or "-",
      res.dest and res.dest.name or "unknown", (res.dest and not offered) and " (not offered)" or "",
      res.offer and U.formatMoney(res.offer) or "-"))
  else
    say("no match: " .. tostring(res.reason))
  end
  AC.Log("ACT", "test message '%s' -> %s", U.esc(arg), res.matched and "MATCH" or ("no match: " .. tostring(res.reason)))
end

commands.sim = function(arg)
  local name, text = arg:match("^(%S+)%s+(.+)$")
  if not name then say("usage: /ac sim <name> <message>") return end
  AC.Log("ACT", "simulated chat message from <%s>: %s", name, U.esc(text))
  AC.ChatMonitor.Process("channel", text, name, "Trade - Simulated", "Trade", true)
end

commands.stats = function()
  local s = AC.ChatMonitor.stats
  say(string.format("messages seen %d, matched %d, requests created %d, duplicates %d, ignored %d, secret/invalid %d",
    s.seen, s.matched, s.requests, s.deduped, s.ignored, s.secret))
end

commands.status = function()
  local db = AC.db
  local min = AC.Pricing.MinPrice()
  local cost, src = AC.Pricing.RuneCost()
  say(string.format("listening %s, debug %s, channels: %s", db.enabled and "ON" or "OFF", db.debug and "ON" or "OFF",
    table.concat(db.chat.channels, ", ")))
  say(string.format("rune cost %s (%s), minimum price %s, active requests %d, log lines %d",
    cost and U.formatMoney(cost) or "unknown", tostring(src), min and U.formatMoney(min) or "none",
    #AC.Requests.ActiveList(), AC.LogMod.count()))
end

-- PROBE (temporary, 2026-12-03): zone sources of party members and removing from the group from a timer (no click)
commands.probe = function(arg)
  local name = arg:match("^kick%s+(.+)$")
  if name then
    say("probe: removing <" .. name .. "> from the group in 1 s (from a timer, not from a click)")
    AC.Log("ACT", "PROBE kick from a timer requested for <%s>", name)
    C_Timer.After(1, function()
      local ok, err = AC.Session.Api.Uninvite(name)
      AC.Log("ACT", "PROBE kick from a timer <%s> ok=%s err=%s", name, tostring(ok), tostring(err))
      say(string.format("probe: kick <%s> ok=%s err=%s (a blocked call shows as [ERR] ADDON_ACTION_BLOCKED)", name,
        tostring(ok), tostring(err)))
    end)
    return
  end
  AC.Session.ProbeZones(say)
end

-- the second copy of the addon (see Core.lua) leaves /ac and the compartment to the first one
if AC.duplicate then return end

SLASH_ARCANECONCIERGE1 = "/ac"
SLASH_ARCANECONCIERGE2 = "/arcane"
SlashCmdList["ARCANECONCIERGE"] = function(msg)
  local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local fn = commands[cmd]
  if not fn then
    help()
    return
  end
  AC.Log("UI", "slash: /ac %s", tostring(msg or ""))
  local ok, err = pcall(fn, rest)
  if not ok then AC.Log("ERR", "/ac %s failed: %s", cmd, tostring(err)) end
end

-- addon compartment entry (## AddonCompartmentFunc in the TOC: ArcaneConcierge_OnCompartmentClick, and
-- ArcaneConcierge_Dev_OnCompartmentClick for the development copy)
_G[ADDON .. "_OnCompartmentClick"] = function()
  AC.UIConfig.Toggle()
end
