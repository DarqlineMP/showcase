-- Fights for gang zones, on the streets of the mode's world. A gang member starts one from the gang screen while it
-- stands in a zone its gang may attack, and the zone's holder defends. For ANNOUNCE_MS both gangs see the zone and the
-- time while the defense gets there and both gangs vote for the arsenal. The member picks how the zone is taken.
-- Holding: the zone's bar fills while more living attackers than defenders stand in it (up to three times as fast),
-- stands on even numbers and falls back while the defenders outnumber them; a full bar gives the attackers the zone,
-- the time running out leaves it to the defenders unless an attacker still stands in it. Kills: the fight runs its
-- whole time and counts the kills between the gangs where the killer or the killed stands in the zone; the attackers
-- take the zone with at least KILLS_TO_TAKE kills and more than the defenders. A gang is in one fight at a time;
-- other gangs fight at once. The dead respawn in their houses and come back by car. Every member of the two gangs
-- sees the HUD, the game's own: the countdown, status lines with the zone's bar in percent or the kills,
-- announcements and the kill feed; the zone flashes on everybody's radar. A fighter is a member that was in the zone
-- or killed one of the other gang during the fight; the results count the fighters.

local gangs = require("gangs")
local turf = require("turf")
local members = require("members")
local span = require("span")

local M = {}

local ANNOUNCE_MS = 60000
local FIGHT_MS = 5 * 60 * 1000
local FINALE_MS = 5000
local TICK_MS = 250
local CAPTURE_S = 90 -- with one attacker more in the zone; more of them speed it up to three times
local MAX_ADVANTAGE = 3
local KILLS_TO_TAKE = 5
-- From the end of a fight that was not called off to the next fight of its gangs, and to the next fight for its zone.
local PAUSE_S = 120
local REST_S = 600
local SLOT_TASK, SLOT_ZONE = 1, 2

local world
local ctx
local fights = {} -- the fights under way, in the order they started
local of_gang = {} -- gang id -> the fight it is in
local pause_until = {} -- gang id -> unix seconds
local rest_until = {} -- zone id -> unix seconds

--- `callbacks` are the mode's: `ready()` says whether the season lets a fight start, `buy(gang)` pays for the arsenal
--- (the price, or nil and the reason), `results(player, data)`, `changed()` follows a new fight, a new phase or a vote,
--- `ended(summary)` comes with the outcome (see `conclude`) and `after()` once a fight is over.
function M.init(mode_world, callbacks)
    world, ctx = mode_world, callbacks
end

local function gang_name(id)
    return gangs.get(id).name
end

local function side_of(f, gang)
    return gang == f.attacker and "attack" or gang == f.defender and "defense" or nil
end

-- Calls `fn(player, gang, side)` for every member of the fight's two gangs.
local function each_member(f, fn)
    for _, gang in ipairs({ f.attacker, f.defender }) do
        for _, player in ipairs(members.players(gang)) do
            fn(player, gang, side_of(f, gang))
        end
    end
end

