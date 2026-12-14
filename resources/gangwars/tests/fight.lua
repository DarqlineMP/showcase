local ANNOUNCE_MS = 60000
local CAPTURE_MS = 90000
local FIGHT_MS = 5 * 60 * 1000
local GROVE_EXIT = { 2496.05, -1692.73 }
local BALLAS_EXIT = { 318.57, 1115.21 }
local VAGOS_EXIT = { 2807.62, -1174.1 }
-- Ballas 15 touches Grove 02 from the north; Ballas 16, east of it, touches Grove 01 and Grove 03.
local GROVE_STREET = { 2470.0, -1700.0, 13.5 } -- in the zone of the Grove house
local BALLAS_15 = { 2160.0, -1424.0, 25.0 }
local OUT_OF_15 = { 2160.0, -1520.0, 20.0 } -- Grove 02, south of it
local EDGE_IN = { 2160.0, -1490.0, 20.0 } -- two seconds apart across the south side of Ballas 15
local EDGE_OUT = { 2160.0, -1503.0, 20.0 }
local BALLAS_16 = { 2305.0, -1424.0, 25.0 }
local BALLAS_05 = { 2450.0, -1132.0, 30.0 } -- touches the Vagos
local VAGOS_HOUSE = { 2741.0, -1569.0, 15.0 } -- in the zone of the Vagos house, which touches Grove 05

-- The pickup shown to the player nearest to x, y.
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

-- Out of the house door onto the gang's street.
local function outside(w, p, exit)
    p:pickup(pickup_near(p, exit[1], exit[2]))
    w:advance(200)
end

local function walk(p, place)
    p:walk_to(place[1], place[2], place[3])
end

-- The capture part of the player's gang screen, opened with the Menu key.
local function capture(w, p)
    p:press("menu")
    w:advance(200)
    p:release("menu")
    w:advance(50)
    return p:view().topics.gang.capture
end

local function start(w, p, kind)
    capture(w, p)
    p:view_action("capture", { kind = kind or "hold" })
    w:advance(200)
end

local function state(w)
    return w:call("gangwars", "fight", "grove")
end

-- Runs the clock until Grove's fight reaches `phase`.
local function until_phase(w, phase)
    for _ = 1, 4000 do
        local s = state(w)
        if s and s.phase == phase then
            return
        end
        w:advance(100)
    end
    error("the fight never reached " .. phase)
end

-- Carl of Grove in Ballas 15, Kane of the Ballas in his house.
local function at_ballas_15(w)
    local carl, kane = in_house(w, "Carl", "grove"), in_house(w, "Kane", "ballas")
    outside(w, carl, GROVE_EXIT)
    walk(carl, BALLAS_15)
    return carl, kane
end

test("the gang screen offers the capture only in a zone of another gang next to one of the player's", function(w)
    local carl = in_house(w, "Carl", "grove")
    outside(w, carl, GROVE_EXIT)
    walk(carl, GROVE_STREET)
    assert_eq(capture(w, carl).reason, "This zone is your gang's: stand in a zone of another gang next to yours.")
    walk(carl, BALLAS_15)
    assert_eq(capture(w, carl).reason, "Ballas have nobody in Gang Wars to defend this zone.")
    in_house(w, "Kane", "ballas")
    assert_eq(capture(w, carl).possible, true)
    walk(carl, BALLAS_05)
    assert_eq(capture(w, carl).reason, "Stand in a zone of another gang next to one of yours.")
end)

test("the zone of a gang's house cannot be attacked", function(w)
    local carl = in_house(w, "Carl", "grove")
    in_house(w, "Vic", "vagos")
    outside(w, carl, GROVE_EXIT)
    walk(carl, VAGOS_HOUSE)
    assert_eq(capture(w, carl).reason, "The zone of a gang's house cannot be attacked.")
end)

