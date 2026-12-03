-- Arcane Concierge: demo mode of the client window (/ac demo): fake clients in every state, to check the layout.
-- The rows show data only: their ids are negative and not in the registry, so row buttons do nothing, and the Cast
-- buttons get no spell (ClientWindow.lua checks Client.demo).
local ADDON, AC = ...
local Client = AC.UIClient

-- a fake request: id, nick, then the fields that put it in the wanted state
local function fake(id, sender, fields)
  fields.id, fields.sender = id, sender
  fields.created = time() - (fields.age or 0)
  return fields
end

function Client.DemoData()
  local t = time()
  local progress = {
    fake(-1, "Arin Duskwalker", { zone = "Thunder Bluff", destKey = "undercity", destName = "Undercity", status = "joined",
      inGroup = true, age = 90, relation = "guild" }),
    fake(-2, "Lumi Ödmark", { zone = "Undercity", destKey = "orgrimmar", destName = "Orgrimmar", status = "cast",
      castAt = t - 5, inGroup = true, age = 120 }),
    fake(-3, "Corvin Ashmane", { zone = "Undercity", destKey = "orgrimmar", destName = "Orgrimmar",
      status = "completed", castAt = t - 30, earned = 6000, inGroup = true, age = 200 }),
    fake(-4, "Averylongdemoname Withsurname", { zone = "Undercity", status = "joined", inGroup = true, age = 20 }),
  }
  local queue = {
    fake(-11, "Brena Stoneleaf", { fromZone = "Undercity", destName = "Orgrimmar", status = "detected", age = 8,
      relation = "guild" }),
    fake(-12, "Doran Hillcrest", { fromZone = "Thunder Bluff", destName = "Undercity", status = "detected",
      inviteFailed = "already in a group", age = 40 }),
    fake(-13, "Silent Fox", { destName = "Orgrimmar", status = "invited", invitedAt = t - 4, autoInvited = true,
      age = 12 }),
    fake(-14, "Ka Vo", { fromZone = "Undercity", destName = "Undercity", status = "detected", sameCity = true, age = 25 }),
    fake(-15, "Tomo Riverbend", { fromZone = "Orgrimmar", destName = "Thunder Bluff", status = "whispered", age = 52,
      relation = "friend" }),
    fake(-16, "Kelvar Ironvale", { destName = "Orgrimmar", status = "invited", invitedAt = t - 9, age = 30 }),
    fake(-17, "Rook Tanner", { fromZone = "Undercity", destName = "Orgrimmar", status = "detected", age = 3,
      classFile = "MAGE", class = "Mage" }),
  }
  return progress, queue
end

-- the open portal countdown shown in demo mode
function Client.DemoPortals()
  return { { destName = "Orgrimmar", left = 42 } }
end

function Client.SetDemo(on)
  Client.demo = on and true or false
  AC.Log("UI", "client window demo %s", Client.demo and "ON" or "OFF")
  if Client.demo then Client.Show() else Client.Refresh() end
end
