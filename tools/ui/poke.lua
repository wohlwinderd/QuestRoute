-- tools/ui/poke.lua: press every button, option and slash command in a set of situations, with
-- the windows drawn after each, and report every Lua error and anything odd.
--   lua5.1 tools/ui/poke.lua fonts.lua   (fonts.lua: written by preview.py; see README)
W_ROOT = W_ROOT or "."
W_SIM_DIR = W_ROOT .. "/tools/sim"
V_FONTS = arg[1] and dofile(arg[1]) or setmetatable({}, { __index = function() return setmetatable({ other = 0.5, line = 1.2 }, { __index = function() return 0.5 end }) end })
local W = dofile(W_SIM_DIR .. "/wow.lua")
local V = dofile(W_ROOT .. "/tools/ui/widgets.lua")
V.frames = {}
local create = CreateFrame
CreateFrame = function(...) local f = create(...); V.frames[#V.frames + 1] = f; return f end
local ns = {}
local errors, n, where = {}, 0, "load"
-- The addon guards many calls with pcall: errors inside those have to show up here too.
local realPcall = pcall
local function note(e)
	e = tostring(e)
	local k = e:gsub("%d+%.%d+", "#")
	if not errors[k] then errors[k] = where; n = n + 1; print("ERROR in [" .. where .. "]: " .. e:sub(1, 300)) end
end
pcall = function(f, ...)
	local r = { realPcall(f, ...) }
	if not r[1] and type(r[2]) == "string" and r[2]:find("%.lua:%d+") and not r[2]:find("tools/") then note(r[2]) end
	return unpack(r, 1, table.maxn(r))
end
local function try(what, f, ...)
	where = what
	local a = { ... }
	local ok, e = xpcall(function() return f(unpack(a)) end, function(m) return m .. "\n" .. debug.traceback("", 3):sub(1, 700) end)
	if not ok then note(e) end
end
for line in io.lines(W_ROOT .. "/QuestRoute.toc") do
	line = line:gsub("\r", ""):gsub("\\", "/")
	if line:match("^[^#].*%.lua$") then assert(loadfile(W_ROOT .. "/" .. line))("QuestRoute", ns) end
end
local chat = 0
local function badText(t) if type(t) == "string" and (t:find("nil", 1, true) and not t:find("%anil") or t:find("table: 0x") or t:find("function: ")) then note("odd text: " .. t) end end
if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME.AddMessage = function(_, m) chat = chat + 1; badText(m) end end
RAID_CLASS_COLORS = { WARRIOR = { r = .78, g = .61, b = .43 }, DRUID = { r = 1, g = .5, b = 0 }, MAGE = { r = .4, g = .8, b = .9 } }
C_ClassColor = nil

local function run() for _ = 1, 4 do local t = W.timers; W.timers = {}; W.time = W.time + 1; for _, x in ipairs(t) do x.fn() end end end
local function settle(what)
	try(what .. " / timers", run)
	try(what .. " / recompute", ns.Recompute)
	try(what .. " / refresh", ns.UI.Refresh, true)
	if ns.pipeline and ns.pipeline.error then note(ns.pipeline.error) end
end
local function add(id, have, complete)
	local q = ns.Forever.Quest(id) or {}
	local objs = {}
	for i, m in ipairs(q.on or {}) do objs[#objs + 1] = { text = (ns.Forever.NpcName(m) or "Mob") .. " slain: " .. have .. "/8", type = "monster", need = 8, have = have } end
	for i, m in ipairs(q.oi or {}) do objs[#objs + 1] = { text = "Item " .. m .. ": " .. have .. "/5", type = "item", need = 5, have = have } end
	W.log[id] = { title = q.n or (ns.QuestDB.Title and ns.QuestDB.Title(id)) or ("Quest " .. id), level = q.l or W.level, header = q.z and W.MAPS[q.z] and W.MAPS[q.z][1] or "Unknown", objectives = objs, complete = complete or false }
	W.order[#W.order + 1] = id
end
local function start(race, class, faction, level, pos, quests)
	W.race, W.class, W.faction, W.level, W.xp, W.xpMax = race, class, faction, level, 100, 9800
	W.time, W.log, W.order, W.done, W.skipped, W.timers = 1000, {}, {}, {}, {}, {}
	W.pos = pos
	for _, q in ipairs(quests) do add(q[1], q[2] or 0, q[3]) end
	W.RebuildRows()
	QuestRouteDB, QuestRouteCharDB, QuestRouteLearnDB = nil, nil, nil
	try("login", V.Fire, "ADDON_LOADED", "QuestRoute")
	try("login", V.Fire, "PLAYER_LOGIN")
	try("login", V.Fire, "PLAYER_ENTERING_WORLD", true, false)
	settle("login")
	try("show", ns.UI.SetShown, true)
end
local WESTFALL = { { 12, 4 }, { 22, 5 }, { 38, 1 }, { 102, 8, true }, { 176, 0 } }

local held
IsShiftKeyDown = function() return held == "shift" end
IsControlKeyDown = function() return held == "ctrl" end
IsAltKeyDown = function() return held == "alt" end
IsModifierKeyDown = function() return held ~= nil end
local clicked = 0
local function press(what)
	-- every visible frame the addon made that reacts to the mouse
	local list = {}
	for _, f in ipairs(V.frames or {}) do
		local s = rawget(f, "_scripts")
		if s and (s.OnClick or s.OnEnter or s.OnMouseUp or s.OnMouseDown or s.OnMouseWheel or s.OnDragStart or s.OnUpdate) and (not f.IsVisible or f:IsVisible()) then list[#list + 1] = f end
	end
	for i, f in ipairs(list) do
		local s = f._scripts
		local id = what .. " / frame " .. i
		if s.OnEnter then try(id .. " enter", s.OnEnter, f) end
		if s.OnClick then
			for _, b in ipairs({ "LeftButton", "RightButton" }) do clicked = clicked + 1; try(id .. " " .. b, s.OnClick, f, b) end
			if f._checked ~= nil or f.SetChecked then try(id .. " again", s.OnClick, f, "LeftButton") end
			for _, k in ipairs({ "shift", "ctrl", "alt" }) do
				held = k
				for _, b in ipairs({ "LeftButton", "RightButton", "MiddleButton" }) do clicked = clicked + 1; try(id .. " " .. k .. "+" .. b, s.OnClick, f, b) end
				held = nil
			end
		end
		if s.OnMouseWheel then try(id .. " wheel", s.OnMouseWheel, f, 1); try(id .. " wheel", s.OnMouseWheel, f, -1) end
		if s.OnMouseDown then try(id .. " down", s.OnMouseDown, f, "LeftButton") end
		if s.OnMouseUp then try(id .. " up", s.OnMouseUp, f, "LeftButton") end
		if s.OnDragStart then try(id .. " drag", s.OnDragStart, f, "LeftButton") end
		if s.OnUpdate then for _ = 1, 3 do if s.OnUpdate then try(id .. " update", s.OnUpdate, f, 0.3) end end end
		if s.OnDragStop then try(id .. " drop", s.OnDragStop, f) end
		if s.OnLeave then try(id .. " leave", s.OnLeave, f) end
	end
	settle(what)
end
local commands = 0
local function slash(text)
	commands = commands + 1
	local id, rest = text:match("^(%S*)%s*(.-)$")
	for _, c in ipairs(ns.Commands.list) do
		if c.id == id then
			if not c.run then note("command does nothing: /qroute " .. id) else try("/qroute " .. text, c.run, rest) end
			settle("/qroute " .. text)
			return
		end
	end
	note("no such command: " .. text)
end

-- 1. Commands: every id bare, and with each value its usage line shows.
start("Human", "WARRIOR", "Alliance", 12, { mapID = 1436, x = 0.55, y = 0.47 }, WESTFALL)
for _, c in ipairs(ns.Commands.list) do
	if c.id ~= "" then
		slash(c.id)
		for word in c.usage:gsub("||", " "):gsub("|", " "):gmatch("%S+") do
			if not word:match("^/") and word ~= c.id and not word:match("[<>%[%]]") then slash(c.id .. " " .. word) end
		end
		slash(c.id .. " nonsense")
		slash(c.id .. " 12")
	end
end
slash("way 50 50"); slash("scale 1"); slash("arrow scale 1.2"); slash("history clear")

-- 2. Windows and buttons, in every look.
local function windows(what)
	try(what .. " options", ns.Options.Open)
	for _, s in ipairs(ns.Options.Sections()) do try(what .. " options " .. s.id, ns.Options.ShowSection, s.id); press(what .. " options " .. s.id) end
	try(what .. " nearby", ns.Nearby.Toggle); press(what .. " nearby")
	try(what .. " skipped", ns.Skipped.Open); press(what .. " skipped")
	try(what .. " tutorial", ns.Tutorial.Start, "replay"); press(what .. " tutorial")
	try(what .. " quest menu", ns.Objectives.OpenMenu, { questID = 12, title = "The People's Militia" }); press(what .. " quest menu")
	try(what .. " guide", ns.UI.SetShown, true); press(what .. " guide")
end
GetCursorPosition = GetCursorPosition or function() return 300, 500 end
for _, skin in ipairs({ "clean", "blizzard" }) do
	start("Human", "WARRIOR", "Alliance", 12, { mapID = 1436, x = 0.55, y = 0.47 }, WESTFALL)
	QuestRouteDB.skin = skin; ns.UI.ApplyTheme(); windows(skin)
end

-- 3. Situations.
local function state() local r = ns.state and ns.state.route or {}; return r[1], #r end
local function situation(name, f) try(name, f); settle(name); press(name .. " guide") end
local home = { mapID = 1436, x = 0.55, y = 0.47 }
local function base() start("Human", "WARRIOR", "Alliance", 12, { mapID = 1436, x = 0.55, y = 0.47 }, WESTFALL) end
base(); situation("empty log", function() W.log, W.order = {}, {}; W.RebuildRows(); V.Fire("QUEST_LOG_UPDATE") end)
base(); situation("dead", function() UnitIsDeadOrGhost = function() return true end; UnitIsGhost = UnitIsDeadOrGhost; V.Fire("PLAYER_DEAD"); V.Fire("PLAYER_ALIVE") end)
UnitIsDeadOrGhost = function() return false end; UnitIsGhost = UnitIsDeadOrGhost
base(); situation("combat", function() InCombatLockdown = function() return true end; V.Fire("PLAYER_REGEN_DISABLED") end)
InCombatLockdown = function() return false end; situation("combat over", function() V.Fire("PLAYER_REGEN_ENABLED") end)
base(); situation("abandon the current quest", function() local s = state(); W.log[s.questID] = nil; for i, q in ipairs(W.order) do if q == s.questID then table.remove(W.order, i); break end end; W.RebuildRows(); V.Fire("QUEST_REMOVED", s.questID) end)
base(); situation("no position", function() W.pos = { mapID = 1436 } end)
base(); situation("unknown map", function() W.pos = { mapID = 999999, x = 0.5, y = 0.5 } end)
base(); situation("continent map", function() W.pos = { mapID = 1415, x = 0.5, y = 0.5 } end)
base()
local entrance = W.pos
local function inside() IsInInstance = function() return true, "party" end; W.pos = { mapID = 291 }; V.Fire("ZONE_CHANGED_NEW_AREA") end
try("in a dungeon", inside); settle("in a dungeon")
if #ns.state.route > 0 then note("the route goes on inside a dungeon") end
IsInInstance = nil; W.pos = entrance; try("out of the dungeon", V.Fire, "ZONE_CHANGED_NEW_AREA"); settle("out of the dungeon")
if #ns.state.route == 0 then note("the route is not back after a dungeon") end
situation("buttons in a dungeon", inside); IsInInstance = nil
base(); situation("other zone", function() W.pos = { mapID = 1413, x = 0.5, y = 0.5 }; V.Fire("ZONE_CHANGED_NEW_AREA") end)
base(); situation("level up", function() W.level = 13; V.Fire("PLAYER_LEVEL_UP", 13) end)
base(); situation("level 60", function() W.level = 60; W.xpMax = 0; V.Fire("PLAYER_LEVEL_UP", 60) end)
base(); situation("unknown quest", function() W.log[999001] = { title = "Brand new quest", level = 12, header = "Westfall", objectives = { { text = "Thing: 0/1", type = "event", need = 1, have = 0 } } }; W.order[#W.order + 1] = 999001; W.RebuildRows(); V.Fire("QUEST_ACCEPTED", 999001) end)
do local shown; for _, l in ipairs({ ns.state.route, ns.state.unknown }) do for _, s in ipairs(l or {}) do if s.questID == 999001 then shown = true end end end; if not shown then note("a quest missing from the data is not shown") end end
base(); situation("failed quest", function() W.log[ns.state.route[1].questID].failed = true; V.Fire("QUEST_LOG_UPDATE") end)
start("Tauren", "DRUID", "Horde", 48, { mapID = 1444, x = 0.75, y = 0.44 }, {})
situation("full log", function()
	local c = 0
	for _, q in ipairs(ns.Forever.GiversOnMap(1444)) do if c < 20 and ns.QuestDB.CanTake(q, 48) then add(q, 1); c = c + 1 end end
	W.RebuildRows(); V.Fire("QUEST_LOG_UPDATE")
end)
if #(ns.state.pickups or {}) > 0 and #W.order >= 20 then note("pick-up box shown with a full log") end
-- every event the addon listens to, with no details, a quest id and a unit
base()
local names, events = {}, 0
for e in pairs(V.events) do names[#names + 1] = e end
table.sort(names)
for _, e in ipairs(names) do
	if e ~= "ADDON_LOADED" then
		for _, a in ipairs({ false, 12, "player", "nameplate1" }) do events = events + 1; try("event " .. e, V.Fire, e, a or nil, a and 12 or nil) end
		settle("event " .. e)
	end
end
-- reload with everything saved, twice
for i = 1, 2 do try("reload", V.Fire, "ADDON_LOADED", "QuestRoute"); try("reload", V.Fire, "PLAYER_LOGIN"); try("reload", V.Fire, "PLAYER_ENTERING_WORLD", false, true); settle("reload") end
-- damaged saved settings
QuestRouteDB = { arrow = false, minimap = 5, fontSize = "big", rows = -3, skin = "gone", theme = "gone", difficulty = 7, scale = "x", selectFirst = "yes" }
try("damaged settings", V.Fire, "ADDON_LOADED", "QuestRoute"); try("damaged settings", V.Fire, "PLAYER_LOGIN"); settle("damaged settings")
print(string.format("%d commands, %d clicks, %d events, %d chat lines: %d problems", commands, clicked, events, chat, n))
os.exit(n == 0 and 0 or 1)
