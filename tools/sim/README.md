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

## Comparing two versions (`compare.py`) and finding waste (`waste.lua`)

```bash
python3 tools/sim/compare.py old "--set=db.trips=false --set=db.parkFar=false" new "" --seeds 1,2
luajit tools/sim/waste.lua Orc WARRIOR 60 150 --seed=1
```

`compare.py` runs each variant for every race and seed, one process per core (luajit when
installed), and gives the paired difference with its standard error; a change under about
twice that is noise. `--seed=N` varies every quest's objective counts by up to 20%.
`waste.lua` charges every hour to a quest and lists the worst paid quests and longest trips.
Windows and map pins are left out of a run unless `--ui` is given; the route is the same.

December 2026, next zone (`Trips.lua`), long trips last (`Route.FarTrip`) and near steps in
the batch order of test version 1.18.0, all off against all on (measured before 1.21.0, which
dropped batch order and brought newer quest data; runs now take about 87 to 93 h):

| Runs | Before | After | Change |
|---|---|---|---|
| 10 races | 117.8 h | 83.8 h | -28.8% (+-1.4) |
| Objective counts x0.6, 6 races | 123.9 h | 110.6 h | -10.7% (+-1.0) |
| Objective counts x1.5, 6 races | 114.0 h | 82.1 h | -28.0% (+-2.0) |
| `--terrain`, 6 races | 124.3 h | 89.1 h | -28.3% (+-2.1) |
| `--noflights`, 6 races | 135.3 h | 91.5 h | -32.4% (+-1.4) |

"Before", an empty zone sends the simulated player to the first quest elsewhere in the log,
then to the suggested zone. That stands in for a choice the old guide left to you, so part of
the gain depends on how well you would have chosen yourself. Next zone alone gave about 5-7%, long trips
last about 15% more, near steps about 6% more. Tried and dropped: leaving a zone early for a
better one (no gain). Batch order itself was about 2% slower and is gone.
The thresholds 0.15 to 0.3 for long trips gave nearly the same result.

## Playing the default guide from level 1 (`play.lua`)

```bash
luajit tools/sim/play.lua Human MAGE 60 --noui --seed=1
```

Plays the log-only guide and checks it at every update: Lua errors, pick-ups or duplicates in the
route, quests that can be done here but are missing, zone advice that does not fit the level, a
step or target that changes while walking to it, and getting stuck. No lines under the summary
line means nothing was found. `--noui` leaves the windows out, `--trace` prints every step,
`--now` runs the route search at once instead of a few milliseconds per frame.

`--chaos` adds a player who misbehaves: wanders, flies across, hops zones, abandons, skips and
restores, takes quests from anywhere, reloads, levels at odd moments. `--dungeons` leaves mid-zone
for a dungeon and comes back one or two levels higher, sometimes five to eight. Each act has its
own check, for example that a grey quest never sits above a worthwhile one and that nothing from
outside shows inside the dungeon.

`--flaky` makes the game return nothing, too little or errors for a moment (13 kinds) and fails
quests; the route has to come back as it was. `--settings` changes options at random, the old
route included. `--foreign` gives every zone another name, as on a client in another language.
`--fine` updates every 40 yards of a walk (about ten times as many checks), `--hidelow` turns on
"Hide low-value steps".

## One zone, quests already in the log (`zones.lua`)

```bash
luajit tools/sim/zones.lua --quests=12 --seed=1
luajit tools/sim/zones.lua --zone=1444 --trace
```

This is how the guide is used by default: no pick-up steps. The character starts at a quest
giver with N quests of the zone in the log, follows the NOW step and takes follow-ups from the
NPCs it turns in at. Yards walked with the older order against `Loop.lua`, 66 zone and faction
pairs (straight lines, level held, the full search done at once):

| Quests | Seed | Older | Loop | Change | Shorter in |
|---|---|---|---|---|---|
| 8 | 3 | 728,917 | 647,873 | -11.1% | 55 of 66 |
| 12 | 1 | 783,736 | 666,285 | -15.0% | 59 of 66 |
| 15 | 4 | 800,819 | 689,868 | -13.9% | 57 of 66 |
| 18 | 2 | 837,812 | 703,612 | -16.0% | 59 of 66 |

`sim.lua` (level 1 to 60) needs a source of quests, so it turns the pick-up steps and next zone on.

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

Ordering the stops inside a leg by terrain walks was also tried (commit b420e89, since
removed): 123.0 h against 123.6 h, 3 races faster, 3 slower, 4 the same, which is within noise.