test("a capture is announced to both gangs, and the zone's bar starts after 60 seconds", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl)
    assert_eq(carl:view(), nil, "the gang screen closes on the start")
    local s = state(w)
    assert_eq(s.zone, "gz_ballas_15")
    assert_eq(s.attacker, "grove")
    assert_eq(s.defender, "ballas")
    assert_eq(s.phase, "announced")
    assert(s.left >= 59, "60 seconds to get there")
    assert_eq(capture(w, kane).fight.attacker, "Grove Street Families", "the defense sees it on its gang screen")
    w:advance(30000)
    assert_eq(state(w).progress, 0, "the bar waits for the announcement")
    w:advance(ANNOUNCE_MS - 30000)
    assert_eq(state(w).phase, "capture")
end)

test("the bar fills in 90 seconds to one attacker more, and the zone changes hands", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl)
    w:advance(ANNOUNCE_MS)
    w:advance(CAPTURE_MS / 2)
    assert_near(state(w).progress, 0.5, 0.05)
    w:advance(CAPTURE_MS / 2 + 500)
    assert_eq(state(w).phase, "finale")
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "grove")
    w:advance(5000)
    assert_eq(state(w), nil)
    assert_eq(carl:interior(), 0, "nobody is moved")
    local results = carl:view().topics.results
    assert_eq(results.title, "Grove Street Families took a Ballas zone")
    assert_eq(results.owner, "Grove Street Families")
    assert(results.players[1].hold >= 89, "the attack counts for the attacker")
    assert_eq(kane:view(), nil, "a member that stayed out of the zone is no fighter and gets no results")
end)

test("the defense gets there during the announcement, and even numbers stop the bar", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl)
    outside(w, kane, BALLAS_EXIT)
    walk(kane, BALLAS_15)
    assert_eq(state(w).phase, "announced", "the Ballas house is less than 60 seconds away on foot")
    w:advance(ANNOUNCE_MS)
    local s = state(w)
    assert_eq(s.phase, "capture")
    assert_eq(s.progress, 0, "one against one stands still")
    walk(kane, OUT_OF_15)
    w:advance(10000)
    assert(state(w).progress > 0.05, "the bar moves once the attacker is alone")
end)

test("the time running out leaves the zone to the defense unless an attacker holds on", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl)
    walk(carl, EDGE_OUT)
    until_phase(w, "capture")
    w:advance(FIGHT_MS - 3000)
    capture(w, kane)
    walk(carl, EDGE_IN)
    w:advance(2000)
    assert(state(w).overtime, "an attacker in the zone holds the time")
    assert_eq(kane:view().topics.gang.capture.fight.overtime, true, "an open gang screen follows the overtime")
    walk(carl, EDGE_OUT)
    w:advance(200)
    assert_eq(state(w).phase, "finale")
    assert_eq(kane:view().topics.gang.capture.fight.phase, "finale", "and the end of the fight")
    w:advance(5000)
    assert_eq(carl:view().topics.results.title, "Ballas held their zone")
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "ballas")
end)

test("after a fight its gangs wait 2 minutes, and its zone 10", function(w)
    local carl = at_ballas_15(w)
    start(w, carl)
    walk(carl, OUT_OF_15)
    w:advance(ANNOUNCE_MS + FIGHT_MS + 500)
    w:advance(5500)
    walk(carl, BALLAS_15)
    assert_eq(capture(w, carl).reason, "Your gang can start the next capture in 2 min.")
    w:advance(120000)
    assert_eq(capture(w, carl).reason, "This zone was fought over lately: it can be attacked in 8 min.")
    walk(carl, BALLAS_16)
    assert_eq(capture(w, carl).possible, true)
end)

test("a gang is in one fight at a time", function(w)
    local carl = at_ballas_15(w)
    start(w, carl)
    local vic = in_house(w, "Vic", "vagos")
    outside(w, vic, VAGOS_EXIT)
    walk(vic, BALLAS_05)
    assert_eq(capture(w, vic).reason, "Ballas are in a fight now.")
end)

test("the fight is off when the defending gang has nobody left in Gang Wars", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl)
    kane:leave()
    w:advance(500)
    assert_eq(state(w).phase, "finale")
    w:advance(5000)
    assert_eq(state(w), nil)
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "ballas")
    assert_eq(carl:view(), nil, "a fight called off shows no results")
    assert_eq(capture(w, carl).reason, "Ballas have nobody in Gang Wars to defend this zone.")
end)

