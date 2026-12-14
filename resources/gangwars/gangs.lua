-- The four gangs. `id` is what the map's `attrs.gang` holds; the color paints the gang's zones, nametags and chat.

local M = {
    { id = "grove", name = "Grove Street Families", color = 0x1FA34A, skins = { 105, 106, 107 }, season = true },
    { id = "ballas", name = "Ballas", color = 0x8E3FB5, skins = { 102, 103, 104 }, season = true },
    { id = "vagos", name = "Los Santos Vagos", color = 0xF2C300, skins = { 108, 109, 110 }, season = true },
    { id = "aztec", name = "Varrios Los Aztecas", color = 0x18B7D9, skins = { 114, 115, 116 }, season = true },
}

local by_id = {}
local season = {}
for _, gang in ipairs(M) do
    by_id[gang.id] = gang
    if gang.season then
        season[#season + 1] = gang
    end
end

--- The gang with this id, or nil.
function M.get(id)
    return by_id[id]
end

--- The gangs of the current season, in the order the gang choice shows them.
function M.season()
    return season
end

return M
