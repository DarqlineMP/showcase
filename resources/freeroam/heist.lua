-- The heist: a scenario built in the Studio without code, `maps/heist.toml`. Each run loads the map into a world of its
-- own for one player, from the block of worlds the coordinator gave Freeroam, and lets the map's rules run it; Freeroam
-- decides who goes in, rewards a success and brings the player back.

local mode = require("mode")
local spawn = require("spawn")
local activity = require("activity")
local score = require("score")

local M = {}

local NAME = "heist"
local POINTS = 20

--- The worlds Freeroam asks the coordinator for: a run's world is the first of them plus the player id, and ids stay
--- below the server's 1000 players.
M.WORLDS = 1000

local function world_of(player)
    return mode.first_world + player:id()
end

-- player id -> the run: { map, player }
local runs = {}

-- The run's map goes, with its scenario and everything it placed, and the player is back in Freeroam's world, unless
-- it leaves Freeroam: the next mode places it.
local function release(player, leaving)
    local run = runs[player:id()]
    runs[player:id()] = nil
    if run then
        run.map:unload()
        if not leaving then
            player:set_virtual_world(0)
        end
    end
    return run ~= nil
end

local LEFT = { death = "The heist is over: you died." }

local function leave(player, reason)
    if release(player, reason == "mode") and reason ~= "disconnect" then
        player:send_message(LEFT[reason] or "You left the heist.")
    end
end

--- Starts a heist for the player at the map's spawn point. `back(player)` takes the player home when the scenario ends
--- the run. Fails with `nil, err`.
function M.start(player, back)
    local ok, err = activity.join(player, NAME, leave)
    if not ok then
        return nil, err
    end
    local map
    map, err = dlmp.load_map("heist", { virtual_world = world_of(player) })
    if not map then
        activity.clear(player)
        return nil, err
    end
    runs[player:id()] = { map = map, player = player }
    local start = map:points("spawn")[1]
    local scenario
    if start then
        player:set_virtual_world(world_of(player))
        ok, err = spawn.move(player, start)
    else
        ok, err = nil, "the heist map has no spawn point"
    end
    if ok then
        scenario, err = map:start_scenario({
            on_end = function(outcome)
                release(player)
                activity.clear(player)
                if outcome == "success" then
                    score.add_points(player, POINTS)
                end
                dlmp.show_announcement(player, {
                    title = outcome == "success" and "Heist done" or "Heist failed",
                    duration_ms = 4000,
                })
                back(player)
            end,
            on_error = function(text)
                print("heist: " .. text)
            end,
        })
    end
    if not scenario then
        release(player)
        activity.clear(player)
        return nil, err
    end
    scenario:join(player)
    return true
end

-- The stop takes the maps along; the players go back to Freeroam's world.
dlmp.add_event_handler("resource_stop", dlmp.resource_root, function()
    for _, run in pairs(runs) do
        run.player:set_virtual_world(0)
    end
end)

dlmp.add_event_handler("player_death", dlmp.root, function(player)
    if activity.of(player) == NAME then
        activity.leave(player, "death")
    end
end)

return M
