-- tools/sim/sim.lua: play a simulated character through QuestRoute's own route.
--
--   lua5.1 tools/sim/sim.lua [race] [class] [maxLevel] [maxHours] [--trace]
--
-- Each tick runs the real ns.Recompute(), takes the NOW step (route[1]) and does it:
-- walk there (straight line at run speed), then accept / work / turn in. Quest XP uses
-- the addon's own XP scaling; objective work time uses XP.WorkSecs; kills give mob XP.
-- The result is a timeline and a summary a change to the routing can be judged by.
local args = { ... }
local flags, sets = {}, {}
for i = #args, 1, -1 do
	local a = args[i]
	local k, v = a:match("^%-%-set=([%w_%.]+)=(.+)$")
	if k then
		local val = tonumber(v) or v
		if v == "true" then val = true elseif v == "false" then val = false end
		sets[#sets + 1] = { k, val }; table.remove(args, i)
	elseif a:match("^%-%-seed=") then flags.seed = tonumber(a:match("=(.+)$")); table.remove(args, i)
	elseif a:match("^%-%-needscale=") then flags.needscale = tonumber(a:match("=(.+)$")); table.remove(args, i)
	elseif a:match("^%-%-") then flags[a:sub(3)] = true; table.remove(args, i) end
end
W_ROOT = W_ROOT or "."
collectgarbage("setpause", 300) -- fewer collections: faster, same results
local W, ns = dofile(W_ROOT .. "/tools/sim/load.lua")

-- --terrain: walks follow the ground (tools/sim/terrain/*.bin from bake_terrain.py).
-- --spf: QuestRoute also sees those walks, as it does with Shortest Path Forever installed.
local Terrain
if flags.terrain or flags.spf then
	flags.terrain = true
	Terrain = dofile(W_ROOT .. "/tools/sim/terrain.lua")
	if not Terrain.Load(W_ROOT .. "/tools/sim/terrain") then
		error("no terrain grids: run python3 -I tools/sim/bake_terrain.py PATH/TO/shortest-path-forever")
	end
end
local OFFMESH = 1.5 -- a walk the grid cannot find costs the straight line times this
if flags.spf then
	-- Shortest Path Forever's public API, version 2 (EstimateWalks), answered at once from the grid.
	rawset(_G, "ShortestPathForever", { API = { version = 2,
		NavVersion = function() return "sim" end,
		EstimateWalks = function(owner, from, targets, callback)
			local ai, ax, ay = W.ToWorld(from.map, from.x, from.y)
			local costs = {}
			for i, t in ipairs(targets) do
				local bi, bx, by = W.ToWorld(t.map, t.x, t.y)
				costs[i] = (ai and bi == ai and Terrain.Yards(ai, ax, ay, bx, by)) or false
			end
			callback(costs)
		end } })
end
if #W.loadErrors > 0 then
	for _, e in ipairs(W.loadErrors) do io.stderr:write("load error: " .. e .. "\n") end
	os.exit(2)
end

local Sim = {}

---------------------------------------------------------------------------
-- Character setup
---------------------------------------------------------------------------
-- Start NPC of each race's first quest (uiMap position comes from the bundled data).
local START_BIND = { Human = "Northshire Abbey", Dwarf = "Coldridge Valley", Gnome = "Coldridge Valley",
	NightElf = "Shadowglen", Orc = "Valley of Trials", Troll = "Valley of Trials", Scourge = "Deathknell",
	Tauren = "Camp Narache", HighOrder = "Valanaar", Windshaper = "Valanaar" }
local START_NPC = { HighOrder = 251362, Windshaper = 251362, Human = 823, Dwarf = 658, Gnome = 658, NightElf = 2079, Orc = 3143, Troll = 3143, Scourge = 1568, Tauren = 2981 }
-- Classic XP needed per level (1..59), WoW: Forever uses the same curve.
local XP_TO_LEVEL = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
	16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800,
	54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200,
	129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
local RUN = 7          -- yards per second on foot
local OTHER_INST = 900 -- seconds charged for a trip to another continent (boat / zeppelin + walking)
local LOG_MAX = 20

function Sim.Reset(race, class)
	W.race, W.class = race, class
	W.faction = W.RACES[race][2]
	W.level, W.xp, W.xpMax = 1, 0, XP_TO_LEVEL[1]
	W.time, W.log, W.order, W.done, W.skipped = 0, {}, {}, {}, {}
	W.RebuildRows()
	local pts = ns.Forever.NPCSpawns(START_NPC[race])
	assert(pts and pts[1], "no start NPC position for " .. race)
	W.pos = { mapID = pts[1].mapID, x = pts[1].x, y = pts[1].y }
	QuestRouteDB, QuestRouteCharDB, QuestRouteLearnDB = nil, nil, nil
	W.Fire("ADDON_LOADED", "QuestRoute")
	W.Fire("PLAYER_LOGIN")
	W.Fire("PLAYER_ENTERING_WORLD", true, false)
	W.timers = {}
	-- Windows, map pins and the arrow only show the route: leave them out unless --ui is given.
	if not flags.ui then
		local function none() end
		ns.UI.Refresh, ns.Pins.Refresh, ns.Item.Update, ns.Arrow.OnRouteUpdated, ns.Nearby.Refresh = none, none, none, none, none
		if ns.Tips then ns.Tips.Rebuild = none end
	end
	-- The 1-60 run needs a source of quests, so it turns the guide's pick-up steps on.
	QuestRouteDB.acceptSteps, QuestRouteDB.trips = true, true
	-- --set=KEY=VALUE: a Legs tunable (Legs.T) or, as db.KEY, a QuestRouteDB setting
	for _, kv in ipairs(sets) do
		local k, v = kv[1], kv[2]
		if k == "batchnear" then ns.Route.BATCH_NEAR = v
		elseif k:match("^far%.") then ns.Route.FAR[k:sub(5)] = v; ns.Route.ResetFar()
		elseif k:match("^trip%.") and ns.Trips then ns.Trips.T[k:sub(6)] = v
		elseif k:match("^db%.") then QuestRouteDB[k:sub(4)] = v
		elseif ns.Legs.T[k] ~= nil then ns.Legs.T[k] = v
		else error("unknown --set key " .. k) end
	end
	-- A new character's hearthstone is bound where it starts.
	W.hearthStart = nil
	if not flags.nohearth then
		W.bind = START_BIND[race]
		ns.Travel.SetHearthHere()
	end
end

local function giveXP(n)
	W.xp = W.xp + math.floor(n + 0.5)
	local up = false
	while W.level < 60 and W.xp >= W.xpMax do
		W.xp = W.xp - W.xpMax
		W.level = W.level + 1
		W.xpMax = XP_TO_LEVEL[W.level] or 1e12
		up = true
		Sim.event("LEVEL " .. W.level)
	end
	if up then W.Fire("PLAYER_LEVEL_UP", W.level) end
end

-- Classic mob XP for a same-level kill.
local function mobXP(level) return level * 5 + 45 end

---------------------------------------------------------------------------
-- Quest log
---------------------------------------------------------------------------
local NEED = { monster = 8, item = 6, object = 4, event = 1 }

-- --seed=N: every quest's objective counts vary by up to 20%, the same way for the same N.
-- Runs of one route differ by a few hours by luck alone; compare changes over several seeds.
local function vary(qid)
	if not flags.seed or flags.seed == 0 then return 1 end
	return 0.8 + 0.4 * (((qid * 7919 + flags.seed * 104729) * 31 % 10007) / 10007)
end

local function objectivesFor(qid)
	local q = ns.Forever.Quest(qid) or {}
	local names = ns.QDBName or {}
	local out = {}
	for _, id in ipairs(q.on or {}) do
		out[#out + 1] = { kind = "monster", id = id, name = (names.n and names.n[id]) or ("Mob " .. id) }
	end
	for _, id in ipairs(q.oi or {}) do
		out[#out + 1] = { kind = "item", id = id, name = (names.i and names.i[id]) or ("Item " .. id) }
	end
	for _, id in ipairs(q.oo or {}) do
		out[#out + 1] = { kind = "object", id = id, name = "Object " .. id }
	end
	if q.te and #q.te > 0 then out[#out + 1] = { kind = "event", name = "Explore the area" } end
	for _, o in ipairs(out) do
		o.need, o.have, o.type = NEED[o.kind], 0, o.kind
		if o.kind ~= "event" then o.need = math.max(1, math.floor(o.need * (flags.needscale or 1) * vary(qid) + 0.5)) end
		if o.kind == "monster" then o.text = o.name .. " slain: 0/" .. o.need
		elseif o.kind == "event" then o.text = o.name
		else o.text = o.name .. ": 0/" .. o.need end
	end
	return out
end

local function refreshObjText(o)
	if o.kind == "monster" then o.text = o.name .. " slain: " .. o.have .. "/" .. o.need
	elseif o.kind == "event" then o.text = o.name .. (o.have >= o.need and " (Complete)" or "")
	else o.text = o.name .. ": " .. o.have .. "/" .. o.need end
end

local function checkComplete(q)
	for _, o in ipairs(q.objectives) do if o.have < o.need then return false end end
	return true
end

function Sim.Accept(qid)
	if W.log[qid] or W.done[qid] then return false end
	if W.skipped and W.skipped[qid] then Sim.event("guide offered abandoned + skipped quest " .. qid); Sim.stats.reoffered = (Sim.stats.reoffered or 0) + 1; return false end
	if #W.order >= LOG_MAX then Sim.event("LOG FULL, cannot accept " .. qid); Sim.stats.logFull = Sim.stats.logFull + 1; return false end
	local rec = ns.Forever.Quest(qid) or {}
	local zone = rec.z and W.MAPS[rec.z] and W.MAPS[rec.z][1] or "Unknown"
	local q = { title = rec.n or ("Quest " .. qid), level = rec.l or W.level, header = zone, objectives = objectivesFor(qid) }
	q.complete = checkComplete(q)
	W.log[qid] = q
	W.order[#W.order + 1] = qid
	W.RebuildRows()
	W.Fire("QUEST_ACCEPTED", qid)
	return true
end

local function removeFromLog(qid)
	W.log[qid] = nil
	for i, id in ipairs(W.order) do if id == qid then table.remove(W.order, i); break end end
	W.RebuildRows()
end

function Sim.TurnIn(qid)
	local q = W.log[qid]
	if not (q and q.complete) then return false end
	local base = ns.Forever.XP(qid) or 0
	local xp = (ns.XP.Scale and ns.XP.Scale(base, q.level, W.level)) or base
	removeFromLog(qid)
	W.done[qid] = true
	Sim.stats.turnins = Sim.stats.turnins + 1
	Sim.stats.questXP = Sim.stats.questXP + (xp or 0)
	giveXP(xp or 0)
	W.Fire("QUEST_TURNED_IN", qid, xp, 0)
	W.Fire("QUEST_REMOVED", qid)
	return true
end

-- Work the objectives that can be done here: every open objective with a spawn within
-- reach of the stop, and at least the first open one. Returns seconds spent.
local REACH = 250
-- Spawn points of one objective as a list of { mapID, x, y }.
local function objPoints(qid, o)
	if o.kind == "monster" then return ns.Forever.NPCSpawns(o.id) end
	if o.kind == "object" then return ns.Forever.ObjectSpawns(o.id) end
	if o.kind == "item" then return ns.Forever.ItemDropPoints(o.id) end
	local rec = ns.Forever.Quest(qid)
	local out = {}
	local te = rec and rec.te or {}
	for i = 1, #te, 3 do out[#out + 1] = { mapID = te[i], x = te[i + 1], y = te[i + 2] } end
	return out
end

local function nearYards(list)
	if type(list) ~= "table" then return nil end
	local best
	local inst0, x0, y0 = W.ToWorld(W.pos.mapID, W.pos.x, W.pos.y)
	for _, p in ipairs(list) do
		local inst, wx, wy = W.ToWorld(p.mapID, p.x, p.y)
		if inst and inst == inst0 then
			local d = math.sqrt((wx - x0) ^ 2 + (wy - y0) ^ 2)
			if not best or d < best then best = d end
		end
	end
	return best
end

function Sim.Work(qid)
	local q = W.log[qid]
	if not q then return 0 end
	local secs, worked = 0, 0
	local PER = { monster = 20, item = 30, object = 12, event = 30 }
	for _, o in ipairs(q.objectives) do
		if o.have < o.need then
			local d = nearYards(objPoints(qid, o))
			if worked == 0 or (d and d <= REACH) then
				local n = o.need - o.have
				secs = secs + n * PER[o.kind]
				if o.kind == "monster" then giveXP(n * mobXP(W.level)); Sim.stats.killXP = Sim.stats.killXP + n * mobXP(W.level) end
				if o.kind == "item" then giveXP(n * 1.5 * mobXP(W.level)); Sim.stats.killXP = Sim.stats.killXP + n * 1.5 * mobXP(W.level) end
				o.have = o.need
				refreshObjText(o)
				worked = worked + 1
			end
		end
	end
	if worked == 0 then return 0 end
	local was = q.complete
	q.complete = checkComplete(q)
	W.Fire("QUEST_LOG_UPDATE")
	if q.complete and not was then W.Fire("QUEST_WATCH_UPDATE", qid) end
	return secs
end

---------------------------------------------------------------------------
-- Movement
---------------------------------------------------------------------------
-- The other faction's capitals (counted, independent of the addon's own rule).
local ENEMY_CAPITAL = {
	Alliance = { [1454] = true, [1456] = true, [1458] = true },
	Horde = { [1453] = true, [1455] = true, [1457] = true },
}

-- Flight masters: a node is learned when the walk passes within LEARN_YD of it (as a
-- player stops to talk to the flight master on the way through). Stored the way
-- Travel.LearnTaxi stores TAXIMAP_OPENED nodes: continent map and position.
local LEARN_YD = 60
local CONT = { [0] = 1415, [1] = 1414 }
local function segDist(px, py, ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	local L = dx * dx + dy * dy
	local t = L > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / L)) or 0
	local cx, cy = ax + t * dx, ay + t * dy
	return math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

local function zoneAt(inst, wx, wy)
	local m = W.MapAt(inst, wx, wy)
	return m and ns.Data.ZoneOf(m) or m
end

function Sim.LearnTaxis(inst, ax, ay, bx, by)
	if flags.noflights then return end
	-- straight lines cross mountains: only a flight master in the zone you leave or
	-- arrive in counts as passed
	local za, zb = zoneAt(inst, ax, ay), zoneAt(inst, bx or ax, by or ay)
	QuestRouteCharDB = QuestRouteCharDB or {}
	QuestRouteCharDB.taxi = QuestRouteCharDB.taxi or {}
	local known = QuestRouteCharDB.taxi
	for id, t in pairs(ns.TravelNet and ns.TravelNet.taxi or {}) do
		if not known[id] and t.i == inst and (not t.f or t.f == W.faction) and CONT[t.i]
			and segDist(t.x, t.y, ax, ay, bx or ax, by or ay) <= LEARN_YD then
			local zt = zoneAt(t.i, t.x, t.y)
			if zt == za or zt == zb then
				local mx, my = W.ToMap(CONT[t.i], t.x, t.y)
				known[id] = { name = t.n, mapID = CONT[t.i], x = mx, y = my }
				Sim.stats.taxisLearned = Sim.stats.taxisLearned + 1
				Sim.event("FLIGHT PATH learned: " .. tostring(t.n))
			end
		end
	end
end

-- The guide's "Set your hearth here" tip: talk to the innkeeper. The bind name is the
-- nearest flight master's town within 400 yd (as an inn name would be), else the zone.
function Sim.Bind()
	local inst, wx, wy = W.ToWorld(W.pos.mapID, W.pos.x, W.pos.y)
	local name, bd
	for _, t in pairs(ns.TravelNet and ns.TravelNet.taxi or {}) do
		if t.i == inst then
			local d = math.sqrt((t.x - wx) ^ 2 + (t.y - wy) ^ 2)
			if d <= 400 and (not bd or d < bd) then name, bd = t.n and t.n:match("^([^,]+)") or t.n, d end
		end
	end
	name = name or (W.MAPS[W.pos.mapID] and W.MAPS[W.pos.mapID][1]) or "Inn"
	if W.bind == name then return end
	W.bind = name
	W.Fire("HEARTHSTONE_BOUND")
	W.time = W.time + 15
	Sim.stats.binds = Sim.stats.binds + 1
	Sim.event("HEARTH set: " .. name)
end

-- Travel time from where you stand to (mapID, x, y): walking (mounted from 40, as the
-- addon assumes), or whatever QuestRoute's own planner (Travel.Suggest: learned flights,
-- boats, zeppelins, tram, portals) finds faster.
function Sim.MoveTo(mapID, x, y)
	local a_i, ax, ay = W.ToWorld(W.pos.mapID, W.pos.x, W.pos.y)
	local b_i, bx, by = W.ToWorld(mapID, x, y)
	local speed = flags.nomount and RUN or ns.Travel.WalkSpeed()
	local walk, yd, straight
	if a_i and b_i and a_i == b_i then
		yd = math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
		if Terrain and Terrain.Has(a_i) and yd > 20 then
			local t = Terrain.Yards(a_i, ax, ay, bx, by)
			straight = yd
			if t then yd = t else yd = yd * OFFMESH end
		end
		walk = yd / speed
	end
	local secs, mode = walk, "walk"
	if not flags.noflights and (not walk or walk > 60) then
		local from = ns.Data.Decorate({ mapID = W.pos.mapID, x = W.pos.x, y = W.pos.y })
		local to = ns.Data.Decorate({ mapID = mapID, x = x, y = y })
		local ok, sug = pcall(ns.Travel.Suggest, from, to)
		local ok, sug = ok, sug
		if ok and type(sug) == "table" and sug.secs and sug.mode ~= "walk" and (not walk or sug.secs < walk) then
			secs, mode = sug.secs, sug.mode
			for _, e in ipairs(sug.steps or {}) do
				if e.mode == "hearth" then
					W.hearthStart = W.time
					Sim.stats.hearths = Sim.stats.hearths + 1
					if mode == "walk" then mode = "hearth" end
				end
			end
			if flags.trace then Sim.event(string.format("TRAVEL %s %.0fs (walk %s): %s", mode, secs,
				walk and string.format("%.0fs", walk) or "n/a", tostring(sug.text))) end
		end
	end
	if not secs then
		secs, mode = OTHER_INST, "hop"
		Sim.stats.continentHops = Sim.stats.continentHops + 1
	end
	if mode == "walk" then
		Sim.stats.yards = Sim.stats.yards + yd
		if straight then
			Sim.stats.straightYards = Sim.stats.straightYards + straight
			Sim.stats.terrainYards = Sim.stats.terrainYards + yd
			if yd == straight * OFFMESH then Sim.stats.offMesh = Sim.stats.offMesh + 1 end
		end
		Sim.LearnTaxis(a_i, ax, ay, bx, by)
	else
		Sim.stats.rides[mode] = (Sim.stats.rides[mode] or 0) + 1
		Sim.stats.rideSecs = Sim.stats.rideSecs + secs
		if b_i then Sim.LearnTaxis(b_i, bx, by) end
	end
	-- Keep the most specific map at the destination (a city stays a city).
	local m = (b_i and W.MapAt(b_i, bx, by, mapID)) or mapID
	if ENEMY_CAPITAL[W.faction] and ENEMY_CAPITAL[W.faction][m] then
		Sim.stats.enemyCity = Sim.stats.enemyCity + 1
		Sim.event("ENEMY CITY: sent into " .. tostring(W.MAPS[m] and W.MAPS[m][1]))
	end
	local nx, ny = x, y
	if m ~= mapID then nx, ny = W.ToMap(m, bx, by) end
	if m ~= W.pos.mapID then Sim.stats.mapChanges = Sim.stats.mapChanges + 1 end
	W.pos = { mapID = m, x = nx, y = ny }
	Sim.stats.travelSecs = Sim.stats.travelSecs + secs
	return secs
end

---------------------------------------------------------------------------
-- Main loop
---------------------------------------------------------------------------
-- The next zone to quest in, and the pick-up there to walk to first.
function Sim.SuggestHop()
	local Z = ns.Zones
	local player = ns.Data.GetPlayerPos()
	local inLog = {}
	for _, qid in ipairs(W.order) do inLog[qid] = true end
	local zones = {}
	local sug = Z.Suggest(W.level, W.faction)
	if sug then zones[#zones + 1] = sug end
	for _, z in ipairs(Z.List()) do
		if z ~= sug and z.min <= W.level and W.level <= z.max and Z.FitsFaction(z, W.faction) then zones[#zones + 1] = z end
	end
	local best
	for _, z in ipairs(zones) do
		local ok, cands = pcall(ns.Discover.AvailableInZone, player, inLog, z.mapID)
		if ok and type(cands) == "table" and #cands > 0 then
			-- the giver with the most other pick-ups within 150 yd (a quest hub)
			local pick, pickN
			for _, c in ipairs(cands) do
				local n = 0
				for _, d in ipairs(cands) do
					if d.point.mapID == c.point.mapID then
						local w, h = W.ToMap and ns.Data.MapSize(c.point.mapID)
						local dx, dy = (c.point.x - d.point.x) * (w or 1000), (c.point.y - d.point.y) * (h or 1000)
						if dx * dx + dy * dy <= 150 * 150 then n = n + 1 end
					end
				end
				if not pickN or n > pickN then pick, pickN = c, n end
			end
			best = { zone = z.name, questID = pick.questID, title = pick.title or ("quest " .. pick.questID),
				mapID = pick.point.mapID, x = pick.point.x, y = pick.point.y }
			break
		end
	end
	return best
end

-- A full log with nothing doable: abandon the quest no located step leads to (else the
-- highest-level one), as a player would.
function Sim.AbandonOne(route)
	local located = {}
	for _, st in ipairs(route) do if st.questID and st.mapID and st.stepType ~= "ACCEPT" and not st.parked then located[st.questID] = true end end
	local pick, pickLv
	for _, qid in ipairs(W.order) do
		local q = W.log[qid]
		local lv = (located[qid] and 0 or 1000) + (q.level or 0)
		if not pickLv or lv > pickLv then pick, pickLv = qid, lv end
	end
	if not pick then return false end
	Sim.event("ABANDON " .. pick .. " [" .. W.log[pick].title .. "] (log full, nothing doable)")
	removeFromLog(pick)
	Sim.stats.abandons = Sim.stats.abandons + 1
	W.Fire("QUEST_REMOVED", pick)
	-- and skip it in QuestRoute, so the guide does not offer it again
	W.skipped = W.skipped or {}
	W.skipped[pick] = true
	pcall(ns.Steps.SkipQuest, pick)
	return true
end

Sim.timeline = {}
function Sim.event(msg)
	local t = W.time or 0
	Sim.timeline[#Sim.timeline + 1] = string.format("%6.1fm L%-2d %s", t / 60, W.level or 0, msg)
	if flags.trace then print(Sim.timeline[#Sim.timeline]) end
end

local function stepLabel(s)
	return string.format("%s %s [%s] %s", s.stepType or "?", tostring(s.questID or ""), tostring(s.title or s.text or ""),
		s.mapID and string.format("@%d %.3f,%.3f", s.mapID, s.x or 0, s.y or 0) or "")
end

function Sim.Run(race, class, maxLevel, maxHours)
	Sim.stats = { steps = 0, turnins = 0, accepts = 0, yards = 0, travelSecs = 0, workSecs = 0, questXP = 0, killXP = 0,
		continentHops = 0, mapChanges = 0, stuck = 0, emptyZone = 0, zoneHops = 0, abandons = 0, taxisLearned = 0, rides = {}, rideSecs = 0, hearths = 0, binds = 0, enemyCity = 0, straightYards = 0, terrainYards = 0, offMesh = 0, noop = 0, logFull = 0, repeats = 0, levelAt = {} }
	Sim.Reset(race, class)
	local lastKey, sameCount = nil, 0
	local limit = (maxHours or 12) * 3600
	while W.level < (maxLevel or 60) and W.time < limit do
		ns.Recompute()
		local route = ns.state and ns.state.route or {}
		local s, abandoned
		for _, st in ipairs(route) do
			if st.mapID and st.x and (st.stepType == "ACCEPT" or st.stepType == "DO" or st.stepType == "TURNIN") and not st.parked then
				s = st; break
			end
		end
		if not s then
			-- parked steps are still steps the guide shows; use one before giving up
			for _, st in ipairs(route) do
				if st.mapID and st.x and (st.stepType == "ACCEPT" or st.stepType == "DO" or st.stepType == "TURNIN")
					and st.parked ~= "logfull" and st.parked ~= "noxp" and st.parked ~= "hostile" and st.parked ~= "far" then s = st; break end
			end
		end
		if not s then
			-- The guide is empty here ("No quests in this zone"). A player would head for
			-- their quests elsewhere: take the first step with the zone filter off.
			local zf = QuestRouteDB.zoneFilter
			QuestRouteDB.zoneFilter = false
			ns.Recompute()
			QuestRouteDB.zoneFilter = zf
			for _, st in ipairs(ns.state and ns.state.route or {}) do
				if st.mapID and st.x and (st.stepType == "ACCEPT" or st.stepType == "DO" or st.stepType == "TURNIN")
					and st.parked ~= "logfull" and st.parked ~= "noxp" and st.parked ~= "hostile" and st.parked ~= "far" then s = st; break end
			end
			if not s and #W.order >= LOG_MAX and Sim.AbandonOne(ns.state and ns.state.route or {}) then
				abandoned = true
			end
			if s then
				Sim.stats.emptyZone = Sim.stats.emptyZone + 1
				Sim.event("EMPTY ZONE " .. tostring(W.MAPS[W.pos.mapID] and W.MAPS[W.pos.mapID][1]) .. ": heading to " .. stepLabel(s))
			end
		end
		if not s and not abandoned then
			-- Nothing left in the log to do: go where the guide's "Suggested:" line points
			-- (or the zone in your level range with the most pick-ups for you).
			local target = Sim.SuggestHop()
			if target then
				Sim.stats.zoneHops = Sim.stats.zoneHops + 1
				Sim.event("SUGGESTED ZONE " .. target.zone .. ": walking to " .. target.title)
				W.time = W.time + Sim.MoveTo(target.mapID, target.x, target.y)
				ns.Recompute()
				for _, st in ipairs(ns.state and ns.state.route or {}) do
					if st.mapID and st.x and (st.stepType == "ACCEPT" or st.stepType == "DO" or st.stepType == "TURNIN")
						and st.parked ~= "logfull" and st.parked ~= "noxp" and st.parked ~= "hostile" and st.parked ~= "far" then s = st; break end
				end
				if not s then
					-- the pick-up itself, if the guide still shows nothing
					s = { stepType = "ACCEPT", questID = target.questID, title = target.title, mapID = target.mapID, x = target.x, y = target.y }
				end
			end
		end
		if abandoned then
			-- re-plan with the freed slot
		elseif not s then
			Sim.stats.stuck = Sim.stats.stuck + 1
			Sim.event("STUCK: no route step (" .. #route .. " in route, " .. #W.order .. " in log)")
			break
		end
		if s then
		local key = (s.stepType or "") .. ":" .. tostring(s.questID)
		if key == lastKey then sameCount = sameCount + 1 else lastKey, sameCount = key, 0 end
		if sameCount >= 3 then
			Sim.stats.repeats = Sim.stats.repeats + 1
			Sim.event("LOOP: " .. stepLabel(s) .. " repeats; skipping it")
			W.time = W.time + 30
			ns.Steps.Skip()
			if Sim.stats.repeats > 40 then Sim.event("too many loops, stopping"); break end
		else
			Sim.stats.steps = Sim.stats.steps + 1
			if s.trip and s.mapID ~= W.pos.mapID then Sim.stats.trips = (Sim.stats.trips or 0) + 1 end
			if flags.trace then Sim.event((s.trip and "TRIP " or "NOW ") .. stepLabel(s)) end
			W.time = W.time + Sim.MoveTo(s.mapID, s.x, s.y)
			local done
			if s.stepType == "ACCEPT" then
				done = Sim.Accept(s.questID)
				if done then Sim.stats.accepts = Sim.stats.accepts + 1 end
				W.time = W.time + 8
			elseif s.stepType == "TURNIN" then
				done = Sim.TurnIn(s.questID)
				W.time = W.time + 8
			else
				local secs = Sim.Work(s.questID)
				done = secs > 0
				W.time = W.time + secs
				Sim.stats.workSecs = Sim.stats.workSecs + secs
			end
			if not done then Sim.stats.noop = Sim.stats.noop + 1 end
			if s.hearthTip and not flags.nohearth then Sim.Bind() end
		end
		end
		if not Sim.stats.levelAt[W.level] then Sim.stats.levelAt[W.level] = W.time end
		if Sim.stats.steps > 20000 or Sim.stats.abandons > 200 then Sim.event("step / abandon cap reached, stopping"); break end
	end
	return Sim.stats
end

function Sim.Summary(race, class)
	local st = Sim.stats
	local lines = {}
	lines[#lines + 1] = string.format("%s %s: level %d (%d/%d xp) after %.1f h", race, class, W.level, W.xp, W.xpMax, W.time / 3600)
	lines[#lines + 1] = string.format("  steps %d, accepted %d, turned in %d, in log %d", st.steps, st.accepts, st.turnins, #W.order)
	lines[#lines + 1] = string.format("  travel %.0f yd (%.1f h), work %.1f h, continent hops %d, map changes %d",
		st.yards, st.travelSecs / 3600, st.workSecs / 3600, st.continentHops, st.mapChanges)
	if Terrain then
		lines[#lines + 1] = string.format("  terrain: walked %.0f yd for %.0f yd of straight line (x%.2f), %d walks off the grid (x%.1f)",
			st.terrainYards, st.straightYards, st.straightYards > 0 and st.terrainYards / st.straightYards or 0, st.offMesh, OFFMESH)
		if flags.spf then
			local _, _, _, ps = ns.Pathing.Status()
			lines[#lines + 1] = string.format("  QuestRoute asked for %d terrain walks: %d answered, %d none, %d cache hits",
				ps.asked, ps.answered, ps.failed, ps.hits)
		end
	end
	local r = {}
	for k, v in pairs(st.rides) do r[#r + 1] = k .. " " .. v end
	table.sort(r)
	lines[#lines + 1] = string.format("  flight paths learned %d; rides: %s (%.1f h); hearths %d, binds %d", st.taxisLearned,
		#r > 0 and table.concat(r, ", ") or "none", st.rideSecs / 3600, st.hearths, st.binds)
	lines[#lines + 1] = string.format("  xp: quests %d, kills %d; no-op steps %d, loops %d, log full %d, empty-zone %d, zone hops %d, abandons %d, enemy city %d, stuck %d",
		st.questXP, st.killXP, st.noop, st.repeats, st.logFull, st.emptyZone, st.zoneHops, st.abandons, st.enemyCity, st.stuck)
	local lv = {}
	for l = 2, 60 do if st.levelAt[l] then lv[#lv + 1] = string.format("%d@%.0fm", l, st.levelAt[l] / 60) end end
	lines[#lines + 1] = "  levels: " .. table.concat(lv, " ")
	return table.concat(lines, "\n")
end

Sim.W, Sim.ns = W, ns
if not SIM_LIBRARY then
	local race, class = args[1] or "Human", args[2] or "WARRIOR"
	Sim.Run(race, class, tonumber(args[3]) or 60, tonumber(args[4]) or 12)
	if flags.line then
		local st = Sim.stats
		local function at(l) return st.levelAt[l] and string.format("%.1f", st.levelAt[l] / 3600) or "-" end
		local nr = 0
		for _, v in pairs(st.rides) do nr = nr + v end
		print(string.format("| %s %s | %d | %.1f | %s | %s | %s | %s | %.0f%% | %d | %d | %.1f | %d/%d | %d | %d | %d | %d | %d | %d | %d |", race, class, W.level, W.time / 3600,
			at(10), at(20), at(30), at(40), 100 * st.travelSecs / math.max(1, W.time), st.taxisLearned, nr, st.rideSecs / 3600,
			st.hearths, st.binds,
			st.turnins, st.emptyZone, st.zoneHops, st.abandons, st.enemyCity, st.repeats + st.noop, st.stuck))
		os.exit(0)
	end
	print(Sim.Summary(race, class))
	if not flags.trace then
		print("  last events:")
		for i = math.max(1, #Sim.timeline - 12), #Sim.timeline do print("   " .. Sim.timeline[i]) end
	end
end
return Sim
