-- Freeroam, the default mode of the official server: the three cities on the freeroam map with the garage, the routes,
-- the intercept and the heist, their records and the score. It started as a fork of the server's `demo` resource and
-- runs as a mode of the coordinator (`modes`): the coordinator moves players in and out through the exports below, and
-- every topic acts only on the players Freeroam holds.

-- Each topic is a module of its own (resource-local `require`); it registers its handlers and commands as it loads.
-- The order is the order the handlers of one event run in.
local mode = require("mode")
require("world")
local activity = require("activity")
require("store")
local score = require("score")
local spawn = require("spawn")
local garage = require("garage")
require("route")
require("intercept")
local heist = require("heist")
local menu_ui = require("menu")

local modes = dlmp.import("modes")

--- Exported: Freeroam takes every player.
function admit()
    return true
end

--- Exported: takes player `id` into Freeroam, back where it left the city or at a spawn point of the featured city.
--- Returns true, or false with the reason.
function enter(id)
    local player = dlmp.get_player(id)
    if not player then
        return false, "no such player"
    end
    -- A member before it spawns, so that its spawn gets the Freeroam loadout.
    mode.add(player)
    local ok, err = spawn.enter(player)
    if not ok then
        mode.remove(player)
        return false, tostring(err)
    end
    score.show(player)
    player:send_message("Freeroam: the Menu key opens the garage, the activities, the cities and the other modes.")
    return true
end

--- Exported: lets player `id` go to another mode. Its activity ends and its vehicle goes; the next mode places it.
function leave(id)
    local player = dlmp.get_player(id)
    if not player or not mode.has(player) then
        return
    end
    spawn.leave(player)
    activity.leave(player, "mode")
    garage.release(player)
    score.hide(player)
    menu_ui.close(player)
    mode.remove(player)
end

--- Exported: what the mode page shows of Freeroam.
function card()
    return { players = mode.count() }
end

--- Exported: the warning of leaving Freeroam now, or nil.
function leave_warning(id)
    local player = dlmp.get_player(id)
    local name = player and activity.of(player)
    if name then
        return "Your " .. name .. " ends if you leave Freeroam now."
    end
end

--- Exported: opens the Freeroam menu; true once shown.
function menu(id)
    local player = dlmp.get_player(id)
    if not player or not mode.has(player) then
        return false
    end
    menu_ui.open(player)
    return true
end

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    local block = modes.register({
        resource = "freeroam",
        title = "Freeroam",
        description = "Explore Los Santos, San Fierro, and Las Venturas. Pick a vehicle, race, or try a solo heist.",
        order = 1,
        default = true,
        worlds = heist.WORLDS,
        root = tostring(dlmp.resource_root),
    })
    mode.first_world = block.first
end)