test("the dead respawn in their house during a fight", function(w)
    local carl = at_ballas_15(w)
    start(w, carl)
    carl:die()
    w:advance(6000)
    assert(carl:is_alive())
    assert_eq(carl:interior(), 3, "back in the Grove house")
    assert(state(w), "the fight goes on")
end)

test("a dead member starts no capture from the gang screen it kept open", function(w)
    local carl = at_ballas_15(w)
    assert_eq(capture(w, carl).possible, true)
    carl:die()
    w:advance(200)
    carl:view_action("capture", { kind = "hold" })
    w:advance(200)
    assert_eq(state(w), nil)
    assert_eq(carl:last_message(), "Start the capture alive, standing in the zone.")
end)

test("a player that takes the id of a fighter who left fights on its own entry", function(w)
    local carl = at_ballas_15(w)
    local ryder = in_house(w, "Ryder", "grove")
    outside(w, ryder, GROVE_EXIT)
    walk(ryder, BALLAS_15)
    start(w, carl, "kills")
    w:advance(500)
    assert_eq(state(w).fighters, 2)
    local id = ryder:id()
    ryder:leave()
    w:advance(200)
    local sweet = in_house(w, "Sweet", "grove")
    assert_eq(sweet:id(), id, "the slot is taken again")
    outside(w, sweet, GROVE_EXIT)
    walk(sweet, BALLAS_15)
    until_phase(w, "finale")
    w:advance(5500)
    local names = {}
    for _, row in ipairs(sweet:view().topics.results.players) do
        names[row.name] = true
    end
    assert(names.Ryder and names.Sweet and names.Carl, "every fighter has a row")
end)

test("a member killed out of the zone it never stood in is no fighter", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl, "kills")
    w:advance(ANNOUNCE_MS)
    outside(w, kane, BALLAS_EXIT)
    local x, y, z = kane:position()
    walk(carl, { x, y, z })
    kane:die(carl)
    w:advance(200)
    local s = state(w)
    assert_eq(s.fighters, 1, "the killer alone")
    assert_eq(s.kills.attack, 0, "no kill in the zone")
    assert_eq(w:call("gangwars", "leave_warning", kane:id()), nil)
end)

-- Kane comes out of his house to Carl, wherever Carl stands, and dies by his hand.
local function killed_at(w, carl, kane, place)
    walk(carl, place)
    if kane:interior() ~= 0 then
        outside(w, kane, BALLAS_EXIT)
    end
    walk(kane, place)
    kane:die(carl)
    w:advance(6000)
end

test("a capture by kills runs its whole time and counts the kills in the zone", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl, "kills")
    w:advance(ANNOUNCE_MS)
    assert_eq(state(w).kind, "kills")
    for _ = 1, 5 do
        killed_at(w, carl, kane, BALLAS_15)
    end
    local s = state(w)
    assert_eq(s.kills.attack, 5)
    assert_eq(s.phase, "capture", "five kills do not end the fight")
    w:advance(s.left * 1000 + 500)
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "grove")
    w:advance(5000)
    local results = carl:view().topics.results
    assert_eq(results.title, "Grove Street Families took a Ballas zone")
    assert_eq(results.reason, "5 kills to 0")
end)

test("a capture by kills counts no kill out of the zone and leaves it to the defense without five", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl, "kills")
    w:advance(ANNOUNCE_MS)
    killed_at(w, carl, kane, OUT_OF_15)
    assert_eq(state(w).kills.attack, 0)
    walk(carl, BALLAS_15)
    w:advance(state(w).left * 1000 + 500)
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "ballas", "an attacker alone in the zone is no capture")
    w:advance(5000)
    assert_eq(
        carl:view().topics.results.reason,
        "0 kills to 0, the attackers needed at least 5 and more than the defenders"
    )
end)

test("leaving Gang Wars warns a fighter, not a member that stayed home", function(w)
    local carl, kane = at_ballas_15(w)
    start(w, carl)
    assert_eq(
        w:call("gangwars", "leave_warning", carl:id()),
        "You are in a fight: leaving Gang Wars takes you out of it."
    )
    assert_eq(w:call("gangwars", "leave_warning", kane:id()), nil)
end)
