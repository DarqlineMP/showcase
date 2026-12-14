-- Spawn and respawn: a player enters Freeroam at a spawn point of the featured city, or where it stood when it left
-- Freeroam for another mode, and respawns in its city; /city and the menu explore the other cities. The operator's
-- featured city is where the activities run.
-- The places are the freeroam map's points: `spawn` ones by `attrs.city`, one of each city with `attrs.main`, and
-- `vehicle_spawn` ones by `attrs.city`, where the activities put vehicles: those with `attrs.grid` (1, 2, ...) are the
-- start grid of the city's route, the others stand apart from it.

local report = require("util").report
local world = require("world")
local activity = require("activity")
local mode = require("mode")

local M = {}

local CITIES = {
    { id = "ls", name = "Los Santos" },
    { id = "sf", name = "San Fierro" },
    { id = "lv", name = "Las Venturas" },
}
M.CITIES = CITIES
local DEFAULT_CITY = "ls"
local RESPAWN_DELAY_MS = 5000

-- The starter loadout handed out on every spawn and on entering Freeroam; the spawn baseline is weaponless, so this is
-- the gamemode-owned init.
local SPAWN_WEAPON, SPAWN_AMMO, SPAWN_ARMOR = 24, 100, 100.0
-- Freeroam's weapon-skill policy: classic PRO for every class. The server floor is a neutral 0, so a gamemode that wants
-- trained players sets it explicitly.
local PRO_SKILL = 999
local DEFAULT_SKIN, DEFAULT_VARIANT = 9, 1

-- city id -> its spawn points, and its main one.
local spawns = {}
local mains = {}
-- city id -> its vehicle points off the grid, and its start grid by slot.
local vehicle_points = {}
local grids = {}
local featured = DEFAULT_CITY
-- By player id: the city the player chose with /city, where it left the city for another mode, and whether it still
-- wears the look of another mode until its respawn.
local city_of = {}
local returns = {}
local undressed = {}

local function city_by_id(id)
    for _, city in ipairs(CITIES) do
        if city.id == id then
            return city
        end
    end
end

local function place_of(point)
    return { x = point.x, y = point.y, z = point.z, heading = point.heading, interior = point.interior }
end

