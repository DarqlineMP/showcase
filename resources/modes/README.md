# modes

The mode coordinator of the official DarqlineMP server. A player picks a mode on its page when joining and opens it
again from the game with the Menu key (F3 by default; players can rebind it). The coordinator moves players between
modes and sends them to the default mode, Freeroam, when a mode lets them go or stops. It holds no rules of any mode.

It also owns two things that apply to every mode: chat reaches only the players in the sender's virtual world, and the
operator's console commands `ban <player id | ip> <minutes, 0 for good> [reason]`, `unban <ip>` and `bans`.

## Writing a mode

A mode is an ordinary resource. It lists `modes` in its dependencies, exports the functions below and registers from
its `resource_start` handler:

```toml
name = "racing"
type = "gamemode"

[server]
scripts = ["server.lua"]
dependencies = ["modes"]
exports = ["admit", "enter", "leave", "card", "leave_warning", "menu"]
```

```lua
local modes = dlmp.import("modes")

dlmp.add_event_handler("resource_start", dlmp.resource_root, function()
    local block = modes.register({
        resource = "racing",
        title = "Racing",
        description = "Circuit races for up to eight drivers.",
        order = 10,
        worlds = 4,
        ends = "2027-03-31",
        root = tostring(dlmp.resource_root),
    })
    -- block.first .. block.first + block.count - 1 are this mode's worlds.
end)
```

The coordinator calls back into the mode because the mode depends on it; nothing about the mode goes into the
coordinator's manifest.

A complete mode to start from is Grove Deathmatch: its [manifest](../deathmatch/resource.toml),
[server.lua](../deathmatch/server.lua) with every export, and [tests](../deathmatch/tests/deathmatch.lua). To try a
change, run the showcase with `deathmatch` in the startup list, set `WIN_KILLS` to 5 in the server's copy,
`resources/deathmatch/server.lua` in the server folder, and run `resource reload deathmatch` in the server console: the
reload reads that copy, not this repository. The reload stops the mode, so its players go to Freeroam; pick
Grove Deathmatch on the mode page again, and its card says "First to 5 kills wins". `darqlinemp-server test deathmatch`
then shows the tests that still expect 10.

### What the coordinator exports

| Function | Use |
|---|---|
| `register(card)` | Called once from `resource_start`. `card.resource` is the mode's resource name, `title` and `description` show on the page, `order` sorts the cards (lower first), `worlds` is how many virtual worlds the mode needs, `ends` (optional) is the last day the mode is on the page (`YYYY-MM-DD`, UTC), `root` is `tostring(dlmp.resource_root)`. Returns `{ first, count }`, a block of worlds no other mode gets; a mode that restarts gets the same block. A bad card raises an error. |
| `release(mode, id)` | The mode lets player `id` go after dropping its own state of the player; the player goes to Freeroam. |
| `choose(id)` | Opens the mode page for player `id`, for a "Change mode" item in the mode's own menu. |

### What a mode exports

| Function | Contract |
|---|---|
| `admit(id)` | Whether the mode takes player `id` now: `true`, or `false` and a reason the page shows. It changes nothing. |
| `enter(id)` | Take player `id`: move the player into the mode's world and spawn or reposition them. Return `true`, or `false` and a reason; a mode that refuses here after `admit` said yes sends the player to Freeroam. The player may not have spawned yet, may be dead, or may come from another mode with their skin and weapons. |
| `leave(id)` | Drop everything the mode holds for player `id`: its state, entities, HUD lines, team and open views. Do not move the player: the next mode places it. |
| `card()` | Live data for the page: `{ players = <number>, status = <short text or nil> }`. |
| `leave_warning(id)` | A short text when leaving now costs player `id` something (a place in a running match), or `nil`. The page asks the player to confirm before it moves them. |
| `menu(id)` | Open the mode's own menu for player `id` and return `true`; anything else makes the Menu key open the mode page. |

### Who drops a player's state

A player is in one mode at a time. Whenever a player leaves a mode, the old mode lets go before the next mode places
the player, so the old mode sees the player where it left them. Whether the coordinator calls `leave` depends on how
the player leaves:

| The player leaves because | The coordinator | The mode |
|---|---|---|
| the mode page moves them to another mode | asks the new mode's `admit`, calls the old mode's `leave`, then the new mode's `enter` | drops its state in `leave` |
| the mode calls `release(mode, id)` | sends the player to Freeroam without calling `leave` | drops its state before it calls `release` |
| the mode's `ends` date has passed | calls the mode's `leave`, then sends the player to Freeroam | drops its state in `leave` |
| the mode stops | sends its players to Freeroam without calling `leave` | undoes, in its own `resource_stop` handler registered with `{ priority = "high" }`, the player state that outlives the resource, such as a frozen player or HUD lines. The high priority runs it before the coordinator's handler, which moves the players into Freeroam: at the normal priority, Freeroam could set a HUD line first and the old mode's cleanup would then clear it |
| the player disconnects | forgets the player and calls nothing | drops its state in its own `player_disconnect` handler, through the player handle the event passes |

### Rules

- A mode acts only on its own players. Every resource hears the events of every player, so check membership in each
  handler, and send HUD lines, notifications and announcements to your players, not to `dlmp.root`.
- Restart `modes` only together with the modes.
- A mode with an `ends` date shows it on its card. From 00:00 UTC on the next day the coordinator keeps the mode off
  the page, on any server. The mode keeps running until the operator stops it. The default mode has no end date.
- Before a player's first choice it is in no mode and has not spawned. When `modes` starts with players online, each
  of them gets the page, in no mode.
