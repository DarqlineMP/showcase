local FIGHT_MS = 5 * 60 * 1000
local PAUSE_MS = 120000
local DAY = 86400
local GROVE_EXIT = { 2496.05, -1692.73 }
local BALLAS_EXIT = { 318.57, 1115.21 }
-- Ballas 15 touches Grove 02 from the north; Ballas 16, east of it, touches Grove 01 and Grove 03.
local BALLAS_15 = { 2160.0, -1424.0, 25.0 }
local NORTH_OF_15 = { 2160.0, -1330.0, 25.0 } -- a Ballas zone north of it
local BALLAS_16 = { 2305.0, -1424.0, 25.0 }
local GROVE_01 = { 2450.0, -1424.0, 25.0 } -- east of Ballas 16

local function pickup_near(p, x, y)
    local best, best_d
    for _, pickup in ipairs(p:pickups()) do
        local d = (pickup.x - x) ^ 2 + (pickup.y - y) ^ 2
        if not best_d or d < best_d then
            best, best_d = pickup, d
        end
    end
    assert(best and best_d < 4, "no pickup near the point")
    return best.id
end

local function in_house(w, name, gang)
    local p = w:join(name)
    w:advance(200)
    p:view_action("choose", { mode = "gangwars" })
    w:advance(200)
    p:view_action("pick", { gang = gang })
    w:advance(200)
    return p
end

local function outside(w, p, exit)
    p:pickup(pickup_near(p, exit[1], exit[2]))
    w:advance(200)
end

local function walk(p, place)
    p:walk_to(place[1], place[2], place[3])
end

-- Opens the player's gang screen with the Menu key.
local function gang_screen(w, p)
    p:press("menu")
    w:advance(200)
    p:release("menu")
    w:advance(50)
    return p:view().topics.gang
end

local function fight(w)
    return w:call("gangwars", "fight", "grove")
end

-- Runs the clock until Grove's fight reaches `phase`.
local function until_phase(w, phase)
    for _ = 1, 4000 do
        local state = fight(w)
        if state and state.phase == phase then
            return
        end
        w:advance(100)
    end
    error("the fight never reached " .. phase)
end

-- Starts the capture of the zone the player stands in and runs out its announcement.
local function start(w, p)
    gang_screen(w, p)
    p:view_action("capture", { kind = "hold" })
    w:advance(200)
    assert(fight(w), "the capture started")
end

-- The attacker stands in the zone until the bar fills; the fight ends.
local function capture(w)
    until_phase(w, "finale")
    w:advance(5500)
end

local function season(w)
    return w:call("gangwars", "season_info")
end

local function now(w)
    local info = season(w)
    return info.ends_at - info.left
end

-- The first fight of a season: Carl of Grove starts the capture of Ballas 15, and the announcement runs out. Kane of
-- the Ballas waits in his house, or with `there` comes to the zone during the announcement, which makes him a fighter,
-- and leaves it again.
local function first_fight(w, there)
    local carl, kane = in_house(w, "Carl", "grove"), in_house(w, "Kane", "ballas")
    outside(w, carl, GROVE_EXIT)
    walk(carl, BALLAS_15)
    start(w, carl)
    if there then
        outside(w, kane, BALLAS_EXIT)
        walk(kane, BALLAS_15)
        walk(kane, NORTH_OF_15)
    end
    until_phase(w, "capture")
    return carl, kane
end

