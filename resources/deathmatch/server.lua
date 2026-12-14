-- Grove Deathmatch: everyone against everyone on Grove Street, in the mode's own world. The first player to 10 kills
-- wins the round, and every count starts again. A mode of the official server's coordinator (`modes`); the server's
-- examples/migration-deathmatch is the same game as a whole server's gamemode.

local modes = dlmp.import("modes")

local WIN_KILLS = 10
local RESPAWN_MS = 3000
local TOP_ROWS = 256
local INFO = 0x33CCFF
local HEALTH_PICKUP, ARMOR_PICKUP = 1240, 1242
local KILLS_LINE = 1
local PRO_SKILL = 999 -- every weapon class at the top skill level

local SPAWNS = {
    { x = 2495.0, y = -1687.0, z = 13.5, heading = 0 },
    { x = 2470.0, y = -1660.0, z = 13.3, heading = 90 },
    { x = 2520.0, y = -1660.0, z = 13.3, heading = 270 },
    { x = 2480.0, y = -1665.0, z = 13.3, heading = 180 },
}
local SKINS = { 105, 106, 107, 270, 271 }

local world -- the mode's world
-- Player id -> its kills this round, for each player in the mode.
local kills = {}
local deaths = {}
local count = 0
-- What each pickup gives, by its id: a pickup does nothing on its own.
local pickup_effects = {}

local function member(player)
    return player ~= nil and kills[player:id()] ~= nil
end

