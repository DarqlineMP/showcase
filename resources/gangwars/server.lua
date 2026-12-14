-- Gang Wars: four gangs fight over the zones of Los Santos (turf.lua) on the streets of the mode's world. It is a
-- mode of the official server's coordinator (`modes`): a player comes in through the mode page, picks a gang, appears
-- in its house, builds its kits in the armory and drives out in the gang's cars, its Burrito among them (supply.lua).
-- Standing in a zone of another gang next to one of its own, a member starts the capture from the gang screen of the
-- Menu key (fight.lua). A fight that ends pays the gangs and counts for the season (season.lua) and for its fighters'
-- results and reputation (profile.lua).

local gangs = require("gangs")
local members = require("members")
local profile = require("profile")
local kits = require("kits")
local turf = require("turf")
local house = require("house")
local screens = require("screens")
local battle = require("fight")
local season = require("season")
local supply = require("supply")
local span = require("span")

local modes = dlmp.import("modes")

local MAP = "gangwars"
local RESPAWN_MS = 5000
local SWITCH_WAIT = 86400 -- seconds from a gang pick to the switch to another gang
local BALANCE = 2 -- players a gang may have more than the smallest gang and still take a newcomer

local world -- the mode's world: the houses, the armories and the streets
local teams = {} -- gang id -> Team
local skin_of = {} -- player id -> the skin its gang gave it
local gains = {} -- player id -> { reputation, rank }: what the last fight gave, for its results

local function report(player, ok, err)
    if not ok then
        player:send_message("error: " .. tostring(err))
    end
    return ok, err
end

-- The look of the player's gang; the walking style is the player's own state and outlives a skin change, so it goes
-- with the skin.
local function dress(player)
    local skin = skin_of[player:id()]
    report(player, player:set_skin(skin, 1))
    report(player, player:set_walking_style(dlmp.default_walking_style_for_skin(skin)))
end

local function arm(player)
    kits.equip(player, profile.kit(player))
    kits.train(player)
    player:add_armor(kits.ARMOR, kits.ARMOR)
end

