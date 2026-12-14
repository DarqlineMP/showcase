-- Players crossing between the modes of the official server through the coordinator. Freeroam registers first and
-- gets worlds 1000..1999 for its heists, so Gang Wars plays in world 2000.
local GANG_WORLD = 2000
local ANNOUNCE_MS = 60000
local CAPTURE_MS = 90000
local GROVE_EXIT = { 2496.05, -1692.73 }
local BALLAS_15 = { 2160.0, -1424.0, 25.0 } -- a Ballas zone next to Grove's

local function card(w, mode)
    return w:call(mode, "card").players
end

-- A player that picked `mode` on the page as it joined.
local function join(w, name, mode)
    local p = w:join(name)
    w:advance(200)
    p:view_action("choose", { mode = mode })
    w:advance(200)
    return p
end

local function to_gang(w, p, gang)
    w:call("modes", "choose", p:id()) -- the Change mode item of the Freeroam menu
    w:advance(200)
    p:view_action("choose", { mode = "gangwars" })
    w:advance(200)
    p:view_action("pick", { gang = gang })
    w:advance(200)
end

local function gang_screen(w, p)
    p:press("menu")
    w:advance(200)
    p:release("menu")
    w:advance(50)
    assert_eq(p:view().entry, "ui/gang.html")
    return p:view().topics.gang
end

-- Out of the Grove house into Ballas 15, which Grove may attack at the start of a season.
local function to_ballas_15(w, p)
    local best, best_d
    for _, pickup in ipairs(p:pickups()) do
        local d = (pickup.x - GROVE_EXIT[1]) ^ 2 + (pickup.y - GROVE_EXIT[2]) ^ 2
        if not best_d or d < best_d then
            best, best_d = pickup, d
        end
    end
    p:pickup(best.id)
    w:advance(200)
    p:walk_to(BALLAS_15[1], BALLAS_15[2], BALLAS_15[3])
end

test("a Freeroam player goes to Gang Wars on the page and back to the place it left", function(w)
    local carl = join(w, "Carl", "freeroam")
    carl:walk_to(2470.0, -1660.0, 13.3)
    to_gang(w, carl, "grove")
    assert_eq(carl:virtual_world(), GANG_WORLD)
    assert_eq(carl:interior(), 3)
    assert_eq(card(w, "freeroam"), 0)
    assert_eq(card(w, "gangwars"), 1)

    gang_screen(w, carl)
    carl:view_action("modes")
    w:advance(200)
    carl:view_action("choose", { mode = "freeroam" })
    w:advance(200)
    assert_eq(carl:virtual_world(), 0)
    local x, y = carl:position()
    assert_near(x, 2470.0, 1.0, "back where it left the city")
    assert_near(y, -1660.0, 1.0)
    assert_eq(card(w, "gangwars"), 0)
    assert_eq(w:call("gangwars", "gang_of", carl:id()), nil)
end)

test("a player in Freeroam does not fight: a capture waits for the other gang in Gang Wars", function(w)
    local carl = join(w, "Carl", "freeroam")
    to_gang(w, carl, "grove")
    to_ballas_15(w, carl)
    local kane = join(w, "Kane", "freeroam")
    assert_eq(gang_screen(w, carl).capture.reason, "Ballas have nobody in Gang Wars to defend this zone.")
    to_gang(w, kane, "ballas")
    assert_eq(gang_screen(w, carl).capture.possible, true)
    carl:view_action("capture", { kind = "hold" })
    w:advance(200)
    assert_eq(w:call("gangwars", "fight", "grove").zone, "gz_ballas_15")
    assert_eq(card(w, "gangwars"), 2)
    assert_eq(card(w, "freeroam"), 0)
end)

test("leaving Gang Wars in a fight asks a fighter to confirm, and Go to Freeroam on the results lets it go", function(w)
    local carl = join(w, "Carl", "freeroam")
    to_gang(w, carl, "grove")
    local kane = join(w, "Kane", "freeroam")
    to_gang(w, kane, "ballas")
    to_ballas_15(w, carl)
    gang_screen(w, carl)
    carl:view_action("capture", { kind = "hold" })
    w:advance(200)

    w:call("modes", "choose", carl:id())
    w:advance(200)
    carl:view_action("choose", { mode = "freeroam" })
    w:advance(200)
    local warning = carl:view().topics.modes.warning
    assert_eq(warning.text, "You are in a fight: leaving Gang Wars takes you out of it.")
    assert_eq(carl:virtual_world(), GANG_WORLD, "nothing happens before the confirmation")
    carl:view_action("stay")
    w:advance(200)

    w:advance(ANNOUNCE_MS + CAPTURE_MS + 1000)
    w:advance(5500)
    assert_eq(carl:view().entry, "ui/results.html")
    carl:view_action("freeroam")
    w:advance(200)
    assert_eq(carl:virtual_world(), 0)
    assert_eq(card(w, "freeroam"), 1)
end)
