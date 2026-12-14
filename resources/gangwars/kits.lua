-- Kits: a player builds three kits of two weapons each from the list below and picks one as active. Ammo is fixed per
-- weapon and armor is the same for everyone. The list leaves out the weapons a high skill lets a player hold in both
-- hands, so the skill policy cannot tip the balance.

local M = {}

-- `slot` is the game's weapon slot: two weapons of one slot cannot be carried together.
M.WEAPONS = {
    { id = 24, name = "Desert Eagle", slot = 2, ammo = 70 },
    { id = 25, name = "Shotgun", slot = 3, ammo = 60 },
    { id = 29, name = "MP5", slot = 4, ammo = 300 },
    { id = 30, name = "AK-47", slot = 5, ammo = 300 },
    { id = 31, name = "M4", slot = 5, ammo = 300 },
    { id = 33, name = "Country Rifle", slot = 6, ammo = 50 },
}
M.COUNT = 3
-- The kits of a new profile; the first is active.
M.DEFAULTS = { { 24, 30 }, { 25, 29 }, { 33, 24 } }
M.ARMOR = 100.0
local SKILL = 999

local by_id = {}
for _, weapon in ipairs(M.WEAPONS) do
    by_id[weapon.id] = weapon
end

--- The weapon of the list with this id, or nil.
function M.weapon(id)
    return by_id[id]
end

--- Whether two weapons make a kit: both of the list, different, and of different slots. Returns true, or nil and the
--- reason.
function M.check(first, second)
    local a, b = by_id[first], by_id[second]
    if not a or not b then
        return nil, "Pick two weapons of the list."
    end
    if a.id == b.id then
        return nil, "Pick two different weapons."
    end
    if a.slot == b.slot then
        return nil, a.name .. " and " .. b.name .. " take the same slot."
    end
    return true
end

--- Takes the player's weapons and gives it the kit's with full ammo, the first one in hand.
function M.equip(player, kit)
    player:clear_weapons()
    player:give_weapon(kit[2], by_id[kit[2]].ammo, false)
    player:give_weapon(kit[1], by_id[kit[1]].ammo, true)
end

--- Fills the ammo of the kit's weapons.
function M.refill(player, kit)
    for _, id in ipairs(kit) do
        player:set_ammo(id, by_id[id].ammo)
    end
end

--- The skill policy of Gang Wars: classic PRO for every weapon class.
function M.train(player)
    for class = 0, 10 do
        player:set_weapon_skill(class, SKILL)
    end
end

return M
