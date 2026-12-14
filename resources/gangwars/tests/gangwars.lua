local WORLD = 1000 -- the first world the coordinator gives, Gang Wars being the only mode here
local GROVE_EXIT = { 2496.05, -1692.73 }
local BALLAS_EXIT = { 318.57, 1115.21 }
local GROVE_STREET_DOOR = { 2495.49, -1691.12 }
local GROVE_ARMORY = { 2493.6, -1694.6, 1014.75 }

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

-- A player that picks Gang Wars on the mode page and sees the gang choice.
local function to_choice(w, name)
    local p = w:join(name)
    w:advance(200)
    p:view_action("choose", { mode = "gangwars" })
    w:advance(200)
    assert_eq(p:view().entry, "ui/choose.html")
    return p
end

local function gang_card(p, id)
    for _, gang in ipairs(p:view().topics.choose.gangs) do
        if gang.id == id then
            return gang
        end
    end
end

-- A player in a gang's house.
local function in_house(w, name, gang)
    local p = to_choice(w, name)
    p:view_action("pick", { gang = gang })
    w:advance(200)
    return p
end

test("the gang choice shows the season's gangs with their players", function(w)
    local p = to_choice(w, "Carl")
    local gangs = p:view().topics.choose.gangs
    assert_eq(#gangs, 4, "four gangs play the season")
    assert_eq(gangs[1].id, "grove")
    assert_eq(gangs[2].id, "ballas")
    assert_eq(gangs[3].id, "vagos")
    assert_eq(gangs[4].id, "aztec")
    assert_eq(gangs[1].players, 0)
    for _, gang in ipairs(gangs) do
        assert(gang.available, gang.id)
    end
    assert(not p:is_spawned(), "nobody spawns before picking a gang")
end)

test("picking a gang brings the player into its house in the mode's world", function(w)
    local p = in_house(w, "Carl", "grove")
    assert(p:is_spawned())
    assert_eq(p:interior(), 3)
    assert_eq(p:virtual_world(), WORLD)
    assert_eq(w:call("gangwars", "gang_of", p:id()), "grove")
    assert_eq(p:view(), nil, "the choice closed")
    assert_eq(w:call("gangwars", "card").players, 1)
end)

test("a gang two players bigger than the smallest takes no newcomer, and the count follows players", function(w)
    local carl = in_house(w, "Carl", "grove")
    local kane = to_choice(w, "Kane")
    assert(gang_card(kane, "grove").available, "one player more than the smallest gang is fine")
    in_house(w, "Sweet", "grove")
    local grove = gang_card(kane, "grove")
    assert_eq(grove.players, 2)
    assert(not grove.available)
    assert_eq(grove.reason, "Grove Street Families has too many players now: Ballas need them more.")
    kane:view_action("pick", { gang = "grove" })
    w:advance(200)
    assert_eq(w:call("gangwars", "gang_of", kane:id()), nil, "the pick is refused")

    w:call("gangwars", "leave", carl:id())
    w:advance(200)
    assert_eq(gang_card(kane, "grove").players, 1, "the count drops at once on the open choice")
    kane:view_action("pick", { gang = "grove" })
    w:advance(200)
    assert_eq(w:call("gangwars", "gang_of", kane:id()), "grove")
end)

test("the house door leads out onto the gang's street door, and only members go in", function(w)
    local carl = in_house(w, "Carl", "grove")
    carl:pickup(pickup_near(carl, GROVE_EXIT[1], GROVE_EXIT[2]))
    w:advance(200)
    assert_eq(carl:interior(), 0, "out on the street")
    local x, y = carl:position()
    assert_near(x, GROVE_STREET_DOOR[1], 1.0)
    assert_near(y, GROVE_STREET_DOOR[2], 1.0)
    -- Standing on the door it came out of does nothing; walking off and back in takes it inside.
    carl:walk_to(GROVE_STREET_DOOR[1], GROVE_STREET_DOOR[2] + 6.0, 13.5)
    w:advance(600)
    carl:pickup(pickup_near(carl, GROVE_STREET_DOOR[1], GROVE_STREET_DOOR[2]))
    w:advance(200)
    assert_eq(carl:interior(), 3, "back in the house")

    local ballas = in_house(w, "Big Bear", "ballas")
    ballas:pickup(pickup_near(ballas, BALLAS_EXIT[1], BALLAS_EXIT[2]))
    w:advance(200)
    ballas:walk_to(GROVE_STREET_DOOR[1], GROVE_STREET_DOOR[2] + 4.0, 13.5)
    ballas:pickup(pickup_near(ballas, GROVE_STREET_DOOR[1], GROVE_STREET_DOOR[2]))
    w:advance(200)
    assert_eq(ballas:interior(), 0, "the Grove house stays shut to the Ballas")
end)

test("the armory keeps the kits, refuses two weapons of one slot and switches the active kit", function(w)
    local p = in_house(w, "Carl", "grove")
    p:walk_to(GROVE_ARMORY[1], GROVE_ARMORY[2], GROVE_ARMORY[3])
    w:advance(200)
    local view = p:view()
    assert_eq(view.entry, "ui/armory.html")
    local armory = view.topics.armory
    assert_eq(armory.active, 1)
    assert_eq(armory.kits[1].first, 24, "the first kit starts as Desert Eagle + AK-47")
    assert_eq(armory.kits[1].second, 30)
    assert_eq(#armory.weapons, 6)

    p:view_action("save", { slot = 2, first = 30, second = 31 })
    w:advance(200)
    assert_eq(p:last_message(), "AK-47 and M4 take the same slot.")
    p:view_action("save", { slot = 2, first = 31, second = 25 })
    w:advance(200)
    assert_eq(p:view().topics.armory.kits[2].first, 31)
    p:view_action("activate", { slot = 2 })
    w:advance(200)
    assert_eq(p:view().topics.armory.active, 2)

    p:walk_to(GROVE_ARMORY[1] + 3.0, GROVE_ARMORY[2] + 2.0, GROVE_ARMORY[3])
    w:advance(200)
    assert_eq(p:view(), nil, "walking out closes the armory")
end)

test("the Menu key opens the gang screen, which leads back to the gang choice", function(w)
    local p = in_house(w, "Carl", "grove")
    p:press("menu")
    w:advance(200)
    p:release("menu")
    local view = p:view()
    assert_eq(view.entry, "ui/gang.html")
    assert_eq(view.topics.gang.gang.id, "grove")
    assert_eq(view.topics.gang.gangs[1].players, 1)
    p:view_action("change_gang")
    w:advance(200)
    assert_eq(p:view().entry, "ui/choose.html")
    assert_eq(p:view().topics.choose.current, "grove")
    p:view_action("modes")
    w:advance(200)
    assert_eq(p:view().resource, "modes", "the way to the other modes")
end)

test("a death outside a fight respawns in the house", function(w)
    local p = in_house(w, "Carl", "grove")
    p:die()
    w:advance(5500)
    assert(p:is_alive())
    assert_eq(p:interior(), 3)
    assert_eq(p:virtual_world(), WORLD)
end)

test("leaving Gang Wars drops the player's gang until it comes back, and the season gang stays its own", function(w)
    local carl = in_house(w, "Carl", "grove")
    w:call("gangwars", "leave", carl:id())
    assert_eq(w:call("gangwars", "gang_of", carl:id()), nil)
    assert_eq(w:call("gangwars", "card").players, 0)

    -- Two Grove and nobody in Vagos: Grove takes no newcomer, yet Carl goes back to the gang he ran with this season.
    in_house(w, "Kane", "ballas")
    in_house(w, "Sweet", "grove")
    in_house(w, "Ryder", "grove")
    assert(w:call("gangwars", "enter", carl:id()))
    w:advance(200)
    local grove = gang_card(carl, "grove")
    assert_eq(grove.players, 2)
    assert(grove.own and grove.available, "the season gang stays open to its member")
    local newcomer = to_choice(w, "Big Bear")
    assert(not gang_card(newcomer, "grove").available, "but not to a newcomer")
end)

test("/turf counts the zones each gang holds", function(w)
    local p = in_house(w, "Carl", "grove")
    p:command("/turf")
    assert_eq(
        p:last_message(),
        "Zones: Grove Street Families 18, Ballas 18, Los Santos Vagos 18, Varrios Los Aztecas 18"
    )
    assert_eq(w:call("gangwars", "owner", "gz_ballas_15"), "ballas")
    assert_eq(w:call("gangwars", "owner", "gz_grove_spawn"), "grove")
end)
