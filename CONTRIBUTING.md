# Contributing

Pull requests are welcome: fixes and features for the official modes, and new community modes. Every pull request runs
the tests of every resource in `resources/` on the server release in [`server-version`](server-version) and needs them
to pass. Pull requests are squash-merged.

## Community modes

A community mode is a resource in `resources/` that plugs into the mode coordinator. Players pick it on the mode page
and come back to Freeroam without reconnecting. [The coordinator's README](resources/modes/README.md) gives the
contract and the rules a mode follows.

### What the pull request brings

- The mode's folder, `resources/<name>/`, with its `resource.toml`, its scripts and its tests in `tests/`. The name
  uses lowercase letters, digits, `_` and `-`, and starts with a letter or a digit.
- A `README.md` in that folder with three sections:
  - **Maintainer**: the GitHub username of the person who maintains the mode.
  - **Running**: what to start besides the showcase resources, and any setting the mode needs.
  - **Test scenario**: the steps a reviewer plays in the game, and what each step should show.
- An `ends` date in the mode's card: the last day of its trial on the official server, in UTC. The author proposes a
  date, and the reviewer confirms it or agrees on another one.
- The pull request template, filled in.

Check the mode on the server release in `server-version` before you open the pull request: start it with the showcase
resources as the [README](README.md#running-the-showcase) shows, and play the test scenario.

### Review

The server runs resources as [trusted code](https://docs.darqline.com/server/#resources-run-as-trusted-code): a
virtual world keeps players apart in the game, but a resource's Lua API reaches the whole server. The reviewer reads
the whole mode, checks that it acts only on its own players, and plays the test scenario. A maintainer of this
repository adds an accepted mode to `official`, whose tests cover the moves between modes.

### The trial

- A merge does not put the mode on the official server. The operator enables a tagged version of this repository
  separately, after the review.
- The mode page shows the end of the trial on the mode's card. On the day after the `ends` date, the coordinator takes
  the mode off the page and sends its players to Freeroam. A pull request that moves the date extends the trial.
- A mode also leaves the rotation when its maintainer leaves or when it breaks, such as when its tests fail on a new
  server release and nobody fixes them. The operator then stops it on the official server.
- A mode that leaves the rotation keeps its source in this repository. A mode whose tests fail on a new server release
  moves from `resources/` to `retired/<name>/` with the pull request that raises `server-version`, and `official`
  drops it from its dependencies and tests: CI tests only `resources/`, so the mode no longer blocks the release.
- Anyone can take over as the maintainer of a mode that left the rotation and propose its return with a pull request
  that fixes it, moves it back to `resources/` if it was retired, and sets a new `ends` date.

## Server releases

When a new server release comes out, a pull request raises `server-version`, and every resource must pass its tests on
that release. The maintainer of a community mode fixes the mode's compatibility problems; a mode nobody fixes is
retired as [the trial](#the-trial) describes.
