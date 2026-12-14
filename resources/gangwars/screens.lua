-- The pages of Gang Wars on a player's screen, one at a time: the gang choice, the gang screen, the armory and the
-- fight's results. A page shows the snapshot its data function builds under the page's name and sends back the
-- actions it declares; the server decides what they do.

local M = {}

local open = {} -- player id -> { name, view, data, on_action }
local on_fail -- fun(player, name, reason)

--- `fail(player, name, reason)` is called when a page cannot load on the player's client.
function M.init(fail)
    on_fail = fail
end

local function push(id, entry)
    if entry.view and entry.view:is_open() then
        local player = entry.view:player()
        if player then
            local ok, err = entry.view:send(entry.name, entry.data(player))
            if not ok then
                print(string.format("gangwars: cannot update the %s page: %s", entry.name, tostring(err)))
            end
        end
    end
end

--- Shows page `name` (`ui/<name>.html`) to the player, replacing whatever page it had. `data(player)` builds its
--- snapshot; `on_action(player, action, args)` takes its actions. Returns true, or nil and the error.
function M.show(player, name, actions, data, on_action)
    local id = player:id()
    local entry = { name = name, data = data }
    local view, err = dlmp.open_view(player, { entry = "ui/" .. name .. ".html", actions = actions }, {
        on_ready = function()
            push(id, entry)
        end,
        on_action = function(view, action, args)
            local who = view:player()
            if who and open[id] == entry then
                on_action(who, action, args)
            end
        end,
        on_close = function(view, reason)
            if open[id] == entry then
                open[id] = nil
            end
            local who = view:player()
            if who and reason ~= "replaced" then
                on_fail(who, name, reason)
            end
        end,
    })
    if not view then
        return nil, err
    end
    entry.view = view
    open[id] = entry
    return true
end

--- The name of the page open on the player's screen, or nil.
function M.current(player)
    local entry = open[player:id()]
    return entry and entry.name
end

--- Closes the player's page, or only page `name` when given.
function M.close(player, name)
    local id = player:id()
    local entry = open[id]
    if entry and (not name or entry.name == name) then
        open[id] = nil
        if entry.view:is_open() then
            entry.view:close()
        end
    end
end

--- Sends the player's page a fresh snapshot.
function M.refresh(player)
    local entry = open[player:id()]
    if entry then
        push(player:id(), entry)
    end
end

--- Sends a fresh snapshot to every player that has page `name` open.
function M.refresh_all(name)
    for id, entry in pairs(open) do
        if entry.name == name then
            push(id, entry)
        end
    end
end

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    open[player:id()] = nil
end)

return M
