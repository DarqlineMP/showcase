# DarqlineMP Showcase

The Lua resources of the official DarqlineMP server, `play.darqline.com`. DarqlineMP is a multiplayer platform for Grand
Theft Auto: San Andreas – The Definitive Edition; its server and Lua API live in
[DarqlineMP/server](https://github.com/DarqlineMP/server).

A player picks a mode when joining and can switch modes later without reconnecting. Each resource is a folder in
[`resources/`](resources/), laid out as in a server's own `resources/` folder.

| Resource | What it is |
|---|---|
| [`modes`](resources/modes/README.md) | The mode coordinator: the mode page, moves between modes, chat per virtual world and operator bans. It has no rules of its own, and every mode, including a community mode, plugs into it the same way. |
| `freeroam` | The default mode: the open city with a garage, free mod shops and Pay'n'Sprays, time trials, group races, the intercept and records. |
| `gangwars` | Four gangs fight for the zones of Los Santos over a season, with a treasury, an arsenal and ranks. |
| [`deathmatch`](resources/deathmatch/README.md) | A community mode on trial: everyone against everyone on Grove Street. |
| `official` | Tests only: it depends on every mode to test the moves between them. The server does not run it. |

## Running the showcase

The resources are written for the server release named in [`server-version`](server-version). Download that release
from [DarqlineMP/server releases](https://github.com/DarqlineMP/server/releases): the server archive for your system
and the resources archive, which brings the `accounts` resource the modes depend on. Then:

1. Unpack the resources archive next to the server, so the server folder holds `resources/`.
2. Copy the folders of this repository's `resources/` into the server's `resources/`.
3. Start the server from its folder with the modes in its startup list. On Linux:

   ```sh
   DARQLINEMP_RESOURCES_STARTUP=accounts,modes,freeroam,gangwars ./darqlinemp-server
   ```

   On Windows, in PowerShell:

   ```powershell
   $env:DARQLINEMP_RESOURCES_STARTUP = "accounts,modes,freeroam,gangwars"
   .\darqlinemp-server.exe
   ```

   Add a community mode's name to the list to play it too, for example `deathmatch`.
4. In the DarqlineMP launcher, open **Direct connect** and connect to `127.0.0.1:23277`. The game opens on the mode
   page. The launcher must be on the same protocol revision as the server release
   ([Connect to it](https://docs.darqline.com/start/#connect-to-it)).

The official server also sets `DARQLINEMP_AUTH_RESOURCE=accounts`, so players keep their profile through the
launcher. Without it, everyone joins as a guest. [Hosting](https://docs.darqline.com/server/) covers the rest of the
server's settings.

## Tests

Each resource keeps its tests in `tests/`. With all of this repository's resources in the server's `resources/`, run a
resource's tests from the server folder:

```sh
darqlinemp-server test modes
```

CI runs the same tests on every push and pull request, on the server release in `server-version`. When a new server
release comes out, a pull request that raises `server-version` must pass them on that release. The official server
runs a tag of this repository only on the server release that the tag names.

## Contributing

Fixes and new community modes come as pull requests: [CONTRIBUTING.md](CONTRIBUTING.md) says what a community mode
brings, how it is reviewed and how its trial on the official server works.

## License

The resources and maps are under the [MIT License](LICENSE); copyright 2026 darkstussy and DarqlineMP contributors. The
Exo 2 font in each resource's `ui/fonts/` is under the SIL Open Font License 1.1 (`exo2-ofl.txt` in that resource).

The licenses do not cover the DarqlineMP name or logo: see
[TRADEMARKS.md](https://github.com/DarqlineMP/server/blob/main/TRADEMARKS.md).

DarqlineMP is an independent, non-commercial project. It is not affiliated with, endorsed or sponsored by Rockstar
Games or Take-Two Interactive. Grand Theft Auto and Grand Theft Auto: San Andreas are trademarks of Take-Two
Interactive Software, Inc. You need your own legal copy of the game to use DarqlineMP.
