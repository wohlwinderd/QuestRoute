# QuestRoute simulator (`tools/sim`)

Runs QuestRoute's real Lua code headless (no game client) and plays a simulated character
from level 1, following the guide's NOW step each time. It is a regression check for routing
changes, in the spirit of a route "judge": does the guide ever stall, loop, lead with a step
you cannot do, or go empty while there is still work to do?

It is a developer tool only. `.pkgmeta` keeps `tools/` out of the packaged addon.

## Run

From the addon folder (needs Lua 5.1, for example `apt-get install lua5.1`):

```bash
lua5.1 tools/sim/sim.lua Human WARRIOR 60 150
```

Arguments: race, class, target level, hour limit. `--trace` prints every NOW step;
`--line` prints one markdown table row. Races: Human, Dwarf, Gnome, NightElf, Orc, Troll,
Scourge, Tauren.

```bash
tools/sim/judge.sh 60 150
```

runs every race and prints a markdown table.

## What it does

- `wow.lua` stands in for the WoW: Forever API: maps, player, quest log, completed quests,
  timers and inert frames. Map geometry is the client's own (`data/maps.lua`, generated from
  wago.tools DB2 `UiMap` and `UiMapAssignment` for build 1.60.1.70862 by `gen_maps.py`).
- `load.lua` loads every file in `QuestRoute.toc` in order, as the game would.
- `sim.lua` loops: `ns.Recompute()`, take the first unparked step, walk there in a straight
  line at 7 yd/s, then accept, work the objectives (time from `XP.WorkSecs`'s per-unit
  rates, kill XP for kill and loot objectives) or turn in (quest XP through `XP.Scale`).

When the guide has nothing in the zone, the simulated player does what a player would: heads
for the first quest elsewhere in the log ("empty zone"), else for the zone the "Suggested:"
line names ("zone hop"). With a full log and nothing doable it abandons and skips one quest.

## Reading the table

- **Loops / no-ops**: the NOW step could not be done (for example a pick-up you already have,
  or one you cannot take with a full log). This should be 0 or close to it.
- **Stuck**: the guide had nothing at all and no zone was suggested.
- **Empty zone / Zone hops**: how often the guide ran out of steps where you stand.
- **Abandons**: quests left behind because the log filled up with quests that cannot be done.

## Limits

Absolute hours are not realistic: the simulator has no flight paths, mounts, deaths, vendor
trips or class training, walks in straight lines (no terrain), and uses fixed objective counts
(8 kills, 6 items, 4 objects). Compare runs with each other, not with real play times.
Skyborne (Zephras Isle) has no start position yet.