test("a season starts with its number and a deadline on a Monday at 00:00 Moscow time", function(w)
    local info = season(w)
    assert_eq(info.number, 1)
    assert_eq(info.last, nil)
    local local_time = info.ends_at + 3 * 3600
    assert_eq(local_time % DAY, 0, "midnight at UTC+3")
    assert_eq((local_time // DAY + 3) % 7, 0, "a Monday")
    assert(info.left >= 3 * DAY and info.left <= 10 * DAY, "three to ten days to go")
    for _, gang in ipairs({ "grove", "ballas", "vagos", "aztec" }) do
        assert_eq(info.gangs[gang].points, 0, gang)
        assert_eq(info.gangs[gang].treasury, 0, gang)
        assert_eq(info.gangs[gang].arsenal, 200, gang)
    end
end)

test("a fight that ends pays the gangs, counts for the season and adds to the fighters' results", function(w)
    local carl, kane = first_fight(w, true)
    capture(w)
    local info = season(w)
    assert_eq(info.gangs.grove.points, 3, "a capture gives 3 points")
    assert_eq(info.gangs.grove.treasury, 250, "100 for the fight and 150 for the capture")
    assert_eq(info.gangs.ballas.points, 0)
    assert_eq(info.gangs.ballas.treasury, 150, "100 for the fight and 25 for each of the 2 zones it holds fewer")
    assert_eq(info.gangs.vagos.treasury, 0, "a gang out of the fight gets nothing")
    local results = carl:view().topics.results
    assert(results.reputation >= 15 + 9, "5 for the fight, 10 for the win and 1 for each 10 seconds in the zone")
    assert_eq(kane:view().topics.results.reputation, 5, "a defender that came and left gets the fight's 5")
    local screen = gang_screen(w, carl)
    assert_eq(screen.stats.fights, 1)
    assert_eq(screen.stats.wins, 1)
    assert_eq(screen.stats.reputation, results.reputation)
    assert_eq(screen.rank, "Rookie")
    assert_eq(screen.next_rank.name, "Soldier")
    assert_eq(screen.gangs[1].points, 3)
    assert_eq(screen.gangs[1].zones, 19)
    assert_eq(gang_screen(w, kane).stats.losses, 1)
end)

test(
    "both gangs vote for the arsenal during the announcement, and a gang buys it when its treasury has the price",
    function(w)
        local carl, kane = first_fight(w)
        capture(w)
        w:advance(PAUSE_MS)
        walk(carl, BALLAS_16)
        start(w, carl)
        local support = gang_screen(w, carl).capture.support
        assert_eq(support.price, 200)
        assert_eq(support.treasury, 250)
        carl:view_action("support", { choice = "arsenal" })
        w:advance(200)
        assert_eq(carl:view().topics.gang.capture.support.arsenal, 1)
        assert_eq(carl:view().topics.gang.capture.support.mine, "arsenal")
        assert_eq(gang_screen(w, kane).capture.support.treasury, 150, "the defense votes from its house")
        kane:view_action("support", { choice = "arsenal" })
        walk(carl, GROVE_01)
        until_phase(w, "capture")
        assert_eq(carl:last_message(), "Your gang bought the arsenal for $200: armor at your Burrito.")
        assert_eq(kane:last_message(), "The treasury has $150 of the arsenal's $200.")
        local state = fight(w)
        assert_eq(state.support.grove, true)
        assert_eq(state.support.ballas, nil)
        assert_eq(season(w).gangs.grove.treasury, 50)
        w:advance(FIGHT_MS + 500)
        w:advance(5500)
        local info = season(w)
        assert_eq(info.gangs.ballas.points, 1, "a defense gives 1 point")
        assert_eq(
            info.gangs.ballas.treasury,
            400,
            "150, 100 for the fight, 100 for the defense and 25 for each of 2 zones"
        )
        assert_eq(info.gangs.grove.treasury, 150, "50 left and 100 for the fight")
        assert_eq(info.gangs.grove.arsenal, 300, "the arsenal costs 100 more for each fight in a row it was bought")
        assert_eq(info.gangs.ballas.arsenal, 200)
    end
)

test("an arsenal vote leaves with its voter", function(w)
    local carl = first_fight(w)
    capture(w)
    w:advance(PAUSE_MS)
    local sweet = in_house(w, "Sweet", "grove")
    walk(carl, BALLAS_16)
    start(w, carl)
    gang_screen(w, sweet)
    sweet:view_action("support", { choice = "arsenal" })
    w:advance(200)
    assert_eq(gang_screen(w, carl).capture.support.arsenal, 1)
    sweet:leave()
    w:advance(200)
    until_phase(w, "capture")
    assert_eq(fight(w).support.grove, nil, "nobody left voted for the arsenal")
    assert_eq(season(w).gangs.grove.treasury, 250)
end)

test("a switch to another gang waits a day from the last pick", function(w)
    local carl = in_house(w, "Carl", "grove")
    local start_time = now(w)
    w:set_unix_time(start_time)
    gang_screen(w, carl)
    carl:view_action("change_gang")
    w:advance(200)
    local ballas = carl:view().topics.choose.gangs[2]
    assert_eq(ballas.available, false)
    assert_eq(ballas.reason, "You can switch gangs in 1 d 0 h.")
    w:set_unix_time(start_time + DAY - 30 * 60)
    gang_screen(w, carl)
    carl:view_action("change_gang")
    w:advance(200)
    assert_eq(carl:view().topics.choose.gangs[2].reason, "You can switch gangs in 30 min.")
    w:set_unix_time(start_time + DAY)
    gang_screen(w, carl)
    carl:view_action("change_gang")
    w:advance(200)
    assert(carl:view().topics.choose.gangs[2].available)
    carl:view_action("pick", { gang = "ballas" })
    w:advance(200)
    assert_eq(w:call("gangwars", "gang_of", carl:id()), "ballas")
    assert_eq(carl:interior(), 5, "in the Ballas house")
end)

test("the season ends at its deadline: zones, treasuries and gangs start over, results stay", function(w)
    local carl, kane = first_fight(w)
    capture(w)
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "grove")
    w:set_unix_time(season(w).ends_at)
    w:advance(11000)
    local info = season(w)
    assert_eq(info.number, 2)
    assert_eq(info.last, "Grove Street Families with 3 points")
    assert_eq(info.gangs.grove.points, 0)
    assert_eq(info.gangs.grove.treasury, 0)
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "ballas", "the map's holders hold again")
    assert_eq(carl:view().entry, "ui/choose.html", "everybody picks a gang for the next season")
    assert_eq(carl:view().topics.choose.season.number, 2)
    assert_eq(w:call("gangwars", "gang_of", kane:id()), nil)
    carl:view_action("pick", { gang = "ballas" })
    w:advance(200)
    assert_eq(gang_screen(w, carl).stats.fights, 1, "the results outlive the season")
end)

