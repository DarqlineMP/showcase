-- The gang houses on the map: an interior with one door that lets in only its gang, the armory inside and the gang's
-- cars outside. Wherever a player arrives, doors ignore it until it walks off that point. An empty gang car goes back
-- to its place after the map's `respawn_delay`, and so does a wreck.

local gangs = require("gangs")
local members = require("members")

local M = {}

-- Wherever a player arrives (a door, a spawn, a gang change), the game may still report a door it touched before the
-- move, or one it lands within reach of: doors ignore the player until it has walked this far from where it arrived.
local DOOR_CLEAR = 1.5
local DOOR_CHECK_MS = 250
-- A cylinder marker is as tall as it is wide, and the map's points stand where a body's center stands, about a meter
-- over the floor: the marker starts half a meter below the point, on the floor, and reaches over the body's center.
local ARMORY_SIZE = 1.3
local ARMORY_DROP = 0.5
local ARMORY_COLOR = 0xFFC000

local spawns = {} -- gang id -> the spawn points in its house
local doors = {} -- pickup id -> { gang, kind = "enter"|"exit" }
local entrance = {} -- gang id -> { x, y, z } of its street door
local armories = {} -- world marker id -> gang id
local car_gang = {} -- vehicle id -> gang id
local car_delay = {} -- vehicle id -> seconds an empty car or a wreck waits before it goes back
local car_timer = {} -- vehicle id -> the timer that brings it back
local seated = {} -- player id -> the gang car that goes back to its place and that the player entered last
local landed = {} -- player id -> { player, x, y, z }: where it arrived, while it still stands there
local on_armory -- fun(player, inside: boolean)

-- Doors ignore the player until it walks off this point.
local function land(player, place)
    landed[player:id()] = { player = player, x = place.x, y = place.y, z = place.z }
end

-- Whether the player still stands where it arrived; forgets the arrival once it walked off.
local function still_landed(id)
    local door = landed[id]
    if not door then
        return false
    end
    local x, y, z = door.player:position()
    if x and (x - door.x) ^ 2 + (y - door.y) ^ 2 + (z - door.z) ^ 2 <= DOOR_CLEAR ^ 2 then
        return true
    end
    landed[id] = nil
    return false
end

local function report(player, ok, err)
    if not ok then
        player:send_message("error: " .. tostring(err))
    end
    return ok, err
end