-- The fighter entry of a member of the two gangs, made on its first deed. `player` is the handle of its connection:
-- a player id is a slot that the next connection may take, so the entry of a player that left moves to `f.gone`.
local function fighter(f, player, gang)
    local id = player:id()
    local entry = f.players[id]
    if entry and entry.player ~= player then
        f.gone[#f.gone + 1] = entry
        entry = nil
    end
    if not entry then
        entry = {
            player = player,
            gang = gang,
            side = side_of(f, gang),
            name = player:name(),
            stats = { breakthrough = 0, hold = 0, defense = 0, kills = 0, deaths = 0 },
        }
        f.players[id] = entry
    end
    return entry
end

-- Whether the player stands on the street of the fight's zone, dead or alive.
local function inside(f, player)
    if player:virtual_world() ~= world or player:interior() ~= 0 then
        return false
    end
    local x, y = player:position()
    local zone = f.zone
    return x ~= nil and x >= zone.min[1] and x <= zone.max[1] and y >= zone.min[2] and y <= zone.max[2]
end

-- Whether the player stands alive on the street of the fight's zone.
local function in_zone(f, player)
    return player:is_alive() and inside(f, player)
end

-- The time left of the phase in milliseconds; 0 in overtime. A one-shot timer ends each phase: a repeating timer that
-- falls behind does not make up its missed runs, so counting ticks would stretch the phase.
local function left_ms(f)
    return f.deadline:remaining_ms()
end

local function arm(f, ms, fn)
    if f.deadline then
        f.deadline:cancel()
    end
    f.deadline = dlmp.set_timer(ms, 1, function()
        fn(f)
    end)
end

local function task(f, side)
    if f.phase == "announced" then
        return side == "attack" and "Get to the flashing zone" or "Get to the flashing zone and defend it"
    end
    if f.kind == "kills" then
        return side == "attack" and "Kill defenders. You or your target must be in the zone."
            or "Kill attackers. You or your target must be in the zone."
    end
    return side == "attack" and "Take the flashing zone" or "Defend the flashing zone"
end

-- The rule of a capture by kills is on the gang screen: a status line holds 63 bytes.
local function kills_text(f)
    return string.format("Attackers %d / Defenders %d", f.kills.attack, f.kills.defense)
end

local function zone_text(f)
    if f.kind == "kills" then
        return f.phase == "announced" and "the capture by kills starts soon" or kills_text(f)
    end
    local percent = math.floor(f.progress * 100)
    if f.phase == "announced" then
        return string.format("%d%% - the capture starts soon", percent)
    elseif f.attack == 0 and f.defense == 0 then
        return string.format("%d%% - nobody there", percent)
    elseif f.attack == f.defense then
        return string.format("%d%% - stopped: even numbers", percent)
    elseif f.attack > f.defense then
        return string.format("%d%% - attackers gain", percent)
    end
    return string.format("%d%% - defenders push back", percent)
end

local function show_status(f, player, side)
    local lines = {
        [SLOT_TASK] = { label = "Task", text = task(f, side) },
        [SLOT_ZONE] = { label = f.kind == "kills" and "Kills" or "Zone", text = zone_text(f) },
    }
    for slot, line in pairs(lines) do
        local ok, err = dlmp.set_status_line(player, slot, line)
        if not ok then
            print(string.format("gangwars: status line %q: %s", line.text, tostring(err)))
        end
    end
end

local function show_countdown(f, player)
    if f.phase == "announced" then
        dlmp.show_countdown(player, { duration_ms = math.max(1, left_ms(f)), label = "Capture starts" })
    elseif f.overtime then
        dlmp.hide_countdown(player)
    else
        dlmp.show_countdown(player, { duration_ms = math.max(1, left_ms(f)), label = "Time left" })
    end
end

local function clear_hud(player)
    dlmp.clear_status_line(player, SLOT_TASK)
    dlmp.clear_status_line(player, SLOT_ZONE)
    dlmp.hide_countdown(player)
end

local function announce(f, title, subtitle)
    each_member(f, function(player)
        dlmp.show_announcement(player, { title = title, subtitle = subtitle, duration_ms = 5000 })
    end)
end

-- Shows the whole HUD to members that joined a gang of the fight, and takes it off those that left (the handle of a
-- player that disconnected acts on nobody); refreshes the status lines of everybody.
local function refresh_hud(f, force)
    local seen = {}
    each_member(f, function(player, _, side)
        local id = player:id()
        seen[id] = true
        local fresh = force or not f.watchers[id]
        f.watchers[id] = player
        if fresh then
            show_countdown(f, player)
        end
        show_status(f, player, side)
    end)
    for id, player in pairs(f.watchers) do
        if not seen[id] then
            f.watchers[id] = nil
            clear_hud(player)
        end
    end
end

-- One step of the zone: members in it become fighters and count; returns true when the bar of a capture by holding
-- filled. The capture phase measures the step by its deadline, up to two ticks: a stalled server does not credit the
-- whole stall to whoever stands in the zone at its end. Overtime has no deadline and steps by TICK_MS.
local function step_zone(f)
    local dt = TICK_MS
    if f.phase == "capture" and not f.overtime then
        local left = left_ms(f)
        dt, f.last_left = math.min(f.last_left - left, 2 * TICK_MS), left
    end
    f.attack, f.defense = 0, 0
    each_member(f, function(player, gang, side)
        if in_zone(f, player) then
            local entry = fighter(f, player, gang)
            if f.phase == "capture" then
                f[side] = f[side] + 1
                local stat = side == "defense" and "defense" or "hold"
                entry.stats[stat] = entry.stats[stat] + dt
            end
        end
    end)
    if f.phase ~= "capture" or f.kind == "kills" then
        return false
    end
    local advantage = math.max(-MAX_ADVANTAGE, math.min(MAX_ADVANTAGE, f.attack - f.defense))
    f.rate = advantage / CAPTURE_S
    f.progress = math.max(0, math.min(1, f.progress + f.rate * dt / 1000))
    return f.progress >= 1
end

-- Each gang buys the arsenal when more of its members voted for it than against it, and the treasury has the price.
local function buy_support(f)
    for _, gang in ipairs({ f.attacker, f.defender }) do
        local yes, no = 0, 0
        for _, choice in pairs(f.votes[gang]) do
            if choice == "arsenal" then
                yes = yes + 1
            else
                no = no + 1
            end
        end
        if yes > no then
            local price, err = ctx.buy(gang)
            local text = err
            if price then
                f.support[gang], f.bought[gang] = true, price
                text = string.format("Your gang bought the arsenal for $%d: armor at your Burrito.", price)
            end
            for _, player in ipairs(members.players(gang)) do
                player:send_message(text)
            end
        end
    end
end

local conclude, finish

-- Calls the fight off when one of its gangs has nobody left in the mode; true then.
local function abandoned(f)
    for _, gang in ipairs({ f.attacker, f.defender }) do
        if members.count(gang) == 0 then
            conclude(f, "cancelled", gang)
            return true
        end
    end
    return false
end

-- The capture time ran out: a capture by kills is decided, a capture by holding goes to overtime while an attacker
-- stands in the zone.
local function time_up(f)
    if abandoned(f) then
        return
    elseif step_zone(f) then
        conclude(f, "capture")
    elseif f.kind == "kills" then
        conclude(f, f.kills.attack >= KILLS_TO_TAKE and f.kills.attack > f.kills.defense and "capture" or "time")
    elseif f.attack > 0 then
        f.overtime = true
        announce(f, "Overtime", "The attackers hold on to the zone")
        each_member(f, function(player)
            show_countdown(f, player)
        end)
        refresh_hud(f, false)
        ctx.changed()
    else
        conclude(f, "time")
    end
end

local function go(f)
    if abandoned(f) then
        return
    end
    buy_support(f)
    f.phase = "capture"
    arm(f, FIGHT_MS, time_up)
    -- Both sides see this: each side's own goal is in its status lines.
    announce(f, "Capture!", "The fight has started")
    refresh_hud(f, true)
    ctx.changed()
end

local function tick(f)
    if f.phase == "finale" or abandoned(f) then
        return
    end
    if step_zone(f) then
        conclude(f, "capture")
        return
    end
    if f.overtime and f.attack == 0 then
        conclude(f, "time")
        return
    end
    refresh_hud(f, false)
end

--- Whether the player may start a capture where it stands: the zone, or nil and the reason.
function M.check(player)
    local gang = members.gang(player)
    if not gang then
        return nil, "Pick a gang first."
    elseif of_gang[gang] then
        return nil, "Your gang is in a fight now."
    elseif not ctx.ready() then
        return nil, "The season does not take fights now."
    elseif not (player:is_spawned() and player:is_alive()) then
        return nil, "Start the capture alive, standing in the zone."
    end
    local now = dlmp.unix_time()
    if now < (pause_until[gang] or 0) then
        return nil, "Your gang can start the next capture in " .. span(pause_until[gang] - now) .. "."
    end
    local targets = turf.targets(gang)
    local x, y = player:position()
    local here = x and player:virtual_world() == world and player:interior() == 0 and turf.at(x, y)
    local target
    for _, zone in ipairs(targets) do
        if zone == here then
            target = zone
        end
    end
    if not target then
        if here and here.owner == gang then
            return nil, "This zone is your gang's: stand in a zone of another gang next to yours."
        elseif here and here.house then
            return nil, "The zone of a gang's house cannot be attacked."
        end
        return nil, "Stand in a zone of another gang next to one of yours."
    end
    local defender = target.owner
    if members.count(defender) == 0 then
        return nil, gang_name(defender) .. " have nobody in Gang Wars to defend this zone."
    elseif of_gang[defender] then
        return nil, gang_name(defender) .. " are in a fight now."
    elseif now < (pause_until[defender] or 0) then
        return nil, gang_name(defender) .. " can be attacked in " .. span(pause_until[defender] - now) .. "."
    elseif now < (rest_until[target.id] or 0) then
        return nil,
            "This zone was fought over lately: it can be attacked in " .. span(rest_until[target.id] - now) .. "."
    end
    return target
end

--- Starts the capture of the zone the player stands in, `kind` "hold" or "kills". Returns true, or nil and the
--- reason.
function M.start(player, kind)
    if kind ~= "hold" and kind ~= "kills" then
        return nil, "Pick how to take the zone: by holding or by kills."
    end
    local zone, reason = M.check(player)
    if not zone then
        return nil, reason
    end
    local attacker = members.gang(player)
    local f = {
        zone = zone,
        kind = kind,
        attacker = attacker,
        defender = zone.owner,
        phase = "announced",
        last_left = FIGHT_MS, -- the capture phase's time left at the last step, in milliseconds
        progress = 0,
        rate = 0,
        attack = 0,
        defense = 0,
        kills = { attack = 0, defense = 0 }, -- the kills that count, by side
        players = {}, -- player id -> fighter entry
        gone = {}, -- the fighter entries of players that left, whose id another player took
        watchers = {}, -- player id -> Player shown the HUD
        votes = { [attacker] = {}, [zone.owner] = {} }, -- gang -> player id -> "arsenal" or "none"
        support = {}, -- gang id -> true once it bought the arsenal
        bought = {}, -- gang id -> what it paid for the arsenal
    }
    arm(f, ANNOUNCE_MS, go)
    fights[#fights + 1] = f
    of_gang[f.attacker], of_gang[f.defender] = f, f
    fighter(f, player, attacker)
    turf.flash(zone.id, attacker)
    announce(
        f,
        gang_name(attacker) .. " attack a " .. gang_name(zone.owner) .. " zone",
        string.format(
            "%s: the capture starts in %d seconds",
            kind == "kills" and "By kills" or "By holding",
            ANNOUNCE_MS // 1000
        )
    )
    refresh_hud(f, true)
    f.timer = dlmp.set_timer(TICK_MS, 0, function()
        tick(f)
    end)
    ctx.changed()
    return true
end

local function results(f)
    local held = turf.held()
    local territory = {}
    for _, gang in ipairs(gangs.season()) do
        territory[#territory + 1] = { gang = gang.name, color = gang.color, zones = held[gang.id] or 0 }
    end
    local rows = {}
    local entries = {}
    for _, entry in ipairs(f.gone) do
        entries[#entries + 1] = entry
    end
    for _, entry in pairs(f.players) do
        entries[#entries + 1] = entry
    end
    for _, entry in ipairs(entries) do
        rows[#rows + 1] = {
            name = entry.name,
            gang = gang_name(entry.gang),
            color = gangs.get(entry.gang).color,
            hold = entry.stats.hold // 1000,
            defense = entry.stats.defense // 1000,
            kills = entry.stats.kills,
        }
    end
    table.sort(rows, function(a, b)
        return a.kills + a.hold + a.defense > b.kills + b.hold + b.defense
    end)
    return {
        title = f.title,
        reason = f.reason,
        owner = gang_name(f.zone.owner),
        cancelled = f.outcome == "cancelled",
        territory = territory,
        players = f.outcome == "cancelled" and {} or rows,
    }
end

-- The fight has an outcome: "capture", "time" or "cancelled" (`gang` has nobody left in the mode). Shows it for
-- FINALE_MS, then `finish` ends the fight. `ctx.ended` gets `{ outcome, attacker, defender, zone, bought, players =
-- { [id] = { player, gang, side, name, stats } } }`, the zone's new holder already set.
function conclude(f, outcome, gang)
    f.outcome = outcome
    f.phase = "finale"
    arm(f, FINALE_MS, finish)
    local zone = f.zone
    turf.flash(zone.id, nil)
    if outcome == "capture" then
        turf.set_owner(zone.id, f.attacker)
        f.title = gang_name(f.attacker) .. " took a " .. gang_name(f.defender) .. " zone"
        if f.kind == "kills" then
            f.reason = string.format("%d kills to %d", f.kills.attack, f.kills.defense)
        end
    elseif outcome == "cancelled" then
        f.title = "The fight is off"
        f.reason = gang_name(gang) .. " left Gang Wars - the zone stays with its gang"
    else
        f.title = gang_name(f.defender) .. " held their zone"
        f.reason = f.kind == "kills"
                and string.format(
                    "%d kills to %d, the attackers needed at least %d and more than the defenders",
                    f.kills.attack,
                    f.kills.defense,
                    KILLS_TO_TAKE
                )
            or "The time ran out"
    end
    for _, player in pairs(f.watchers) do
        dlmp.hide_countdown(player)
    end
    announce(f, f.title, f.reason)
    ctx.ended({
        outcome = outcome,
        attacker = f.attacker,
        defender = f.defender,
        zone = zone.id,
        bought = f.bought,
        players = f.players,
    })
    ctx.changed()
end

function finish(f)
    f.timer:cancel()
    f.deadline:cancel()
    local data = results(f)
    for _, player in pairs(f.watchers) do
        clear_hud(player)
    end
    if f.outcome ~= "cancelled" then
        local now = dlmp.unix_time()
        pause_until[f.attacker], pause_until[f.defender] = now + PAUSE_S, now + PAUSE_S
        rest_until[f.zone.id] = now + REST_S
    end
    for i, other in ipairs(fights) do
        if other == f then
            table.remove(fights, i)
            break
        end
    end
    of_gang[f.attacker], of_gang[f.defender] = nil, nil
    if f.outcome ~= "cancelled" then
        for id, entry in pairs(f.players) do
            local player = dlmp.get_player(id)
            if player and player == entry.player and members.gang(player) == entry.gang then
                ctx.results(player, data)
            end
        end
    end
    ctx.after()
end

local function state(f)
    local count = 0
    for _ in pairs(f.players) do
        count = count + 1
    end
    local support = {}
    for gang in pairs(f.support) do
        support[gang] = true
    end
    return {
        zone = f.zone.id,
        kind = f.kind,
        attacker = f.attacker,
        defender = f.defender,
        phase = f.phase,
        left = (left_ms(f) + 999) // 1000, -- rounded up, as a countdown shows it
        overtime = f.overtime == true,
        progress = f.progress,
        kills = { attack = f.kills.attack, defense = f.kills.defense },
        fighters = count,
        support = support,
        area = { f.zone.min[1], f.zone.min[2], f.zone.max[1], f.zone.max[2] },
    }
end

--- The fight of the gang for the gang screen and the tests, or nil: `{ zone, kind, attacker, defender, phase, left,
--- overtime, progress, kills = { attack, defense }, fighters, support = { [gang] = true }, area = { min_x, min_y,
--- max_x, max_y } }`; `left` is in seconds and `progress` the bar of a capture by holding (0..1).
function M.state(gang)
    local f = of_gang[gang]
    return f and state(f)
end

--- The fights under way, as `state` gives each.
function M.all()
    local list = {}
    for _, f in ipairs(fights) do
        list[#list + 1] = state(f)
    end
    return list
end

--- Whether any fight runs, finales included.
function M.running()
    return fights[1] ~= nil
end

--- Whether the player fights now: a member of a fighting gang that was in the zone or killed one of the other.
function M.has(player)
    local f = of_gang[members.gang(player)]
    return f ~= nil and f.phase ~= "finale" and f.players[player:id()] ~= nil
end

--- Whether the gang has the arsenal for the fight it is in.
function M.armored(gang)
    local f = of_gang[gang]
    return f ~= nil and f.phase ~= "finale" and f.support[gang] == true
end

--- The arsenal vote of the player's gang while its capture is announced, for the gang screen: `{ price, treasury,
--- arsenal, none, mine }`, `price` and `treasury` coming from `info(gang)`; nil otherwise.
function M.support(player, info)
    local gang = members.gang(player)
    local f = of_gang[gang]
    local votes = f and f.phase == "announced" and f.votes[gang]
    if not votes then
        return nil
    end
    local count = { arsenal = 0, none = 0 }
    for _, choice in pairs(votes) do
        count[choice] = count[choice] + 1
    end
    local price, treasury = info(gang)
    return { price = price, treasury = treasury, arsenal = count.arsenal, none = count.none, mine = votes[player:id()] }
end

--- Records the player's arsenal vote, "arsenal" or "none", while its gang's capture is announced. Returns true, or nil
--- and the reason.
function M.vote_support(player, choice)
    local gang = members.gang(player)
    local f = of_gang[gang]
    local votes = f and f.phase == "announced" and f.votes[gang]
    if not votes then
        return nil, "The arsenal is chosen while a capture is announced."
    end
    votes[player:id()] = choice
    ctx.changed()
    return true
end

--- Takes the HUD of its gang's fight and its arsenal vote off a member that leaves the mode, changes its gang or
--- disconnects.
function M.leave(player)
    local id = player:id()
    for _, f in ipairs(fights) do
        if f.watchers[id] then
            f.watchers[id] = nil
            clear_hud(player)
        end
        for _, votes in pairs(f.votes) do
            votes[id] = nil
        end
    end
end

--- Takes the fights' HUD off their players and stops the zones flashing as the resource stops.
function M.stop()
    for _, f in ipairs(fights) do
        for _, player in pairs(f.watchers) do
            clear_hud(player)
        end
        turf.flash(f.zone.id, nil)
    end
end

dlmp.add_event_handler("player_death", dlmp.root, function(player, killer, weapon)
    local gang = members.gang(player)
    local f = gang and of_gang[gang]
    if not f or f.phase == "finale" then
        return
    end
    local by = killer and members.gang(killer)
    local side = by and by ~= gang and side_of(f, by)
    if side then
        local own = fighter(f, killer, by)
        own.stats.kills = own.stats.kills + 1
        if inside(f, player) then
            fighter(f, player, gang)
        end
        local counts = f.kind == "kills" and f.phase == "capture" and left_ms(f) > 0
        if counts and (inside(f, killer) or inside(f, player)) then
            f.kills[side] = f.kills[side] + 1
            refresh_hud(f, false)
            ctx.changed()
        end
    end
    local entry = f.players[player:id()]
    if entry then
        entry.stats.deaths = entry.stats.deaths + 1
    end
    each_member(f, function(other)
        dlmp.add_kill_feed(other, { killer = killer, victim = player, cause = weapon })
    end)
end)

dlmp.add_event_handler("player_spawn", dlmp.root, function(player)
    local gang = members.gang(player)
    local f = gang and of_gang[gang]
    if f and f.watchers[player:id()] and f.phase ~= "finale" then
        show_countdown(f, player)
    end
end)

return M
