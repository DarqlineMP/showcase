-- The game's mod shops and Pay'n'Sprays serve the players of Freeroam for free, except during an activity: a repair in the
-- middle of a race or of an intercept would decide it.

local activity = require("activity")
local mode = require("mode")

local FREE = 0

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    assert(dlmp.set_mod_shops_open(true, FREE))
    assert(dlmp.set_resprays_open(true, FREE))
end)

-- The setting is the server's and would outlive Freeroam, with nobody left to turn the players of other modes away.
dlmp.add_event_handler("resource_stop", dlmp.resource_root, function()
    dlmp.set_mod_shops_open(false)
    dlmp.set_resprays_open(false)
end)

local function serves(_vehicle, player)
    return mode.has(player) and not activity.of(player)
end

dlmp.add_event_handler("mod_shop_enter", dlmp.root, serves)
dlmp.add_event_handler("vehicle_respray", dlmp.root, serves)
