-- The mode coordinator of the official server. A player picks a mode on its page when joining, and later through the
-- Menu key; the coordinator moves players between modes and sends them to the default mode (Freeroam) when a mode lets
-- them go or stops. It holds no rules of any mode. A mode is a resource that lists `modes` in its dependencies and
-- registers from its `resource_start`; the contract is in README.md.

require("chat")
require("bans")

local PAGE = "ui/index.html"
local MENU_ACTION = "menu"
local MENU_KEY = "F3"
-- The blocks of worlds the modes get start here, apart from world 0, which belongs to the default mode.
local FIRST_WORLD = 1000
local REFRESH_MS = 1000
local DAY = 86400
local MONTHS = {
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
}

-- resource name -> { name, title, description, order, default, root, proxy, block, ends, until_text, retired }
local modes = {}
-- resource name -> { first, count }: a mode that restarts gets its block back.
local blocks = {}
local next_world = FIRST_WORLD
-- player id -> the resource name of its mode; nil before the first choice.
local current = {}
-- player id -> { view, revision, raise, warning = { mode, text }|nil, notice = string|nil }
local pages = {}

-- A mode with an end date leaves the page at 00:00 UTC of the day after it.
local function on_page(mode)
    return not mode.ends or dlmp.unix_time() < mode.ends
end

local function sorted()
    local list = {}
    for _, mode in pairs(modes) do
        if on_page(mode) then
            list[#list + 1] = mode
        end
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then
            return a.order < b.order
        end
        return a.name < b.name
    end)
    return list
end

local function default_mode()
    for _, mode in pairs(modes) do
        if mode.default then
            return mode
        end
    end
end

-- Calls an export of a mode. A failing mode is logged and answers nothing: it must not break the coordinator.
local function call(mode, fn, ...)
    local ok, first, second = pcall(mode.proxy[fn], ...)
    if not ok then
        print(string.format("modes: %s.%s failed: %s", mode.name, fn, tostring(first)))
        return nil
    end
    return first, second
end

local function snapshot(id)
    local page = pages[id]
    local cards = {}
    for _, mode in ipairs(sorted()) do
        local card = call(mode, "card", id)
        card = type(card) == "table" and card or {}
        cards[#cards + 1] = {
            id = mode.name,
            title = mode.title,
            description = mode.description,
            players = math.tointeger(card.players) or 0,
            status = type(card.status) == "string" and card.status or nil,
            ends = mode.until_text,
            current = current[id] == mode.name,
        }
    end
    return { cards = cards, chosen = current[id] ~= nil, warning = page.warning, notice = page.notice }
end

-- `fresh` raises the view's revision: a confirmation counts only from a page that shows this snapshot. A raise that
-- could not be sent goes with the next snapshot.
local function push(id, fresh)
    local page = pages[id]
    if page and page.view:is_open() then
        local raise = fresh or page.raise
        local revision = raise and page.revision + 1 or nil
        local ok, err = page.view:send("modes", snapshot(id), revision)
        if ok then
            page.revision, page.raise = revision or page.revision, false
        else
            page.raise = raise
            print("modes: cannot update the page: " .. tostring(err))
        end
    end
end

local function close_page(id)
    local page = pages[id]
    pages[id] = nil
    if page and page.view:is_open() then
        page.view:close()
    end
end

local open

-- Sends the player to the default mode. When none takes it, the player is in no mode and gets the page, unless
-- `no_page` says the page has just failed.
local function to_default(player, except, no_page)
    local id = player:id()
    local mode = default_mode()
    if mode and mode.name ~= except then
        local ok, reason = call(mode, "enter", id)
        if ok then
            current[id] = mode.name
            close_page(id)
            return true
        end
        print(string.format("modes: %s did not take player %d: %s", mode.name, id, tostring(reason)))
    end
    current[id] = nil
    if not no_page then
        open(player, "Pick a mode.")
    end
    return false
end