local function pick_skin(player, gang)
    local list = gangs.get(gang).skins
    local skin = skin_of[player:id()]
    for _, own in ipairs(list) do
        if own == skin then
            return skin
        end
    end
    return list[math.random(#list)]
end

-- How many players run with `gang`, the player itself left out.
local function others(player, gang)
    return members.count(gang) - (members.gang(player) == gang and 1 or 0)
end

-- Whether the player may join the gang now: its own gang always, another one while that gang has fewer than BALANCE
-- players more than the smallest gang, and a day after the last pick for a switch. Returns true, or false and the
-- reason.
local function available(player, gang)
    local own = profile.gang(player)
    if own == gang or members.gang(player) == gang then
        return true
    end
    if not profile.gang_known(player) then
        return false, "Your profile is still loading."
    end
    if own then
        local wait = (profile.chosen_at(player) or 0) + SWITCH_WAIT - dlmp.unix_time()
        if wait > 0 then
            return false, "You can switch gangs in " .. span(wait) .. "."
        end
    end
    local smallest
    for _, other in ipairs(gangs.season()) do
        if not smallest or others(player, other.id) < others(player, smallest.id) then
            smallest = other
        end
    end
    if others(player, gang) - others(player, smallest.id) >= BALANCE then
        return false, gangs.get(gang).name .. " has too many players now: " .. smallest.name .. " need them more."
    end
    return true
end

local show_choice, show_gang, show_armory, show_results

local function refresh()
    screens.refresh_all("choose")
    screens.refresh_all("gang")
end

local function choice_data(player)
    local list = {}
    for _, gang in ipairs(gangs.season()) do
        local ok, reason = available(player, gang.id)
        list[#list + 1] = {
            id = gang.id,
            name = gang.name,
            color = gang.color,
            players = members.count(gang.id),
            available = ok,
            reason = reason,
            own = profile.gang(player) == gang.id,
        }
    end
    local info = season.info()
    return {
        gangs = list,
        current = members.gang(player),
        season = info and { number = info.number, last = info.last },
    }
end

local function join(player, id)
    local gang = gangs.get(id)
    if not gang or not gang.season or battle.has(player) then
        return
    end
    if members.gang(player) == id then
        screens.close(player)
        return
    end
    local ok, reason = available(player, id)
    if not ok then
        player:send_message(reason)
        screens.refresh(player)
        return
    end
    local pid = player:id()
    battle.leave(player)
    profile.set_gang(player, id)
    members.set_gang(player, id)
    skin_of[pid] = pick_skin(player, id)
    report(player, player:set_frozen(false))
    report(player, player:set_team(teams[id]))
    report(player, player:set_virtual_world(world))
    local alive = player:is_spawned() and player:is_alive()
    -- A player that has not spawned yet, or a dead one, is dressed and armed by `player_spawn`.
    if report(player, house.bring(player, id, skin_of[pid], RESPAWN_MS)) and alive then
        dress(player)
        arm(player)
    end
    screens.close(player)
    refresh()
    player:send_message("You run with " .. gang.name .. ". The Menu key opens the gang screen; the armory is inside.")
end

function show_choice(player)
    return screens.show(
        player,
        "choose",
        {
            pick = { gang = { type = "string", max_len = 16 } },
            modes = {},
        },
        choice_data,
        function(who, action, args)
            if action == "pick" then
                join(who, args.gang)
            else
                modes.choose(who:id())
            end
        end
    )
end

-- The capture part of the gang screen: the fight of the player's gang, or the button to start one here and why it
-- cannot start.
local function capture_data(player)
    local state = battle.state(members.gang(player))
    if state then
        return {
            fight = {
                attacker = gangs.get(state.attacker).name,
                defender = gangs.get(state.defender).name,
                phase = state.phase,
                left = state.left,
                overtime = state.overtime,
                kind = state.kind,
                kills = state.kills,
            },
            support = battle.support(player, function(gang)
                return season.arsenal_price(gang), season.treasury(gang)
            end),
        }
    end
    local zone, reason = battle.check(player)
    return { possible = zone ~= nil, reason = reason }
end

local function gang_data(player)
    local gang = gangs.get(members.gang(player))
    local info = season.info()
    local held = turf.held()
    local list = {}
    for _, other in ipairs(gangs.season()) do
        local entry = info and info.gangs[other.id]
        list[#list + 1] = {
            name = other.name,
            color = other.color,
            own = other.id == gang.id,
            players = members.count(other.id),
            zones = held[other.id] or 0,
            points = entry and entry.points,
            treasury = entry and entry.treasury,
            arsenal = entry and entry.arsenal,
        }
    end
    local stats = profile.stats(player)
    local rank = profile.rank_of(stats.reputation)
    local next_rank
    for _, entry in ipairs(profile.RANKS) do
        if not next_rank and entry.from > stats.reputation then
            next_rank = { name = entry.name, from = entry.from }
        end
    end
    return {
        gang = { id = gang.id, name = gang.name, color = gang.color },
        gangs = list,
        capture = capture_data(player),
        fighting = battle.has(player),
        season = info and { number = info.number, left = span(info.left) },
        stats = stats,
        rank = rank.name,
        rank_from = rank.from,
        next_rank = next_rank,
    }
end

function show_gang(player)
    return screens.show(
        player,
        "gang",
        {
            capture = { kind = { type = "string", max_len = 8 } },
            support = { choice = { type = "string", max_len = 8 } },
            change_gang = {},
            modes = {},
            close = {},
        },
        gang_data,
        function(who, action, args)
            if action == "capture" then
                local ok, err = battle.start(who, args.kind)
                if ok then
                    screens.close(who)
                else
                    who:send_message(err)
                    screens.refresh(who)
                end
            elseif action == "support" then
                if args.choice == "arsenal" or args.choice == "none" then
                    local ok, err = battle.vote_support(who, args.choice)
                    if not ok then
                        who:send_message(err)
                    end
                end
            elseif action == "change_gang" then
                if battle.has(who) then
                    who:send_message("You fight for your gang now.")
                else
                    report(who, show_choice(who))
                end
            elseif action == "modes" then
                modes.choose(who:id())
            else
                screens.close(who)
            end
        end
    )
end

local function armory_data(player)
    local own, active = profile.kits(player)
    local list = {}
    for slot, kit in ipairs(own) do
        list[slot] = { first = kit[1], second = kit[2] }
    end
    return { weapons = kits.WEAPONS, kits = list, active = active }
end

-- A new kit is equipped at once in the house; on the street the player gets it when it respawns.
local function rearm(player)
    if player:is_spawned() and player:is_alive() and player:interior() ~= 0 then
        kits.equip(player, profile.kit(player))
    end
end

function show_armory(player)
    local slot = { type = "integer", min = 1, max = kits.COUNT }
    local weapon = { type = "integer", min = 0, max = 255 }
    return screens.show(
        player,
        "armory",
        {
            save = { slot = slot, first = weapon, second = weapon },
            activate = { slot = slot },
            close = {},
        },
        armory_data,
        function(who, action, args)
            if action == "save" then
                local ok, err = profile.save_kit(who, args.slot, args.first, args.second)
                if not ok then
                    who:send_message(err)
                elseif args.slot == select(2, profile.kits(who)) then
                    rearm(who)
                end
                screens.refresh(who)
            elseif action == "activate" then
                if report(who, profile.activate(who, args.slot)) then
                    rearm(who)
                end
                screens.refresh(who)
            else
                screens.close(who)
            end
        end
    )
end

-- Drops everything Gang Wars holds for the player; the coordinator or the next mode places it.
local function drop(player)
    battle.leave(player)
    screens.close(player)
    house.forget(player)
    report(player, player:set_team(nil))
    report(player, player:set_frozen(false))
    members.remove(player)
    skin_of[player:id()] = nil
    refresh()
end

function show_results(player, data)
    return screens.show(player, "results", { freeroam = {}, close = {} }, function()
        return data
    end, function(who, action)
        if action == "freeroam" then
            drop(who)
            modes.release("gangwars", who:id())
        else
            screens.close(who)
        end
    end)
end

--- Exported: Gang Wars takes every player; the gang choice decides the rest.
function admit()
    return true
end

--- Exported: takes player `id` into Gang Wars: it waits in the mode's world for its pick on the gang choice. Returns
--- true, or false with the reason.
function enter(id)
    local player = dlmp.get_player(id)
    if not player then
        return false, "no such player"
    end
    members.add(player)
    report(player, player:set_virtual_world(world))
    if player:is_spawned() and player:is_alive() then
        report(player, player:set_frozen(true))
    end
    local ok, err = show_choice(player)
    if not ok then
        drop(player)
        return false, "The gang choice cannot open: " .. tostring(err)
    end
    refresh()
    return true
end

--- Exported: lets player `id` go to another mode.
function leave(id)
    local player = dlmp.get_player(id)
    if player and members.has(player) then
        drop(player)
    end
end

--- Exported: what the mode page shows of Gang Wars.
function card()
    local list = battle.all()
    local status
    if list[1] then
        local fights = {}
        for _, state in ipairs(list) do
            fights[#fights + 1] = gangs.get(state.attacker).name .. " attack " .. gangs.get(state.defender).name
        end
        status = "Fights: " .. table.concat(fights, ", ")
    else
        local held = turf.held()
        local parts = {}
        for _, gang in ipairs(gangs.season()) do
            parts[#parts + 1] = string.format("%s %d", gang.name, held[gang.id] or 0)
        end
        status = "Zones: " .. table.concat(parts, ", ")
    end
    return { players = members.count(), status = status }
end

--- Exported: the warning of leaving Gang Wars now, or nil.
function leave_warning(id)
    local player = dlmp.get_player(id)
    if player and battle.has(player) then
        return "You are in a fight: leaving Gang Wars takes you out of it."
    end
end

--- Exported: opens the gang screen, or the gang choice while the player has no gang; true once shown.
function menu(id)
    local player = dlmp.get_player(id)
    if not player or not members.has(player) then
        return false
    end
    local ok, err
    if members.gang(player) then
        ok, err = show_gang(player)
    else
        ok, err = show_choice(player)
    end
    return report(player, ok, err) == true
end

--- Exported: the gang of player `id`, or nil before it picks one.
function gang_of(id)
    local player = dlmp.get_player(id)
    return player and members.gang(player)
end

--- Exported: the gang that holds zone `id` of the map, or nil for an unknown zone.
function owner(id)
    return turf.owner(id)
end

--- Exported: the fight gang `gang` is in as `{ zone, name, attacker, defender, phase, left, overtime, progress,
--- fighters, support = { [gang] = true }, area = { min_x, min_y, max_x, max_y } }` (`left` in seconds, `progress` the
--- zone's bar, 0..1), or nil.
function fight(gang)
    return battle.state(gang)
end

--- Exported: the season as `{ number, ends_at, left, last, gangs = { [id] = { points, treasury, arsenal } } }`
--- (`ends_at` in unix seconds, `left` in seconds, `arsenal` the price), or nil before the storage answered.
function season_info()
    return season.info()
end

-- A fight ended: one that was not called off pays the gangs, counts for the season and adds to the results of its
-- fighters still connected; a called-off fight pays back the arsenal.
local function ended(summary)
    if summary.outcome == "cancelled" then
        for gang, price in pairs(summary.bought) do
            season.refund(gang, price)
        end
        return
    end
    local winner = summary.outcome == "capture" and summary.attacker or summary.defender
    local statements = {}
    for id, entry in pairs(summary.players) do
        local player = dlmp.get_player(id)
        if player and player == entry.player then
            local won = entry.gang == winner
            local s = entry.stats
            local seconds = (s.breakthrough + s.hold + s.defense) // 1000
            local reputation = 5 + (won and 10 or 0) + 2 * s.kills + seconds // 10
            local statement, rank = profile.add_stats(player, {
                fights = 1,
                wins = won and 1 or 0,
                losses = won and 0 or 1,
                kills = s.kills,
                deaths = s.deaths,
                point_seconds = seconds,
                reputation = reputation,
            })
            statements[#statements + 1] = statement
            gains[id] = { reputation = reputation, rank = rank and rank.name }
        end
    end
    season.record(summary, statements)
end

-- A season ended: the players of Gang Wars pick a gang for the next one.
local function new_season(result)
    profile.new_season()
    for _, player in ipairs(members.players()) do
        dlmp.show_announcement(player, {
            title = "Season " .. result.number .. " is over",
            subtitle = result.text,
            duration_ms = 8000,
        })
        if members.gang(player) then
            members.set_gang(player, nil)
            report(player, player:set_team(nil))
            if player:is_spawned() and player:is_alive() then
                report(player, player:set_frozen(true))
            end
            report(player, show_choice(player))
        end
    end
    refresh()
end

screens.init(function(player, name, reason)
    player:send_message("The " .. name .. " page did not load (" .. reason .. ").")
    if name == "choose" and members.has(player) and not members.gang(player) then
        drop(player)
        modes.release("gangwars", player:id())
    end
end)

-- A profile read from storage changes what the player's open page shows.
profile.init(screens.refresh)

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    local block = modes.register({
        resource = "gangwars",
        title = "Gang Wars",
        description = "Join one of four gangs and fight for territory in Los Santos.",
        order = 2,
        worlds = 1,
        root = tostring(dlmp.resource_root),
    })
    world = block.first
    local map = assert(dlmp.load_map(MAP, { virtual_world = world }))
    local document = assert(dlmp.read_map(MAP))
    for _, gang in ipairs(gangs) do
        teams[gang.id] = assert(dlmp.create_team({ name = gang.name, color = gang.color, friendly_fire = false }))
    end
    house.init(map, document, world, function(player, inside)
        if inside then
            report(player, show_armory(player))
        else
            screens.close(player, "armory")
        end
    end)
    turf.init(map, document)
    battle.init(world, {
        ready = season.ready,
        buy = season.buy_arsenal,
        results = function(player, data)
            local mine = {}
            for key, value in pairs(data) do
                mine[key] = value
            end
            local gain = gains[player:id()]
            gains[player:id()] = nil
            if gain then
                mine.reputation = gain.reputation
                if gain.rank then
                    dlmp.show_announcement(player, {
                        title = "New rank: " .. gain.rank,
                        subtitle = "Reputation " .. profile.stats(player).reputation,
                        duration_ms = 6000,
                    })
                end
            end
            report(player, show_results(player, mine))
        end,
        changed = refresh,
        ended = ended,
        after = function()
            season.after_fight()
            refresh()
        end,
    })
    supply.init(map, battle.armored)
    season.init({ busy = battle.running, ready = refresh, closed = new_season })
    print("gangwars started")
end)

-- The coordinator does not ask a stopping mode to `leave`, and a frozen player and the fight's HUD outlive the
-- resource: the stop takes them back itself, ahead of the coordinator, so that it clears no line of the next mode.
dlmp.add_event_handler("resource_stop", dlmp.resource_root, function()
    battle.stop()
    for _, player in ipairs(dlmp.players()) do
        if members.has(player) then
            report(player, player:set_frozen(false))
        end
    end
end, { priority = "high" })

dlmp.add_event_handler("player_spawn", dlmp.root, function(player)
    if not members.gang(player) then
        return
    end
    dress(player)
    arm(player)
    house.arrived(player)
end)

dlmp.add_event_handler("player_death", dlmp.root, function(player)
    local gang = members.gang(player)
    if not gang then
        return
    end
    house.forget(player)
    report(player, house.bring(player, gang, skin_of[player:id()], RESPAWN_MS))
end)

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    battle.leave(player)
    skin_of[player:id()] = nil
    refresh()
end)

dlmp.add_console_command("gangwars_end_season", function()
    if not season.ready() then
        print("The season is not loaded, or it ends after the fight under way.")
        return
    end
    season.close()
    print(battle.running() and "The season ends after the fights under way." or "The season is over.")
end)

-- /turf counts the zones each gang holds.
dlmp.add_command_handler("turf", function(player)
    local held = turf.held()
    local parts = {}
    for _, gang in ipairs(gangs.season()) do
        parts[#parts + 1] = string.format("%s %d", gang.name, held[gang.id] or 0)
    end
    player:send_message("Zones: " .. table.concat(parts, ", "))
    return true
end)
