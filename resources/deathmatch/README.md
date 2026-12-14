# deathmatch

Grove Deathmatch, a community mode: everyone against everyone on Grove Street, in the mode's own virtual world. A kill
counts for the killer, a player respawns on the street three seconds after a death, and the first player to 10 kills
wins the round. Then every count starts again. Health and armor pickups stand on the street. The Menu key shows the
kills table, with a **Change mode** button that opens the mode page.

## Maintainer

[@DarkStussy](https://github.com/DarkStussy)

## Running

Copy `deathmatch` into the server's `resources/` with the showcase resources and add it to the startup list:
`DARQLINEMP_RESOURCES_STARTUP=accounts,modes,freeroam,gangwars,deathmatch`. It needs no settings.

Its card sets `ends = "2027-01-31"`. From February 1, 2027 (UTC), the coordinator keeps the mode off the mode page on
any server, a local one too. To play it after that date, set a later `ends` in `server.lua`.

## Test scenario

Two players, A and B.

1. A joins. The mode page shows the Grove Deathmatch card with its end date. A picks it and spawns on Grove Street
   with a Desert Eagle, an M4, armor and pro skill with every weapon; the status line shows `Kills 0`.
2. B picks Freeroam and drives to Grove Street. A and B do not see each other.
3. B opens the mode page (Menu key, then **Change mode**) and picks Grove Deathmatch. A kills B: A's status line shows
   `Kills 1`, both see the kill in the kill feed, and B respawns on the street after three seconds.
4. A presses the Menu key: the kills table lists A with 1 kill. **Change mode** opens the mode page; picking Freeroam
   asks A to confirm that its kills are lost. A confirms and appears in the city.
5. The operator runs `resource stop deathmatch` in the server console while B plays it: B goes to Freeroam without reconnecting,
   and the card leaves the mode page.