-- The page's choice: the new mode says whether it takes the player, the old one lets it go, and the new one takes it.
-- A leave that costs something asks for confirmation first; a confirmation counts only for the warning the page shows
-- now, for this mode. A mode that refuses the player after all hands it to the default mode.
local function switch(player, name, confirmed)
    local id = player:id()
    local page = pages[id]
    local target = modes[name]
    if not target or not on_page(target) then
        page.warning, page.notice = nil, "This mode is not available now."
        push(id)
        return
    end
    if current[id] == name then
        close_page(id)
        return
    end
    local from = current[id] and modes[current[id]]
    if from then
        local warning = call(from, "leave_warning", id)
        if type(warning) == "string" and warning ~= "" then
            local asked = page.warning
            if not (confirmed and asked and asked.mode == name and asked.text == warning) then
                page.warning, page.notice = { mode = name, text = warning }, nil
                push(id, true)
                return
            end
        end
    end
    local ok, reason = call(target, "admit", id)
    if not ok then
        page.warning = nil
        page.notice = type(reason) == "string" and reason or (target.title .. " cannot take you now.")
        push(id)
        return
    end
    if from then
        call(from, "leave", id)
    end
    current[id] = nil
    ok, reason = call(target, "enter", id)
    if not ok then
        print(string.format("modes: %s did not take player %d: %s", name, id, tostring(reason)))
        to_default(player, name)
        return
    end
    current[id] = name
    close_page(id)
end

--- Opens the page for the player, or refreshes it with `notice`. Returns false when the view cannot open.
function open(player, notice)
    local id = player:id()
    local page = pages[id]
    if page and page.view:is_open() then
        page.notice, page.warning = notice, nil
        push(id)
        return true
    end
    page = { notice = notice, revision = 0 }
    local view, err = dlmp.open_view(player, {
        entry = PAGE,
        actions = {
            choose = {
                mode = { type = "string", max_len = 32 },
                confirm = { type = "boolean", optional = true },
            },
            stay = {},
            close = {},
        },
    }, {
        on_ready = function()
            push(id)
        end,
        on_action = function(view, name, args, revision)
            local who = view:player()
            if not who or pages[id] ~= page then
                return
            end
            if name == "choose" then
                -- An action sent in the same step as the one that raised the revision still arrives.
                switch(who, args.mode, args.confirm == true and revision == page.revision)
            elseif name == "stay" then
                page.warning = nil
                push(id)
            elseif current[id] then
                close_page(id)
            else
                -- Closing the page before the first choice leads into the default mode.
                to_default(who)
            end
        end,
        on_close = function(view, reason)
            if pages[id] == page then
                pages[id] = nil
            end
            local who = view:player()
            if reason ~= "replaced" and who then
                who:send_message("The mode page did not load (" .. reason .. ").")
                if not current[id] then
                    to_default(who, nil, true)
                end
            end
        end,
    })
    if not view then
        player:send_message("The mode page cannot open: " .. tostring(err))
        return false
    end
    page.view = view
    pages[id] = page
    return true
end

