-- QuestRoute: Commands.lua
-- One table of slash commands, used by the slash handler, /qroute help, and
-- the Commands options page, so the list cannot drift out of date.
local ADDON, ns = ...
local C = {}
ns.Commands = C

-- Display order of groups on the Commands page and in /qroute help.
C.GROUPS = { "Window", "Route", "Arrow", "Map/Minimap", "Data", "Misc" }

-- id is the primary token after /qroute ("" for a bare /qroute).
-- aliases are other tokens that run the same handler.
-- usage is what is shown in the list; desc is one plain-English sentence.
C.list = {
	-- Window
	{ id = "", aliases = {}, group = "Window", usage = "/qroute", desc = "Show or hide the guide window." },
	{ id = "show", aliases = {}, group = "Window", usage = "/qroute show", desc = "Show the guide window." },
	{ id = "hide", aliases = {}, group = "Window", usage = "/qroute hide", desc = "Hide the guide window, the arrow, and QuestRoute's pins." },
	{ id = "collapse", aliases = {}, group = "Window", usage = "/qroute collapse", desc = "Collapse or expand the guide list." },
	{ id = "min", aliases = { "minimize", "minimised" }, group = "Window", usage = "/qroute min", desc = "Minimize the guide to just the header bar (zone, level, and a restore button) and hide the navigation arrow. Click the button or type /qroute min again to restore. Remembered across /reload and logins." },
	{ id = "lock", aliases = {}, group = "Window", usage = "/qroute lock", desc = "Lock the guide window so it cannot be dragged or resized." },
	{ id = "unlock", aliases = {}, group = "Window", usage = "/qroute unlock", desc = "Unlock the guide window so it can be dragged and resized." },
	{ id = "scale", aliases = {}, group = "Window", usage = "/qroute scale <0.5-2>", desc = "Set the guide window scale." },
	{ id = "reset", aliases = {}, group = "Window", usage = "/qroute reset", desc = "Reset the guide window position." },
	{ id = "resetsize", aliases = {}, group = "Window", usage = "/qroute resetsize", desc = "Reset the guide window to its default size." },
	{ id = "rows", aliases = {}, group = "Window", usage = "/qroute rows <1-30>", desc = "Set how many steps the list can show." },
	{ id = "compact", aliases = {}, group = "Window", usage = "/qroute compact", desc = "Toggle a more compact guide window." },
	{ id = "font", aliases = {}, group = "Window", usage = "/qroute font <8-16>", desc = "Set the guide window font size." },
	{ id = "theme", aliases = {}, group = "Window", usage = "/qroute theme native||class||blue||dark||horde||parchment", desc = "Set the guide window look. native (default) uses Blizzard's own frame, or your UI suite's look." },
	{ id = "skin", aliases = {}, group = "Window", usage = "/qroute skin auto||clean||blizzard||elvui||tukui", desc = "Which look the native theme uses: auto picks ElvUI or Tukui when loaded, otherwise the clean look. blizzard brings back the classic tooltip frame." },
	{ id = "config", aliases = { "options" }, group = "Window", usage = "/qroute config", desc = "Open the options panel. /qroute options also works." },

	-- Route
	{ id = "next", aliases = {}, group = "Route", usage = "/qroute next", desc = "Advance to the next step." },
	{ id = "prev", aliases = {}, group = "Route", usage = "/qroute prev", desc = "Go back to the previous step. After a skip, this un-skips it and takes you back." },
	{ id = "skip", aliases = {}, group = "Route", usage = "/qroute skip", desc = "Skip the current step. It is remembered until you restore it or turn the quest in." },
	{ id = "unskip", aliases = {}, group = "Route", usage = "/qroute unskip  |  /qroute unskip all", desc = "Restore the last skipped step (or every skipped step with all)." },
	{ id = "skipped", aliases = {}, group = "Route", usage = "/qroute skipped", desc = "Open the list of skipped quests, with Restore on each row and Restore all." },
	{ id = "refresh", aliases = {}, group = "Route", usage = "/qroute refresh", desc = "Clear what QuestRoute remembers this session and recalculate the route." },
	{ id = "accept", aliases = {}, group = "Route", usage = "/qroute accept on||off", desc = "Off (default): the route is only the quests in your log for the zone you are in, in the shortest loop. On: the older route, which also sends you to quests you could pick up." },
	{ id = "track", aliases = {}, group = "Route", usage = "/qroute track on||off", desc = "Also track the current step with the game's map arrow." },
	{ id = "zone", aliases = {}, group = "Route", usage = "/qroute zone on||off", desc = "Only show quests in your current zone (on by default)." },
	{ id = "dungeon", aliases = { "dungeons" }, group = "Route", usage = "/qroute dungeon on||off", desc = "Include dungeon and raid quests (off by default)." },
	{ id = "filter", aliases = {}, group = "Route", usage = "/qroute filter grey||green||yellow||orange", desc = "Set the lowest quest colour shown (default green)." },
	{ id = "red", aliases = {}, group = "Route", usage = "/qroute red on||off", desc = "Show or hide quests far above your level." },
	{ id = "nearby", aliases = {}, group = "Route", usage = "/qroute nearby", desc = "Open the window of quests you could pick up near you." },
	{ id = "discover", aliases = {}, group = "Route", usage = "/qroute discover on||off", desc = "Turn nearby quest discovery on or off." },
	{ id = "auto", aliases = {}, group = "Route", usage = "/qroute auto accept||turnin on||off", desc = "Auto-accept or auto-turn-in. /qroute auto on||off sets both." },
	{ id = "bypass", aliases = {}, group = "Route", usage = "/qroute bypass shift||ctrl||alt", desc = "Key that skips auto-accept and auto-turn-in while held." },
	{ id = "item", aliases = {}, group = "Route", usage = "/qroute item on||off||reset", desc = "Show, hide, or reset the quest item / hearth button next to the NOW step." },
	{ id = "itembutton", aliases = {}, group = "Route", usage = "/qroute itembutton on||off", desc = "Show or hide the quest item / hearth button next to the NOW step (same as /qroute item)." },
	{ id = "pickups", aliases = {}, group = "Route", usage = "/qroute pickups on||off", desc = "Show or hide the PICK UP HERE box: quests offered around you. They are never route steps (on by default)." },
	{ id = "rescan", aliases = {}, group = "Route", usage = "/qroute rescan", desc = "Re-read the quests this character already turned in, so they and quests with missing prerequisites are never suggested." },
	{ id = "arrowfade", aliases = {}, group = "Arrow", usage = "/qroute arrowfade on||off", desc = "Fade the arrow out once you are inside the quest's objective area (on by default)." },
	{ id = "classfirst", aliases = { "class" }, group = "Route", usage = "/qroute classfirst on||off||status", desc = "Put quests for your class first when they are in your zone and you are the level for them (on by default). Never another class's quests." },
	{ id = "selectfirst", aliases = { "select" }, group = "Route", usage = "/qroute selectfirst on||off||status", desc = "When you select a quest in the log or tracker, make that quest the NOW step (on by default). Works with Questie's tracker too." },
	{ id = "difficulty", aliases = { "diff" }, group = "Route", usage = "/qroute difficulty relaxed||normal||challenging", desc = "How hard you want your quests. Relaxed (default) suggests a zone about 3 levels below you; Normal is about 1–2 below or at level; Challenging is at or a little above. Used to suggest a zone and to order the tracker." },
	{ id = "hub", aliases = { "town" }, group = "Route", usage = "/qroute hub on||off", desc = "In a town or quest hub, finish every nearby turn-in and pick-up before heading out (on by default)." },
	{ id = "noxp", aliases = { "events" }, group = "Route", usage = "/qroute noxp on||off", desc = "Pick-ups that give no XP (holiday, reputation and war-effort turn-ins, Craftsman's Writs, repeatable missions) go to the bottom of the route, marked 'no XP', instead of leading. Class quests and quests that unlock another quest are not affected (on by default)." },
	{ id = "trips", aliases = { "nextzone" }, group = "Route", usage = "/qroute trips on||off", desc = "When this zone has nothing left to do, lead with the zone that pays the most XP for the travel and work: turn-ins, open objectives and pick-ups (off by default)." },
	{ id = "far", aliases = { "longtrips" }, group = "Route", usage = "/qroute far on||off", desc = "Pick-ups whose objective and turn-in are a long way off for little XP go to the bottom of the route, marked 'long trip, little XP' (on by default). Class quests are not affected." },
	{ id = "legs", aliases = { "guide" }, group = "Route", usage = "/qroute legs on||off", desc = "Guide-style legs: pick up everything at a quest hub, do the area's objectives in one loop, then turn in. The current step only changes when you make progress or leave the area (on by default)." },
	{ id = "colors", aliases = { "colours" }, group = "Window", usage = "/qroute colors on||off", desc = "Colour quest names by difficulty, like the game's quest log (on by default)." },
	{ id = "history", aliases = {}, group = "Route", usage = "/qroute history clear", desc = "Clear the checked-off history above the current step." },

	-- Arrow
	{ id = "arrow", aliases = {}, group = "Arrow", usage = "/qroute arrow on||off||lock||unlock||reset||eta||colors||text||scale <0.5-2>", desc = "Control the waypoint arrow." },
	{ id = "corpse", aliases = {}, group = "Arrow", usage = "/qroute corpse on||off", desc = "When you die, point the arrow back to your body (on by default)." },
	{ id = "way", aliases = {}, group = "Arrow", usage = "/qroute way <x> <y> [zone]", desc = "Point the arrow at coordinates. /qroute way alone clears it." },

	-- Map / Minimap
	{ id = "pins", aliases = {}, group = "Map/Minimap", usage = "/qroute pins on||off", desc = "Show or hide step pins on the world map." },
	{ id = "lines", aliases = {}, group = "Map/Minimap", usage = "/qroute lines on||off", desc = "Show or hide the line through upcoming steps on the world map. /qroute lines minimap on||off also toggles the minimap line." },
	{ id = "minilines", aliases = {}, group = "Map/Minimap", usage = "/qroute minilines on||off", desc = "Show or hide the route line on the minimap. It stays inside the minimap and stops short of pins (on by default)." },
	{ id = "minimap", aliases = {}, group = "Map/Minimap", usage = "/qroute minimap on||off", desc = "Show or hide step pins on the minimap (not the minimap button)." },
	{ id = "zonepins", aliases = { "availablepins" }, group = "Map/Minimap", usage = "/qroute zonepins on||off", desc = "Show or hide pins for unaccepted quests in the current zone. They never join the route until you are nearby or accept them (on by default)." },
	{ id = "questiepins", aliases = {}, group = "Map/Minimap", usage = "/qroute questiepins auto||show||hide", desc = "When Questie is loaded: auto (default) hides our map and minimap pins where Questie already shows them; show always draws ours; hide hides ours whenever Questie is loaded. The route line stays." },
	{ id = "questieplates", aliases = {}, group = "Data", usage = "/qroute questieplates offset||hide||show", desc = "When Questie is loaded: offset (default) moves our nameplate icons so they don't sit on Questie's; hide defers to Questie; show always draws ours." },
	{ id = "minimapbtn", aliases = { "minimapbutton" }, group = "Map/Minimap", usage = "/qroute minimapbtn on||off", desc = "Show or hide the minimap button. /qroute minimap button on||off also works." },
	{ id = "poi", aliases = {}, group = "Map/Minimap", usage = "/qroute poi", desc = "Turn the game's quest POIs back on if they were disabled." },

	-- Data
	{ id = "data", aliases = {}, group = "Data", usage = "/qroute data on||off||stats", desc = "Bundled Forever quest data (QuestieDB) for levels, race/class filters and flags; locations always stay on." },
	{ id = "learn", aliases = {}, group = "Data", usage = "/qroute learn stats||on||off||export||import||clear", desc = "Account-wide location memory, including shareable export and import." },
	{ id = "travel", aliases = {}, group = "Data", usage = "/qroute travel on||off", desc = "Suggest the fastest walk, flight, boat, zeppelin, tram, lift, portal or hearthstone route." },
	{ id = "paths", aliases = { "terrain" }, group = "Data", usage = "/qroute paths on||off||status", desc = "Terrain walking times: Shortest Path Forever's public walking API if it is loaded, otherwise Polestar's walking router, otherwise a straight-line estimate." },
	{ id = "tracker", aliases = {}, group = "Route", usage = "/qroute tracker  |  /qroute tracker questroute||blizzard||status", desc = "Choose the objective tracker: QuestRoute (OBJECTIVES list in the guide, Blizzard's tracker hidden) or Blizzard (our list hidden, default tracker restored). Bare /qroute tracker toggles. Left-click a quest to focus it on the minimap; right-click opens a menu; Shift+Left routes to it; Shift+Right opens the quest log." },
	{ id = "objectives", aliases = { "objlist" }, group = "Route", usage = "/qroute objectives all||watched  |  /qroute objectives on||off", desc = "When the QuestRoute tracker is on: list every quest-log quest (default) or watched quests only. on||off is another way to pick QuestRoute or Blizzard (same as /qroute tracker)." },
	{ id = "hearth", aliases = {}, group = "Data", usage = "/qroute hearth  |  /qroute hearth here", desc = "Show your current bind (from GetBindLocation), or snapshot it where you stand. The guide only suggests hearthing when that bind helps the route." },
	{ id = "xp", aliases = {}, group = "Data", usage = "/qroute xp on||off", desc = "Show or hide XP and time on each step." },
	{ id = "lowvalue", aliases = {}, group = "Data", usage = "/qroute lowvalue hide||show", desc = "Hide or show steps that are poor XP for the time. Turn-ins are never hidden." },
	{ id = "tips", aliases = {}, group = "Data", usage = "/qroute tips on||off", desc = "Show or hide \"Needed for\" lines on mob and item tooltips." },
	{ id = "plates", aliases = {}, group = "Data", usage = "/qroute plates on||off||counts||size small||medium||large||status", desc = "Show or hide quest icons and counts (3/7) on nameplates of mobs you need. counts toggles the count; size sets how big they are (default large)." },

	-- Misc
	{ id = "tutorial", aliases = { "tour" }, group = "Window", usage = "/qroute tutorial", desc = "Show the first-run tour of the guide window and its tools. /qroute tutorial reset shows it again as a first-run." },
	{ id = "help", aliases = { "?" }, group = "Misc", usage = "/qroute help", desc = "Print this command list in chat. /qr help and /qroute ? do the same." },
	{ id = "commands", aliases = {}, group = "Misc", usage = "/qroute commands", desc = "Open this command list in the options panel." },
	{ id = "changelog", aliases = { "log" }, group = "Misc", usage = "/qroute changelog", desc = "Open the in-game changelog." },
	{ id = "debug", aliases = {}, group = "Misc", usage = "/qroute debug", desc = "Print a quest-pipeline report (counts at each stage) for bug reports. /qroute debug on||off toggles extra debug messages." },
}

