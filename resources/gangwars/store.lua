-- Who holds each capturable zone, kept in the resource's storage so a restart of the server or of the resource keeps
-- the turf map until the season ends. The official server keeps its storage in SQLite, the only backend this resource declares.

local M = {}

local ALL = "SELECT zone, gang FROM territories"
local SET = "INSERT INTO territories (zone, gang) VALUES (?, ?) ON CONFLICT (zone) DO UPDATE SET gang = excluded.gang"

--- Passes `callback(owners)`, zone id -> gang id, once the storage answers.
function M.load(callback)
    local ok, err = dlmp.db.query(ALL, {}, function(rows, query_err)
        if not rows then
            print("gangwars: cannot read the territories: " .. tostring(query_err))
            return
        end
        local owners = {}
        for _, row in ipairs(rows) do
            owners[row.zone] = row.gang
        end
        callback(owners)
    end)
    if not ok then
        print("gangwars: cannot read the territories: " .. tostring(err))
    end
end

--- The statement that records that `gang` holds `zone`, for a transaction.
function M.set(zone, gang)
    return { SET, { zone, gang } }
end

--- The statement that forgets every owner, so that the map's owners hold again.
M.CLEAR = { "DELETE FROM territories" }

return M
