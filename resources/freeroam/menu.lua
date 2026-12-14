-- The Freeroam menu, which the coordinator's Menu key opens anywhere in Freeroam: the garage, the activities, the cities,
-- the records, the help and the way to another mode. It is the resource's HUD page (`ui/hud.html`), which every client
-- has loaded already, so `dlmp.focus_hud` opens it without a page load. The operator picks the featured city with the
-- console command `featured <ls|sf|lv>`.

local report = require("util").report
local mode = require("mode")
local spawn = require("spawn")
local activity = require("activity")
local garage = require("garage")
local route = require("route")
local heist = require("heist")
local store = require("store")
local score = require("score")

local M = {}

local modes = dlmp.import("modes")

local SECTIONS = { garage = true, activities = true, cities = true, records = true, help = true }

local HELP = {
    "The Menu key opens this menu anywhere in Freeroam.",
    "Garage: a vehicle of your own in the featured city. You own one at a time; take another to replace it.",
    "Time trial: drive the city's route against the clock, any time.",
    "Group race: everyone drives the same car. Sign-ups close 30 seconds after the first racer joins; at least two racers are needed. Keep playing while you wait.",
    "Intercept: now and then a marked van appears. Drive it through the checkpoints, or destroy it to stop the delivery.",
    "Heist: enter the yard, grab the bag, and deliver it to the marked drop-off within 90 seconds. You play it alone, in a world of your own.",
    "Cities: where you respawn. /city explores the others too.",
    "Hold P for the score of the session. Best times, wins and completions stay with your profile.",
}

-- player id -> { view, section, notice, records, live }: the menu that has the player's input.
local menus = {}

-- How often an open menu checks the parts that change under it: the group race and the player's activity.
local LIVE_POLL_MS = 500

local function race_of(player)
    local lobby = route.lobby()
    return {
        joined = route.in_lobby(player),
        waiting = lobby and lobby.count or 0,
        city = lobby and lobby.city.name,
        running = route.racing(),
    }
end

local function live_key(player)
    local race = race_of(player)
    return string.format(
        "%s|%s|%d|%s|%s",
        tostring(race.joined),
        tostring(race.running),
        race.waiting,
        race.city or "",
        activity.of(player) or ""
    )
end

local function snapshot(player, menu)
    local city = spawn.featured()
    local vehicles = {}
    for i, entry in ipairs(garage.MODELS) do
        vehicles[i] = { model = entry.model, name = entry.name }
    end
    local cities = {}
    for i, entry in ipairs(spawn.CITIES) do
        cities[i] = { id = entry.id, name = entry.name }
    end
    return {
        section = menu.section,
        notice = menu.notice,
        featured = city.id,
        city = spawn.city_of(player).id,
        cities = cities,
        vehicles = vehicles,
        model = garage.model_of(player),
        activity = activity.of(player),
        race = race_of(player),
        records = menu.records,
        help = HELP,
    }
end

-- Sends the player's menu its state. Returns true, or nil and the error.
local function push(player)
    local menu = menus[player:id()]
    if not menu or not menu.view:is_open() then
        return true
    end
    local key = live_key(player)
    local ok, err = menu.view:send("menu", snapshot(player, menu))
    if ok then
        -- Only a snapshot that left counts: after a refused one the poll sends again.
        menu.live = key
    else
        print("freeroam: cannot update the menu: " .. tostring(err))
    end
    return ok, err
end

-- The records come from the storage later: the menu shows them once they arrive, if it is still the same menu.
local function load_records(player, menu)
    local city = spawn.featured()
    local same = store.same(player)
    local function still()
        local who = same()
        return who and menus[who:id()] == menu and who or nil
    end
    store.top(city.id, function(rows)
        if not still() then
            return
        end
        store.stats(player, function(stats)
            local who = still()
            if not who then
                return
            end
            local list = {}
            for i, row in ipairs(rows or {}) do
                list[i] = { name = row.name, time = score.format_time(row.best_ms) }
            end
            local best = store.best(who, city.id)
            menu.records = {
                city = city.name,
                rows = list,
                failed = rows == nil,
                best = best and score.format_time(best),
                wins = stats and stats.wins,
                completions = stats and stats.completions,
            }
            push(who)
        end)
    end)
end