local function members()
    local list = {}
    for _, player in ipairs(dlmp.players()) do
        if member(player) then
            list[#list + 1] = player
        end
    end
    return list
end

local function tell(player, text)
    player:send_message({ { text = text, color = INFO } })
end

local function show_kills(player)
    dlmp.set_status_line(player, KILLS_LINE, { label = "Kills", text = tostring(kills[player:id()]) })
end

local function random_spawn()
    local spot = SPAWNS[math.random(#SPAWNS)]
    return { x = spot.x, y = spot.y, z = spot.z, heading = spot.heading }
end

local function arm(player)
    player:set_health(100)
    player:set_armor(50)
    player:clear_weapons()
    player:give_weapon(24, 70)
    player:give_weapon(31, 200, true)
    -- Weapon skills are the player's state, which the mode sets like its weapons: the server starts them at zero.
    for class = 0, 10 do
        player:set_weapon_skill(class, PRO_SKILL)
    end
end

-- Places the player on the street: a living one at once, one that has not spawned yet spawns there, a dead one
-- respawns there after `delay_ms`. `player_spawn` arms the last two.
local function place(player, delay_ms)
    local at = random_spawn()
    if not player:is_spawned() then
        at.skin = SKINS[math.random(#SKINS)]
        return player:spawn(at)
    elseif player:is_alive() then
        local ok, err = player:teleport(at)
        if ok then
            arm(player)
        end
        return ok, err
    end
    at.delay_ms = delay_ms
    return player:set_respawn(at)
end

local function show_top(player)
    local rows = {}
    for _, other in ipairs(members()) do
        rows[#rows + 1] = { other:name(), tostring(kills[other:id()]) }
    end
    table.sort(rows, function(a, b)
        return tonumber(a[2]) > tonumber(b[2])
    end)
    -- A table dialog holds up to 256 rows: show the best.
    for i = #rows, TOP_ROWS + 1, -1 do
        rows[i] = nil
    end
    -- The table may outlive the player's stay in the mode (the trial ends while it is open): both buttons still work.
    return dlmp.show_dialog(player, {
        kind = "table",
        title = "Kills",
        columns = { "Player", "Kills" },
        rows = rows,
        button1 = "Close",
        button2 = "Change mode",
    }, function(who, button)
        if button == 2 then
            modes.choose(who:id())
        end
    end)
end

-- Drops everything the mode holds for the player.
local function drop(player)
    if not member(player) then
        return
    end
    kills[player:id()], deaths[player:id()] = nil, nil
    count = count - 1
    dlmp.clear_status_line(player, KILLS_LINE)
end

--- Exported: the deathmatch takes every player.
function admit()
    return true
end

--- Exported: takes player `id` onto the street of the mode's world. Returns true, or false with the reason.
function enter(id)
    local player = dlmp.get_player(id)
    if not player then
        return false, "no such player"
    end
    -- A member before it spawns, so that its spawn arms it.
    kills[id], deaths[id] = 0, 0
    count = count + 1
    local ok, err = player:set_virtual_world(world)
    if ok then
        ok, err = place(player, RESPAWN_MS)
    end
    if not ok then
        drop(player)
        return false, tostring(err)
    end
    show_kills(player)
    tell(player, "Grove Deathmatch: first to " .. WIN_KILLS .. " kills wins. The Menu key shows who is winning.")
    return true
end

--- Exported: lets player `id` go to another mode; the next mode places it.
function leave(id)
    drop(dlmp.get_player(id))
end

--- Exported: what the mode page shows of the deathmatch.
function card()
    local best, best_kills = nil, 0
    for _, player in ipairs(members()) do
        if kills[player:id()] > best_kills then
            best, best_kills = player, kills[player:id()]
        end
    end
    local status = best and string.format("Leader: %s, %d kills", best:name(), best_kills)
        or ("First to " .. WIN_KILLS .. " kills wins")
    return { players = count, status = status }
end

--- Exported: the warning of leaving with kills this round, or nil.
function leave_warning(id)
    local n = kills[id]
    if n and n > 0 then
        return string.format("Your %d kills this round are lost if you leave.", n)
    end
end

--- Exported: shows the kills table, with the way to the mode page; true once shown.
function menu(id)
    local player = dlmp.get_player(id)
    if not member(player) then
        return false
    end
    return show_top(player) == true
end

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    local block = modes.register({
        resource = "deathmatch",
        title = "Grove Deathmatch",
        description = "Everyone against everyone on Grove Street. First to " .. WIN_KILLS .. " kills wins the round.",
        order = 50,
        worlds = 1,
        ends = "2027-01-31",
        root = tostring(dlmp.resource_root),
    })
    world = block.first
    local health = assert(dlmp.create_pickup({
        model = HEALTH_PICKUP,
        x = 2480.0,
        y = -1675.0,
        z = 13.4,
        respawn_ms = 30000,
        virtual_world = world,
    }))
    local armor = assert(dlmp.create_pickup({
        model = ARMOR_PICKUP,
        x = 2510.0,
        y = -1675.0,
        z = 13.4,
        respawn_ms = 30000,
        virtual_world = world,
    }))
    pickup_effects[health:id()] = function(player)
        return player:set_health(100)
    end
    pickup_effects[armor:id()] = function(player)
        return player:set_armor(100)
    end
    assert(dlmp.create_object({ model = 3279, x = 2496.0, y = -1648.0, z = 12.5, rz = 90, virtual_world = world }))
end)

-- The coordinator sends the players to the default mode without calling `leave`, and the HUD line outlives the
-- resource: the stop clears it ahead of the coordinator, so that it clears no line of the next mode.
dlmp.add_event_handler("resource_stop", dlmp.resource_root, function()
    for _, player in ipairs(members()) do
        dlmp.clear_status_line(player, KILLS_LINE)
    end
end, { priority = "high" })

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    drop(player)
end)

dlmp.add_event_handler("player_spawn", dlmp.root, function(player)
    if member(player) then
        arm(player)
    end
end)

dlmp.add_event_handler("pickup_interact", dlmp.root, function(player, pickup)
    local effect = member(player) and pickup_effects[pickup:id()]
    if effect and effect(player) then
        dlmp.collect_pickup(pickup)
    end
end)

dlmp.add_event_handler("player_death", dlmp.root, function(player, killer, weapon)
    if not member(player) then
        return
    end
    local everyone = members()
    for _, other in ipairs(everyone) do
        dlmp.add_kill_feed(other, { killer = member(killer) and killer or nil, victim = player, cause = weapon })
    end
    deaths[player:id()] = deaths[player:id()] + 1
    place(player, RESPAWN_MS)
    if not member(killer) or killer:id() == player:id() then
        return
    end
    local id = killer:id()
    kills[id] = kills[id] + 1
    show_kills(killer)
    if kills[id] >= WIN_KILLS then
        for _, other in ipairs(everyone) do
            dlmp.show_announcement(other, { title = killer:name() .. " wins!", duration_ms = 5000 })
            kills[other:id()] = 0
            show_kills(other)
        end
    end
end)

dlmp.add_command_handler("stats", function(player)
    if not member(player) then
        return
    end
    local id = player:id()
    tell(player, string.format("Kills: %d, deaths: %d", kills[id], deaths[id]))
    return true
end)
