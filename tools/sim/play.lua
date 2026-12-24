-- tools/sim/play.lua: play the default guide (log-only route) from level 1 and check it at
-- every update. The character follows the NOW step, takes the quests PICK UP HERE lists where
-- it turns in, and when the zone is done goes to the zone most of its log is for, else to a
-- quest giver on the map, else to the suggested zone.
--   luajit tools/sim/play.lua RACE CLASS [maxLevel] [--seed=N] [--trace] [--noui] [--now] [--chaos] [--dungeons]
--        [--flaky] [--settings] [--foreign] [--hidelow] [--fine]
-- --flaky: the game returns nothing, too little or errors for a moment, quests fail; the route
-- has to come back as it was. --settings: changes options at random. --foreign: a client in
-- another language (every zone name differs from the bundled English ones).
-- --dungeons: now and then leaves mid-zone and comes back one or two levels higher, sometimes five to eight.
-- --chaos: a player who wanders, abandons, skips, hoards, hops zones, reloads and levels at
-- odd moments; every act is followed by its own check.
-- Prints one line per kind of problem with a count and the first examples.
SIM_LIBRARY = true
local opt, pos = { seed = 1 }, {}
for _, a in ipairs(arg or {}) do
	local k, v = a:match("^%-%-(%w+)=?(.*)$")
	if k then opt[k] = tonumber(v) or true else pos[#pos + 1] = a end
end
local simFile = assert(loadfile((W_ROOT or ".") .. "/tools/sim/sim.lua"))
local Sim = opt.noui and simFile("--seed=" .. opt.seed) or simFile("--seed=" .. opt.seed, "--ui")
local ns, W = Sim.ns, Sim.W
local F = ns.Forever
-- The route search runs a few milliseconds per frame, as in the game; --now runs it at once.
ns.Loop.now = opt.now and true or false
local worker
if not opt.now then
	local clock, create = 0, CreateFrame
	debugprofilestop = function() clock = clock + 0.6; return clock end
	CreateFrame = function(...)
		local f = create(...)
		f.SetScript = function(self, k, fn) if k == "OnUpdate" then worker = fn and { self, fn } or nil end end
		return f
	end
	local made = ns.Loop.Refine
	ns.Loop.Refine = function(...) local c = CreateFrame; made(...); CreateFrame = c end
end
local function frames(n) while worker and n > 0 do n = n - 1; worker[2](worker[1], 0.016) end end
if opt.foreign then for _, m in pairs(W.MAPS) do m[1] = "\195\150" .. m[1]:reverse() end end
local race, class, maxLevel = pos[1] or "Human", pos[2] or "WARRIOR", tonumber(pos[3]) or 60
Sim.stats = { steps = 0, turnins = 0, accepts = 0, yards = 0, travelSecs = 0, workSecs = 0, questXP = 0, killXP = 0,
	continentHops = 0, mapChanges = 0, taxisLearned = 0, rides = {}, rideSecs = 0, hearths = 0, binds = 0, enemyCity = 0,
	straightYards = 0, terrainYards = 0, offMesh = 0, noop = 0, logFull = 0, levelAt = {} }
Sim.Reset(race, class)
QuestRouteDB.acceptSteps, QuestRouteDB.trips = false, false
if opt.hidelow then QuestRouteDB.hideLowValue = true end

local found, order = {}, {}
local function problem(kind, text)
	local p = found[kind]
	if not p then p = { n = 0, ex = {}, seen = {} }; found[kind] = p; order[#order + 1] = kind end
	p.n = p.n + 1
	if not p.seen[text] and #p.ex < 6 then p.seen[text] = true; p.ex[#p.ex + 1] = string.format("L%d %s: %s", W.level, W.MAPS[W.pos.mapID] and W.MAPS[W.pos.mapID][1] or "?", text) end
end
local function yards(a, b)
	local i, ax, ay = W.ToWorld(a.mapID, a.x, a.y)
	local j, bx, by = W.ToWorld(b.mapID, b.x, b.y)
	if not i or i ~= j then return nil end
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end
local function name(s) return s and (s.stepType .. " " .. tostring(s.questID) .. " " .. tostring(s.title)) or "nothing" end
local function key(s) return s and s.stepType .. ":" .. tostring(s.questID) end
local worst, updates, cpu = 0, 0, 0
local quiet = false
local function here(p) return ns.Data.InCurrentZone({ mapID = p.mapID, zoneID = ns.Data.ZoneOf(p.mapID) }, ns.state.player) end

local function update()
	local c = os.clock()
	local ok, err = pcall(ns.Recompute)
	if ok and ns.UI.Refresh then ok, err = pcall(ns.UI.Refresh, true) end
	c = os.clock() - c; cpu = cpu + c; updates = updates + 1; if c > worst then worst = c end
	if not ok then problem("Lua error", tostring(err)) end
	if ns.pipeline and ns.pipeline.error then problem("Lua error", tostring(ns.pipeline.error)) end
	local st = ns.state
	if not st then problem("no state", ""); return end
	if quiet then return st end
	if opt.noui then ns.Arrow.Refresh() end -- without windows nothing else moves the arrow
	local cur, t = ns.Steps.GetCurrent(), ns.Arrow.GetTarget()
	if cur and cur.mapID and t and t.questID and t.questID ~= cur.questID then problem("arrow points at another quest", name(cur) .. " but the arrow at " .. tostring(t.questID))
	elseif cur and cur.mapID and not t and QuestRouteDB.arrow and QuestRouteDB.arrow.enabled ~= false then problem("no arrow target", name(cur)) end
	if opt.settings then
		for _, s in ipairs(st.route) do if s.stepType == "ACCEPT" and not QuestRouteDB.acceptSteps then problem("pick-up in the route", name(s)) end end
		return st
	end
	local seen, open = {}, false
	for i, s in ipairs(st.route) do
		if s.stepType == "ACCEPT" then problem("pick-up in the route", name(s)) end
		if ns.Steps.IsSkipped(s) then problem("skipped step in the route", name(s)) end
		if s.x and (s.x ~= s.x or s.y ~= s.y) then problem("step with a broken position", name(s)) end
		if seen[key(s)] then problem("step listed twice", name(s)) end
		seen[key(s)] = true
		local q = W.log[s.questID]
		if not q then problem("step for a quest not in the log", name(s))
		elseif (s.stepType == "TURNIN") ~= (q.complete and true or false) then problem("wrong kind of step", name(s)) end
		if s.parked then open = open or s elseif open and not s.selectFirst then problem("parked step above an open one", name(open) .. " above " .. name(s)); open = false end
	end
	local low
	for _, s in ipairs(st.route) do
		if s.stepType == "DO" and not s.selectFirst and not (ns.QuestDB.IsMyClassQuest(s.questID, s.header)) then
			local c = ns.XP.Colour(s.level, nil, s.questID)
			if c == "grey" then low = low or s
			elseif low and not s.parked then problem("grey quest above a worthwhile one", string.format("%s (%d) above %s (%d)", name(low), low.level or 0, name(s), s.level or 0)); break end
		end
	end
	local box = {}
	for _, s in ipairs(st.pickups or {}) do
		if box[s.questID] then problem("box lists a quest twice", name(s)) end
		box[s.questID] = true
		if ns.Steps.IsSkipped(s) then problem("box lists a skipped quest", name(s)) end
		if W.log[s.questID] or W.done[s.questID] then problem("box lists a quest you have or did", name(s))
		elseif not ns.QuestDB.CanTake(s.questID, W.level) then problem("box lists a quest you cannot take", name(s)) end
	end
	if #W.order >= 20 and next(box) then problem("box shown with a full log", #(st.pickups) .. " rows") end
	-- everything in the log that can be done here has to be in the list
	for _, st_ in ipairs(st.unknown or {}) do seen[key(st_)] = true; seen["Q" .. tostring(st_.questID)] = true end
	for _, id in ipairs(QuestRouteDB.hideLowValue and {} or W.order) do
		local q = W.log[id]
		local k = (q.complete and "TURNIN:" or "DO:") .. id
		if not seen[k] and not seen["Q" .. id] and not ns.Steps.IsSkipped({ stepType = q.complete and "TURNIN" or "DO", questID = id }) and not ns.XP.IsInstanceQuest(id) and not ns.QuestDB.IsPvP(id) then
			for _, p in ipairs(q.complete and F.FinisherPoints(id) or F.IncompleteObjectivePoints(id, st.quests and (function() for _, x in ipairs(st.quests) do if x.questID == id then return x.objectives end end end)() or {})) do
				if here(p) then problem("quest doable here is missing", k .. " " .. tostring(q.title)); break end
			end
		end
	end
	local line = ns.Zones.AdviceLine()
	if line then
		local cur = ns.Zones.ForMap(W.pos.mapID)
		local best = ns.Zones.Suggest(W.level, nil, ns.Zones.GetDifficulty(), W.pos.mapID)
		if best and best.max and W.level > best.max then problem("advice: zone below your level", line .. " (from " .. tostring(cur and cur.name) .. " " .. tostring(cur and cur.min) .. "-" .. tostring(cur and cur.max) .. ")") end
		if best and best.min and W.level < best.min then problem("advice: zone above your level", line) end
	end
	return st
end

-- Walk there in a few updates: the NOW step has to hold on the way.
local function walk(s)
	local target, at = { mapID = s.mapID, x = s.x, y = s.y }, { mapID = W.pos.mapID, x = W.pos.x, y = W.pos.y }
	local d = yards(at, target)
	if d and d > 60 and d < 4000 and at.mapID == target.mapID then
		local parts = opt.fine and math.max(4, math.ceil(d / 40)) or 4 -- --fine: an update every 40 yd
		for i = 1, parts - 1 do
			W.pos = { mapID = at.mapID, x = at.x + (target.x - at.x) * i / parts, y = at.y + (target.y - at.y) * i / parts }
			W.time = W.time + d / 7 / parts
			if opt.fine then frames(5) end
			local st = update()
			local n = st and st.route[1]
			if n and key(n) ~= key(s) and ns.Loop.Enabled() then
				problem("next step changed while walking", string.format("%s -> %s (%d yd walk)", name(s), name(n), d))
				return false
			end
			if n and n.mapID and ns.Loop.Enabled() and yards(n, target) and yards(n, target) > 300 then problem("target moved while walking", string.format("%s by %d yd", name(s), yards(n, target))); return false end
		end
	end
	Sim.MoveTo(target.mapID, target.x, target.y)
	return true
end

local function takeBox()
	local n = 0
	for _, s in ipairs(ns.state.pickups or {}) do
		if #W.order < 18 and not W.log[s.questID] then
			if s.mapID then Sim.MoveTo(s.mapID, s.x, s.y) end
			if Sim.Accept(s.questID) then n = n + 1 end
		end
	end
	return n
end

---------------------------------------------------------------------------
-- Chaos
---------------------------------------------------------------------------
local rng = opt.seed * 7919 + 13
local function rnd(n) rng = (rng * 16807) % 2147483647; return rng % n + 1 end
local acts, did = {}, {}
local function drop(id)
	W.log[id] = nil
	for i, x in ipairs(W.order) do if x == id then table.remove(W.order, i); break end end
	W.RebuildRows(); W.Fire("QUEST_REMOVED", id)
end
local function first() local st = update(); if worker then frames(200); st = update() end; return st and st.route[1], st end
local function inRoute(k) for _, s in ipairs(ns.state.route) do if key(s) == k then return s end end end
local allGivers
local function randomQuest()
	if not allGivers then
		allGivers = {}
		for m in pairs(W.MAPS) do for _, q in ipairs(F.GiversOnMap(m) or {}) do allGivers[#allGivers + 1] = q end end
		table.sort(allGivers)
	end
	for _ = 1, 200 do
		local q = allGivers[rnd(#allGivers)]
		if q and not W.log[q] and ns.QuestDB.CanTake(q, W.level) and ns.PickupLevelOK((F.Quest(q) or {}).l) then return q end
	end
end
acts[#acts + 1] = { "wander", function() W.pos = { mapID = W.pos.mapID, x = rnd(90) / 100 + 0.04, y = rnd(90) / 100 + 0.04 }; first() end }
acts[#acts + 1] = { "hop to another zone", function()
	local q = randomQuest(); local p = q and F.StarterPoints(q)[1]
	if p and not F.InEnemyCapital(p.mapID) then W.pos = { mapID = p.mapID, x = p.x, y = p.y }; W.Fire("ZONE_CHANGED_NEW_AREA"); first() end
end }
acts[#acts + 1] = { "take a quest from anywhere", function()
	local q = #W.order < 20 and randomQuest()
	if q and Sim.Accept(q) then
		first(); local shown
		for _, l in ipairs({ ns.state.route, ns.state.unknown or {} }) do for _, s in ipairs(l) do if s.questID == q then shown = true end end end
		if shown then did.shown = (did.shown or 0) + 1 end
	end
end }
acts[#acts + 1] = { "abandon", function()
	local id = W.order[rnd(math.max(#W.order, 1))]
	if id then drop(id); first(); for _, s in ipairs(ns.state.route) do if s.questID == id and s.stepType ~= "ACCEPT" then problem("abandoned quest still in the route", name(s)) end end end
end }
acts[#acts + 1] = { "abandon the current quest", function() local s = first(); if s then drop(s.questID); first() end end }
acts[#acts + 1] = { "skip and undo", function()
	local s = first(); if not s then return end
	local k, title = key(s), name(s)
	ns.Steps.Skip(); first()
	if inRoute(k) then problem("skip did nothing", title) end
	if rnd(3) > 1 then
		ns.Steps.UnskipLast(true); local _, st = first()
		if not inRoute(k) and not opt.settings then problem("undo skip did not bring it back", title)
		elseif inRoute(k) then local c = ns.Steps.GetCurrent(); if key(c) ~= k then problem("undo skip: another step is current", title .. " but " .. name(c)) end end
		ns.Steps.FollowRoute()
	end
end }
acts[#acts + 1] = { "restore all skipped", function() ns.Steps.UnskipAll(); first(); if ns.Steps.NumSkipped() > 0 then problem("restore all left some", "") end end }
acts[#acts + 1] = { "pick another step", function()
	local _, st = first(); local s = st and st.route[rnd(math.max(#st.route, 1))]
	if s then local k = key(s); ns.Steps.Select(s); first(); local c = ns.Steps.GetCurrent(); if inRoute(k) and key(c) ~= k then problem("picked step not kept", name(s) .. " but " .. name(c)) end; ns.Steps.FollowRoute() end
end }
acts[#acts + 1] = { "half progress", function()
	local id = W.order[rnd(math.max(#W.order, 1))]; local q = id and W.log[id]
	for _, o in ipairs(q and q.objectives or {}) do if o.have < o.need - 1 then o.have = o.have + 1; o.text = o.text:gsub("%d+/", o.have .. "/", 1) end end
	W.Fire("QUEST_LOG_UPDATE"); first()
end }
acts[#acts + 1] = { "finish a quest elsewhere", function()
	local id = W.order[rnd(math.max(#W.order, 1))]; local q = id and W.log[id]
	if q then for _, o in ipairs(q.objectives) do o.have = o.need; o.text = o.text:gsub("%d+/", o.have .. "/", 1) end; q.complete = true; W.Fire("QUEST_LOG_UPDATE"); first() end
end }
acts[#acts + 1] = { "reload", function()
	local a, _, before = first(), nil, ns.Steps.NumSkipped(); local k, t = key(a), name(a)
	ns.Loop.Reset(); W.Fire("ADDON_LOADED", "QuestRoute"); W.Fire("PLAYER_LOGIN"); W.Fire("PLAYER_ENTERING_WORLD", false, true)
	local b = first()
	if ns.Steps.NumSkipped() ~= before then problem("reload lost skipped steps", before .. " -> " .. ns.Steps.NumSkipped()) end
	if a and not b then problem("route empty after a reload", t) end
end }
acts[#acts + 1] = { "level up", function() if W.level < maxLevel - 1 then W.level = W.level + 1; W.Fire("PLAYER_LEVEL_UP", W.level); first() end end }
acts[#acts + 1] = { "position unknown for a moment", function()
	local a, p = first(), W.pos; local n = #ns.state.route
	W.pos = { mapID = p.mapID }; first(); W.pos = p; first()
	if #ns.state.route ~= n then problem("route changed after the position came back", n .. " -> " .. #ns.state.route .. " steps") end
end }
acts[#acts + 1] = { "change difficulty", function() ns.Zones.Cycle(); first() end }
acts[#acts + 1] = { "stand still", function()
	if not ns.Loop.Enabled() then return end
	local a, _ = first(); local k, order1 = key(a), {}
	for i, s in ipairs(ns.state.route) do order1[i] = key(s) end
	for _ = 1, 4 do W.time = W.time + 5; first()
		if key(ns.state.route[1]) ~= k then problem("next step changed while standing still", name(a) .. " -> " .. name(ns.state.route[1])); break end
	end
	local moved; for i, s in ipairs(ns.state.route) do if order1[i] ~= key(s) then moved = true end end
	if moved then problem("order changed while standing still", name(a)) end
end }
acts[#acts + 1] = { "fly across", function()
	local q = randomQuest(); local p = q and F.StarterPoints(q)[1]; if not p then return end
	local i, ax, ay = W.ToWorld(W.pos.mapID, W.pos.x, W.pos.y); local j, bx, by = W.ToWorld(p.mapID, p.x, p.y)
	if i and i == j then for t = 1, 6 do local wx, wy = ax + (bx - ax) * t / 6, ay + (by - ay) * t / 6; local m = W.MapAt(i, wx, wy); if m then local x, y = W.ToMap(m, wx, wy); W.pos = { mapID = m, x = x, y = y }; W.time = W.time + 10; update() end end; first() end
end }
-- Off to a dungeon in the middle of a zone, back at the same spot one or two levels higher (now
-- and then more) with the same log: grey quests must not lead, the box must not offer quests now
-- too low, and the zone advice has to fit the new level.
local function colour(s) return ns.XP.Colour(s.level, nil, s.questID) end
local function dungeonTrip(levels)
	first()
	local back, had = W.pos, {}
	for _, s in ipairs(ns.state.route) do had[s.questID] = s end
	-- inside: no map, or one the client has no data for
	local inside, zoneText = IsInInstance, GetZoneText
	IsInInstance = function() return true, "party" end; GetZoneText = function() return "The Deadmines" end
	W.pos = rnd(2) == 1 and { mapID = 291, x = 0.5, y = 0.5 } or { mapID = 291 }
	W.Fire("ZONE_CHANGED_NEW_AREA"); first()
	for _, s in ipairs(QuestRouteDB.zoneFilter ~= false and ns.state.route or {}) do if s.header ~= "The Deadmines" then problem("inside a dungeon: a quest from outside is in the route", name(s)); break end end
	if ns.Zones.AdviceLine() then problem("inside a dungeon: zone advice", ns.Zones.AdviceLine()) end
	for _ = 1, levels do if W.level < maxLevel - 1 then W.level = W.level + 1; W.time = W.time + 3600; W.Fire("PLAYER_LEVEL_UP", W.level); first() end end
	IsInInstance, GetZoneText = inside, zoneText
	W.pos = back; W.Fire("ZONE_CHANGED_NEW_AREA")
	local s, st = first()
	did.trips = (did.trips or 0) + 1
	local now, better, grey = {}, nil, 0
	for _, x in ipairs(st.route) do
		now[x.questID] = true
		if x.stepType == "DO" and not x.parked then if colour(x) ~= "grey" then better = better or x end end
		if x.stepType == "DO" and colour(x) == "grey" then grey = grey + 1 end
	end
	if grey > 0 then did.greyTrips = (did.greyTrips or 0) + 1 end
	for id, x in pairs(had) do if not opt.settings and not QuestRouteDB.hideLowValue and W.log[id] and not now[id] then problem("quest lost from the route after a dungeon trip", name(x)) end end
	if s and s.stepType == "DO" and colour(s) == "grey" and better then problem("back from a dungeon: a grey quest leads", string.format("%s (%d) before %s (%d)", name(s), s.level or 0, name(better), better.level or 0)) end
	for _, x in ipairs(st.pickups or {}) do if (x.level or 0) < W.level - 3 and not x.classQuest then problem("back from a dungeon: box offers a low quest", name(x) .. " (" .. tostring(x.level) .. ")") end end
	local z, line = ns.Zones.ForMap(W.pos.mapID), ns.Zones.AdviceLine()
	if z and z.max and W.level > z.max then
		if not line then problem("back from a dungeon: no advice in an outlevelled zone", z.name .. " " .. z.min .. "-" .. z.max) else did.moved = (did.moved or 0) + 1 end
	end
end
acts[#acts + 1] = { "dungeon trip", function() dungeonTrip(rnd(4) == 1 and 4 + rnd(4) or rnd(2)) end }
---------------------------------------------------------------------------
-- A client that hiccups
---------------------------------------------------------------------------
local function none() return nil end
local function boom() error("client error") end
local function emptyTable() return {} end
local function zero() return 0, 0 end
local Q, M = C_QuestLog, C_Map
local glitches = {
	{ "objectives missing", { { Q, "GetQuestObjectives", emptyTable }, { _G, "GetNumQuestLeaderBoards", zero } } },
	{ "objectives without text", { { Q, "GetQuestObjectives", function(id) local q, o = W.log[id], {}; for i in ipairs(q and q.objectives or {}) do o[i] = { finished = false } end return o end } } },
	{ "no map", { { M, "GetBestMapForUnit", none } } },
	{ "no position", { { M, "GetPlayerMapPosition", none }, { _G, "UnitPosition", none } } },
	{ "completed list not loaded", { { Q, "IsQuestFlaggedCompleted", function() return false end }, { Q, "GetAllCompletedQuestIDs", emptyTable }, { _G, "GetQuestsCompleted", function(t) return t or {} end } } },
	{ "log not loaded", { { Q, "GetNumQuestLogEntries", zero }, { _G, "GetNumQuestLogEntries", zero }, { Q, "IsOnQuest", none }, { Q, "GetLogIndexForQuestID", none } } },
	{ "headers collapsed", { { Q, "GetNumQuestLogEntries", function() return 1, #W.order end }, { _G, "GetNumQuestLogEntries", function() return 1, #W.order end } } },
	{ "map info missing", { { M, "GetMapInfo", none } } },
	{ "world positions missing", { { M, "GetWorldPosFromMapPos", none } } },
	{ "level 0", { { _G, "UnitLevel", zero } } },
	{ "no zone name", { { _G, "GetZoneText", function() return "" end }, { _G, "GetRealZoneText", function() return "" end } } },
	{ "quest calls error", { { Q, "GetInfo", boom }, { Q, "GetQuestObjectives", boom }, { _G, "GetQuestLogTitle", boom } } },
	{ "map calls error", { { M, "GetBestMapForUnit", boom }, { M, "GetPlayerMapPosition", boom }, { M, "GetMapInfo", boom } } },
}
local function glitch()
	local g = glitches[rnd(#glitches)]
	local a = first(); local had, n, was = {}, 0, ns.Loop.Enabled()
	for _, s in ipairs(ns.state.route) do had[key(s)] = s; n = n + 1 end
	local saved = {}
	for i, f in ipairs(g[2]) do saved[i] = rawget(f[1], f[2]); f[1][f[2]] = f[3] end
	quiet = true
	local login = rnd(3) == 1 -- as on a login: the plan is made anew
	if login then ns.ResetSession() end
	for _ = 1, rnd(3) do W.time = W.time + 1; first() end
	quiet = false
	for i, f in ipairs(g[2]) do f[1][f[2]] = saved[i] end
	W.Fire("QUEST_LOG_UPDATE"); W.time = W.time + 5
	local b = first()
	did["hiccup: " .. g[1]] = (did["hiccup: " .. g[1]] or 0) + 1
	if not (was and ns.Loop.Enabled()) then return end -- the old route may re-order its pick-ups
	for k, s in pairs(had) do if not inRoute(k) then problem("step gone after a hiccup", g[1] .. ": " .. name(s)); break end end
	if #ns.state.route > n then problem("extra steps after a hiccup", g[1] .. ": " .. n .. " -> " .. #ns.state.route) end
	if a and b and not login and key(a) ~= key(b) then problem("next step changed by a hiccup", g[1] .. ": " .. name(a) .. " -> " .. name(b)) end
end
-- A timer ran out or the escort died: the quest stays in the log but cannot be finished.
local function failQuest()
	local id
	for _, x in ipairs(W.order) do if not W.log[x].complete and not W.log[x].failed then id = x; break end end
	if not id then return end
	W.log[id].failed = true; W.Fire("QUEST_LOG_UPDATE"); first()
	did["quest failed"] = (did["quest failed"] or 0) + 1
	for _, s in ipairs(ns.state.route) do if s.questID == id and not s.parked and not s.selectFirst then problem("sent to a failed quest", name(s)) end end
	drop(id); first()
end
local function setting()
	local db = QuestRouteDB
	local list = {
		{ "showDungeon", { true, false } }, { "showRed", { true, false } }, { "hideLowValue", { true, false } }, { "selectFirst", { true, false } },
		{ "pickupSuggest", { true, false } }, { "pickupBelow", { 0, 3, 8 } }, { "pickupMaxAbove", { 0, 3 } }, { "useQuestDB", { true, false } },
		{ "learn", { true, false } }, { "discover", { true, false } }, { "travel", { true, false } }, { "xpInfo", { true, false } },
		{ "compact", { true, false } }, { "objAll", { true, false } }, { "zoneFilter", { true, false } }, { "colorFloor", { "grey", "green", "yellow", "orange" } },
		{ "difficulty", { "relaxed", "normal", "challenging" } }, { "maxRows", { 1, 10, 30 } }, { "acceptSteps", { true, false, false } }, { "classFirst", { true, false } },
	}
	local o = list[rnd(#list)]; local v = o[2][rnd(#o[2])]
	db[o[1]] = v; did["set " .. o[1]] = (did["set " .. o[1]] or 0) + 1
	first()
end
local function safely(what, f)
	local ok, e = pcall(f)
	if not ok then problem("Lua error", what .. ": " .. tostring(e)) end
end
local function chaos()
	local a = acts[rnd(#acts)]
	did[a[1]] = (did[a[1]] or 0) + 1
	local ok, e = pcall(a[2])
	if not ok then problem("Lua error", a[1] .. ": " .. tostring(e)) end
end

local bad, idle, tried, steps, lastKey, same = {}, 0, {}, 0, nil, 0
local flips = 0
while W.level < maxLevel and steps < 6000 do
	steps = steps + 1
	W.time = W.time + 2
	if opt.chaos and rnd(6) == 1 then chaos() end
	if opt.flaky and rnd(5) == 1 then safely("hiccup", glitch) end
	if opt.flaky and rnd(20) == 1 then safely("failed quest", failQuest) end
	if opt.settings and rnd(5) == 1 then safely("setting", setting) end
	if opt.dungeons and rnd(25) == 1 then local ok, e = pcall(dungeonTrip, rnd(4) == 1 and 4 + rnd(4) or rnd(2)); if not ok then problem("Lua error", "dungeon trip: " .. tostring(e)) end end
	local st = update()
	if worker then frames(200); st = update() end
	if not st then break end
	local s = st.route[1]
	if s and not s.parked and key(s) == lastKey then same = same + 1 else same, lastKey = 0, key(s) end
	if opt.trace then print(steps, W.level, W.MAPS[W.pos.mapID][1], name(s), s and s.parked or "", #W.order) end
	if s and s.mapID and not s.parked and not bad[key(s)] then
		idle = 0
		if walk(s) or flips > 3 then
			flips = 0
			if yards(W.pos, s) and yards(W.pos, s) > 5 then Sim.MoveTo(s.mapID, s.x, s.y) end
			local ok
			if s.stepType == "TURNIN" then ok = Sim.TurnIn(s.questID)
			elseif s.stepType == "ACCEPT" and QuestRouteDB.acceptSteps then ok = Sim.Accept(s.questID) else local t = Sim.Work(s.questID); W.time = W.time + t; ok = t > 0 end
			if not ok then problem("nothing to do at the step", name(s)); bad[key(s)] = true end
			if ok and s.stepType == "TURNIN" then update(); takeBox() end
		else flips = flips + 1 end
	else
		-- the zone is done: new quests here, then the zone the log is for, then the suggested one
		idle = idle + 1
		if takeBox() == 0 then
			local went
			local ok, list = pcall(ns.Discover.AvailableInZone, st.player, st.inLog)
			for _, c in ipairs(ok and list or {}) do
				if c.point and not tried[c.questID] and ns.PickupLevelOK(c.level) and #W.order < 18 then
					tried[c.questID] = W.level; Sim.MoveTo(c.point.mapID, c.point.x, c.point.y); went = Sim.Accept(c.questID); break
				end
			end
			if not went then
				local count, best, bp = {}, nil, nil
				for _, id in ipairs(W.order) do
					local q = W.log[id]
					if not bad[(q.complete and "TURNIN:" or "DO:") .. id] and (q.level or 1) <= W.level + 3 and not ns.XP.IsInstanceQuest(id) and not ns.QuestDB.IsPvP(id) then
						for _, p in ipairs(q.complete and F.FinisherPoints(id) or F.ObjectivePoints(id)) do
							local z = ns.Data.ZoneOf(p.mapID)
							if z and not here(p) and not F.InEnemyCapital(p.mapID) then count[z] = (count[z] or 0) + 1; if not best or count[z] > count[best] then best, bp = z, p end; break end
						end
					end
				end
				if best and idle < 12 then Sim.MoveTo(bp.mapID, bp.x, bp.y)
				else
					local z = ns.Zones.Suggest(W.level, nil, ns.Zones.GetDifficulty(), W.pos.mapID)
					local g
					for _, q in ipairs(z and F.GiversOnMap(z.mapID) or {}) do
						if ns.QuestDB.CanTake(q, W.level) and not W.log[q] and not tried[q] and ns.PickupLevelOK((F.Quest(q) or {}).l) then g = F.StarterPoints(q)[1]; if g then tried[q] = W.level; break end end
					end
					if g then Sim.MoveTo(g.mapID, g.x, g.y)
					elseif idle > 6 then
						if next(tried) then local any; for q, l in pairs(tried) do if l < W.level then tried[q] = nil; any = true end end end
						W.level = W.level + 1; idle = 0 -- grind a level: not a routing question
						Sim.stats.ground = (Sim.stats.ground or 0) + 1
					end
				end
			end
			if #W.order >= 18 then -- make room: the lowest quest that cannot be done here
				local low; for _, id in ipairs(W.order) do if not low or (W.log[id].level or 0) < (W.log[low].level or 0) then low = id end end
				if low and idle > 3 then W.log[low] = nil; for i, id in ipairs(W.order) do if id == low then table.remove(W.order, i); break end end; W.skipped[low] = true; W.RebuildRows(); W.Fire("QUEST_REMOVED", low) end
			end
		end
	end
	if same > 25 then problem("stuck on one step", tostring(lastKey)); bad[lastKey or ""] = true; same = 0 end
end
print(string.format("== %s %s seed %d: level %d, %d steps, %d turn-ins, %d updates (avg %.1f ms, worst %.0f ms), levels ground %d", race, class, opt.seed, W.level, steps, Sim.stats.turnins, updates, cpu / updates * 1000, worst * 1000, Sim.stats.ground or 0))
table.sort(order)
for _, k in ipairs(order) do
	print(string.format("  %5d x %s", found[k].n, k))
	for _, e in ipairs(found[k].ex) do print("            " .. e) end
end
if did.trips then print(string.format("  %d dungeon trips: %d with grey quests in the log, %d back in an outlevelled zone", did.trips, did.greyTrips or 0, did.moved or 0)) end
if opt.chaos or opt.flaky or opt.settings then
	did.trips, did.greyTrips, did.moved = nil, nil, nil
	local t, n = {}, 0
	for k, v in pairs(did) do if k ~= "shown" then t[#t + 1] = k .. " " .. v; n = n + v end end
	table.sort(t); print("  chaos: " .. n .. " acts: " .. table.concat(t, ", "))
end
