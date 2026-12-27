# QuestRoute changelog

## 1.20.0 — December 21, 2026

- **The loop planner (new default, `/qroute planner loop|classic`).** Works only from the quests in your log: every objective area in the best order, then one trip back to hand them all in. A turn-in is slotted in early only when it costs under 100 yd. The order is kept while you play and re-planned only when your quests change, you change zone, or you wander far from the route.
- **PICK UP HERE.** At a hub, quests within 150 yd from 3 levels below you up to the Difficulty setting's top (Relaxed: your level, Normal: +1, Challenging: +2; class quests up to +2), class quests first. They stay out of the route until accepted. Click to point the arrow at the giver; shift-click to skip.
- **Zone advice.** On reaching a hub, and at most every 5 minutes, the footer says if you outlevelled the zone or another zone fits better.
- **Arrow fade.** The arrow fades inside a quest's objective area (60 yd in, 90 yd out). `/qroute arrowfade off` keeps it solid.
- **Kept from earlier versions.** Selected quest first, then your class quests here; watched quests swept first; dungeon and raid objectives after the loop; red, gather-separately and above-level class quests parked last; prerequisites first; the next-quest-hub step when nothing is left nearby. Hide low-value steps no longer reshuffles the order every update; the classic skin's distance line keeps updating under a zone advice line; elite and group pick-ups are tagged. A pick-up that is already a route step is not listed again under PICK UP HERE.
- **Command hints display correctly.** WoW reads `|n`, `|c`, `|t`, `|h`, `|a` and `|r` as formatting codes, so hints such as `relaxed|normal|challenging` lost letters or broke lines ("relaxed\nnormal" showed as "ormal"). Every hint in chat, tooltips, the Options and Commands pages, the tour and the in-game changelog now shows its `|` separators.
- **Zone filter in Alterac Mountains.** Where the game's map for the spot you stand on cannot be read as a zone, the current-zone filter used to let every quest in your log through (Durotar and Mulgore steps while questing in Alterac). It now filters by the zone's name when that is a known zone.
- **No early trip back across a zone border.** Quests done in Alterac Mountains but handed in at Tarren Mill (Hillsbrad) were not counted for the Tarren Mill hub, so a finished quest there (Infiltration) was sent back first while Prison Break In and Stone Tokens were still open. A turn-in up to 2,500 yd over a zone border now counts for its hub, so the hub waits for those quests.
- **No more trips to another zone for a quest only highlighted in the log.** The quest log and map select a quest on their own when they open; that selection was taken as "do this first" and could send you across the world (Hinterlands at level 48: Turn in Grim Message at Grom'gol, Stranglethorn Vale, as NOW). A selection made as the log opens is ignored, and a quest only selected in the log no longer pulls in a step from another zone. Clicking a quest in the objective tracker or on the map still puts it first.
- **Grab everything at the hub before heading out.** Standing at a quest hub (within 150 yd), its turn-ins and then its pick-ups that fit your level come first, even while you still have objectives open, so one trip out covers the old and the new quests. Before, pick-ups only showed once your log was empty.
- **Easiest quests first.** The route does your quests in this zone from the lowest level to the highest; quests of the same level are done in the shortest walk, and quests in the same spot (150 yd) are done together. Elite and group quests are now part of the loop, just after the solo quests of their level.
- **The route stays put when you pick up a quest on the way.** A quest accepted while you are out goes to the end of the route, whatever its level. Quests picked up together at a hub are planned together, and leftovers are sorted in when the next loop starts.
- **Prerequisite turn-ins first.** A finished quest that opens another quest in this zone for you (your faction, your level window, not done yet) is handed in first. Every other turn-in waits for the end of the loop, or is slotted in when it costs under 100 yd.
- **Tracked and class quests no longer jump ahead** (`/qroute classfirst` turns class-first back on). A quest you click still goes first, but only when it has a step in the zone you are in.
- **The route is re-planned when you arrive somewhere new.** The order was kept from wherever it was first planned (for example before you flew in), so standing at Revantusk Village it still sent you to the far west of the Hinterlands first and then back east. Each update now compares the kept order with a plan from where you stand and switches when that saves at least 300 yd (or a fifth of the walk).
- **Zone suggestion by quests left for you.** The suggested zone is now the one with the most quests you have not done yet in your level window (3 below you up to the Difficulty's top, as PICK UP HERE), for your faction, counted from the bundled quest data; quests you turn in are taken off at once. Before, the pick came from the zones' official level ranges alone and often named a thin zone (level 28 Alliance: Thousand Needles with 6 quests, Duskwood has 51). The zone you are in stays the pick while it has at least 60% of the best zone's quests; a zone on another continent needs a third more; your starting zone comes first up to level 10; Zephras Isle is suggested only to Skyborne. The footer now shows the count, for example "Duskwood (18-34) · 27 quests". Checked at every level 1-60 for every race on all three Difficulty settings. The official ranges are still shown and used when no data is available.
- **Zone level ranges from the Mobalytics Forever zone map.** 38 zones now show the map's questing ranges (for example Duskwood 18-30, The Barrens 10-25, Stranglethorn Vale 30-45) instead of the wider in-game group finder ranges, which are kept in the data. Zephras Isle, the Riverglades, Shen'dralas, Burning Steppes and Mount Hyjal keep their earlier ranges.
- **PvP quests left out.** Battleground quests (Alterac Valley, Warsong Gulch, Arathi Basin), Darkspear Islands PvP quests and Field of Honor weeks (247 quests, mostly from battlemasters in the capital cities) are no longer suggested as pick-ups, counted for zone suggestions, or put in the route.
- **Quest data updated to QuestieDB of December 21, 2026 (Forever).** 35 quests added (6,150 in all), about 200 corrected (givers, turn-ins, levels, race and class limits, prerequisites), and NPC and object spawns refreshed from QuestieDB's newer Forever traces. The Ruins of Lordaeron quests now count as dungeon quests, as QuestieDB sorts them. The generator is back in the source as `tools/gen_questiedb.py`.
- **Objective next to you first.** A new plan starts with an objective area right next to you (150 yd) when that adds at most 150 yd, instead of saving it for the end of the loop (Mulgore: Kyle's Gone Missing in Bloodhoof Village came last).
- **Steadier next step.** While you walk, the next step no longer swaps between a turn-in and an objective: a hub keeps its place in the plan instead of being re-placed by cost each update (Wetlands: The Greenwarden and Ormer's Revenge took turns). When the nearest spot of an objective moves next to you (within 150 yd), that area is done first instead of after a long walk out and back (Tirisfal: A New Plague). Checked on 20 real zones: 0 early turn-ins, 0 far-away target swaps mid-walk, 860 yd walked per quest (was 878).
- **Smoother questing (tested on real zones).** A new simulator quests 20 real zones from the bundled Forever data (pick-ups at hubs, objectives, turn-ins, chains). Fixes from it: the route starts with the objective next to you instead of walking 286 yd out and working back (Deathknell: Discipline 5 yd away came last); a ready turn-in is handed in first only when you are at its NPC (40 yd), not anywhere within 150 yd, so you no longer walk back to the hub between two nearby objectives; the loop of objective areas ends at the hub you hand most quests in at. Leaving open objectives behind and coming back for them: 10 times to 2 over the 20 zones, 878 yd walked per quest (classic planner: 902).
- **Faster updates.** When the game's map markers arrive a moment after you accept a quest, the route updates right away instead of waiting for the next quest event.
- **Setup check.** On a character's first login QuestRoute reports how many completed quests it found; those and quests with missing prerequisites are never suggested. `/qroute rescan` reads them again.

## 1.19.0 — December 21, 2026

- **A calmer guide window (new default look, `/qroute skin clean`).** Dark panel with soft rounded corners and one gold accent; the current step on a soft card; quest icons instead of dots in NEXT; distance, XP and time on one quiet line; a one-line footer with the suggested zone under it. Quest names keep their difficulty colour and level. `/qroute skin blizzard` restores the previous look.

## 1.18.0 — December 21, 2026

- **Batch order.** Do every objective in your log first, then every turn-in, then the next pick-ups, then repeat. A quest is no longer slotted in for turn-in the moment it finishes. Nearest-first order is kept inside each phase; the quest you pick still comes first. `/qroute batch off` (or the Quests-tab checkbox) restores the old order.
- **Footer fix.** With nothing in your zone, "No quests in this zone | N dungeon hidden" and the "Suggested:" line are shown in the footer next to Nearby instead of on top of the OBJECTIVES header.

## 1.17.2 — December 19, 2026

- Fixed the item / hearth button on the NOW step doing nothing when clicked. The button sits on top of the NOW row, which is a clickable row drawn above it, so the row took the click instead. The button now sits above the NOW row, so a click uses the quest item or your hearthstone. Hover tooltips and Alt-drag still work, and the button still stays off the guide window so the window is not protected in combat. No new files, so /reload is enough.

## 1.17.1 — December 18, 2026

- Fixed the suggested zone line disappearing from the bottom of the guide. The distance update that runs as you move was replacing the 'Suggested:' line with a second copy of the distance and time.
- Quests you are tracking (on the quest watch list) now come before quests you are not tracking. A quest you select yourself still comes first. Tracked quests in your current zone lead the steps there, and tracked quests in other zones lead the steps for other zones, after your current zone is finished. Parked steps stay at the bottom, and a quest still never comes before its prerequisite. Tracking or untracking a quest updates the route.

## 1.17.0 — December 17, 2026

- Custom graphics and UI refresh: ships a lean custom `Textures/` pack (outlined chevron arrow with green/amber/red heading tint and arrival checkmark, numbered map pins, and distinct Accept, Turn-in, Objective, Travel, and Hearth step icons). World map lines now highlight the active leg in bright solid gold while dimming lookahead legs 2–7, and fixed the minimap button hover black-square bug on 1.60.1.
- Route feel helpers on top of 1.16.2's fast zero-crossing core: added a compact, non-reordering "While you're here" drawer (1–3 muted rows docked under NOW with `+Xs` detour tags, auto-hidden when empty, combat-lockdown safe), mid-zone resync on login/reload/zone entry, detour-based catch-up parking for reduced-XP quests over 60s off-route (protecting prerequisites, ready turn-ins, class quests, and your selected quest), and sticky active-step hysteresis so moving past `MOVE_REROUTE` does not whip the arrow.
- Forever quest data refreshed to QuestieDB v1.1.15 Forever (GPLv3, December 15, 2026): updated both the bundled QDB tables (1.1.11 to 1.1.15) and the Forever trace/authored tables (1.1.3 to 1.1.15; +921 quests, +197 NPC spawns, +56 object spawns) with fresh Forever XP, Hyjal/centaur faction fixes, and new zone data.
- Performance and onboarding: hoisted shared map-pin tooltips to eliminate redraw closure churn, short-circuited stationary minimap redraws, and trimmed first-run onboarding to a 2-step quickstart (full 12-page guide remains available via `/qroute tutorial`). Adds new Lua and Texture files: a full game restart is required (not just `/reload`).

## 1.16.2 — December 14, 2026

- Routes now go to the nearest step first, everywhere in the zone, and finish one place before moving to the next. The lines on the world map no longer cross themselves. This fixes steps that were taken in the guide's order instead of by distance: for example in Elwynn Forest, Speak with Gramma 460 yards away led while Goldtooth, right next to you, waited. When steps are about equally near, a turn-in comes before an objective and an objective before a pick-up, and a quest's pick-up, objective and turn-in always stay in that order. Checked with a simulated character for every starting zone and both factions, level 1 to 60: no far step ahead of a near one, no walking back and forth between places, and crossing lines in 2 of 92,603 route plans instead of 4,973, with 7 to 15 percent less distance walked and 9 to 22 percent fewer backtracks than 1.16.0. When the only way to remove a crossing is to leave a place and come back to it, the route does that (in about 6 of every 10,000 plans); otherwise each place is done in one piece. The two crossings left are cases where uncrossing the lines would send you to a step more than 400 yards away while one 200 yards away waits, and that rule comes first. Your selected quest still goes first, and class quests keep their rules.

## 1.16.1 — December 14, 2026

- Fixed routes that sent you away while nearby steps waited, and routes that zigzagged between places. Reported by a level 8 Dwarf Paladin in Kharanos, who was told to turn in Evershine at Brewnall Village about 800 yards west while Kharanos steps were still open, with the world map lines running back and forth. A check of every starting race, both factions and Skyborne, from level 1 to 60 found the same kinds of problems in other zones. Since 1.15.2 every ready turn-in in your zone went to the top of the route, however far away, and steps at one place could be split up by steps somewhere else. Now the route is grouped by place (steps within about 300 yards of each other): steps near you come first, unless the route leads with one of your class quests, and each other place is done in one trip, keeping the planner's order inside a place. A ready turn-in still leads when it is within 250 yards of you, close to the step that leads and not far from you, or no farther than that step when nothing is near you. Red and over-level quests, gather-separately item quests and class quests above your level are still parked, class quests are still only for your class, and a quest you select yourself still comes first. The world map lines follow the step order. /reload is enough; this version adds no new files.

## 1.16.0 — December 14, 2026

- The navigation arrow now turns into a green check mark when you reach the quest giver of an Accept or Turn in step: within 12 yards, or when its quest or gossip window is open nearby. It switches back to the arrow when you move more than 18 yards away (a little leeway so it doesn't flicker) or when the step moves on. Objective steps (kill, collect, use, explore), travel and next-hub steps, and the corpse arrow keep the normal arrow. The check uses the game's own ready-check texture, so no new file is added and /reload is enough.

## 1.15.2 — December 7, 2026

- Fixed the guide leading with a quest you can't reasonably do yet. A level 21 Warrior in the Barrens was sent to "Complete Brutal Armor (30)", a red Warrior class quest whose items (Iron Bar and others) have no drop source in the data, while four quests were ready to turn in. Now: red (way over level) quests in your log, and item-collection quests with no mob or object drop source (crafted or vendor items), are parked at the bottom of the route and never lead; the meaningless time and XP/h estimate is not shown for them, and they are tagged "gather separately". Ready turn-ins in your zone go before starting a new objective. Class quests above your level no longer lead, and a class lead-in that hands you on to a much harder class quest at the same NPC (Speak with Thun'grim to Brutal Armor) is held back until you are closer to its level. A quest you select yourself still comes first. /reload is enough; this version adds no new files.

## 1.15.1 — December 7, 2026

- The Kill / Talk / Collect label under the quest icon on nameplates is gone: it sat over the right end of the health bar and covered the mob's level. Nameplates now show only the quest icon and the progress count (such as 0/10), just off and above the plate's top-right corner, clear of the health bar and the level. The "Nameplate action labels" option and the /qroute plates kinds toggle are removed; /qroute plates kinds still works and says the labels were removed. /reload is enough; this version adds no new files.

## 1.15.0 — December 7, 2026

- Forever quest data built in, from QuestieDB. QuestRoute now ships the WoW: Forever quest database from QuestieDB v1.1.11 (Forever release, GPLv3, by the QuestieDB/Questie contributors): 6,092 quests with levels, race, class and faction requirements, prerequisites and exclusive quests, quest givers and turn-ins (4,811 NPCs and 1,069 objects with positions), and clustered objective areas, converted to Forever map coordinates. Every starting zone has data now (Valley of Trials, Camp Narache, Deathknell, Northshire, Coldridge Valley, Shadowglen and Zephras Isle), so a new character of any race is offered its first quests, and quests the game doesn't mark on the map still get a location. Data priority: the bundled Forever data, then the older Forever traces, then the game's own markers. The old Classic (CMaNGOS) quest files are no longer shipped or used. Quest givers whose NPC belongs to the other faction are not offered, and quests that close each other out (exclusive quests) are respected. Recomputing near many quest givers is faster (zone suggestions and map lookups are cached). The data is about 1.1 MB on disk, loads in roughly 20 ms and uses about 2.8 MB of memory. QuestRoute is still standalone: no other addon is needed, and it does not read QuestieDB or Questie. This version adds new data files: a full game restart is required (not just /reload).

## 1.14.1 — December 7, 2026

- Every starting zone checked with guide-style legs: Valley of Trials, Camp Narache, Deathknell, Northshire, Coldridge Valley, Shadowglen and Zephras Isle (Orc, Troll, Tauren, Undead, Human, Dwarf, Gnome, Night Elf and both Skyborne factions). Fixed: the 1.14.0 "next quest hub" step, shown when nothing is left nearby, never appeared in game; it does now, so a fresh character with nothing in range is pointed at the closest hub instead of an empty guide. Undercity, Thunder Bluff, Darnassus, Ironforge, Stormwind and Orgrimmar now count as one area with the zone around them, so the guide no longer goes empty in Undercity while your quests are out in Tirisfal, and a turn-in inside the city stays on the guide while you quest outside. Teldrassil to Darkshore (and any island to the mainland) now suggests the boat at Rut'theran instead of a walk across the water. Quest givers from Forever data or your learned cache that have no race or faction recorded are no longer offered when they stand in the other faction's starting zone. Skyborne (High Order and Windshaper) characters are matched to Zephras Isle by race ID, not only by name. /reload is enough; this version adds no new files.

## 1.14.0 — December 7, 2026

- Guide-style legs: the route now plays like a hand-made guide. At a quest hub it lists every turn-in and pick-up first (including the zone's other pick-ups standing at that hub, not only the nearest eight), then the objectives around the hub in one loop (overlapping kill and collect areas together), then the turn-ins back at the hub, then the next hub. The current (NOW) step only changes when you make progress (accept, finish an objective, turn in, skip, or select a quest) or clearly leave the leg: new nearby steps join after it instead of reshuffling the list, and if you wander off only the rest of the leg is re-planned from where you are. Slightly harder pick-ups at a hub are taken last in town and their objectives come after the easier ones; much harder ones never lead. When nothing is left nearby the guide points at the next quest hub in the zone instead of an empty list, and at a town you will loop back to it suggests setting your hearth there. Class quests first, selected quest first, skips and the dungeon toggle still apply; group and elite quests stay out of solo loops. In a level 1-30 Horde simulation on QuestRoute's own data the NOW step changed its mind without progress 8-13 times instead of 57-74, with 17-38% fewer zone switches and 5-10% less travel time. Turn it off with /qroute legs off or Options > Quests & Routing > Guide-style legs for the 1.13 order. Planning is bounded (capped legs, a bounded 2-opt pass, cached per leg). This version adds Legs.lua: a full game restart is required (not just /reload).

## 1.13.6 — December 7, 2026

- Minimizing the guide window keeps its top edge (and left/right) fixed, so the header stays where it was instead of shrinking around a CENTER or mid-side anchor and appearing in the middle of the old window. The saved position is now a top-based anchor (TOPLEFT, or TOPRIGHT when the window is in the right half of the screen) relative to UIParent, in UIParent scale space. Existing CENTER and other saved positions are migrated on load without moving the window; dragging also saves a top-based anchor. Positions are clamped to the screen. In combat the re-anchor waits for the deferred layout flush from 1.13.5. /reload is enough; this version adds no new TOC file.

## 1.13.5 — December 6, 2026

- Fixes an ADDON_ACTION_BLOCKED error on QuestRouteScroll:SetShown during combat. The quest-item SecureActionButton is now parented to UIParent (not the guide window), so the window and scroll frame stay unprotected. All structural layout (Show/Hide/SetSize/SetPoint and similar) on the guide is deferred in combat and applied when combat ends; the distance ticker only updates text while you are in combat. Minimize and the Blizzard tracker hide/show also wait until you leave combat. /reload is enough; this version adds no new TOC file.

## 1.13.4 — December 6, 2026

- Fixes a 'script ran too long' error (Data.lua / Zones.ForMap) when the guide window refreshes a full quest log. Zone lookup is now an indexed mapID and name cache, built once and reused, so ObjectiveZone is O(1). Each objective's zone and sort key is computed once per Refresh (decorate-sort); the sort comparator never calls ForMap or scans Data. Refresh groups the NEXT list once instead of twice. Forced updates from bursty events (QUEST_LOG_UPDATE and similar) coalesce, with at most one Recompute on a short interval. /reload is enough; this version adds no new TOC file.

## 1.13.3 — December 6, 2026

- Grey text in the guide window is easier to read over bright terrain. Secondary text (the Step line, footer, suggested zone, '...' icons) is near-white (about 0.90), in-progress objective lines are white-ish (0.95), and finished objectives stay green. Trivial-quest [level] tags are a lighter grey (about 0.75) so they still read as grey but stay legible. Every guide-window font string has a 1-pixel black drop shadow, set through Compat. Options: a Window background opacity slider (default 80%), a Text outline checkbox for a thin OUTLINE, and a Font size slider (the same 8–16 range as /qroute font). A Minimize button sits in the header next to the level text. It shrinks the window to the header bar (zone, level, and a restore button) and hides the navigation arrow; click it again or type /qroute min to restore the window and the arrow (unless the arrow is turned off in Options). The minimized state is remembered across /reload and logins. The guide still counts as open, so Blizzard's tracker stays hidden in QuestRoute mode. /reload is enough; this version adds no new TOC file.

## 1.13.2 — December 6, 2026

- The OBJECTIVES right-click menu now opens at the cursor. In 1.13.1 it appeared in the middle of the screen (easy to see with the guide window docked at the top right), because a missing anchor fell back to the centre of UIParent. The menu is parented to UIParent at scale 1 (so a scaled guide window does not move it), placed at the cursor position divided by UIParent:GetEffectiveScale(), anchored TOPLEFT to UIParent BOTTOMLEFT, and clamped to the screen. If it would go off the right edge it opens to the left of the cursor. Frame strata is DIALOG, above the guide window. /reload is enough; this version adds no new TOC file.

## 1.13.1 — December 6, 2026

- Clicks in the OBJECTIVES list now work like Blizzard's tracker. Left-click focuses the quest on the minimap and map, using Forever's super-track / quest-POI API when it is there (C_SuperTrack, SetSuperTrackedQuestID, QuestPOI, all through Compat). If those APIs are missing, QuestRoute's own minimap pin and arrow point at that quest's objective without changing the route order. The focused quest is visually distinct in the list. Right-click opens a small custom menu (not UIDropDownMenu): Focus/Unfocus on minimap, View in Quest Log, Track/Untrack, Share Quest (only when you are in a group and the quest is shareable), Abandon Quest (Blizzard's own confirm via SetAbandonQuest and StaticPopup ABANDON_QUEST, or our own confirm if that isn't available), Skip in QuestRoute, and Cancel. The menu closes on Escape, a click elsewhere, and when combat starts. Abandon and share are called only from the click itself, never in combat. Shift+Left routes to the quest (the old left-click); Shift+Right opens the quest log (the old right-click). The two earlier checkboxes (Hide Blizzard objective tracker, and the objectives list on/off) are now one setting: Objective tracker: QuestRoute or Blizzard, a radio pair on the Quests options tab (not a dropdown). QuestRoute shows the OBJECTIVES section and hides Blizzard's tracker; Blizzard hides our section and fully restores theirs. Existing saved values are migrated. /qroute tracker questroute|blizzard (bare /qroute tracker toggles). The first-run tutorial mentions the setting. /reload is enough; this version adds no new TOC file.

## 1.13.0 — December 6, 2026

- Your quest log now lives in the guide window. A new OBJECTIVES section below NOW / NEXT lists every quest in your log (or only watched ones: /qroute objectives watched) grouped by zone, with your current zone first and the other zones by level range, ties by name. Each zone header shows a count and can be clicked to collapse it. Inside a zone, quests that are ready to turn in come first, then the rest from easiest to hardest for your level. Each quest shows its [level] in the standard grey / green / yellow / orange / red colours, Elite and Dungeon tags, and its objectives as - 0/40 Stolen Ore, with finished objectives in green with a check and Ready for turn-in in green. The quest QuestRoute is on is highlighted. Left-click a quest to route to it; right-click opens it in the quest log. The window scrolls to fit. Blizzard's own objective tracker is now hidden by default while the guide window is open, so there is one tracker instead of two. This is done out of combat only (deferred to the end of combat), with SetAlpha and mouse-off and a post-hook that takes it back down if the game re-shows it; no Blizzard function is replaced. Turn it back on with /qroute tracker (it toggles; /qroute tracker show|hide|status) or the option Hide Blizzard objective tracker; closing the guide window or turning the list off also brings it back. /qroute objectives on|off|all|watched. This version adds a new file (Objectives.lua): fully restart the game after unzipping; /reload will not load it.

## 1.12.5 — December 6, 2026

- The guide's NEXT list (your remaining objectives) is now grouped by zone. Your current zone comes first; the others follow by their level range from the zone table (ties by name). Inside a zone, quests are sorted easiest to hardest for your level, then by name. Each zone header shows how many quests are in it and can be clicked to collapse or expand that group. The level next to each quest uses the standard grey / green / yellow / orange / red colours. The list re-sorts when you level up or change zone. NOW (the current route step) is unchanged.

## 1.12.4 — December 1, 2026

- Relaxed quest suggestions no longer lead with an above-level quest when an easier one is available. At level 24, Relaxed still targets ~21; a level 25 quest is now lower priority than a 24 or a 21 (it can still appear if nothing easier remains). The same rule keeps a town pick-up that is above your level from jumping the queue — a ready turn-in next to you is still finished first. The suggested zone also stays with the zone you are in when you can still quest there: standing in Hillsbrad at level 20 no longer points you at the Barrens just because the Relaxed target (17) sits one level below Hillsbrad's range.

## 1.12.3 — December 1, 2026

- The guide now always reads your live hearth bind from GetBindLocation(), and refreshes it on login (PLAYER_ENTERING_WORLD) and when you set your home (HEARTHSTONE_BOUND or CONFIRM_BINDER). A saved Razor Hill (or any earlier inn) is ignored once your stone is bound somewhere else — for example Tarren Mill — and the suggestion is only offered when that bind actually helps the route (flight or running is used otherwise). An unknown bind name is handled gracefully: the guide will not invent a destination that isn't your inn. /qroute hearth shows the live bind.

## 1.12.2 — December 1, 2026

- The guide's Back button (<) now takes you back after you skip a quest by accident: it un-skips that step and makes it current again. (Before, a skip removed the step from the route and Back had nowhere to go.) Right-click Back, or the Undo button that appears after a skip, restores the last skip at any time. /qroute unskip does the same; /qroute unskip all restores every skipped step. /qroute skipped (also under Options > Quests & Routing, and on the minimap menu) opens a list of skipped quests with Restore on each row and Restore all. Skips stay saved per character until you restore them or turn the quest in. This version adds Skipped.lua — a full game restart is required (not just /reload).

## 1.12.1 — December 1, 2026

- Show tutorial no longer errors on Forever (interface 16001) with “bad argument #1 to SetTextColor (Usage: self:SetTextColor(color [, a]))”. Text, vertex and texture colours now go through a compatibility helper that uses a ColorMixin object when the client wants one, and still accepts r,g,b on FontStrings that use the older signature. /qroute tutorial, the Options header button and the minimap menu all open the tour again. This is a new file (Compat.lua), so fully restart the game after unzipping; /reload will not load it.

## 1.12.0 — December 1, 2026

- The guide now suggests a questing zone from Forever's 1–60 zone level ranges, aimed about 3 levels below you by default (Relaxed) so kills and turn-ins stay manageable. Normal is about 1–2 levels below you or at your level; Challenging is at or a little above. /qroute difficulty relaxed|normal|challenging, or the Difficulty control in Options. The suggested zone is shown in the guide footer and is used when ordering and suggesting quests. Your selected quest still comes first, and class quests still only lead for your class at the right level. Ranges come from Blizzard / Wowhead Forever and the in-game group finder (client 1.60.1.70938), including Zephras Isle, the Riverglades, Shen'dralas and Mount Hyjal; Classic numbers are not used as fact, and unverified ranges are marked. The options panel is split into tabbed sections (General, Map & Arrow, Quests & Routing, Nameplates & Tooltips, Automation, Advanced) so the old two-column list no longer clips the last row; Show tutorial and Difficulty stay in the header, always visible. The changelog and commands pages use version/section headers, spacing and a scroll area that does not clip. A 1.11.0 bug that made Show tutorial (and /qroute tutorial) look like it did nothing is fixed: the tour was being anchored off the left of the screen whenever the guide window sat on the left, and a replay requested in combat was dropped after the fight.

## 1.11.0 — November 30, 2026

- A short first-run tutorial now opens the first time you log in after installing QuestRoute. It walks through the guide window, step clicks, the item and hearth button, the arrow, map and minimap lines, Nearby, nameplates, class-quests-first, skins, the minimap menu, Questie coexistence, travel times, and the main slash commands. Each page has Back, Next and Skip tutorial (Skip or Finish means it will not open itself again). It waits until you are out of combat and the world has loaded. If you already had QuestRoute, you get a small prompt offering the tour instead of twelve pages opening on their own. /qroute tutorial shows it again; there is also a Show tutorial entry in Options and on the minimap button's menu.

## 1.10.0 — November 29, 2026

- When you select a quest in the quest log or on the objective tracker (or super-track it, including from Questie's tracker), the guide puts that quest's next step first as NOW. It stays first even if the step is in another zone; the distance and zone are shown there. Clicking away, or finishing the quest, goes back to the normal route. Class and level rules still apply: another class's quest is not pulled forward, and a pick-up you are not the level for is not either. Prerequisite quests in the list stay in front. Turn it off with /qroute selectfirst off or in the options.
- When the current step needs a quest item or suggests your hearthstone (or a hearth toy you own), a clickable button appears next to the NOW step with the item's icon, count and cooldown. Click it to use the item without opening your bags. A key bind is in Key Bindings > AddOns > QuestRoute (QuestRoute: use step item). The button is only set up out of combat; changes made during a fight wait until combat ends. /qroute itembutton on|off (on by default); /qroute item still works, including item reset.
- QuestRoute plays nicely when Questie is loaded. Our world-map and minimap pins hide where Questie is already showing icons for those quests (the route line stays). Our nameplate icons are moved so they don't sit on Questie's, or you can hide ours instead. Selecting a quest in Questie's tracker also sets the NOW step. /qroute questiepins auto|show|hide and /qroute questieplates offset|hide|show. Questie is not required, and Classic coordinates from Questie are never treated as Forever locations.

## 1.9.3 — November 28, 2026

- The route line on the world map shows again when OpenMap is loaded. OpenMap paints its stitched map on top of Blizzard's canvas, so our line was being drawn underneath it (and only for the current zone). The line and step pins now sit above OpenMap's art and follow OpenMap's canvas positions, including neighbouring zones still on screen. /qroute lines still turns the world-map line on or off; the minimap line is separate.
- The world-map line also refreshes when the map is resized, including the windowed map with the quest log open. Mapster and Leatrix Maps keep Blizzard's canvas, so they use the same path.

## 1.9.2 — November 28, 2026

- The minimap button's right-click menu now labels the corpse-arrow toggle as "Corpse arrow: on" or "Corpse arrow: off". In 1.9.1 it showed only the word "corpse", because the label was missing even though the click still toggled the setting.
- The menu opens beside the minimap button (and stays on the screen) instead of hanging down over the guide window. Every menu entry has a proper label, and they all still work.

## 1.9.1 — November 28, 2026

- The guide window now looks like part of the game's own UI. The new default theme, "native", draws it with Blizzard's own tooltip frame and border, a gold header in the game's header font, white body text and Blizzard status bars (for your XP, the route's extra XP and each step's progress). It replaces the dark-blue look of 1.9.0.
- If ElvUI is loaded, the window uses ElvUI's own backdrop, border, status-bar texture, font and value colour. If Tukui is loaded, it uses Tukui's media and colours. If neither is loaded, or anything about them cannot be read, it uses Blizzard's look. /qroute skin auto|blizzard|elvui|tukui chooses (auto is the default); /qroute skin shows what is loaded.
- The window text follows the font your UI uses (and /qroute font sizes are now steps up or down from Blizzard's own sizes); decorative fonts are not used for small text.
- Everything from 1.9.0 stays: the NOW and NEXT sections, compact next lines with "+ n steps...", the buttons that appear when the mouse is over the window (now plain gold text buttons: < > Skip Opt - x), the XP bar, the footer and Ctrl + mouse wheel to scale.
- The "navy" theme is removed. If you were on navy or the old default (class colours) you are moved to native once. /qroute theme class, blue, dark, horde and parchment are still there and tint Blizzard's frame.


## 1.9.0 — November 28, 2026

- The guide window has a new look: a flat dark-blue card with a blue-to-cyan line across the top, a header with the zone, your step number (Step 3 / 12) and your level with the route time, and a thin XP bar showing your level progress with what the route would add in gold.
- The window now has a NOW section (the current step plus any steps at the same spot, with live objective counts and a progress bar) and a NEXT section with one compact line per upcoming step, four at first and "+ n steps..." to expand. Every step is still clickable (select, right-click for the quest log, Shift-click to skip) and still has its tooltip.
- The buttons (previous, next, skip, options, collapse, hide) now appear when the mouse is over the window; the Nearby button is at the bottom. Ctrl + mouse wheel over the window changes its scale. Dragging, resizing, locking, /qroute scale and the saved position work as before.
- A new "navy" theme is the default and the other themes use the same flat card. If you were on the old default (class colours) you are moved to navy once; /qroute theme class brings the class colours back.


## 1.8.3 — November 24, 2026

- Fixed a Lua error that could block /ginvite (and other protected chat commands such as /invite) while QuestRoute was loaded. QuestRoute's slash command is no longer left as a pending entry in the game's slash table, which could taint the invite. Closing the guide window and the usual route behaviour are unchanged.


## 1.8.2 — November 23, 2026

- The route line now also draws on the minimap, from you through the next steps, in the same order as the world map. It stays inside the minimap for every common size and shape (round, square, and the corner, side and tricorner shapes used by SexyMap, ElvUI, Leatrix Plus and Basic Minimap), follows zoom and a rotating minimap, and stops short of the step pins and the game's quest dots. Turn it off with /qroute minilines off, in the options, or from the minimap button's right-click menu. Closing the guide window hides it, like the arrow and pins.


## 1.8.1 — November 20, 2026

- A class quest learned on one character is no longer offered to a different class on the same account. Suggested pick-ups, the Nearby list, zone pins and the route all use the current character's class, race, faction and level, including locations saved in the shared learned cache. Class quests stay hidden until you are the level for them.


## 1.8.0 — November 19, 2026

- More Forever-verified quest locations, rebuilt from QuestieDB v1.1.3 traces and authored forever fixes only. Classic coordinates are still never used: a quest with no Forever point stays 'no location'. Coverage is better in Durotar, Mulgore and the Barrens, and in later and new Forever zones.
- Optional pins for unaccepted quests on the current zone map (/qroute zonepins). They show what you can pick up in the zone, clustered when several sit together, and they never join the route until you are nearby or you accept them. After a turn-in in town the guide still finishes the town's remaining turn-ins and pick-ups before heading out.
- Nameplate markers can show a Kill, Talk or Collect label. The bold outlined count stays just above and slightly outside the top-right corner of the nameplate. /qroute plates kinds turns the labels off.
- If Shortest Path Forever is loaded, walking times use its public walking API (EstimateWalks). Otherwise QuestRoute uses Polestar's walking router when that is installed, or the same straight-line estimate as before. Missing addons, errors and combat all fall back safely.


## 1.7.13 — November 14, 2026

- Class quests first: a quest for your class leads the route when its next step (pick-up, objective or turn-in) is in the zone you are in and you are the level for it, for example the Veteran Uzzek turn-in while you are in the Barrens near Far Watch Post. It never pulls you out of the zone, in a town it goes first among the town's own steps, and chains and completed quests are respected. Turn it off with /qroute classfirst off or in the options.
- Pick-ups for other classes are never offered, even with the built-in quest data switched off.


## 1.7.12 — November 14, 2026

- Fixed the guide going empty with a Lua error (Data.lua:209, attempt to concatenate local 'y'). When a quest's only open objective had no learned locations, while its finished objectives did (for example Drive Them Out with only Herak's Head left), QuestRoute read the wrong part of its saved location memory and the whole route failed. It now reads the right objective, and every saved point is checked before it is used.
- One quest that hits an error while being located can no longer empty the guide. That quest is listed without a location, and /qroute debug shows the error.
- The shared location memory is checked and repaired at login, so a damaged entry fixes itself and nothing has to be deleted.


## 1.7.11 — November 14, 2026

- Fixed the guide going empty (No quests in this zone) after switching characters and back. The game can bring a quest-log zone header back collapsed, and quests under a collapsed header were invisible to QuestRoute. It now remembers which quests each character has and recovers them from the game (and from the objective tracker) even when their header is collapsed.
- QuestRoute starts clean on every login, re-reads the quest log a few times while the game finishes loading, and no longer remembers a map it could not read yet. While the game briefly puts you on the continent map, nothing is hidden by the zone filter.
- A quest in your log is always listed, even if a completed-quests list mentions it.
- When there are no steps, the window shows only its message: old checked-off rows are no longer drawn under it. If every quest is hidden under collapsed headers, it says so.
- /qroute refresh now clears everything QuestRoute remembers for the session before rebuilding the route. /qroute debug reports quests recovered from collapsed headers.


## 1.7.10 — November 14, 2026

- The nameplate quest icon and count now sit just above and off the top-right corner of the nameplate (above the level box) instead of in line with the bar. They still draw on top, and /qroute plates size and /qroute plates counts work as before.


## 1.7.9 — November 14, 2026

- Fixed the nameplate quest count drawing behind the level box (only /6 showed). The icon and count now sit past the level box with a clear gap, draw above every part of the nameplate, and the whole count always fits.
- QuestRoute now finds the level box even when the nameplate doesn't name it, by placing the mark after the right-most visible piece of the nameplate, and places it again a moment after the nameplate appears.


## 1.7.8 — November 14, 2026

- Nameplate quest counts are now large and easy to read: bold outlined yellow numbers on a dark backing, with a bigger quest icon to match.
- The icon and count now sit to the right of the health bar and level box, centred on the bar, instead of crowding the top corner of the nameplate.
- Added /qroute plates size small|medium|large (default large). /qroute plates counts still turns the numbers on or off.


## 1.7.7 — November 14, 2026

- Quest names in the guide and the Nearby window are now coloured by difficulty, the same grey, green, yellow, orange and red as the game's quest log. QuestRoute asks the game for the colour first. /qroute colors on|off.
- Fixed quest progress not updating while you quest: objective counts read during a fight could come back hidden, and the guide kept the blank values. QuestRoute now keeps the last counts it saw, re-reads the quest log the moment combat ends, and refreshes right away when an objective ticks.
- Fixed missing objectives on clients that only report them through the quest log's objective list.
- Nameplate quest icons now also use the game's own answer for whether a mob is part of a quest in your log, show the count next to the icon (3/7), and draw above the nameplate. Collect objectives named after the animal, such as a Plainstrider Beak from an Adult Plainstrider, now match. /qroute plates on|off|counts|status.
- If the game's quest lines on mob tooltips are turned off (the showQuestTrackingTooltips setting), /qroute plates and /qroute debug now say so.
- In a town, village or camp, the route now finishes every nearby turn-in and pick-up before it sends you out to the field. A pick-up whose earlier quest is still out in the field waits for it. Field quests keep the easiest-first order. /qroute hub on|off.
- Quests this character already turned in, including ones finished before you installed QuestRoute, are never offered as pick-ups, even where QuestRoute has no data for the quest.
- Quest chains: any one of several earlier quests now unlocks a quest when the data says so, quests that need several earlier quests wait for all of them, and pick-one groups disappear once you finish another quest in the group.
- The arrow no longer points at a flight master or your hearth when you are already closer to the step itself.


## 1.7.6 — November 13, 2026

- Walking times now follow the terrain (around cliffs, through tunnels and real zone crossings) when Polestar is installed: QuestRoute asks Polestar's walking router, which started from Shortest Path Forever by Cillian Berragan. Thanks to Polestar (0xFitz) and Cillian Berragan.
- Without Polestar, or where its walking maps have no data, QuestRoute keeps its straight-line estimate as before. No walking maps are bundled, so QuestRoute's size and memory do not change.
- Added /qroute paths on|off|status. The route order (easiest to hardest) is unchanged; only the time estimates and the walk-or-fly choice use the terrain walk.


## 1.7.5 — November 11, 2026

- Skyborne characters (High Order and Windshaper) now see their race's quests, including Skyborne-only quests such as Strength and Mercy. Those quests stay hidden from other races.
- The Valanaar skyboats are placed correctly: the eastern dock goes to Dalaran in the Alterac Mountains, and the western dock goes to Skywatcher Plateau in Mulgore. Players of either faction can take either boat. The old dock 20 pointer into the Eastern Kingdoms is gone.


## 1.7.4 — November 11, 2026

- The options page keeps both columns inside the Settings window at any width or UI scale. Long checkbox labels wrap instead of running off the right edge, and rows grow so the wrapped text does not overlap.
- Help text under each column and the credits line also follow the panel width. The Commands and Changelog pages were checked and tightened so their text stays inside the window too.


## 1.7.3 — November 11, 2026

- For kill, collect and gather quests, the arrow now always points at the nearest place you can do the work — a known mob, node or item drop — even when the game only draws a shaded area on the map and you are already in that zone.
- If there is no spawn point, the arrow points at the centre of the game's objective area. Finished objectives are skipped. The old In this zone — see the map message is gone.
- Standing in the objective area keeps the distance and the step name; the arrow still hides when you close the window, and still points at your corpse when you are dead.


## 1.7.2 — November 10, 2026

- Fixed an empty quest list in subzones (for example Stonetalon Peak) when the current-zone filter is on. Caves and subzones still count as the parent zone.
- Fixed a quest-log scan that could drop every quest, or leave the window blank, on some clients.
- Quests without location data now show as location unknown instead of disappearing from the list.
- Added /qroute debug, which prints a pasteable count of each route-building stage for bug reports. /qroute debug on|off still toggles extra debug messages.

## 1.7.1 — November 10, 2026

- Added author credit (Raxxiety) and Twitch link.

## 1.7.0 — November 10, 2026

- Locations now also use Forever-verified coordinates bundled from QuestieDB (player traces and authored Forever fixes only — never inherited Classic positions). The game's own map markers still come first, then those Forever points, then places you have learned in game, otherwise the step is shown as no location.
- When the next step is a long way off, QuestRoute now plans a route of its own: walking, flights you have already learned, boats, zeppelins, the Deeprun Tram, lifts, portals and your hearthstone. It picks the fastest combination, shows the steps in the window (for example Fly to Crossroads, or Take the zeppelin to Grom'gol), and points the arrow at the flight master or dock first. Turn this off with `/qroute travel off`.
- A full walkable terrain grid was looked at for this release but is not shipped: the mesh is about eleven megabytes, which is too large for the addon. Walking time is still estimated as a straight line with a detour factor, and island landmasses (Teldrassil and the like) are not treated as walkable from the mainland.

## 1.6.0 — November 9, 2026

- When you die, the arrow points back to your body and shows the distance, labelled Your corpse. After you resurrect, quest guidance resumes on its own. If the body is in another zone or can't be found, it says Corpse: other zone and does not error. Turn this off with /qroute corpse off (also on the options page and the minimap menu).
- Quest steps are still easiest to hardest, but quests at or below your level are grouped, then harder quests in bands of about two levels. Inside a band the route walks an efficient path (nearest neighbour, then a 2-opt cleanup) and does pick-ups, objectives and turn-ins at the same hub in one visit. A ready turn-in you are already next to can still slot in. Prerequisites are respected. The list still stays put unless you move a fair distance, change zone or change your quest log.

## 1.5.2 — November 9, 2026

- Escape no longer closes the QuestRoute window. The window only closes from the X button, the minimap button, or slash commands, and Escape still opens the game menu.

## 1.5.1 — November 9, 2026

- Only shows quests for the zone you are in. Caves and subzones count as the parent zone. Turn this off with /qroute zone off.
- If a quest is a shaded area on the map, the arrow hides while you are already in that zone and points you there when you are not.
- The guide window is resizable (drag the bottom-right corner). Size is saved per character; /qroute resetsize restores it. Text stays inside the window and the list scrolls if needed.
- A minimap button sits on the rim: left-click shows or hides the window, right-click opens a menu, shift- or ctrl-click skips the current step. /qroute minimapbtn on brings it back.
- Closing the window also hides the arrow and QuestRoute's map pins, and clears a super-track it set. Opening the window brings them back. Open or closed is remembered per character after a reload.
- This changelog is on the options page (Esc > Options > AddOns > QuestRoute > Changelog, or /qroute changelog).
- A Commands page under Options lists every slash command. /qroute help, /qr help and /qroute ? print the same list in chat; /qroute commands opens the page.

## 1.5.0 — November 9, 2026

- The arrow backdrop is fully transparent: only the arrow and its text show.
- Map and minimap pins use the game's own waypoint and quest markers with a step number, not a plain square.
- The guide theme follows your class colour by default. /qroute theme class|blue|dark|horde|parchment to change it.
- Class quests for other classes are left out of Accept steps and Nearby.
- RestedXP mentions and compatibility are gone.
- Locations come only from the game's map markers or from points this account has learned — never from Classic-era coordinates.
- Dungeon and raid quests are hidden by default (/qroute dungeon on to show them). An open-world turn-in, such as The Glowing Shard in Ratchet, still appears.
- Steps are ordered easiest first (lowest recommended level), then nearest from where you stand. Nearby turn-ins can slot in. The list stays put unless you move a fair distance.

## 1.4.0 — November 9, 2026

- QuestRoute is standalone: Questie is not required and is no longer supported.
- Built-in quest data for Horde levels 1–30 (Orc and Troll starts): recommended levels, race and class filters, and dungeon flags. It does not supply locations.
- /qroute data on|off|stats turns that data on or off and shows its size.

## 1.3.1 — November 8, 2026

- Dungeon XP note corrected after the November 8 hotfix (dungeon kill XP up 50%).
- Updating now requires a full game restart: /reload does not load new addon files.

## 1.3.0 — November 2026

- Accept steps and a Nearby window (/qroute nearby) find quests you can pick up near you.
- Learns quest locations as you play (account-wide). /qroute learn export and import share them with friends.
- Each step can show XP and a time estimate. Low-value steps can be hidden; turn-ins are never hidden.
- Long legs can suggest a flight path you have unlocked or your hearthstone when it is ready.
- Mobs and items you still need can show a tooltip line and a nameplate icon.
- /qroute compact, /qroute font, and /qroute theme to change the look.

## 1.2.0 — November 2026

- Optional auto-accept and auto-turn-in, with a bypass key (Shift, Ctrl, or Alt).
- A quest-item button for the current step, with a key bind.
- An options panel under Esc > Options > AddOns > QuestRoute.

## 1.1.0 — November 2026

- Numbered step pins on the world map and minimap, with an optional line through upcoming steps.
- Next, previous, and skip controls for the current step.

## 1.0.0 — November 2026

- First release: a live guide built from your own quest log, with typed steps (Accept, Complete, Turn in) and a waypoint arrow.
