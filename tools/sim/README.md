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

Arguments: race, class, target level, hour limit. `--trace` prints every NOW step and trip;
`--line` prints one markdown table row; `--noflights` turns off flight paths, boats and
portals (another continent then costs a flat 15 minutes); `--nohearth` leaves the hearthstone
unused; `--nomount` keeps run speed after 40. Races: Human, Dwarf, Gnome, NightElf, Orc, Troll,
Scourge, Tauren, HighOrder and Windshaper (the Alliance and Horde Skyborne, starting on
Zephras Isle at *Coming of Age*, race IDs 95 and 96).

```bash
tools/sim/judge.sh 60 150
tools/sim/judge.sh 60 150 --noflights
```

runs every race and prints a markdown table (extra flags go to every run).

## What it does

- `wow.lua` stands in for the WoW: Forever API: maps, player, quest log, completed quests,
  timers and inert frames. Map geometry is the client's own (`data/maps.lua`, generated from
  wago.tools DB2 `UiMap` and `UiMapAssignment` for build 1.60.1.70862 by `gen_maps.py`).
- `load.lua` loads every file in `QuestRoute.toc` in order, as the game would.
- `sim.lua` loops: `ns.Recompute()`, take the first unparked step and travel there, then accept, work the objectives (time from `XP.WorkSecs`'s per-unit
  rates, kill XP for kill and loot objectives) or turn in (quest XP through `XP.Scale`).

Travel uses QuestRoute's own planner, `Travel.Suggest`: walking (run speed, mounted from 40
as the addon assumes) or, when faster, learned flights, boats, zeppelins, the tram and portals
from the bundled travel network. A flight master is learned when a walk passes within 60
yards of it in the zone you leave or arrive in, stored the way `Travel.LearnTaxi` stores it.

The hearthstone starts bound where the race starts (Northshire Abbey, Coldridge Valley and so
on). A trip uses it when `Travel.Suggest` routes through it, and it then has a 1 hour cooldown.
When the NOW step carries the guide's "Set your hearth here" tip (Legs.lua), the simulated
player binds there; the bind name is the nearest flight master's town, else the zone.

Parked steps are only taken when nothing else is left, and never a pick-up parked as
"quest log full", "no XP" or "in an enemy city": a player on a leveling run skips those.

When the guide has nothing in the zone, the simulated player does what a player would: heads
for the first quest elsewhere in the log ("empty zone"), else for the zone the "Suggested:"
line names ("zone hop"). With a full log and nothing doable it abandons and skips one quest.

## Reading the table

- **Loops / no-ops**: the NOW step could not be done (for example a pick-up you already have,
  or one you cannot take with a full log). This should be 0 or close to it.
- **Stuck**: the guide had nothing at all and no zone was suggested.
- **Empty zone / Zone hops**: how often the guide ran out of steps where you stand.
- **Enemy city**: trips that ended inside the other faction's capital. Should be 0.
- **Abandons**: quests left behind because the log filled up with quests that cannot be done.
- **Flight paths / Rides / Ride h**: flight masters learned, trips by flight, boat, portal or
  hearth (or flat continent hops with `--noflights`), and hours spent on them.
- **Hearths/binds**: hearthstone uses, and times the guide's set-hearth tip was followed.

## Limits

Absolute hours are not realistic: the simulator has no deaths, vendor trips or
class training, walks in straight lines (no terrain, so a walk can cross mountains or water
the planner does not know about), and uses fixed objective counts
(8 kills, 6 items, 4 objects). Compare runs with each other, not with real play times.
Both Skyborne runs use the Warrior class; which classes Skyborne can be is not modelled.

## Tuning (`tune.py`)

```bash
python3 tools/sim/tune.py --hours 150 --jobs 4
python3 tools/sim/tune.py --only LEG_RADIUS --needscale 0.6
```

