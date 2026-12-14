-- The score of the session in Freeroam: kills and deaths on the status lines, the kill feed, and the score table held
-- on a key with the points and best route times the activities award. Only what happens in Freeroam counts, and only
-- its players see it. Nothing here outlives the connection; `store.lua` keeps the records.

local util = require("util")
local mode = require("mode")
local report = util.report

local M = {}

-- By player id: reset on connect and dropped on disconnect (ids are reused).
local kills = {}
local deaths = {}
local points = {}
local best_ms = {}
local total_kills = 0

--- `m:ss.mmm` for a time in milliseconds.
function M.format_time(ms)
    return string.format("%d:%02d.%03d", ms // 60000, ms // 1000 % 60, ms % 1000)
end

--- Adds session points to the player.
function M.add_points(player, amount)
    points[player:id()] = (points[player:id()] or 0) + amount
end

--- Notes a route time; the table shows the player's best of the session.
function M.add_time(player, ms)
    local best = best_ms[player:id()]
    if not best or ms < best then
        best_ms[player:id()] = ms
    end
end

-- The personal status line, and the total of Freeroam above it.
local function show_score(player)
    local id = player:id()
    dlmp.set_status_line(player, 2, { label = "You", text = string.format("%d / %d", kills[id] or 0, deaths[id] or 0) })
end

local function show_total(player)
    dlmp.set_status_line(player, 1, { label = "Total kills", text = tostring(total_kills) })
end

--- Shows the score lines to a player that entered Freeroam.
function M.show(player)
    show_total(player)
    show_score(player)
end

-- By player id: true while Freeroam shows the player the score table, held on a key. The player's table is hidden only
-- then: another mode may show its own.
local score_holders = {}

local function hide_score(player)
    if score_holders[player:id()] then
        score_holders[player:id()] = nil
        dlmp.hide_table(player)
    end
end

--- Takes the score lines and the table off a player that leaves Freeroam.
function M.hide(player)
    dlmp.clear_status_line(player, 1)
    dlmp.clear_status_line(player, 2)
    hide_score(player)
end

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    dlmp.register_action("freeroam_score", "Freeroam: score (hold)", "P")
end)

dlmp.add_event_handler("player_connect", dlmp.root, function(player)
    local id = player:id()
    kills[id], deaths[id], points[id], best_ms[id] = 0, 0, 0, nil
end)

-- The killer is nil for an unattributed death, e.g. a fall.
dlmp.add_event_handler("player_death", dlmp.root, function(player, killer, weapon)
    if not mode.has(player) then
        return
    end
    local id = player:id()
    deaths[id] = (deaths[id] or 0) + 1
    show_score(player)
    local members = mode.players()
    for _, member in ipairs(members) do
        dlmp.add_kill_feed(member, { killer = killer, victim = player, cause = weapon })
    end
    if killer and mode.has(killer) then
        local kid = killer:id()
        kills[kid] = (kills[kid] or 0) + 1
        total_kills = total_kills + 1
        for _, member in ipairs(members) do
            show_total(member)
        end
        show_score(killer)
        killer:send_message(string.format("You killed %s (weapon %d)", player:name(), weapon))
        player:send_message(string.format("Killed by %s", killer:name()))
    end
end)

local function score_rows()
    local rows = {}
    for _, player in ipairs(mode.players()) do
        local id = player:id()
        rows[#rows + 1] = {
            { text = player:name(), color = player:health() < 30 and 0xFF6060 or nil },
            kills[id] or 0,
            deaths[id] or 0,
            points[id] or 0,
            best_ms[id] and M.format_time(best_ms[id]) or "-",
        }
    end
    table.sort(rows, function(a, b)
        return a[4] > b[4]
    end)
    return rows
end
local function score_spec(extra)
    local spec = {
        title = "Score",
        columns = {
            "Name",
            { title = "Kills", align = "right" },
            { title = "Deaths", align = "right" },
            { title = "Points", align = "right" },
            { title = "Best route", align = "right" },
        },
        rows = score_rows(),
    }
    for key, value in pairs(extra or {}) do
        spec[key] = value
    end
    return spec
end

-- Held on a key: a passive table that follows the game until the key comes up.
dlmp.add_event_handler("player_action", dlmp.root, function(player, name, pressed)
    if name ~= "freeroam_score" then
        return
    end
    if not pressed then
        hide_score(player)
    elseif mode.has(player) then
        local ok, err = dlmp.show_table(player, score_spec())
        report(player, ok, err)
        score_holders[player:id()] = ok or nil
    end
end)

-- An open table follows the game; the selection and the scroll stay on the client.
dlmp.set_timer(1000, 0, function()
    for id in pairs(score_holders) do
        local player = dlmp.get_player(id)
        if player then
            dlmp.update_table(player, score_spec())
        end
    end
end)

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    local id = player:id()
    kills[id], deaths[id], points[id], best_ms[id] = nil, nil, nil, nil
    score_holders[id] = nil
end)

return M
