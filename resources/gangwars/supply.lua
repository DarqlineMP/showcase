-- Ammo at a gang's Burrito: a member on foot near a Burrito of its own gang gets the full ammo of its active kit, at
-- most once in REFILL_REST_MS, in a fight or not; armor too while its gang has the arsenal for the fight under way. The
-- Burritos are gang cars of the map: only their gang drives them, and an empty one or a wreck goes back to its house.

local gangs = require("gangs")
local members = require("members")
local kits = require("kits")
local profile = require("profile")

local M = {}

local BURRITO_MODEL = 482
local REFILL_RADIUS = 5.0
local REFILL_REST_MS = 10000
local CHECK_MS = 500
local SUPPLY_COLOR = 0x4FC3F7

local burritos = {} -- gang id -> { Vehicle }
local refilled = {} -- player id -> `clock` at its last refill
local clock = 0
local armored -- fun(gang) -> boolean

local function near_burrito(player, gang)
    local x, y, z = player:position()
    if not x then
        return false
    end
    for _, burrito in ipairs(burritos[gang] or {}) do
        if not burrito:is_wrecked() then
            local bx, by, bz = burrito:position()
            if bx and (x - bx) ^ 2 + (y - by) ^ 2 + (z - bz) ^ 2 <= REFILL_RADIUS ^ 2 then
                return true
            end
        end
    end
    return false
end

local function check()
    clock = clock + CHECK_MS
    for _, gang in ipairs(gangs.season()) do
        for _, player in ipairs(members.players(gang.id)) do
            local id = player:id()
            if
                player:is_alive()
                and not player:vehicle()
                and clock - (refilled[id] or -REFILL_REST_MS) >= REFILL_REST_MS
                and near_burrito(player, gang.id)
            then
                refilled[id] = clock
                kits.refill(player, profile.kit(player))
                local text = "Ammo refilled"
                if armored(gang.id) then
                    player:set_armor(kits.ARMOR)
                    text = "Ammo and armor refilled"
                end
                dlmp.add_notification(player, { text = text, color = SUPPLY_COLOR })
            end
        end
    end
end

--- Takes the gangs' Burritos among the cars of the loaded map; `armor(gang)` says whether a gang's Burritos give armor
--- now.
function M.init(map, armor)
    armored = armor
    for _, entry in ipairs(map:vehicles()) do
        local gang = gangs.get(entry.attrs.gang)
        if gang and entry.vehicle:model() == BURRITO_MODEL then
            burritos[gang.id] = burritos[gang.id] or {}
            table.insert(burritos[gang.id], entry.vehicle)
        end
    end
    for _, gang in ipairs(gangs.season()) do
        if not burritos[gang.id] then
            print("gangwars: the map gives " .. gang.name .. " no Burrito: its members get ammo only in the armory")
        end
    end
    dlmp.set_timer(CHECK_MS, 0, check)
end

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    refilled[player:id()] = nil
end)

return M