A Forge-style search over QuestRoute's routing settings: Legs tunables (`Legs.T`) and
QuestRouteDB options, set per run with `--set=KEY=VALUE` (`--set=db.routeBand=3` for an
option). It tries one setting at a time (coordinate descent) and keeps a value only when the
mean hours to 60 over all races drops by at least 0.5%, at least 5 of 8 races get faster, no
race enters an enemy capital and loops do not grow. `--needscale` multiplies the simulated
kill / item / object counts; check a winner at 0.6 and 1.5 before changing a default.

First search (December 2026, 150 h cap): of 21 candidate values, only `LEG_RADIUS=900` passed
(118.9 h to 117.0 h), and it did not hold up: 0.6% slower at `--needscale 0.6` and 1.4% slower
at 1.5. The shipped defaults stayed. `routeBand`, `ANCHOR_CAP` and `ABOVE_DO=3` changed
nothing in these runs (legs mode does not read the band). Differences under about 2% between
two runs are within what small route changes cause, so treat them as noise.

## Terrain walking (`--terrain`, `--spf`)

By default walks are straight lines. With terrain grids baked from Shortest Path Forever's
walking maps (https://github.com/cjber/shortest-path-forever, GPL-3.0, Copyright (C) 2026
Cillian Berragan), walks follow the ground instead:

```bash
git clone --depth 1 https://github.com/cjber/shortest-path-forever ../shortest-path-forever
python3 -I tools/sim/bake_terrain.py ../shortest-path-forever   # writes tools/sim/terrain/0.bin, 1.bin (git-ignored)
tools/sim/judge.sh 60 150 --terrain   # walks follow the ground; QuestRoute plans with straight lines
tools/sim/judge.sh 60 150 --spf       # QuestRoute also gets the walks, as with Shortest Path Forever installed
```

`bake_terrain.py` reads the data files only; it does not run Shortest Path Forever's code.
It keeps each cell's surface (blocked, ground, water) and its steps to the eight neighbours,
merged into 32-yard cells, for Eastern Kingdoms and Kalimdor (other maps stay straight
lines). Floors, bridges, caves and drops are left out, so a town on several levels is
walked as its ground. `terrain.lua` runs A* over those cells (swimming costs 1.5 times as
much). `--spf` answers QuestRoute's `ShortestPathForever.API.EstimateWalks` calls from the
same grid.

First run (December 2026, 150 h cap, all 10 races reach 60):

| Walks | Mean hours to 60 | Range |
|---|---|---|
| Straight lines | 119.1 | 115.9–123.6 |
| Terrain, QuestRoute plans straight | 123.8 | 120.3–128.7 |
| Terrain, QuestRoute sees it (`--spf`) | 123.6 | 120.1–128.6 |

Ground walks are about 11% longer than the straight line, which costs about 4% of the total
time. Giving QuestRoute the walks gains only about 0.2 h, because the order of legs inside a
zone does not use walking times; only the travel choice (walk, fly, boat, hearth) does.

### Terrain-aware legs (`terrainLegs`)

`QuestRouteDB.terrainLegs = true` makes the order of stops inside a leg (nearest
neighbour, 2-opt, cheapest insertion, the next-leg and next-hub choice) use terrain walks
from `Pathing.lua` instead of straight lines; leg radius, hub and grouping distances stay
straight. It only acts when Shortest Path Forever or Polestar's router is loaded.

With `--spf --set=db.terrainLegs=true`, all 10 races: 123.0 h mean to 60 against 123.6 h
with it off: 3 races faster (Night Elf -4.6 h, Tauren -1.6 h, Troll -2.1 h), 3 slower (Orc
+1.9 h), 4 the same. That is below the 2% noise level and fails `tune.py`'s rule (5 of 8
races faster), so it stays off. Terrain walks are about 11% longer than straight lines almost
everywhere inside a zone, so they rarely change which stop is nearest. The simulator answers
every walk at once; in the game answers arrive over a few frames (at most 12 searches
pending), so the in-game effect would be smaller still.