local function random_spawn(gang)
    local list = spawns[gang]
    local point = list[math.random(#list)]
    return { x = point.x, y = point.y, z = point.z, heading = point.heading, interior = point.interior }
end

--- Takes the houses, doors, armories and gang cars of the map loaded into `world`. `armory(player, inside)` is called
--- when a gang member steps into its own armory and out of it.
function M.init(map, document, world, armory)
    on_armory = armory
    for _, gang in ipairs(gangs) do
        spawns[gang.id] = {}
    end
    for _, point in ipairs(map:points("spawn")) do
        local list = assert(spawns[point.attrs.gang], "spawn point " .. point.id .. " names no gang")
        list[#list + 1] = point
    end
    local pickup_pos = {}
    for _, entry in ipairs(document.pickup or {}) do
        pickup_pos[entry.id] = entry.pos
    end
    for _, entry in ipairs(map:pickups()) do
        local kind = entry.attrs.door
        if kind then
            local gang = assert(gangs.get(entry.attrs.gang), "door " .. entry.id .. " names no gang")
            assert(kind == "enter" or kind == "exit", "door " .. entry.id .. " is neither enter nor exit")
            doors[entry.pickup:id()] = { gang = gang.id, kind = kind }
            if kind == "enter" then
                local pos = pickup_pos[entry.id]
                entrance[gang.id] = { x = pos[1], y = pos[2], z = pos[3] }
            end
        end
    end
    for _, point in ipairs(map:points("armory")) do
        local gang = assert(gangs.get(point.attrs.gang), "armory " .. point.id .. " names no gang")
        local marker = assert(dlmp.create_world_marker({
            x = point.x,
            y = point.y,
            z = point.z - ARMORY_DROP,
            size = ARMORY_SIZE,
            color = ARMORY_COLOR,
            virtual_world = world,
            interior = point.interior,
        }))
        armories[marker:id()] = gang.id
    end
    for _, entry in ipairs(map:vehicles()) do
        local gang = gangs.get(entry.attrs.gang)
        if gang then
            car_gang[entry.vehicle:id()] = gang.id
            car_delay[entry.vehicle:id()] = entry.respawn_delay
        end
    end
    for _, gang in ipairs(gangs.season()) do
        assert(#spawns[gang.id] > 0, "the map has no spawn point of " .. gang.name)
        assert(entrance[gang.id], "the map has no street door of " .. gang.name)
    end
    -- Frees the doors of a player that walked off where it arrived, even if it comes back to the same door later.
    dlmp.set_timer(DOOR_CHECK_MS, 0, function()
        for id in pairs(landed) do
            still_landed(id)
        end
    end)
end

--- Moves the player into a house of its gang: a living one at once, one that has not spawned yet spawns there in
--- `skin`, a dead one respawns there after `delay_ms`. Returns true or nil and the error.
function M.bring(player, gang, skin, delay_ms)
    local place = random_spawn(gang)
    local ok, err
    if not player:is_spawned() then
        place.skin = skin
        ok, err = player:spawn(place)
    elseif player:is_alive() then
        ok, err = player:teleport(place)
    else
        place.delay_ms = delay_ms
        ok, err = player:set_respawn(place)
    end
    if ok then
        land(player, place)
    end
    return ok, err
end

--- Notes where a player that just spawned stands, so that the doors ignore it there.
function M.arrived(player)
    local x, y, z = player:position()
    if x then
        land(player, { x = x, y = y, z = z })
    end
end

local function bring_back(vehicle)
    local id = vehicle:id()
    local delay = car_delay[id]
    if not delay or delay <= 0 then
        return
    end
    if car_timer[id] then
        car_timer[id]:cancel()
    end
    car_timer[id] = dlmp.set_timer(delay * 1000, 1, function()
        car_timer[id] = nil
        if vehicle:occupant_count() == 0 then
            local ok, err = dlmp.respawn_vehicle(vehicle)
            if not ok then
                print(string.format("gangwars: cannot bring back vehicle %d: %s", id, tostring(err)))
            end
        end
    end)
end

-- A disconnect or a move to another world frees the player's seat without `player_exit_vehicle`: the car still goes
-- back once empty.
local function free_seat(id)
    local vehicle = seated[id]
    seated[id] = nil
    if vehicle then
        bring_back(vehicle)
    end
end

--- Forgets where the player arrived and the gang car it sat in: the player dies or leaves the mode's world.
function M.forget(player)
    landed[player:id()] = nil
    free_seat(player:id())
end

-- A door: the street door takes its gang's members into the house, the house door takes them out onto the street.
dlmp.add_event_handler("pickup_interact", dlmp.resource_root, function(player, pickup)
    local door = doors[pickup:id()]
    local id = player:id()
    if not door or not members.has(player) or still_landed(id) then
        return
    end
    if members.gang(player) ~= door.gang then
        player:send_message("This is the house of " .. gangs.get(door.gang).name .. ".")
        return
    end
    local place
    if door.kind == "enter" then
        place = random_spawn(door.gang)
    else
        local out = entrance[door.gang]
        place = { x = out.x, y = out.y, z = out.z, interior = 0 }
    end
    if report(player, player:teleport(place)) then
        land(player, place)
    end
end)

dlmp.add_event_handler("world_marker_enter", dlmp.resource_root, function(player, marker)
    local gang = armories[marker:id()]
    if gang and members.gang(player) == gang then
        on_armory(player, true)
    end
end)

dlmp.add_event_handler("world_marker_leave", dlmp.resource_root, function(player, marker)
    local gang = armories[marker:id()]
    if gang and members.gang(player) == gang then
        on_armory(player, false)
    end
end)

dlmp.add_event_handler("vehicle_start_enter", dlmp.root, function(vehicle, player)
    local gang = car_gang[vehicle:id()]
    if gang and members.gang(player) ~= gang then
        player:send_message("This car belongs to " .. gangs.get(gang).name .. ".")
        return false
    end
end)

dlmp.add_event_handler("player_enter_vehicle", dlmp.root, function(player, vehicle)
    local id = vehicle:id()
    local timer = car_timer[id]
    if timer then
        timer:cancel()
        car_timer[id] = nil
    end
    seated[player:id()] = car_delay[id] and vehicle or nil
end)

dlmp.add_event_handler("player_exit_vehicle", dlmp.root, function(player, vehicle)
    seated[player:id()] = nil
    if car_gang[vehicle:id()] then
        bring_back(vehicle)
    end
end)

dlmp.add_event_handler("vehicle_death", dlmp.resource_root, function(vehicle)
    if car_gang[vehicle:id()] then
        bring_back(vehicle)
    end
end)

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    M.forget(player)
end)

return M
