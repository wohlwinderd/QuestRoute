# Third-party notices for QuestRoute

QuestRoute is a standalone World of Warcraft: Forever addon (GPL-3.0). It does not require
Questie, QuestieDB, Shortest Path Forever, or InFlight to be installed. The notices below
cover data that is bundled inside QuestRoute.

## QuestieDB (Forever)

- Project: https://github.com/Questie/QuestieDB
- Data used (since QuestRoute 1.20.0): QuestieDB **1.1.15**, commit
  `8599550e450f1266e2b537492db67f45e3f961b2` (December 21, 2026), Forever export.
  Earlier: v1.1.11 (tag `v1.1.11`, commit `3544060832c89501431f34cad50f08a036cb137c`, release
  asset `QuestieDB-1.1.11-Forever.zip`, December 6, 2026), then 1.1.15 at commit
  `8495a119bb78f3eddcffe5d4557794247396566b` (December 15, 2026).
- Authors (from the QuestieDB TOC): code by Logonz; data by Muehe, TheCrux (BreakBB),
  Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else who contributed to
  Questie and QuestieDB.
- Licence: GNU General Public License v3.0. QuestRoute is GPL-3.0 as well; the full licence
  text is in `LICENSE`.
- What is bundled (`Data/QDB_Quest.lua`, `Data/QDB_NPC.lua`, `Data/QDB_Obj.lua`,
  `Data/QDB_Item.lua`, and `Data/QDB_Req.lua` with profession and reputation
  requirements from QuestieDB 1.1.15): a compact conversion of QuestieDB's Forever export
  (`tools/export-forever.lua --include-authored`: Forever quest, NPC, object and item
  databases), converted to Forever uiMap coordinates with QuestieDB's
  `support/Forever/Zones` tables, plus Forever quest XP (`xpDB-traces.lua`, then
  `xpDB-classic.lua` from `support/Forever/QuestXP`). Spawns are clustered and capped; quest
  text is not included. The generator is `tools/gen_questiedb.py` (QuestRoute, GPL-3.0; a
  development tool, not part of the addon download).
- Older layer, still bundled: `Data/Forever_*.lua` from QuestieDB v1.1.3 Forever traces and
  authored fixes (used only for quests the QuestieDB data above does not have).
- Only Forever-flavor data is used; no Era/TBC/Wrath/other flavor inputs.
- Changes: QuestRoute re-encodes the data (field selection, clustering, string packing). It is
  not the QuestieDB database format and is not loaded by, or loaded from, QuestieDB.
- QuestRoute is standalone: it does not need, detect or read QuestieDB or Questie at runtime.
  It does not use the Questie name or logo as branding; "QuestieDB" is credited here as the
  data source.

## Shortest Path Forever

- Project: https://github.com/cjber/shortest-path-forever
- Author: cjber
- Licence: GPL-3.0-or-later
- What is bundled: a compact travel network (taxi nodes and directed flight times,
  docks, boats, zeppelins, lifts, the Deeprun Tram, public portals, and island
  landmass boxes) derived from SPF's `Data/` tables. The full navigation mesh is not
  shipped (about 10.8 MB).
- SPF itself cites wago.tools DB2 tables for Forever build 1.60.1.70862
  (TaxiNodes, TaxiPath, TaxiPathNode, TransportAnimation, and related) and
  CMaNGOS classic-db (https://github.com/cmangos/classic-db, GPL-3.0).

## Polestar (optional terrain walking times, since 1.7.6)

- Project: https://github.com/fitzforge/polestar (Polestar Guides, CurseForge:
  https://www.curseforge.com/wow/addons/polestar), Copyright (c) 2026 The Polestar
  authors (0xFitz / fitzforge). Licence: GPL-3.0-or-later.
- Polestar's walking router (`Polestar_Nav`, global `Polestar_NavEngine`) started from
  Shortest Path Forever v1.16.0, Copyright (C) 2026 Cillian Berragan
  (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later).
- What QuestRoute uses: `Pathing.lua` prefers Shortest Path Forever's documented public API
  (`ShortestPathForever.API` versions 1 and 2, `EstimateWalks` and `NavVersion` when present)
  when that addon is loaded. If it is not, it calls Polestar's public router (`Available`,
  `Resident`, `FindCost`) on the copy an installed Polestar has already loaded. No Polestar or
  Shortest Path walking-map data is bundled; QuestRoute never loads `Polestar_Nav` itself.
  Polestar's shipped walking maps are partly drawn from Leffe's private navigation maps (used
  by Polestar with Leffe's permission), so QuestRoute does not copy or redistribute them.
- Without either addon, QuestRoute uses its own straight-line estimate.

## InFlight (flight durations)

Some directed taxi durations in the bundled travel network come from InFlight's classic
measurements, as already compiled by Shortest Path Forever (266 of 286 paths measured;
the rest estimated at 32 yards per second).

```
MIT License

Copyright (c) 2009-2024 TotalPackage, 2022 Deranjata, 2025-2026 LudiusMaximus

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

InFlight source reference used by Shortest Path Forever:
https://github.com/LudiusMaximus/InFlight/tree/2efdd7ba6d0e094edf84a04eeb40c038f004ea52

## OpenMap (optional, since 1.9.3)

- Project: https://www.curseforge.com/wow/addons/openmap
  (source: https://github.com/openmap-world/openmap)
- Licence: MIT.
- What QuestRoute uses: the documented public `OpenMapAPI` (canvas positions,
  art frame level, view-change callbacks) when OpenMap is loaded, so the route
  line and step pins sit on OpenMap's stitched world map. No OpenMap source or
  media is bundled. If OpenMap is missing or its API errors, QuestRoute uses
  Blizzard's WorldMapFrame canvas as before.

## Factoruide Guide (window structure idea, since 1.9.0)

- Project: https://www.curseforge.com/wow/addons/factoruide-guide
  (source: https://github.com/brouznouf/factoruide)
- Licence: MIT, Copyright (c) 2026 Factoruide contributors.
- What QuestRoute took: the idea of arranging the guide window as a header, a NOW section
  (current step and steps at the same spot), a NEXT section of compact lines with a "+ n steps"
  expander, a thin XP bar and tools that appear while the mouse is over the window. That is an
  idea, not code. QuestRoute's window is written from scratch and looks different: since 1.9.1 it
  is drawn with Blizzard's own frame textures, fonts and status bars (or ElvUI's / Tukui's media
  when those are loaded). No Factoruide source file, texture, media file, colour value or font
  size table is included, and Factoruide's quest data (GPL-3.0) is not used. The notice is kept
  because the arrangement began there.

MIT licence text (Factoruide):

```
MIT License

Copyright (c) 2026 Factoruide contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## CMaNGOS classic-db

Quest names, levels, race/class masks, prerequisites and related filters in
`Data/Quests_*.lua` come from CMaNGOS classic-db (GPL-3.0). Those files may still
contain Classic spawn positions; QuestRoute does not use them as a location source.
See the README "About the quest database" section.