local map
local function rebuildMap()
	map = {}
	for _, e in ipairs(C.list) do
		map[e.id] = e
		for _, a in ipairs(e.aliases or {}) do map[a] = e end
	end
end

function C.Lookup(cmd)
	if not map then rebuildMap() end
	if cmd == nil then return nil end
	return map[cmd]
end

function C.Bind(id, fn)
	-- Bind by id so aliases share the same handler.
	for _, e in ipairs(C.list) do
		if e.id == id then e.run = fn; break end
	end
	map = nil
end

local function grouped()
	local by = {}
	for _, name in ipairs(C.GROUPS) do by[name] = {} end
	for _, e in ipairs(C.list) do
		local g = e.group or "Misc"
		by[g] = by[g] or {}
		by[g][#by[g] + 1] = e
	end
	return by
end

-- Plain text for the in-game Commands page (wrapped in a scroll frame).
function C.Text()
	local parts = {
		"Slash commands: /qroute or /qr. Type /qroute help to print this list in chat.",
		"",
	}
	local by = grouped()
	for i, name in ipairs(C.GROUPS) do
		if i > 1 then parts[#parts + 1] = "" end
		parts[#parts + 1] = name
		for _, e in ipairs(by[name] or {}) do
			parts[#parts + 1] = (e.usage or ("/qroute " .. e.id)) .. "  —  " .. (e.desc or "")
		end
	end
	return table.concat(parts, "\n")
end

-- One line per command, plus a short header, for /qroute help in chat.
function C.ChatLines()
	local credit = (ns.Changelog and ns.Changelog.CreditChat and ns.Changelog.CreditChat())
		or "by Raxxiety  twitch.tv/raxxiety"
	local lines = {
		credit,
		"Slash commands (/qroute or /qr). The same list is under Options > Commands, or type /qroute commands.",
	}
	local by = grouped()
	for _, name in ipairs(C.GROUPS) do
		lines[#lines + 1] = name .. ":"
		for _, e in ipairs(by[name] or {}) do
			lines[#lines + 1] = "  " .. (e.usage or ("/qroute " .. e.id)) .. "  —  " .. (e.desc or "")
		end
	end
	return lines
end

function C.PrintHelp(printfn)
	printfn = printfn or ns.Print
	for _, line in ipairs(C.ChatLines()) do
		printfn(line)
	end
end
