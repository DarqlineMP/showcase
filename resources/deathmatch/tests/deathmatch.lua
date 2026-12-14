-- The deathmatch alone under the coordinator: no default mode runs, so a player the mode lets go gets the mode page.
local WORLD = 1000 -- the first world the coordinator gives, the deathmatch being the only mode here
local JAN_1 = 1798761600 -- 2027-01-01 00:00 UTC, within the trial
local JAN_31_LATE = 1801439980 -- 2027-01-31 23:59:40 UTC, the trial's last seconds
local FEB_1 = 1801440000 -- 2027-02-01 00:00 UTC, the trial is over

-- A player that picked the deathmatch on the page as it joined and has spawned.
local function join(w, name)
    local p = w:join(name)
    w:advance(200)
    p:view_action("choose", { mode = "deathmatch" })
    w:advance(1000)
    return p
end

-- Two players in the deathmatch next to each other, so that a kill counts.
local function pair(w)
    local carl, kane = join(w, "Carl"), join(w, "Kane")
    kane:walk_to(carl:position())
    return carl, kane
end

test("the page shows the deathmatch until the trial's last day", function(w)
    w:set_unix_time(JAN_1)
    local p = w:join("Carl")
    w:advance(200)
    local cards = p:view().topics.modes.cards
    assert_eq(#cards, 1)
    assert_eq(cards[1].id, "deathmatch")
    assert_eq(cards[1].ends, "Until January 31, 2027")
    assert_eq(cards[1].status, "First to 10 kills wins")
end)

test("a player that picks the deathmatch spawns armed on the street of the mode's world", function(w)
    w:set_unix_time(JAN_1)
    local p = join(w, "Carl")
    assert(p:is_spawned())
    assert_eq(p:view(), nil, "the page closed")
    assert_eq(p:virtual_world(), WORLD)
    assert_eq(p:interior(), 0)
    assert_eq(p:armor(), 50)
    assert_eq(w:call("deathmatch", "card").players, 1)
end)

test("a kill counts for the killer and the victim respawns in the mode's world", function(w)
    w:set_unix_time(JAN_1)
    local carl, kane = pair(w)
    kane:die(carl)
    assert(not kane:is_alive())
    assert_eq(w:call("deathmatch", "card").status, "Leader: Carl, 1 kills")
    assert_eq(w:call("deathmatch", "leave_warning", carl:id()), "Your 1 kills this round are lost if you leave.")
    assert_eq(w:call("deathmatch", "leave_warning", kane:id()), nil)
    w:advance(3500)
    assert(kane:is_alive(), "respawned after three seconds")
    assert_eq(kane:virtual_world(), WORLD)
    assert_eq(kane:armor(), 50)
end)

test("ten kills win the round and every count starts again", function(w)
    w:set_unix_time(JAN_1)
    local carl, kane = pair(w)
    for _ = 1, 9 do
        kane:die(carl)
        w:advance(3500)
        kane:walk_to(carl:position())
    end
    assert_eq(w:call("deathmatch", "card").status, "Leader: Carl, 9 kills")
    kane:die(carl)
    assert_eq(w:call("deathmatch", "card").status, "First to 10 kills wins")
    assert_eq(w:call("deathmatch", "leave_warning", carl:id()), nil)
end)

test("a player that quits leaves the mode", function(w)
    w:set_unix_time(JAN_1)
    local carl = join(w, "Carl")
    join(w, "Kane")
    carl:leave()
    w:advance(200)
    assert_eq(w:call("deathmatch", "card").players, 1)
end)

test("after the trial's last day the mode leaves the page and lets its players go", function(w)
    w:set_unix_time(JAN_31_LATE)
    local p = join(w, "Carl")
    w:advance(1100)
    assert_eq(p:view(), nil, "the last seconds of the trial still play")
    w:set_unix_time(FEB_1)
    w:advance(1100)
    local page = assert(p:view(), "with no default mode the player gets the page")
    assert_eq(#page.topics.modes.cards, 0)
    assert_eq(w:call("deathmatch", "card").players, 0, "the coordinator called the mode's leave")
end)

test("a mode past its end date is not offered", function(w)
    w:set_unix_time(FEB_1)
    local p = w:join("Carl")
    w:advance(200)
    assert_eq(#p:view().topics.modes.cards, 0)
    p:view_action("choose", { mode = "deathmatch" })
    w:advance(200)
    assert_eq(p:view().topics.modes.notice, "This mode is not available now.")
end)