-- The end of the last day of `text` (YYYY-MM-DD, UTC) in unix seconds and the date as the page shows it, or nil.
local function last_day(text)
    local year, month, day = string.match(text, "^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not year then
        return nil
    end
    year, month, day = math.tointeger(tonumber(year)), math.tointeger(tonumber(month)), math.tointeger(tonumber(day))
    local start = dlmp.time({ year = year, month = month, day = day })
    local date = start and dlmp.date(start)
    -- dlmp.time carries an out-of-range day into the next month: 2027-02-30 is not a date.
    if not date or date.month ~= month or date.day ~= day then
        return nil
    end
    return start + DAY, string.format("%s %d, %d", MONTHS[month], day, year)
end

--- Exported: a mode registers from its `resource_start` with its card: `resource` (its resource name), `title`,
--- `description`, `order` (place on the page, lower first), `worlds` (how many worlds of its own it needs), `default`
--- (the mode released players go to; it plays in world 0), `ends` (the last day it is on the page, YYYY-MM-DD in UTC)
--- and `root` (`tostring(dlmp.resource_root)`, by which the coordinator tells its stop). Returns `{ first, count }`,
--- its block of worlds. A bad card raises an error.
function register(card)
    assert(type(card) == "table", "register takes a card")
    local name = card.resource
    assert(type(name) == "string" and name ~= "", "the card names no resource")
    assert(type(card.title) == "string" and card.title ~= "", "the card of " .. name .. " has no title")
    assert(type(card.root) == "string", "the card of " .. name .. " has no root")
    local count = math.tointeger(card.worlds or 0)
    assert(count and count >= 0, "the card of " .. name .. " asks for a bad number of worlds")
    local ends, until_text
    if card.ends ~= nil then
        assert(not card.default, "the default mode " .. name .. " cannot have an end date")
        ends, until_text = last_day(tostring(card.ends))
        assert(ends, "the card of " .. name .. " has a bad end date, not YYYY-MM-DD")
    end
    if card.default then
        local other = default_mode()
        assert(not other or other.name == name, "the default mode is " .. (other and other.name or "?") .. " already")
    end
    local proxy = dlmp.import(name)
    local block = blocks[name]
    if not block or block.count < count then
        block = { first = next_world, count = count }
        next_world = next_world + count
        blocks[name] = block
    end
    modes[name] = {
        name = name,
        title = card.title,
        description = type(card.description) == "string" and card.description or "",
        order = math.tointeger(card.order) or 100,
        default = card.default == true,
        root = card.root,
        proxy = proxy,
        block = block,
        ends = ends,
        until_text = until_text and "Until " .. until_text,
    }
    print(string.format("modes: %s registered, worlds %d..%d", name, block.first, block.first + block.count - 1))
    modes[name].retired = not on_page(modes[name])
    if modes[name].retired then
        print("modes: " .. name .. " is past its end date and stays off the page")
    end
    return { first = block.first, count = block.count }
end

--- Exported: mode `mode` lets player `id` go, having dropped its own state of the player; the player goes to the
--- default mode. Returns false when the player is not in that mode.
function release(mode, id)
    if current[id] ~= mode then
        return false
    end
    local player = dlmp.get_player(id)
    if not player then
        current[id] = nil
        return false
    end
    to_default(player, mode)
    return true
end

--- Exported: opens the mode page for player `id` ("Change mode" in a mode's menu). Returns false when it cannot open.
function choose(id)
    local player = dlmp.get_player(id)
    return player ~= nil and open(player)
end

-- A mode past its end date lets its players go to the default mode; it keeps running until the operator stops it.
local function retire_ended()
    for name, mode in pairs(modes) do
        local ended = not on_page(mode)
        if ended and not mode.retired then
            print("modes: " .. name .. " reached its end date and left the page")
            for _, player in ipairs(dlmp.players()) do
                local id = player:id()
                if current[id] == name then
                    call(mode, "leave", id)
                    current[id] = nil
                    to_default(player, name)
                end
            end
        end
        mode.retired = ended
    end
end

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    local ok, err = dlmp.register_action(MENU_ACTION, "Menu", MENU_KEY)
    if not ok then
        print("modes: the Menu key has no default: " .. tostring(err))
        assert(dlmp.register_action(MENU_ACTION, "Menu"))
    end
    dlmp.set_timer(REFRESH_MS, 0, function()
        retire_ended()
        for id in pairs(pages) do
            push(id)
        end
    end)
    -- Players online when the coordinator starts are in no mode: they pick one, as on joining.
    for _, player in ipairs(dlmp.players()) do
        open(player)
    end
end)

dlmp.add_event_handler("player_connect", dlmp.root, function(player)
    if not open(player) then
        to_default(player, nil, true)
    end
end)

dlmp.add_event_handler("player_disconnect", dlmp.root, function(player)
    current[player:id()], pages[player:id()] = nil, nil
end)

-- The Menu key opens the menu of the player's mode; without a mode, or when the mode shows none, the page.
dlmp.add_event_handler("player_action", dlmp.root, function(player, name, pressed)
    if name ~= MENU_ACTION or not pressed then
        return
    end
    local id = player:id()
    if pages[id] then
        if current[id] then
            close_page(id)
        end
        return
    end
    local mode = current[id] and modes[current[id]]
    if mode and call(mode, "menu", id) == true then
        return
    end
    open(player)
end)

-- A mode that stops sends its players to the default mode; its block of worlds stays reserved for its restart.
dlmp.add_event_handler("resource_stop", dlmp.root, function()
    local key = tostring(dlmp.source)
    for name, mode in pairs(modes) do
        if mode.root == key then
            modes[name] = nil
            for _, player in ipairs(dlmp.players()) do
                if current[player:id()] == name then
                    current[player:id()] = nil
                    to_default(player, name)
                end
            end
            print("modes: " .. name .. " stopped")
        end
    end
end)
