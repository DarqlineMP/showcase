-- Freeroam is a mode of the official server's coordinator (`modes`): the players it holds now, and the worlds it got.
-- Every handler that acts on a player checks `has` first, and what reaches players goes to `players`, not the server.

local M = {}

-- player id -> true while Freeroam holds the player
local members = {}

--- The first world of the block the coordinator gave Freeroam; set when it registers.
M.first_world = nil

--- Whether Freeroam holds the player.
function M.has(player)
    return members[player:id()] == true
end

function M.add(player)
    members[player:id()] = true
end

function M.remove(player)
    members[player:id()] = nil
end

--- How many players Freeroam holds.
function M.count()
    local n = 0
    for _ in pairs(members) do
        n = n + 1
    end
    return n
end

--- The players Freeroam holds.
function M.players()
    local list = {}
    for _, player in ipairs(dlmp.players()) do
        if members[player:id()] then
            list[#list + 1] = player
        end
    end
    return list
end

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    members[player:id()] = nil
end)

return M
