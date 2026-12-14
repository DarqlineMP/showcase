-- What Gang Wars keeps of a player: the gang it runs with this season, its kits, and its results and reputation over
-- every season, by the account id the `accounts` resource gives. A guest (a server without an auth resource, or a test's virtual player) keeps them only while
-- connected. The official server keeps its storage in SQLite, the only backend this resource declares.

local kits = require("kits")

local M = {}

local accounts = dlmp.import("accounts")

local LOAD_GANG = "SELECT gang, chosen_at FROM members WHERE account = ?"
local SAVE_GANG = [[
INSERT INTO members (account, gang, chosen_at) VALUES (?, ?, ?)
ON CONFLICT (account) DO UPDATE SET gang = excluded.gang, chosen_at = excluded.chosen_at
]]
local LOAD_STATS = "SELECT fights, wins, losses, kills, deaths, point_seconds, reputation FROM stats WHERE account = ?"
local ADD_STATS = [[
INSERT INTO stats (account, fights, wins, losses, kills, deaths, point_seconds, reputation) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT (account) DO UPDATE SET fights = fights + excluded.fights, wins = wins + excluded.wins,
    losses = losses + excluded.losses, kills = kills + excluded.kills, deaths = deaths + excluded.deaths,
    point_seconds = point_seconds + excluded.point_seconds, reputation = reputation + excluded.reputation
]]
local STATS = { "fights", "wins", "losses", "kills", "deaths", "point_seconds", "reputation" }

-- The ranks by the reputation they start at.
M.RANKS = {
    { name = "Rookie", from = 0 },
    { name = "Soldier", from = 100 },
    { name = "Hustler", from = 400 },
    { name = "Enforcer", from = 1000 },
    { name = "Veteran", from = 2500 },
    { name = "OG", from = 5000 },
}
local LOAD_KITS = "SELECT slot, first, second FROM kits WHERE account = ?"
local SAVE_KIT = [[
INSERT INTO kits (account, slot, first, second) VALUES (?, ?, ?, ?)
ON CONFLICT (account, slot) DO UPDATE SET first = excluded.first, second = excluded.second
]]
local LOAD_ACTIVE = "SELECT slot FROM active_kits WHERE account = ?"
local SAVE_ACTIVE =
    "INSERT INTO active_kits (account, slot) VALUES (?, ?) ON CONFLICT (account) DO UPDATE SET slot = excluded.slot"

-- player id -> { account, gang, chosen_at, season, gang_known, kits = { { first, second }, ... }, active,
-- saved = { [slot] = true }, activated, stats = { fights, ... } }
local profiles = {}
-- Counts the seasons that ended while the resource ran: a gang read for an earlier one is out of date.
local season = 0
local on_loaded -- fun(player)

--- `loaded(player)` follows each part of a profile read from storage.
function M.init(loaded)
    on_loaded = loaded
end

local function account_of(player)
    local ok, id = pcall(accounts.account_id, player:id())
    return ok and id or nil
end

local function fresh(account)
    local list = {}
    for i, kit in ipairs(kits.DEFAULTS) do
        list[i] = { kit[1], kit[2] }
    end
    local stats = {}
    for _, key in ipairs(STATS) do
        stats[key] = 0
    end
    return {
        account = account,
        season = season,
        gang_known = account == nil,
        kits = list,
        active = 1,
        saved = {},
        stats = stats,
    }
end

local function report(what, err)
    print(string.format("gangwars: cannot %s: %s", what, tostring(err)))
end

-- Runs a query whose rows go to `apply` while the profile is still the player's; a failed read applies no rows.
local function load_rows(player, profile, sql, apply)
    local ok, err = dlmp.db.query(sql, { profile.account }, function(rows, query_err)
        if not rows then
            report("read the profile of " .. player:name(), query_err)
        end
        if profiles[player:id()] == profile then
            apply(rows or {})
            if on_loaded then
                on_loaded(player)
            end
        end
    end)
    if not ok then
        report("read the profile of " .. player:name(), err)
        apply({})
    end
end

local function save(sql, params)
    local ok, err = dlmp.db.exec(sql, params, function(changes, exec_err)
        if not changes then
            report("save a profile", exec_err)
        end
    end)
    if not ok then
        report("save a profile", err)
    end
end

local function load(player)
    local profile = fresh(account_of(player))
    profiles[player:id()] = profile
    if not profile.account then
        return
    end
    -- What the player changed before the rows came is newer than the rows, and already saved.
    load_rows(player, profile, LOAD_GANG, function(rows)
        profile.gang_known = true
        if not profile.gang and profile.season == season and rows[1] then
            profile.gang, profile.chosen_at = rows[1].gang, rows[1].chosen_at
        end
    end)
    -- The stored results come on top of what the player earned since it connected, which is saved already.
    load_rows(player, profile, LOAD_STATS, function(rows)
        for _, key in ipairs(STATS) do
            profile.stats[key] = profile.stats[key] + (rows[1] and rows[1][key] or 0)
        end
    end)
    load_rows(player, profile, LOAD_KITS, function(rows)
        for _, row in ipairs(rows) do
            if profile.kits[row.slot] and not profile.saved[row.slot] and kits.check(row.first, row.second) then
                profile.kits[row.slot] = { row.first, row.second }
            end
        end
    end)
    load_rows(player, profile, LOAD_ACTIVE, function(rows)
        local slot = rows[1] and rows[1].slot
        if profile.kits[slot] and not profile.activated then
            profile.active = slot
        end
    end)
end

local function of(player)
    local profile = profiles[player:id()]
    if not profile then
        load(player)
        profile = profiles[player:id()]
    end
    return profile
end

--- The gang the player runs with this season, or nil.
function M.gang(player)
    return of(player).gang
end

--- Whether the gang the player stored is known: a signed-in player's is not until its profile was read.
function M.gang_known(player)
    return of(player).gang_known
end

--- When the player last picked its gang, in unix seconds, or nil.
function M.chosen_at(player)
    return of(player).chosen_at
end

--- Makes `gang` the player's gang of the season; a new pick starts the day a switch waits.
function M.set_gang(player, gang)
    local profile = of(player)
    if profile.gang ~= gang then
        profile.gang, profile.chosen_at = gang, dlmp.unix_time()
        if profile.account then
            save(SAVE_GANG, { profile.account, gang, profile.chosen_at })
        end
    end
end

--- Forgets every player's gang of the season as a new one starts; the storage forgets them with the season's end.
function M.new_season()
    season = season + 1
    for _, profile in pairs(profiles) do
        profile.gang, profile.chosen_at = nil, nil
    end
end

--- The rank of a reputation as `{ name, from }`.
function M.rank_of(reputation)
    local rank = M.RANKS[1]
    for _, entry in ipairs(M.RANKS) do
        if reputation >= entry.from then
            rank = entry
        end
    end
    return rank
end

--- The player's results over every season: `{ fights, wins, losses, kills, deaths, point_seconds, reputation }`.
function M.stats(player)
    return of(player).stats
end

--- Adds the results of a fight, `delta` holding the keys of `stats`. Returns the statement that stores them for the
--- caller's transaction, or nil for a guest, and the new rank when the reputation reached one.
function M.add_stats(player, delta)
    local profile = of(player)
    local before = M.rank_of(profile.stats.reputation)
    local params = { profile.account }
    for _, key in ipairs(STATS) do
        profile.stats[key] = profile.stats[key] + (delta[key] or 0)
        params[#params + 1] = delta[key] or 0
    end
    local after = M.rank_of(profile.stats.reputation)
    return profile.account and { ADD_STATS, params } or nil, after ~= before and after or nil
end

--- The player's kits by slot, and the active slot.
function M.kits(player)
    local profile = of(player)
    return profile.kits, profile.active
end

--- The player's active kit as `{ first, second }`.
function M.kit(player)
    local profile = of(player)
    return profile.kits[profile.active]
end

--- Stores a kit in a slot. Returns true, or nil and the reason.
function M.save_kit(player, slot, first, second)
    local profile = of(player)
    if not profile.kits[slot] then
        return nil, "There is no such kit slot."
    end
    local ok, err = kits.check(first, second)
    if not ok then
        return nil, err
    end
    profile.kits[slot] = { first, second }
    profile.saved[slot] = true
    if profile.account then
        save(SAVE_KIT, { profile.account, slot, first, second })
    end
    return true
end

--- Makes a slot the active kit. Returns true, or nil and the reason.
function M.activate(player, slot)
    local profile = of(player)
    if not profile.kits[slot] then
        return nil, "There is no such kit slot."
    end
    profile.active = slot
    profile.activated = true
    if profile.account then
        save(SAVE_ACTIVE, { profile.account, slot })
    end
    return true
end

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    for _, player in ipairs(dlmp.players()) do
        load(player)
    end
end)

dlmp.add_event_handler("player_connect", dlmp.root, function(player)
    load(player)
end)

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    profiles[player:id()] = nil
end)

return M
