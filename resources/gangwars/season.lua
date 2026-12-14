-- The season: its number and end, each gang's points, treasury and arsenal price, and the result of the season before.
-- A fight that ends records its outcome here; the season ends at its deadline (Monday 00:00 Moscow time), as soon as
-- one gang holds every zone but the other gangs' houses, or by the operator's command. The fights under way finish first and count.

local gangs = require("gangs")
local turf = require("turf")
local store = require("store")

local M = {}

local DAY = 86400
local OFFSET_MIN = 180 -- the deadline is midnight at UTC+3
local SHORTEST = 3 * DAY -- a season that would be shorter runs on to the Monday after
local CHECK_MS = 10000
-- The last fight's results and a new rank stay on screen this long before the season's end replaces them.
local RESULTS_MS = 8000
local BATCH = 256 -- the most statements one transaction takes

local POINTS = { capture = 3, defense = 1 }
local SHARE = 100 -- each side of a fight that ends
local PAY = { capture = 150, defense = 100 }
local BEHIND = 25 -- for each zone the gang holds fewer than the other gang of the fight
local CAP = 2000
local ARSENAL = 200
local ARSENAL_STEP = 100 -- on top, for each fight in a row the gang bought it in

local LOAD = "SELECT number, ends_at, last_result FROM season WHERE id = 1"
local LOAD_GANGS = "SELECT gang, points, treasury, arsenal_run FROM gang_season"
local CREATE = "INSERT INTO season (id, number, ends_at) VALUES (1, ?, ?)"
local SAVE_GANG = [[
INSERT INTO gang_season (gang, points, treasury, arsenal_run) VALUES (?, ?, ?, ?)
ON CONFLICT (gang) DO UPDATE SET points = excluded.points, treasury = excluded.treasury,
    arsenal_run = excluded.arsenal_run
]]
local NEXT = "UPDATE season SET number = ?, ends_at = ?, last_result = ? WHERE id = 1"

-- { number, ends_at, last, gangs = { [id] = { points, treasury, run } } } once the storage answered
local state
local ending -- true while the season waits for the fight under way, then its results, to end
-- { busy() -> boolean, ready(), closed({ number, text }) }
local hooks

--- The deadline of a season that starts at `now`: the next Monday 00:00 at UTC+3 at least three days on.
function M.deadline(now)
    local today = assert(dlmp.date(now, OFFSET_MIN))
    -- Monday is weekday 1, so the next one is 8 - weekday days on: a week on when today is a Monday. The days go on
    -- top of today's midnight, as dlmp.time refuses a Monday past the year 9999.
    local midnight = assert(dlmp.time({ year = today.year, month = today.month, day = today.day }, OFFSET_MIN))
    local ends = midnight + (8 - today.weekday) * DAY
    if ends - now < SHORTEST then
        ends = ends + 7 * DAY
    end
    return ends
end

local function blank()
    local list = {}
    for _, gang in ipairs(gangs.season()) do
        list[gang.id] = { points = 0, treasury = 0, run = 0 }
    end
    return list
end