local function random_point(city_id)
    local list = spawns[city_id]
    return list[math.random(#list)]
end

local function spawn_at(player, skin, point)
    local args = place_of(point)
    args.skin, args.variant = skin, DEFAULT_VARIANT
    local ok, err = player:spawn(args)
    if ok then
        dlmp.hide_dialog(player)
        report(player, player:set_walking_style(dlmp.default_walking_style_for_skin(skin)))
    end
    return ok, err
end

local function dress(player)
    report(player, player:set_skin(DEFAULT_SKIN, DEFAULT_VARIANT))
    report(player, player:set_walking_style(dlmp.default_walking_style_for_skin(DEFAULT_SKIN)))
end

local function arm(player)
    player:give_weapon(SPAWN_WEAPON, SPAWN_AMMO, true)
    player:add_armor(SPAWN_ARMOR, SPAWN_ARMOR)
    for class = 0, 10 do
        player:set_weapon_skill(class, PRO_SKILL)
    end
end

-- Moves a player to a point of the map: a spawned one at once, one that has not spawned yet spawns there.
local function place(player, point)
    if player:is_spawned() then
        return player:teleport(place_of(point))
    end
    return spawn_at(player, DEFAULT_SKIN, point)
end

--- The city with this id, or nil.
function M.city(id)
    return city_by_id(id)
end

--- The city where players enter Freeroam and the activities run.
function M.featured()
    return city_by_id(featured)
end

function M.set_featured(city)
    featured = city.id
end

--- The main point of a city.
function M.main(city)
    return mains[city.id]
end

--- Moves the player to a point of the map, for an activity that keeps the player.
function M.move(player, point)
    return place(player, point)
end

--- Brings a player that enters Freeroam into world 0: back where it left the city, or at a spawn point of the featured
--- city the first time. A player that comes from another mode gets the Freeroam look and loadout. Fails with `nil, err`, and
--- the player stays in its world with its look, its loadout and its place for the return.
function M.enter(player)
    local id = player:id()
    local at = place_of(returns[id] or random_point(featured))
    local from = player:virtual_world()
    local ok, err = player:set_virtual_world(0)
    if not ok then
        return nil, err
    end
    if not player:is_spawned() then
        ok, err = spawn_at(player, DEFAULT_SKIN, at)
    elseif not player:is_alive() then
        at.delay_ms = RESPAWN_DELAY_MS
        ok, err = player:set_respawn(at)
        if ok then
            undressed[id] = true
        end
    else
        ok, err = player:teleport(at)
        if ok then
            dress(player)
            player:clear_weapons()
            arm(player)
        end
    end
    if not ok then
        player:set_virtual_world(from)
        return nil, err
    end
    returns[id] = nil
    return true
end

--- Keeps the place for the player's return as it leaves Freeroam: where it stands in the city. The coordinator lets a
--- mode go before the next one places the player. A dead player returns to a spawn point.
function M.leave(player)
    local id = player:id()
    undressed[id], returns[id] = nil, nil
    if player:is_spawned() and player:is_alive() and player:virtual_world() == 0 then
        local x, y, z = player:position()
        if x then
            returns[id] = { x = x, y = y, z = z, heading = player:heading(), interior = player:interior() }
        end
    end
end

--- The city's vehicle points off the start grid: where a garage vehicle and the intercept's van appear.
function M.vehicle_points(city)
    return vehicle_points[city.id]
end

--- The start grid of the city's route, by slot; slot 1 is where a lone runner starts.
function M.grid(city)
    return grids[city.id]
end

--- The points of the city other than its main one.
function M.side_points(city)
    local points = {}
    for _, point in ipairs(spawns[city.id]) do
        if point ~= mains[city.id] then
            points[#points + 1] = point
        end
    end
    return points
end

--- The city the player respawns in: the one it chose, or the featured one.
function M.city_of(player)
    return city_by_id(city_of[player:id()] or featured)
end

--- Makes the city the one the player respawns in.
function M.set_city(player, city)
    city_of[player:id()] = city.id
end

--- Takes the player out of its activity and to a random point of the city, where it respawns from then on.
function M.to_city(player, city)
    activity.leave(player, "moved")
    local ok, err = M.move(player, random_point(city.id))
    if ok then
        M.set_city(player, city)
    end
    return ok, err
end

--- Takes the player to a random point of the city, where it respawns from then on, and tells it so. Returns true, or
--- nil and the error.
function M.go(player, city)
    local ok, err = M.to_city(player, city)
    if ok then
        player:send_message(city.name .. ": you respawn here. The Cities item of the menu changes it.")
    end
    return ok, err
end

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    for _, point in ipairs(world.map:points("spawn")) do
        local list = spawns[point.attrs.city]
        if not list then
            list = {}
            spawns[point.attrs.city] = list
        end
        list[#list + 1] = point
        if point.attrs.main ~= nil then
            mains[point.attrs.city] = point
        end
    end
    for _, city in ipairs(CITIES) do
        vehicle_points[city.id], grids[city.id] = {}, {}
    end
    for _, point in ipairs(world.map:points("vehicle_spawn")) do
        local city = assert(city_by_id(point.attrs.city), "vehicle point " .. point.id .. " names no city")
        if point.attrs.grid then
            grids[city.id][point.attrs.grid] = point
        else
            table.insert(vehicle_points[city.id], point)
        end
    end
    for _, city in ipairs(CITIES) do
        assert(mains[city.id], "the freeroam map has no main spawn point in " .. city.name)
        assert(#vehicle_points[city.id] > 0, "the freeroam map has no vehicle point in " .. city.name)
        assert(#grids[city.id] >= 2, "the freeroam map has no start grid of two slots in " .. city.name)
    end
    assert(dlmp.set_spawn_point(place_of(mains[DEFAULT_CITY])))
end)

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    city_of[player:id()] = nil
    returns[player:id()] = nil
    undressed[player:id()] = nil
end)

-- A fresh, weaponless player of Freeroam materialized (its first spawn or a respawn): arm the starter sidearm and armor.
-- give_weapon lands while the ped is still materializing; add_armor is additive. Weapon skills are gamemode-owned (the
-- server floor is a neutral 0).
dlmp.add_event_handler("player_spawn", dlmp.root, function(player)
    if not mode.has(player) then
        return
    end
    if undressed[player:id()] then
        undressed[player:id()] = nil
        dress(player)
    end
    arm(player)
end)

-- Where and when a death in Freeroam respawns: a random point of the player's city, or of the featured one. The actual
-- respawn rides the client-requested, server-gated pull path.
dlmp.add_event_handler("player_death", dlmp.root, function(player)
    if not mode.has(player) then
        return
    end
    local args = place_of(random_point(city_of[player:id()] or featured))
    args.delay_ms = RESPAWN_DELAY_MS
    if player:set_respawn(args) then
        player:send_message("Wasted - respawning in 5s")
    end
end)

return M