test("the next season ends on the first Monday 00:00 Moscow time at least three days on", function(w)
    -- { the calendar at the season's end, the next deadline }; the season ends within 10 seconds of the first. The
    -- first season's deadline comes from the host's clock at start, so the cases lie past any real clock.
    local cases = {
        { 13570063200, 13570837200 }, -- Saturday 2400-01-08 01:00 -> Monday 2400-01-17, two days are too few
        { 13571096400, 13571442000 }, -- Thursday 2400-01-20 00:00 -> Monday 2400-01-24
        { 13574595600, 13575070800 }, -- Tuesday 2400-02-29 12:00 -> Monday 2400-03-06, from the leap day across the month's end
        { 253402117200, 253402462800 }, -- Thursday 9999-12-30 00:00 -> Monday 10000-01-03, past the calendar's last year
    }
    for number, case in ipairs(cases) do
        w:set_unix_time(case[1])
        w:advance(11000)
        local info = season(w)
        assert_eq(info.number, number + 1)
        assert_eq(info.ends_at, case[2])
    end
end)

test("a deadline during a fight waits for the fight and its results, and the fight counts", function(w)
    local carl = first_fight(w)
    w:set_unix_time(season(w).ends_at)
    w:advance(11000)
    assert_eq(season(w).number, 1, "the fight under way finishes first")
    capture(w)
    assert_eq(carl:view().entry, "ui/results.html")
    assert_eq(season(w).number, 1, "the results show first")
    w:advance(8200)
    local info = season(w)
    assert_eq(info.number, 2)
    assert_eq(info.last, "Grove Street Families with 3 points")
end)

test("a deadline in the last moments of a fight still lets its results show first", function(w)
    local carl = first_fight(w)
    until_phase(w, "finale")
    -- The deadline passes just before the finale ends, most likely after the season's last deadline check.
    w:advance(4800)
    w:set_unix_time(season(w).ends_at)
    for _ = 1, 10 do
        if not fight(w) then
            break
        end
        w:advance(100)
    end
    assert_eq(carl:view().entry, "ui/results.html")
    w:advance(7800)
    assert_eq(season(w).number, 1, "the season waits for the results")
    w:advance(400)
    assert_eq(season(w).number, 2)
end)

test("no capture starts after the deadline", function(w)
    local carl = in_house(w, "Carl", "grove")
    in_house(w, "Kane", "ballas")
    outside(w, carl, GROVE_EXIT)
    walk(carl, BALLAS_15)
    w:set_unix_time(season(w).ends_at)
    assert_eq(gang_screen(w, carl).capture.reason, "The season does not take fights now.")
    carl:view_action("capture", { kind = "hold" })
    w:advance(200)
    assert_eq(fight(w), nil)
    w:advance(10000)
    assert_eq(season(w).number, 2)
end)
