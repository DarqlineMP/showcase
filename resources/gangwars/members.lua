-- The players Gang Wars holds and the gang each runs with now. The coordinator hands a player over with `enter` and
-- takes it back with `leave`; in between the player picks a gang on the gang choice and has one from then on.

local M = {}

local present = {} -- player id -> true
local gang_of = {} -- player id -> gang id

function M.add(player)
    present[player:id()] = true
end

function M.remove(player)
    present[player:id()], gang_of[player:id()] = nil, nil
end

--- Whether Gang Wars holds the player.
function M.has(player)
    return present[player:id()] == true
end

--- The gang the player runs with now, or nil while it has none.
function M.gang(player)
    return gang_of[player:id()]
end

function M.set_gang(player, gang)
    gang_of[player:id()] = gang
end

--- How many players Gang Wars holds, or how many run with `gang`.
function M.count(gang)
    local n = 0
    for id in pairs(present) do
        if not gang or gang_of[id] == gang then
            n = n + 1
        end
    end
    return n
end

--- The players Gang Wars holds, or those that run with `gang`.
function M.players(gang)
    local list = {}
    for _, player in ipairs(dlmp.players()) do
        local id = player:id()
        if present[id] and (not gang or gang_of[id] == gang) then
            list[#list + 1] = player
        end
    end
    return list
end

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    present[player:id()], gang_of[player:id()] = nil, nil
end)

return M