-- Stores the statements in order; a fight of many signed-in players takes more than one transaction for its players'
-- results, which come after the zone and the gangs.
local function run(statements, what)
    for first = 1, #statements, BATCH do
        local batch = table.move(statements, first, math.min(first + BATCH - 1, #statements), 1, {})
        local ok, err = dlmp.db.transaction(batch, function(done, tx_err)
            if not done then
                print(string.format("gangwars: cannot %s: %s", what, tostring(tx_err)))
            end
        end)
        if not ok then
            print(string.format("gangwars: cannot %s: %s", what, tostring(err)))
        end
    end
end

-- The gang that holds every zone but the other gangs' houses, or nil.
local function master()
    for _, gang in ipairs(gangs.season()) do
        if turf.whole(gang.id) then
            return gang
        end
    end
end

-- The winner of the season, or nil for a draw: the gang that holds every zone it can, else the one with the most points,
-- else the one with the most zones among those.
local function winner()
    local gang = master()
    if gang then
        return gang
    end
    local held = turf.held()
    local best, tied
    for _, other in ipairs(gangs.season()) do
        local entry = state.gangs[other.id]
        local key = { entry.points, held[other.id] or 0 }
        if not best or key[1] > best.key[1] or (key[1] == best.key[1] and key[2] > best.key[2]) then
            best, tied = { gang = other, key = key }, false
        elseif key[1] == best.key[1] and key[2] == best.key[2] then
            tied = true
        end
    end
    return not tied and best.gang or nil
end

local function close_now()
    ending = nil
    local gang = winner()
    local text
    if gang then
        text = string.format("%s with %d points", gang.name, state.gangs[gang.id].points)
    else
        local top = 0
        for _, entry in pairs(state.gangs) do
            top = math.max(top, entry.points)
        end
        text = string.format("a draw at %d points", top)
    end
    local number = state.number
    state = { number = number + 1, ends_at = M.deadline(dlmp.unix_time()), last = text, gangs = blank() }
    run({
        store.CLEAR,
        { "DELETE FROM members" },
        { "DELETE FROM gang_season" },
        { NEXT, { state.number, state.ends_at, text } },
    }, "start the next season")
    turf.reset()
    hooks.closed({ number = number, text = text })
end

--- Ends the season now, or after the fight under way and its results.
function M.close()
    if not state or ending then
        return
    end
    if hooks.busy() then
        ending = true
    else
        close_now()
    end
end

--- Ends the season that waited for its last fight once the results have shown; the caller runs it once a fight is over.
function M.after_fight()
    -- The deadline may have passed after the last check, while the fight finished.
    if (ending or dlmp.unix_time() >= state.ends_at) and not hooks.busy() then
        ending = true
        dlmp.set_timer(RESULTS_MS, 1, close_now)
    end
end

--- Whether fights may start: the season is loaded, its deadline has not passed, and it does not wait to end.
function M.ready()
    return state ~= nil and not ending and dlmp.unix_time() < state.ends_at
end

--- What the arsenal costs the gang now.
function M.arsenal_price(gang)
    return ARSENAL + ARSENAL_STEP * state.gangs[gang].run
end

--- The gang's treasury.
function M.treasury(gang)
    return state.gangs[gang].treasury
end

--- Buys the arsenal for the gang's side of a fight. Returns the price paid, or nil and the reason.
function M.buy_arsenal(gang)
    local price = M.arsenal_price(gang)
    local entry = state.gangs[gang]
    if entry.treasury < price then
        return nil, string.format("The treasury has $%d of the arsenal's $%d.", entry.treasury, price)
    end
    entry.treasury = entry.treasury - price
    return price
end

--- Pays back what a gang paid for the arsenal of a fight that was called off.
function M.refund(gang, price)
    local entry = state.gangs[gang]
    entry.treasury = math.min(CAP, entry.treasury + price)
end

--- Records a fight that ended: `fight` is `{ outcome, attacker, defender, zone, bought = { [gang] = price } }`, the
--- zone's new holder already set; `extra` holds statements of the same fight to store with it (the players' results).
--- Pays the gangs, counts the points and ends the season once one gang holds every zone it can.
function M.record(fight, extra)
    local won = fight.outcome == "capture" and fight.attacker or fight.defender
    local entry = state.gangs[won]
    entry.points = entry.points + (fight.outcome == "capture" and POINTS.capture or POINTS.defense)
    entry.treasury = entry.treasury + (fight.outcome == "capture" and PAY.capture or PAY.defense)
    local held = turf.held()
    local statements = {}
    if fight.outcome == "capture" then
        statements[1] = store.set(fight.zone, fight.attacker)
    end
    for _, gang in ipairs({ fight.attacker, fight.defender }) do
        local own = state.gangs[gang]
        local other = gang == fight.attacker and fight.defender or fight.attacker
        local behind = (held[other] or 0) - (held[gang] or 0)
        own.treasury = math.min(CAP, own.treasury + SHARE + BEHIND * math.max(0, behind))
        own.run = fight.bought[gang] and own.run + 1 or 0
        statements[#statements + 1] = { SAVE_GANG, { gang, own.points, own.treasury, own.run } }
    end
    for _, statement in ipairs(extra) do
        statements[#statements + 1] = statement
    end
    run(statements, "store the fight for " .. fight.zone)
    if fight.outcome == "capture" and master() then
        M.close()
    end
end

--- The season as the screens and the `season` export show it: `{ number, ends_at, left, last, gangs = { [id] = {
--- points, treasury, arsenal } } }`, or nil before the storage answered.
function M.info()
    if not state then
        return nil
    end
    local list = {}
    for id, entry in pairs(state.gangs) do
        list[id] = { points = entry.points, treasury = entry.treasury, arsenal = M.arsenal_price(id) }
    end
    return {
        number = state.number,
        ends_at = state.ends_at,
        left = math.max(0, state.ends_at - dlmp.unix_time()),
        last = state.last,
        gangs = list,
    }
end

local function load()
    local rows, err = dlmp.db.query_await(LOAD)
    if not rows then
        print("gangwars: cannot read the season: " .. tostring(err))
        return
    end
    local loaded = { gangs = blank() }
    if rows[1] then
        loaded.number, loaded.ends_at, loaded.last = rows[1].number, rows[1].ends_at, rows[1].last_result
    else
        loaded.number, loaded.ends_at = 1, M.deadline(dlmp.unix_time())
        local ok, create_err = dlmp.db.exec_await(CREATE, { loaded.number, loaded.ends_at })
        if not ok then
            print("gangwars: cannot start the first season: " .. tostring(create_err))
            return
        end
    end
    local list
    list, err = dlmp.db.query_await(LOAD_GANGS)
    if not list then
        print("gangwars: cannot read the gangs' season: " .. tostring(err))
        return
    end
    for _, row in ipairs(list) do
        if loaded.gangs[row.gang] then
            loaded.gangs[row.gang] = { points = row.points, treasury = row.treasury, run = row.arsenal_run }
        end
    end
    state = loaded
    -- A restart may come between the fight that took the last zone and the season's end.
    if dlmp.unix_time() >= state.ends_at or master() then
        close_now()
    end
    hooks.ready()
end

--- Loads the season and watches its deadline. `busy()` says whether a fight runs, `ready()` follows the load, and
--- `closed({ number, text })` follows the end of a season, `text` being its result.
function M.init(callbacks)
    hooks = callbacks
    dlmp.async(load)
    dlmp.set_timer(CHECK_MS, 0, function()
        if state and dlmp.unix_time() >= state.ends_at then
            M.close()
        end
    end)
end

return M
