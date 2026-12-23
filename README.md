# QuestRoute (WoW: Forever) — v1.21.0

by Raxxiety · [twitch.tv/raxxiety](https://www.twitch.tv/raxxiety)

A guide-style leveling helper built live from **your own quest log** instead of a pre-written
guide. It works for any quest, including Forever-only zones, and updates as you accept, progress
and turn in quests.

Built for **World of Warcraft: Forever 1.60.1** (interface `16001`, API checked against client
build 1.60.1.70862 from Nov 7, 2026). Licence: GPL-3.0 (see `LICENSE` and "About the quest
database").

## New in 1.21.0

- The route is now only the quests in your log for the zone you are in, in the shortest loop it can find. Every open objective and every turn-in is planned together, including the walk back for quests you have not finished yet. It no longer sends you to pick up quests or to another zone: take new quests as you turn in and it re-plans at once. In our simulator the walk is about 17 to 21% shorter than with the old order.
- New: PICK UP HERE. At a quest hub the window lists quests you can accept within 150 yards, near your level, class quests first. They join the route when you accept them, never before. Click one to point the arrow at the quest giver, shift-click to skip it. /qroute pickups turns the box off.
- New: a calmer guide window, the new default look: a dark panel with soft corners, one gold accent, quest icons, and distance, XP and time on one quiet line. /qroute skin blizzard brings the old look back; ElvUI and Tukui keep their own.
- Fixed quests being suggested that the quest giver does not offer you: profession and reputation requirements are now checked. If the game still does not offer a suggested quest when you talk to its giver, it is dropped until you level up, log in again or it is offered.
- Quest data updated to QuestieDB of December 21, 2026 (Forever): 35 quests added, about 200 corrected. PvP quests are left out of the route and the suggestions. Zone suggestions count the quests you have left at your level, and only name zones whose level range fits you.
- Finished objectives no longer attract the route. Group, elite and dungeon objectives wait until your solo quests here are done. So do objectives you have outlevelled, for example after a few levels in dungeons: they are marked 'below your level', and finished ones can still be turned in. Inside a dungeon the route from outside is hidden and comes back when you leave. After a flight, a hearth or a dungeon the route is planned again the moment you arrive. A quest that can only go on in another zone waits at the bottom, marked 'other zone'. So does a failed quest, marked 'failed: abandon it to try again'. You are never sent into the other faction's capital.
- New: the arrow fades inside a quest's objective area (/qroute arrowfade), the footer says when another zone fits you better, and the first login on a character reads the quests it already turned in (/qroute rescan reads them again).
- The class-first, tracked-first, town-first and guide-style leg settings now only act in the old route, which also sends you to quests to pick up: Options > Advanced > Old route with pick-up steps, or /qroute accept on. It is switched off once for everyone.
- Fixed the opacity and font size sliders, which had no visible track or handle; font size changes now reach text already on screen; rows and labels grow with the font and the footer no longer runs into the list. 'Hide low-value steps' no longer makes the next step jump around as you walk. QuestRoute no longer learns a wrong objective spot when the game briefly has no quest counts. New files were added: restart the game fully, /reload is not enough.

## New in 1.16.2

**Nearest step first.** Routes now go to the nearest step first, everywhere in the zone, and finish one place before moving to the next. The lines on the world map no longer cross themselves. This fixes steps that were taken in the guide's order instead of by distance: for example in Elwynn Forest, Speak with Gramma 460 yards away led while Goldtooth, right next to you, waited. When steps are about equally near, a turn-in comes before an objective and an objective before a pick-up, and a quest's pick-up, objective and turn-in always stay in that order. Checked with a simulated character for every starting zone and both factions, level 1 to 60: no far step ahead of a near one, no walking back and forth between places, and crossing lines in 2 of 92,603 route plans instead of 4,973, with 7 to 15 percent less distance walked and 9 to 22 percent fewer backtracks than 1.16.0. When the only way to remove a crossing is to leave a place and come back to it, the route does that (in about 6 of every 10,000 plans); otherwise each place is done in one piece. The two crossings left are cases where uncrossing the lines would send you to a step more than 400 yards away while one 200 yards away waits, and that rule comes first. Your selected quest still goes first, and class quests keep their rules.

## New in 1.16.1

**Nearby steps first, one trip to far places.** A ready turn-in far across the zone no longer jumps to the top of the route, and the steps at a far place are done together in one trip instead of the route zigzagging back and forth. A ready turn-in still leads when it is near you or in the place you are working in. `/reload` is enough.

## New in 1.16.0

**Check mark at the quest giver.** When the NOW step is an Accept or Turn in step and you reach its NPC (within 12 yards, or when its quest or gossip window is open nearby), the arrow becomes a green check mark. It goes back to the arrow when you move more than 18 yards away or the step moves on. Objective, travel, next-hub and corpse targets keep the normal arrow. `/reload` is enough.

## New in 1.15.2

**No more leading with quests you can't reasonably do yet.** Red (way over level) quests in your log and item-collection quests with no drop source in the data (crafted or vendor items) are parked at the bottom of the route. Ready turn-ins in your zone go before starting a new objective. Class quests above your level, and class lead-ins that hand you on to a much harder class quest, no longer lead. A quest you select yourself still comes first. `/reload` is enough.

## New in 1.15.1

**Nameplate action label removed.** The Kill / Talk / Collect label under the quest icon on nameplates covered the mob's level at the right end of the health bar, so it is gone. Nameplates show only the quest icon and the progress count (such as 0/10), just off and above the plate's top-right corner. `/reload` is enough.

## New in 1.15.0

**Forever quest data built in (from QuestieDB).** QuestRoute now ships the WoW: Forever quest database from [QuestieDB](https://github.com/Questie/QuestieDB) v1.1.11 (Forever release, GPLv3): about 6,100 quests with levels, race, class and faction requirements, prerequisites, quest givers and turn-ins, and objective areas, for every starting zone (Valley of Trials, Camp Narache, Deathknell, Northshire, Coldridge Valley, Shadowglen, Zephras Isle) and the rest of 1-60. Quests the game doesn't mark on the map now have a location, and the right first quests are offered on a brand-new character of any race. Data priority: this bundled Forever data, then the older Forever traces, then the game's own markers. The old Classic (CMaNGOS) quest files are no longer shipped or used. QuestRoute is still standalone: no other addon is needed. Adds new data files: **fully restart the game** (`/reload` is not enough).

## New in 1.14.1

**Every starting zone checked.** The next-hub step now shows in game when nothing is nearby; Undercity, Thunder Bluff, Darnassus, Ironforge, Stormwind and Orgrimmar count as one area with their zone (no empty guide in Undercity); Teldrassil to Darkshore suggests the Rut'theran boat; other-faction quest givers with no recorded faction are never offered in the other faction's starting zone; Skyborne starts on Zephras Isle by race ID. `/reload` is enough.

## New in 1.14.0

**Guide-style legs.** The route flows hub by hub like a hand-made guide: every turn-in and pick-up at the hub first, then the area's objectives in one loop, then the turn-ins back at the hub, then the next hub. The NOW step holds until you make progress or clearly leave the area; wandering off re-plans only the rest of the leg. When nothing is left nearby it points at the next quest hub, and it suggests setting your hearth at a town you will loop back to. `/qroute legs off` (or Options > Quests & Routing) brings back the 1.13 order. Adds `Legs.lua`: **fully restart the game** (`/reload` is not enough).

## New in 1.13.6

Minimizing the guide keeps its top edge fixed, so the header no longer jumps to the middle of the old window. Saved and dragged positions use a top-based anchor (migrated on load without a jump). `/reload` is enough.

## New in 1.13.5

Fixes an ADDON_ACTION_BLOCKED error (`QuestRouteScroll:SetShown`) in combat. The quest-item button is parented to UIParent so the guide window stays unprotected; layout (including minimize and the Blizzard tracker) is deferred until combat ends, and the distance ticker only updates text. `/reload` is enough.

## New in 1.13.4

Fixes a 'script ran too long' hitch when refreshing a full quest log: zone lookup is indexed and cached, sorting no longer scans Data, and bursty quest-log events coalesce to one Recompute. `/reload` is enough.

## New in 1.13.3

Guide-window secondary text is brighter and has a drop shadow so it stays readable over bright terrain. Options include window opacity, a text outline, and a font-size slider. A **Minimize** button next to the level text shrinks the window to the header bar and hides the arrow (`/qroute min`). `/reload` is enough.

## New in 1.13.2

The OBJECTIVES right-click menu opens at the cursor (UI-scale-correct, flips left at the right edge of the screen). `/reload` is enough.

## New in 1.13.1

OBJECTIVES clicks match Blizzard: left-click focuses the quest on the minimap (Shift+Left still routes; Shift+Right opens the log). Right-click opens a small menu for focus, the quest log, track, share, abandon, and skip. A single **Objective tracker: QuestRoute / Blizzard** setting on the Quests tab replaces the two old checkboxes; `/qroute tracker` toggles it. `/reload` is enough.

## New in 1.13.0

The guide window now has an **OBJECTIVES** section listing your quest log by zone (current zone first), ready-to-turn-in first, then easiest to hardest, with objective counts, difficulty-coloured levels, Elite/Dungeon tags, and a highlight on the quest you are routing to. Click to route, right-click for the quest log. Blizzard's own tracker is hidden by default (out of combat); `/qroute tracker` brings it back. New file `Objectives.lua`: fully restart the game.

## New in 1.12.5

The guide's **NEXT** list groups remaining objectives **by zone** (the zone you are in first, then other zones by their level range). Inside a zone, quests are sorted **easiest to hardest** for your level. Each zone header shows a quest count and can be collapsed. Quest levels use the standard grey / green / yellow / orange / red colours.

## New in 1.12.4

Relaxed no longer leads with an **above-level** quest when an easier one is available. At level 24 it still targets about 21, so a level 25 quest is lower priority than a 24 or a 21. The suggested zone stays with the zone you are in when you can still quest there (for example Hillsbrad at 20, instead of sending you back to the Barrens).

## New in 1.12.3

The guide always uses your **live hearth bind** (`GetBindLocation()`), not a leftover inn such as Razor Hill after you have bound at Tarren Mill. It only suggests hearthing when that bind actually helps the route; otherwise it suggests a flight or running. `/qroute hearth` shows the current bind.

## New in 1.12.2

If you skip a quest by accident, the guide's **Back** button (`<`) takes you back to it and un-skips it. Right-click Back, or **Undo**, restores the last skip at any time. `/qroute unskip` does the same; `/qroute unskip all` restores every skipped step. `/qroute skipped` opens a list with **Restore** on each row and **Restore all**. Skips stay saved per character until you restore them or turn the quest in.

## New in 1.12.1

Show tutorial no longer errors on Forever with `SetTextColor(color [, a])`. Colours go through a compatibility helper (ColorMixin when the client wants it). Fully restart after unzipping so `Compat.lua` loads; `/reload` will not.

## New in 1.12.0

The guide now suggests a questing zone from Forever's 1–60 zone level ranges. **Relaxed** (the default) aims about 3 levels below you so kills and turn-ins stay manageable; **Normal** is about 1–2 levels below you or at your level; **Challenging** is at or a little above. `/qroute difficulty relaxed|normal|challenging`, or the Difficulty control in Options. A **Suggested zone** line is shown in the guide footer, and the same target is used when ordering and suggesting quests. Your selected quest still comes first, and class quests still only lead for your class at the right level. Ranges come from Blizzard / Wowhead Forever and the in-game group finder, including Zephras Isle, the Riverglades, Shen'dralas and Mount Hyjal. Since 1.20.0 the pick itself is the zone with the most quests you have not done yet at your level for your faction (counted from the bundled quest data), with the zone you are in kept while it still has a fair share; the ranges are the fallback.

The options panel is split into tabbed sections so settings are no longer one long clipped list; Show tutorial and Difficulty stay in the header. The changelog and commands pages have section headers and a scroll area that does not clip. Show tutorial is fixed: in 1.11.0 the tour could open off the left of the screen when the guide window was on the left.

## New in 1.11.0

A short **first-run tutorial** opens the first time you log in after a fresh install. It walks through the guide window, step clicks, the item and hearth button, the arrow, map lines, Nearby, nameplates, class-quests-first, skins, the minimap menu, Questie coexistence, travel times and the main commands. **Skip tutorial** (or Finish on the last page) means it will not open itself again. It waits until you are out of combat and the world has loaded. Anyone upgrading from an older QuestRoute gets a small prompt offering the tour, rather than the pages opening on their own. `/qroute tutorial` shows it again.

## New in 1.10.0

- **Selected quest first.** Selecting a quest in the quest log or on the objective tracker (or super-tracking it, including from Questie's tracker) makes that quest the **NOW** step, even if it is in another zone (the distance and zone are shown). Clearing the selection, or finishing the quest, returns to the normal route. Class and level rules and quest chains are still respected. `/qroute selectfirst on|off` (on by default).
- **Clickable item / hearth button.** When the current step needs a quest item or suggests your hearthstone (or a hearth toy you own), a button appears next to the NOW step with the icon, count and cooldown. Click it, or use the key bind **QuestRoute: use step item**. It is only set up out of combat. `/qroute itembutton on|off` (on by default).
- **Questie coexistence.** When Questie is loaded, our world-map and minimap pins hide where Questie already shows the same quest (the route line stays), and our nameplate icons are offset so they don't overlap Questie's. Selecting a quest in Questie's tracker also sets NOW. `/qroute questiepins auto|show|hide` and `/qroute questieplates offset|hide|show`. Questie is not required. Classic coordinates from Questie are never treated as Forever locations.

## New in 1.9.3

The route line on the world map shows again when [OpenMap](https://www.curseforge.com/wow/addons/openmap) is loaded. The line and step pins sit above OpenMap's stitched map and use OpenMap's public API for their positions, including neighbouring zones still on screen. `/qroute lines` still toggles the world-map line; the minimap line is separate (`/qroute minilines` or `/qroute lines minimap`). The line also follows a resized or windowed map (the quest log side panel). Mapster and Leatrix Maps keep Blizzard's canvas, so they work as they did.

## New in 1.9.2

The minimap button's right-click menu now says **Corpse arrow: on** or **Corpse arrow: off** (in 1.9.1 it showed only the word "corpse"). The menu opens beside the button and stays on the screen, so it no longer covers the guide window.

## New in 1.9.1

The guide window now looks like part of your own UI.

- **Native look (default).** `/qroute theme native` draws the window with Blizzard's own tooltip
  frame and border, a gold header in the game's header font, white body text and Blizzard status
  bars (your XP, the XP the route would add, and each step's progress). It replaces the dark-blue
  look from 1.9.0.
- **UI suites.** With **ElvUI** loaded the window uses ElvUI's own backdrop, border, status-bar
  texture, font and value colour; with **Tukui** loaded, its media and colours. `/qroute skin
  auto|blizzard|elvui|tukui` chooses (auto is the default and picks a loaded suite); `/qroute skin`
  shows what was found. Anything missing or unreadable falls back to Blizzard's look. NDui and
  GW2 UI are not supported yet: they do not expose their media in a way that can be read safely.
- **Your font.** Window text follows the font your UI uses, shifted by `/qroute font` from
  Blizzard's own sizes; decorative fonts are skipped.
- **Same layout as 1.9.0.** The header (zone, `Step 3 / 12`, level, route time), the **NOW**
  section (the current step plus steps at the same spot, with live counts and a progress bar),
  **NEXT** (compact lines, `+ n steps...` to expand), the XP bar and the footer with Nearby. The
  buttons (`<` `>` Skip Opt `-` `x`) appear when the mouse is over the window, and Ctrl + mouse
  wheel scales it.
- **Themes.** `navy` is gone. If you were on navy or the old default (`class`) you are moved to
  `native` once. `class`, `blue`, `dark`, `horde` and `parchment` still work and tint Blizzard's
  frame: `/qroute theme native|class|blue|dark|horde|parchment`.

The NOW / NEXT arrangement and the tools-on-hover idea were inspired by
[Factoruide Guide](https://www.curseforge.com/wow/addons/factoruide-guide) (MIT). No code, art,
colours or fonts of theirs are used. See `THIRD_PARTY.md`.

## New in 1.9.0

The guide window got a header, NOW and NEXT sections, an XP bar and tools on hover (a dark-blue
card look that 1.9.1 replaced with the native look above).

## New in 1.8.3

Fixed a Lua error that could block `/ginvite` (and other protected chat commands such as `/invite`) while QuestRoute was loaded. QuestRoute's own slash command is no longer left pending in the game's slash table.

## New in 1.8.2

The route line now also draws on the minimap, from you through the next steps. It stays inside the minimap for every common size and shape (round, square, corner, side and tricorner), follows zoom and a rotating minimap, and stops short of the step pins and the game's quest dots. `/qroute minilines on|off` (on by default). Closing the guide window hides it, like the arrow and pins.

## New in 1.8.1

Class quests learned on one character are not offered to a different class on the same account. Nearby, zone pins and the route all follow the character you are playing: class, race, faction and level. Class quests wait until you are the level for them.

## New in 1.8.0

- **More Forever-verified locations.** Bundled points were rebuilt from QuestieDB v1.1.3
  Forever traces and authored `forever*Fixes` only. Classic coordinates are still never used.
  A quest with no Forever point and nothing learned stays "no location".
- **Optional zone pick-up pins.** `/qroute zonepins` (on by default) marks unaccepted quests
  you can take on the current zone map. Nearby markers are clustered so the map stays clean.
  These pins never join the route until you are nearby or you accept the quest, and a turn-in
  in town still finishes the town's remaining steps before the guide sends you out.
- **Kill, Talk and Collect** labels on nameplate markers. The bold outlined count stays just
  above and slightly outside the top-right corner. `/qroute plates kinds` turns the labels off.
- **Shortest Path Forever walking times.** If that addon is loaded, walk times use its public
  `EstimateWalks` API. Otherwise an installed Polestar walking router is used, or the
  straight-line estimate. Missing addons, errors and combat all fall back safely.

## New in 1.7.13

- **Class quests first.** A quest for your class leads the route when its next step is in your
  zone and you are the level for it (e.g. the Veteran Uzzek turn-in near Far Watch Post). It
  never pulls you out of the zone or out of town mid-turn-ins. `/qroute classfirst on|off|status`.

## New in 1.7.12

- **Empty guide fixed (Lua error at Data.lua:209).** A quest whose only open objective had no
  learned locations broke the whole route. Fixed at the source; saved location memory is
  checked and repaired at login, and one bad quest can no longer empty the guide.

## New in 1.7.11

- **No more empty guide after switching characters.** Quests under a collapsed quest-log header
  are recovered, so the guide no longer says "No quests in this zone" while you have quests there.
  Login is cleaner too, and the empty message no longer has old rows drawn over it.
  `/qroute refresh` clears the session and rebuilds.

## New in 1.7.10

- **Nameplate count above the corner.** The quest icon and count sit just above and off the
  top-right corner of the nameplate, above the level box.

## New in 1.7.9

- **Nameplate count no longer hidden.** It sits past the level box with a clear gap and draws on
  top of the nameplate, so the full count (e.g. `0/6`) shows.

## New in 1.7.8

- **Readable nameplate counts.** Large outlined numbers on a dark backing, a bigger icon, placed
  right of the health bar and level box. `/qroute plates size small|medium|large` (default large).

## New in 1.7.7

- **Difficulty colours.** Quest names in the guide and Nearby window use the game's own grey,
  green, yellow, orange and red. `/qroute colors on|off`.
- **Progress updates fixed.** Counts read mid-fight can be hidden on Forever; QuestRoute keeps
  the last counts, re-reads the log when combat ends, and refreshes the moment an objective ticks.
- **Better nameplate icons.** Uses the game's own "is this mob for one of my quests" answer, shows
  `3/7` next to the icon, and matches collect objectives such as Plainstrider Beak.
  `/qroute plates on|off|counts|status`. For the best results keep the game's quest lines on mob
  tooltips on: `/console showQuestTrackingTooltips 1`.
- **Town first.** In a town or quest hub, every nearby turn-in and pick-up comes before the route
  sends you to the field. `/qroute hub on|off`.
- **No repeat pick-ups.** Quests this character already turned in, even before installing
  QuestRoute, are never offered again. Quest-chain prerequisites are checked more carefully.

## New in 1.7.6

- **Terrain walking times.** With Polestar installed, walk times go around cliffs and through
  tunnels and real zone crossings, using Polestar's walking router (started from Shortest Path
  Forever by Cillian Berragan). Without it, or where it has no walking data, the old straight-line
  estimate stays. Nothing is bundled, so size and memory are unchanged. `/qroute paths
  on|off|status`. The route order is unchanged.

## New in 1.7.5

- **Skyborne quests.** High Order and Windshaper characters now see their race's quests,
  including Skyborne-only quests such as Strength and Mercy. Those quests stay hidden from
  other races.
- **Valanaar skyboats.** The eastern dock in Valanaar goes to Dalaran in the Alterac
  Mountains, and the western dock goes to Skywatcher Plateau in Mulgore. Players of either
  faction can take either boat. The old "dock 20" pointer into the Eastern Kingdoms is gone.

## New in 1.7.4

- **Options page stays inside the window.** Both columns are sized from the Settings panel's
  actual width, so labels wrap instead of running off the right edge at any width or UI scale.
  Rows grow with the wrapped text so they do not overlap. Help text and credits follow the same
  width. The Commands and Changelog pages were tightened the same way.

## New in 1.7.3

- **Arrow points at the work, not the shaded area.** For kill, collect and gather quests, the
  arrow always points at the nearest known mob, node or item drop, even when the game only
  draws a shaded area on the map and you are already in that zone. If no spawn point is known,
  it points at the centre of the game's objective area. Finished objectives are skipped. The
  old "In this zone — see the map" message is gone. Standing in the area keeps the distance
  and the step name. Closing the window still hides the arrow, and the corpse arrow still
  takes priority when you are dead.

## New in 1.7.2

- Fixed an empty quest list in subzones (for example Stonetalon Peak) when the current-zone filter is on. Caves and subzones still count as the parent zone.
- Fixed a quest-log scan that could drop every quest, or leave the window blank, on some clients.
- Quests without location data now show as location unknown instead of disappearing from the list.
- Added `/qroute debug`, which prints a pasteable count of each route-building stage for bug reports. `/qroute debug on|off` still toggles extra debug messages.

## New in 1.7.1

- Added author credit (Raxxiety) and Twitch link, shown in the options, changelog and commands pages, this README, and at the top of `/qroute help`.

## New in 1.7.0

- **Forever-verified locations.** When the game has no map marker, QuestRoute can still send
  you to a place using coordinates bundled from [QuestieDB](https://github.com/Questie/QuestieDB)
  v1.1.3 (GPLv3). Only Forever player traces and authored `forever*Fixes` are used. Inherited
  Classic or Era positions (including converted percentages in QuestieDB's base data) are **not**
  used, and the CMaNGOS coordinates already in `Data/Quests_*.lua` are still never used for the
  arrow or the route. Trust order: the game's own marker, then those Forever points, then places
  this account has learned in game, otherwise the step is shown as no location. QuestRoute stays
  a standalone addon: Questie and QuestieDB do not need to be installed, and QuestRoute does not
  use the Questie name or logo as branding.
- **Built-in travel routing.** When the next step is a long way off, the addon compares walking
  with flights you have already learned, boats, zeppelins, the Deeprun Tram, lifts, portals and
  your hearthstone, and picks the fastest combination. The plan is listed in the guide window
  (for example "Fly to Crossroads" or "Take the zeppelin to Grom'gol") and the arrow points at
  the flight master or dock first. Unknown flight paths are never used, and Alliance-only nodes
  are hidden from Horde characters (and the other way around). `/qroute travel off` turns this
  off. The travel network is bundled from Shortest Path Forever (GPL-3.0-or-later; wago.tools
  DB2 build 1.60.1.70862 and CMaNGOS classic-db) with InFlight flight durations (MIT). See
  `THIRD_PARTY`.
- **Walking grid not in this release.** A terrain-accurate walkable mesh exists upstream but is
  about eleven megabytes, which is too large to ship. Walking time is estimated as a straight
  line with a detour factor; island landmasses such as Teldrassil are not treated as walkable
  from the mainland.

## New in 1.6.0

- **Corpse arrow.** If you die, the waypoint arrow points back to your body, labelled
  "Your corpse", with the distance. After you resurrect (or take a spirit healer), it goes
  back to the current quest step on its own. If the body is on another map or the client
  can't place it, the arrow hides and says "Corpse: other zone" — it will not error inside
  an instance. The arrow still hides when you close the guide window. On by default;
  `/qroute corpse off` turns it off (also on the options page and the minimap right-click
  menu).
- **Less running between quests.** The route is still easiest to hardest by recommended
  level, but quests at or below your level are grouped, then harder quests in bands of
  about two levels. Inside a band it builds a tighter path: cluster steps at the same hub,
  walk nearest-neighbour from where you stand, then a 2-opt cleanup to cut crossing legs.
  Pick-ups, objectives and turn-ins at the same place are done in one visit. A ready
  turn-in you are already next to can still slot in. Prerequisites are honoured. Quests
  with no location sit at the end of their band. The list still stays put unless you move
  a fair distance, change zone, or your quest log changes.

## New in 1.5.2

- **Escape leaves the window open.** Pressing Escape no longer closes the guide. It still
  opens the game menu as usual. Close the window with the X button, the minimap button, or
  `/qroute hide`.

## New in 1.5.1

- **Current zone only.** The list, map pins and arrow show only quests whose objective or
  turn-in (or, if there's no location, the quest log's zone header) is in the zone you're in.
  Caves and subzones count as the parent zone. The list updates when you change zones. If
  nothing in your log belongs here, the window says "No quests in this zone". Turn the filter
  off with `/qroute zone off` (it's on by default).
- **Area objectives and the arrow.** When the game marks a quest as a shaded area on the map,
  the arrow still points at the nearest place you can kill or gather (a known spawn, node or
  item drop). If no spawn is known, it points at the centre of that area. Finished objectives
  are skipped. Turn-ins, talk-to NPCs and travel waypoints keep the arrow as usual. Closing
  the window still hides the arrow.
- **Layout.** Titles, objectives, coordinates, tags and the footer stay inside the window,
  with wrapping or clipping so they don't run off the right edge or under the header buttons.
  A scroll frame is used when the list is taller than the window.
- **Resizable window.** Drag the grip at the bottom-right corner. The size is saved per
  character. `/qroute resetsize` restores the default size.
- **Minimap button.** A standalone button sits on the minimap rim (no extra library). Drag it
  around the edge; its place is saved per character. Left-click shows or hides the window,
  right-click opens a menu (options, arrow, zone filter, dungeon quests, lock, reset size or
  position, theme, hide the button), and shift- or ctrl-click skips the current step. The
  tooltip shows the current step and progress. `/qroute minimapbtn on` brings the button back
  if you hid it. (`/qroute minimap on|off` is still the command for pins on the minimap.)
- **Closing the window hides the rest.** The X button, the minimap toggle and `/qroute hide`
  also hide the arrow and QuestRoute's map and minimap pins, and clear a Blizzard
  super-track QuestRoute set. Opening the window brings the arrow and pins back (if those
  settings are on). Open or closed is saved per character, so it stays closed after a reload.
  Escape does not close the window.
- **In-game changelog.** Esc > Options > AddOns > QuestRoute > Changelog, or `/qroute changelog`.
  The same notes are in `CHANGELOG.md`.
- **Commands list.** Esc > Options > AddOns > QuestRoute > Commands, or `/qroute commands`.
  `/qroute help`, `/qr help` and `/qroute ?` print the same list in chat.

## New in 1.5.0

- **Clear arrow.** The backdrop behind the waypoint arrow is fully transparent: only the arrow
  and its text show. You can still drag it when it's unlocked.
- **Proper map pins.** World-map and minimap pins use the client's own waypoint / quest-POI
  markers (`Waypoint-MapPin-Tracked` and friends) with a step number on them, not a plain
  square. If an atlas isn't in the client, it falls back to other built-in quest icons, never
  to a coloured box.
- **Class colours.** The guide theme follows the player's class colour by default
  (`C_ClassColor` / `RAID_CLASS_COLORS`), including Forever's newer classes when the client
  has a colour for them. `/qroute theme class|blue|dark|horde|parchment` to change it.
- **Your class only.** Class quests for other classes are left out of Accept steps and Nearby.
  Unknown or new classes are handled without errors.
- **No RestedXP.** The `rxp` command, the compatibility mode, the option and every mention of
  RestedXP are gone.
- **No Classic coordinates in the route.** Locations come only from Blizzard's quest POIs and
  waypoints, or from points this account has learned in game. If the game has no marker and
  nothing has been learned, the quest stays **"no location"** — the arrow will not point at a
  Classic-era guess. The embedded database is still used for recommended levels, race/class
  filters, prerequisites and dungeon/raid flags, not for places.
- **Dungeon and raid quests are hidden** by default (`/qroute dungeon on` to show them). A
  quest is classified from the client's tag/type (`C_QuestLog.GetQuestTagInfo`,
  `C_QuestLog.GetQuestType`) plus the database flag when present, and only for that quest —
  a later dungeon step in a chain does not taint an open-world step. An open-world turn-in or
  talk (for example The Glowing Shard in Ratchet) is not tagged or hidden as a dungeon quest.
- **Easiest first.** Steps are ordered by recommended level, lowest first. Among quests of a
  similar level, the route walks nearest-neighbour from where you stand. A turn-in that's
  ready can slot in when you're already nearby. The list stays put unless you move a fair
  distance or a clearly closer stop appears, so it doesn't jump around every second. Skip and
  Next follow this order.

## New in 1.4.0

- **Standalone: no Questie needed, and no Questie support.** All QuestieDB/Questie code, options
  and commands (`/qroute questie`, `/qroute questiepins`) are gone, along with the "route badge"
  pin mode that only existed to avoid duplicate Questie icons. Map pins are always the full
  numbered icons again.
- **Built-in quest database** for Horde levels 1-30 (Orc and Troll starts): 323 quests in Durotar
  (Valley of Trials, Razor Hill, Sen'jin/Echo Isles), Orgrimmar, the Barrens, Stonetalon,
  Ashenvale, Hillsbrad and Thousand Needles, plus Rogue and Shaman class quests. Each quest has its
  level and minimum level, race/class limits, prerequisite, quest giver and turn-in NPC with
  locations, and up to three spawn areas per objective (mob, item drop or object).
- **Trust order:** Blizzard's own marker first; then what this account has learned in Forever;
  then the database; then nothing. When the game has a marker, the database is not used at all.
  When the learning cache has a point for an objective or quest giver, it replaces the database
  one. Steps from the database say `(classic data)`.
- `/qroute data on|off|stats` and an options checkbox switch the database on or off and show its
  size.

See **About the quest database** below for where the data comes from and the licence.

## New in 1.3.1

- Dungeon XP note corrected (Nov 8 hotfix: dungeon kill XP +50%), and update instructions now
  say to restart the game fully (a `/reload` doesn't load new files).

## New in 1.3.0

- **Finds quests to pick up.** Accept steps and a **Nearby** window (`N` button or
  `/qroute nearby`) combine the game's own offers, quest givers this account has met before, and
  (since 1.4) the built-in database. Level-filtered: grey and red quests are hidden by default
  (`/qroute filter`, `/qroute red on`); database quests your race or class can't take, or whose
  prerequisite you haven't done, are left out too.
- **Locations for quests Blizzard doesn't mark.** When the game has no marker, QuestRoute uses
  where you (or friends, via export) saw the objective tick up, and otherwise (since 1.4) the
  database. Points are grouped into areas and the route goes to the best nearby area, with the
  source shown under the step: `(learned)`, `(classic data)`, `(3 areas)`.
- **Learns as you play** (account-wide): quest givers, turn-in NPCs, where kills and loot
  counted, and the XP each quest gave. `/qroute learn export` gives a one-line string a
  guildmate can paste into `/qroute learn import` (checked; imported points count less than
  your own).
- **XP and time per step.** `+1,550 xp · ~3m · (31k/h)`, with a footer total and % of your
  level. Steps that are poor XP for the time get a **low value** tag (`/qroute lowvalue hide`
  drops them; turn-ins are never hidden). Dungeon, group and elite quests are tagged.
- **Smarter route.** Stops within ~60 yd are done in one visit (a town's pick-ups and turn-ins
  together). Long legs suggest a **flight path** you've unlocked (learned when you open a flight
  master's map) or your **hearthstone** when it's ready, with the time saved.
- **Tooltips and nameplates.** Mobs and items you still need show `Needed for: Vile Familiars 4/8`
  (skipped when the game's tooltip already lists the objective), and their nameplates get a small
  quest icon. Both stay silent in instances or wherever the game hides unit identity.
- **Your log, this zone, one loop.** The route is only the quests in your log for the zone you are in, ordered so the whole walk (objectives and turn-ins) is as short as possible. Take new quests as you turn in and it re-plans.
- **Pick-up steps are optional.** `/qroute accept on` brings back steps that send you to new quests; `/qroute trips on` then also leads you to the next zone.
- **Look.** `/qroute compact`, `/qroute font 8-16`, `/qroute theme native|class|blue|dark|horde|parchment`, `/qroute skin auto|clean|blizzard|elvui|tukui`.

### About the quest database

- **Source:** QuestieDB 1.1.15, Forever export (https://github.com/Questie/QuestieDB, commit
  `8599550e450f1266e2b537492db67f45e3f961b2`, December 21, 2026; since 1.15.0, first from the v1.1.11 Forever release),
  licensed **GPL-3.0**. Authors per QuestieDB: code by Logonz; data by Muehe, TheCrux (BreakBB),
  Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and the other Questie/QuestieDB contributors.
  Only the Forever flavor is used: QuestieDB's own Forever export (`tools/export-forever.lua
  --include-authored`), its Forever zone tables (`support/Forever/Zones`) and Forever map
  bounds. No Era, TBC, Wrath or other flavor inputs, and no Classic fallbacks.
- **What is bundled** (`Data/QDB_*.lua`, generated by `tools/gen_questiedb.py`): quest IDs,
  names, quest and minimum levels, race/class masks, prerequisites (`preQuestSingle`,
  `preQuestGroup`, `exclusiveTo`), giver and turn-in NPCs/objects with up to four positions each,
  objective NPCs/objects/items and explore areas with their spawn positions clustered (radius 3%
  of the map, at most six areas per map and three maps per target), the NPC names used in
  tooltips, the faction of quest-giver NPCs, and Forever quest XP. Positions are converted to
  Forever uiMap 0-1 coordinates with QuestieDB's Forever `areaIdToUiMapId` and subzone tables.
  Quest text is not included. Records are stored as compact strings and decoded on first use.
- **Priority:** the bundled QuestieDB Forever data, then the older Forever traces in
  `Data/Forever_*.lua` (QuestieDB v1.1.3 traces, kept only for quests the new data lacks), then
  the game's own markers, then places this account has learned. A finished quest whose turn-in
  the game marks still uses the game's marker.
- **Not used:** the Classic CMaNGOS quest files (retired in 1.15.0), QuestieDB or Questie at
  runtime (QuestRoute reads no QuestieDB globals and does not list it as a dependency), Wowhead
  (its terms forbid scraping), and ForeverDB (its API needs a key approved through a Battle.net
  login). Quest and NPC names are Blizzard Entertainment's.
- **Travel network (since 1.7.0):** Shortest Path Forever by cjber
  (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later), itself built from
  wago.tools DB2 tables for build 1.60.1.70862 and CMaNGOS classic-db, with InFlight classic
  directed flight times (MIT). This is travel data only (flight paths, boats, zeppelins), not
  quest positions. Credits and licence notices: `THIRD_PARTY.md`.
- **Terrain walking times (since 1.7.6, optional):** Polestar by 0xFitz / The Polestar authors
  (https://github.com/fitzforge/polestar, GPL-3.0-or-later), whose walking router started from
  Shortest Path Forever by Cillian Berragan. Used only when Polestar is installed; nothing from
  it is bundled. See `THIRD_PARTY.md`.
- **Licence:** QuestRoute is distributed under the **GNU GPL v3** (see `LICENSE`), which also
  covers the bundled QuestieDB data.

## Install

1. Close the game and unzip `QuestRoute-v1.13.4.zip` (the folder inside is `QuestRoute`).
2. Put the `QuestRoute` folder in `World of Warcraft\_forever_\Interface\AddOns\`
   (Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`). If the game is
   installed elsewhere, use Battle.net, pick **Forever**, then gear > **Show in Explorer**.
   The final path must be `...\AddOns\QuestRoute\QuestRoute.toc`.
3. Start the game and make sure QuestRoute is ticked on the character-select **AddOns** screen.

**Updating from an older version:** exit the game completely, replace the `QuestRoute` folder,
then start the game again. `/reload` does **not** load files that are new to the `.toc`, and
1.4 added the quest database files, and **1.7.0 adds `Forever.lua`, `Data/Forever_*.lua` and
  `Data/TravelNet.lua`**, so after only a `/reload` the addon would be half-loaded. Do a full
  restart for 1.7.0. **1.7.6 adds `Pathing.lua` to the `.toc`**, so do a full game
  restart after installing 1.7.6 (`/reload` is not enough). 1.7.7 to 1.8.0 add no new files:
  coming from 1.7.6 or later, replacing the folder and typing `/reload` is enough.

## What you get

- **Guide window:** numbered steps of three kinds, each with its own icon:
  **Accept** (yellow `!`, quests offered near you), **Complete** (objectives with live counts,
  e.g. `4/8 Vile Familiar slain`; finished objectives greyed), and **Turn in** (yellow `?`).
  The current step is highlighted in blue, and the list scrolls to keep it near the top.
  Your last couple of finished or skipped steps stay above it, greyed with a check mark.
  Each step shows its zone, coordinates and distance.
- **Buttons:** `<` previous, `>` next, **Skip**, **N** nearby quests, **O** options, `-` collapse, `x` hide.
  - Left-click a step to make it current.
  - Shift-click a step to skip it.
  - Right-click a step to open it in the quest log.
  - Scroll with the mouse wheel.
- **Auto-advance:** when you finish objectives, accept or turn in a quest, the list moves on by itself.
- **Arrow:** points at the current step, with the distance under it. It disappears when you arrive.
  It can be colour-coded (green = ahead, yellow = to the side, red = behind) or a single gold arrow
  (`/qroute arrow colors`).
- **Map pins:** the next 7 steps are numbered on the world map, with a gold line from you through
  them. The minimap shows them too, and the current step sticks to the minimap edge when it's out of range.
- **Quest item button:** if the current step's quest has a usable item, a button for it appears
  next to the window. Alt-drag to move it. It can't change during combat (a game rule), so it
  updates when combat ends.
- **Auto accept / auto turn-in:** both **off** by default. Hold **Shift** (configurable) while
  talking to an NPC to do it by hand. It never chooses a reward when there's a choice, and never
  completes a quest that costs gold.
- **Key bindings:** Esc > Options > Key Bindings > AddOns > QuestRoute has Next step,
  Previous step, Skip step, Show/hide window and Use quest item.
- **Options panel:** Esc > Options > AddOns > QuestRoute, or `/qroute config`.

## Slash commands (`/qroute` or `/qr`)

| Command | What it does |
|---|---|
| `/qroute` | show / hide the guide window |
| `/qroute config` | options panel |
| `/qroute changelog` | in-game changelog (also under Options > QuestRoute > Changelog) |
| `/qroute commands` | in-game command list (also under Options > QuestRoute > Commands) |
| `/qroute help`, `/qr help`, `/qroute ?` | print the command list in chat |
| `/qroute corpse on|off` | point the arrow at your body when you die (on by default) |
| `/qroute next`, `prev`, `skip`, `unskip` | step controls (`unskip` brings skipped steps back) |
| `/qroute show`, `hide`, `refresh`, `reset`, `resetsize`, `collapse` | window (reset size is also in `/qroute resetsize`) |
| `/qroute lock`, `unlock`, `scale 1.2`, `rows 12` | window lock, scale and row cap |
| `/qroute arrow on/off/lock/unlock/reset` | arrow |
| `/qroute arrow eta`, `colors`, `text`, `scale 1.2` | arrow ETA, direction colours, step name, size |
| `/qroute way 45.2 67.8 [zone]` | point the arrow at coordinates. `/qroute way` alone clears it |
| `/qroute pins on/off`, `lines on/off`, `minimap on/off` | map pins and lines |
| `/qroute auto accept on/off`, `auto turnin on/off`, `auto off` | automation |
| `/qroute bypass shift/ctrl/alt` | key that pauses automation |
| `/qroute item on/off/reset` | quest item button |
| `/qroute accept on/off` | add steps that send you to quests to pick up (off by default) |
| `/qroute track on/off` | also use Blizzard's built-in quest tracking marker |
| `/qroute dungeon on/off` | include dungeon and raid quests (off by default) |
| `/qroute zone on/off` | only show quests in your current zone (on by default) |
| `/qroute minimapbtn on/off` | minimap button (`/qroute minimap button on/off` also works) |
| `/qroute nearby` | window of quests you could pick up near you |
| `/qroute filter grey/green/yellow/orange` | lowest quest colour shown (default green) |
| `/qroute red on/off` | include quests far above your level |
| `/qroute discover on/off` | quest discovery (nearby window and extra Accept steps) |
| `/qroute data on/off/stats` | built-in quest data (levels, filters, flags; not locations) |
| `/qroute learn stats/on/off/export/import/clear` | account-wide location memory |
| `/qroute travel on/off` | flight path and hearthstone hints |
| `/qroute hearth`, `/qroute hearth here` | show / set your hearthstone spot (also learned when you bind) |
| `/qroute xp on/off`, `/qroute lowvalue hide/show` | XP and time line, low-value steps |
| `/qroute tips on/off`, `/qroute plates on/off` | tooltip lines, nameplate icons |
| `/qroute compact`, `font 8-16`, `theme native/class/blue/dark/horde/parchment` | window look |
| `/qroute history clear`, `/qroute poi`, `/qroute debug` | misc |

## How the route is built

1. **Your quest log.** For an in-progress kill, collect or gather quest, candidate spots come
   first from bundled Forever-verified mob, node and item-drop spawns for objectives you have
   not finished, and from places this account has learned, grouped (~150 yd) so the route
   (and the arrow) go to the cluster nearest you. If no spawn is known, the game's map marker
   or the centre of a shaded objective area is used (`GetQuestsOnMap`, `GetNextWaypoint`,
   `QuestPOIGetIconInfo`). Finished quests use Blizzard's turn-in marker, then Forever or
   learned turn-in NPCs. There is no Classic-coordinate fallback: no marker, no Forever
   spawn and nothing learned means "no location".
2. **Pick-ups.** The game's offers (`C_QuestLine`) and learned quest givers within ~900 yd.
   Class quests that aren't for your class, and dungeon/raid pick-ups (unless you turn those on),
   are left out.
3. **Order.** Easiest to hardest by recommended level, loosened into bands: everything at or
   below your level is one group, then harder quests in bands of about two levels
   (`QuestRouteDB.routeBand`, default 2). Inside a band, nearby stops are clustered, a
   nearest-neighbour tour starts from where you stand, and a 2-opt pass shortens crossing
   legs. A ready turn-in that's already nearby can slot in. Prerequisites are kept in order.
   Quests with no location go at the end of their band. The order is sticky, so a few yards
   of movement doesn't reshuffle the list. Each leg gets a walk / fly / hearth estimate.
4. **XP.** From the quest log (`GetQuestLogRewardXP`), else what you earned last time at this
   level. Time = travel + a rough per-objective estimate (20 s per kill, 30 s per item, 12 s per
   object).

It recalculates on quest-log changes, on zone changes and after you move about 150 yards.

## Limits

- No hand-written route, so there are no "grind to 80%", class-training or vendor steps, and no
  reward picking. Order comes from distance, not a speedrunner's plan.
- Walking times are a straight line times a detour factor, not a path around mountains or
  rivers. A terrain-accurate grid was not shipped (it is about eleven megabytes). Island
  landmasses such as Teldrassil are blocked from mainland walking, but other unpathable
  terrain is not. Flight times use InFlight measurements where they exist, otherwise an
  estimate. Only flight paths you have already learned are used. Time estimates are rough
  and have not been verified on a live character yet.
- Dungeon and raid *quests* are left out of the route by default (`/qroute dungeon on` to
  include them). Open-world turn-ins and talks of a dungeon-flagged quest still appear and are
  not tagged [Dungeon]. Since a hotfix at about 11:05 AM PST on Nov 8, 2026, kill experience in
  dungeons is up 50% (Kaivax, "Dungeon Enemy XP Increased - November 8",
  https://us.forums.blizzard.com/en/wow/t/dungeon-enemy-xp-increased-november-8/2406595). That
  hotfix covers kills only. Dungeon *quests* still give 50% less of their extra XP above
  normal quest values (WoW: Forever Beta Development Notes, Oct 1, 2026). QuestRoute does not
  count dungeon kill XP or plan dungeon runs.
- In dungeons the game gives no position or facing, so the arrow, distances and minimap pins
  pause there; tooltip lines and nameplate icons are off there too.
- If the **Classic** preset turned Quest POIs off, type `/qroute poi`.
- Bundled locations come from QuestieDB's Forever data (see "About the quest database"). Per
  QuestieDB's own notes, much of its Forever coordinate data started as converted base data and
  is being corrected from Forever player traces, so a few points may be off; the game's marker
  and your learned points still help there. Objective counts are not in the data (the game
  supplies them).
- Turn the bundled quest filters off with `/qroute data off`.
- The corpse arrow in 1.6.0 depends on `C_DeathInfo.GetCorpseMapPosition`, which the Forever UI uses on the map; it has not been verified on a live character yet. The 1.7.0 travel planner and Forever coordinates likewise have not been verified in the live client. Use `/qroute debug` and report anything odd.
