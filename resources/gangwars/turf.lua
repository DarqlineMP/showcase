-- Turf: the map's gang zones, who holds each and which touch. The map's `gang` attribute is the holder until the
-- storage knows better, and `spawn` marks the zone of a gang's house, which nobody can take. Zones touch when they
-- share a side: a gang may attack a zone of another gang next to one of its own, but not a house zone, so every gang
-- keeps a zone to attack from.

local gangs = require("gangs")
local store = require("store")

local M = {}

local TOUCH = 0.5 -- meters of slack where two sides meet

local zones = {} -- in map order
local by_id = {}

local function paint(zone)
    local ok, err = zone.handle:set_color(gangs.get(zone.owner).color)
    if not ok then
        print(string.format("gangwars: cannot paint zone %s: %s", zone.id, tostring(err)))
    end
end

local function touch(a, b)
    local x_overlap = math.min(a.max[1], b.max[1]) - math.max(a.min[1], b.min[1])
    local y_overlap = math.min(a.max[2], b.max[2]) - math.max(a.min[2], b.min[2])
    local side_by_side = math.abs(a.max[1] - b.min[1]) < TOUCH or math.abs(b.max[1] - a.min[1]) < TOUCH
    local one_over_other = math.abs(a.max[2] - b.min[2]) < TOUCH or math.abs(b.max[2] - a.min[2]) < TOUCH
    return (side_by_side and y_overlap > TOUCH) or (one_over_other and x_overlap > TOUCH)
end

--- Takes the gang zones of the loaded map, `document` being the same map as `dlmp.read_map` gives it, then the
--- holders the storage kept. Every zone names its gang, and every gang of the season has the zone of its house.
function M.init(map, document)
    local areas = {}
    for _, entry in ipairs(document.gang_zone or {}) do
        areas[entry.id] = entry
    end
    for _, entry in ipairs(map:gang_zones()) do
        local area = areas[entry.id]
        local gang = assert(gangs.get(entry.attrs.gang), "zone " .. entry.id .. ": gang must be a gang id")
        local zone = {
            id = entry.id,
            name = area.name or entry.id,
            owner = gang.id,
            start = gang.id,
            min = area.min,
            max = area.max,
            handle = entry.gang_zone,
            house = entry.attrs.spawn ~= nil,
            neighbors = {},
        }
        zones[#zones + 1] = zone
        by_id[zone.id] = zone
    end
    for i, a in ipairs(zones) do
        for j = i + 1, #zones do
            local b = zones[j]
            if touch(a, b) then
                table.insert(a.neighbors, b)
                table.insert(b.neighbors, a)
            end
        end
        -- The map's `color` is only what Studio shows; the holder decides what players see.
        paint(a)
    end
    for _, gang in ipairs(gangs.season()) do
        local found
        for _, zone in ipairs(zones) do
            found = found or (zone.house and zone.start == gang.id)
        end
        assert(found, "the map marks no zone of the house of " .. gang.name)
    end
    store.load(function(owners)
        for id, gang in pairs(owners) do
            local zone = by_id[id]
            -- A fight that ended before the storage answered is newer than the stored holder.
            if zone and not zone.changed and gangs.get(gang) then
                zone.owner = gang
                paint(zone)
            end
        end
    end)
end

--- The zone with this id as `{ id, name, owner, house, min, max, neighbors }`, or nil.
function M.zone(id)
    return by_id[id]
end

--- The zones in map order.
function M.zones()
    return zones
end

--- The zone that holds the point `x, y` on the street, or nil.
function M.at(x, y)
    for _, zone in ipairs(zones) do
        if x >= zone.min[1] and x <= zone.max[1] and y >= zone.min[2] and y <= zone.max[2] then
            return zone
        end
    end
end

--- The gang that holds the zone, or nil for an unknown zone.
function M.owner(id)
    local zone = by_id[id]
    return zone and zone.owner
end

--- Gives the zone to a gang; the caller stores it (`store.set`).
function M.set_owner(id, gang)
    local zone = by_id[id]
    zone.owner, zone.changed = gang, true
    paint(zone)
end

--- Makes the zone pulse in a gang's color on everybody's radar while it is fought over, or stops it with nil.
function M.flash(id, gang)
    local zone = by_id[id]
    local ok, err
    if gang then
        ok, err = zone.handle:flash(gangs.get(gang).color)
    else
        ok, err = zone.handle:stop_flash()
    end
    if not ok then
        print(string.format("gangwars: cannot flash zone %s: %s", id, tostring(err)))
    end
end

--- Gives every zone back to the gang the map names, as a season starts; the caller clears the storage.
function M.reset()
    for _, zone in ipairs(zones) do
        zone.owner, zone.changed = zone.start, true
        paint(zone)
    end
end

--- How many zones each gang holds, by gang id; a gang with none is missing.
function M.held()
    local held = {}
    for _, zone in ipairs(zones) do
        held[zone.owner] = (held[zone.owner] or 0) + 1
    end
    return held
end

--- The zones the gang may attack, in map order: those of other gangs next to one it holds, houses aside.
function M.targets(gang)
    local list = {}
    for _, zone in ipairs(zones) do
        if zone.owner ~= gang and not zone.house then
            for _, other in ipairs(zone.neighbors) do
                if other.owner == gang then
                    list[#list + 1] = zone
                    break
                end
            end
        end
    end
    return list
end

--- Whether the gang holds every zone it can: all but the houses of the other gangs.
function M.whole(gang)
    for _, zone in ipairs(zones) do
        if zone.owner ~= gang and not zone.house then
            return false
        end
    end
    return true
end

return M