local function take_vehicle(player, model)
    local city = spawn.featured()
    activity.leave(player, "moved")
    local points = spawn.vehicle_points(city)
    local entry, err = garage.take(player, model, points[math.random(#points)])
    if not entry then
        return nil, err
    end
    spawn.set_city(player, city)
    player:send_message(entry.name .. ": yours until you take another one.")
    return true
end

-- Runs an item of the menu. Returns true when it is done and the menu closes, or nil and why it cannot run.
local function run(player, name, args)
    if name == "take" then
        local model = math.tointeger(args.model)
        for _, entry in ipairs(garage.MODELS) do
            if entry.model == model then
                return take_vehicle(player, model)
            end
        end
        return nil, "this vehicle is not in the garage"
    elseif name == "trial" then
        return route.trial(player)
    elseif name == "race" then
        -- The page asks to join or to leave: a toggle from a stale page could join the next race instead.
        if args.join == route.in_lobby(player) then
            return nil, args.join and "you are in the group race already" or "you are not in the group race"
        end
        local result, err = route.toggle_race(player)
        if result == "joined" then
            player:send_message("You're signed up for the group race. Keep playing while you wait.")
        elseif result == "left" then
            player:send_message("You left the group race.")
        end
        return result ~= nil, err
    elseif name == "heist" then
        return heist.start(player, function(who)
            report(who, spawn.to_city(who, spawn.featured()))
        end)
    elseif name == "city" then
        local city = args.city == "random" and spawn.CITIES[math.random(#spawn.CITIES)] or spawn.city(args.city)
        if not city then
            return nil, "no such city"
        end
        return spawn.go(player, city)
    end
end

local ACTIONS = {
    section = { name = { type = "string", max_len = 16 } },
    take = { model = { type = "integer" } },
    trial = {},
    race = { join = { type = "boolean" } },
    heist = {},
    city = { city = { type = "string", max_len = 8 } },
    mode = {},
    close = {},
}

--- Opens the menu for a player Freeroam holds, on `section` (`garage` by default), or turns the open one to it.
function M.open(player, section)
    local id = player:id()
    section = SECTIONS[section] and section or "garage"
    local menu = menus[id]
    if menu and menu.view:is_open() then
        menu.section, menu.notice = section, nil
        push(player)
        return true
    end
    menu = { section = section }
    -- The view layer: the radar, the HUD widgets and the chat would cover the menu in its place among the HUD pages.
    local view, err = dlmp.focus_hud(player, { input = "full", actions = ACTIONS, layer = "view" }, {
        on_action = function(v, name, args)
            local who = v:player()
            if not who or menus[id] ~= menu or not mode.has(who) then
                return
            end
            if name == "section" then
                if SECTIONS[args.name] then
                    menu.section, menu.notice = args.name, nil
                end
                return
            elseif name == "close" then
                M.close(who)
                return
            elseif name == "mode" then
                -- The mode page takes the input from the menu, which then hears `replaced`.
                if modes.choose(id) then
                    menus[id] = nil
                else
                    menu.notice = "the mode page cannot open now"
                    push(who)
                end
                return
            end
            local ok, reason = run(who, name, args)
            if ok then
                M.close(who)
            else
                menu.notice = reason and tostring(reason) or "this cannot run now"
                push(who)
            end
        end,
        on_close = function(v, reason)
            if menus[id] == menu then
                menus[id] = nil
            end
            local who = v:player()
            if who and reason ~= "replaced" then
                who:send_message("The Freeroam menu did not load (" .. reason .. ").")
            end
        end,
    })
    if not view then
        report(player, nil, err)
        return false
    end
    menu.view = view
    menus[id] = menu
    local sent, send_err = push(player)
    if not sent then
        M.close(player)
        report(player, nil, send_err)
        return false
    end
    load_records(player, menu)
    return true
end

--- Takes the input back from the player's menu, if it has one open.
function M.close(player)
    local menu = menus[player:id()]
    menus[player:id()] = nil
    if menu and menu.view:is_open() then
        menu.view:close()
    end
end

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    menus[player:id()] = nil
end)

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    dlmp.set_timer(LIVE_POLL_MS, 0, function()
        for id, menu in pairs(menus) do
            local player = dlmp.get_player(id)
            if player and menu.live ~= live_key(player) then
                push(player)
            end
        end
    end)
end)

-- /city with no city opens the menu on the cities.
dlmp.add_command_handler("city", function(player, id)
    if not mode.has(player) then
        return true
    end
    local city = spawn.city(id)
    if city then
        report(player, spawn.go(player, city))
    elseif id then
        player:send_message("usage: /city [ls|sf|lv]")
    else
        M.open(player, "cities")
    end
    return true
end)

dlmp.add_console_command("featured", function(id)
    local city = spawn.city(id)
    if not city then
        print("usage: featured <ls|sf|lv>")
        return
    end
    spawn.set_featured(city)
    print("featured: " .. city.name)
end)

return M
