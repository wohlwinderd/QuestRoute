-- tools/sim/zones.lua: how short is the walk through one zone's quests?
-- The character stands at a quest giver with quests of that zone in the log, follows the NOW
-- step, and takes follow-up quests from the NPCs it turns in at (within 40 yd), as a player
-- does. The guide only sees the quest log. Level is held, so every order faces the same quests.
--   luajit tools/sim/zones.lua [--quests=N] [--seed=N] [--set=loop.KEY=V] [--nofollow] [--trace]
-- Prints, per zone and faction, the yards walked with the old order and with Loop.lua.
SIM_LIBRARY = true
local want = { quests = 12, seed = 1 }
local pass = {}
for _, a in ipairs(arg or {}) do
	local k, v = a:match("^%-%-(%w+)=?(.*)$")
	if k == "quests" or k == "seed" or k == "zone" then want[k] = tonumber(v) elseif k == "set" then
		local n, x = v:match("^loop%.([%w_]+)=(.+)$"); want.set = want.set or {}; want.set[n] = tonumber(x)
	elseif k then want[k] = true end
end
-- A fresh copy of the addon for every run: it remembers this session's turn-ins.
local simFile = assert(loadfile((W_ROOT or ".") .. "/tools/sim/sim.lua"))
local Sim, ns, W, F
local function fresh()
	Sim = simFile("--seed=" .. want.seed)
	ns, W = Sim.ns, Sim.W
	F = ns.Forever
	ns.Loop.now = true
	for k, v in pairs(want.set or {}) do ns.Loop.T[k] = v end
end
fresh()

local function inZone(list, zone)
	for _, p in ipairs(list) do if ns.Data.SameZone(ns.Data.ZoneOf(p.mapID), zone) then return p end end
end
local rnd
local function random(n) rnd = (rnd * 16807) % 2147483647; return rnd % n + 1 end

local function yards(a, b)
	local i, ax, ay = W.ToWorld(a.mapID, a.x, a.y)
	local j, bx, by = W.ToWorld(b.mapID, b.x, b.y)
	if not i or i ~= j then return nil end
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

local function doable(qid, zone, level)
	local r = F.Quest(qid)
	return r and r.l and r.l > 0 and r.l <= level + 2 and ns.QuestDB.CanTake(qid, level)
		and not (ns.XP.IsInstanceQuest and ns.XP.IsInstanceQuest(qid))
		and not (F.UnsourcedItems and F.UnsourcedItems(qid))
end

local function run(race, class, zone, level, loop, picks)
	fresh()
	Sim.stats = { steps = 0, turnins = 0, accepts = 0, yards = 0, travelSecs = 0, workSecs = 0, questXP = 0, killXP = 0,
		continentHops = 0, mapChanges = 0, taxisLearned = 0, rides = {}, rideSecs = 0, hearths = 0, binds = 0, enemyCity = 0,
		straightYards = 0, terrainYards = 0, offMesh = 0, noop = 0, logFull = 0, levelAt = {} }
	Sim.Reset(race, class)
	W.level, W.xpMax = level, 1e12
	QuestRouteDB.acceptSteps, QuestRouteDB.trips, QuestRouteDB.travel = false, false, true
	ns.Loop.off = not loop
	ns.ResetSession(); ns.QuestDB.ResetPlayer()
	rnd = want.seed * 7919 + zone * 31 + 17
	if not picks then
		local pool = {}
		for _, qid in ipairs(F.GiversOnMap(zone)) do
			if doable(qid, zone, level) and inZone(F.StarterPoints(qid), zone) then
				local o, e = F.ObjectivePoints(qid), F.FinisherPoints(qid)
				if #e > 0 and inZone(e, zone) and (#o == 0 or inZone(o, zone)) then pool[#pool + 1] = qid end
			end
		end
		table.sort(pool)
		picks = {}
		while #pool > 0 and #picks < want.quests do picks[#picks + 1] = table.remove(pool, random(#pool)) end
	end
	if #picks < 4 then return nil end
	for _, q in ipairs(picks) do Sim.Accept(q) end
	local g = inZone(F.StarterPoints(picks[1]), zone)
	W.pos = { mapID = g.mapID, x = g.x, y = g.y }
	local walked, turnins, moves, cpu, worst, bad = 0, 0, 0, 0, 0, 0
	local last, same
	while moves < 400 do
		local c = os.clock()
		ns.Recompute()
		c = os.clock() - c; cpu = cpu + c; if c > worst then worst = c end
		local s
		for _, st in ipairs(ns.state and ns.state.route or {}) do
			if st.mapID and st.x and not st.parked and st.stepType ~= "ACCEPT"
				and ns.Data.InCurrentZone({ zoneID = st.zoneID, mapID = st.mapID }, { zoneID = zone }) then s = st; break end
		end
		if not s then
			if want.trace then for _, st in ipairs(ns.state and ns.state.route or {}) do print("   shown", st.stepType, st.title, st.parked) end
				for _, st in ipairs(ns.state and ns.state.unknown or {}) do print("   no location", st.title) end
				print("   left in log", #W.order, "hidden in other zones", ns.state and ns.state.zoneHidden, "player in", W.MAPS[W.pos.mapID][1], ns.pipeline.error) end
			break
		end
		moves = moves + 1
		if want.trace then print(string.format("%5d %s %s %s", walked, s.stepType, s.title or "?", s.objText or "")) end
		walked = walked + (yards(W.pos, s) or 5000)
		W.pos = { mapID = s.mapID, x = s.x, y = s.y }
		W.time = W.time + 60
		local ok
		if s.stepType == "TURNIN" then
			ok = Sim.TurnIn(s.questID)
			if ok then
				turnins = turnins + 1
				if not want.nofollow then
					for _, q in ipairs(F.GiversOnMap(zone)) do
						if #W.order < 20 and not W.log[q] and doable(q, zone, level) then
							for _, p in ipairs(F.StarterPoints(q)) do
								local d = yards(W.pos, p)
								if d and d <= 40 and inZone(F.ObjectivePoints(q), zone) and inZone(F.FinisherPoints(q), zone) then Sim.Accept(q); break end
							end
						end
					end
				end
			end
		else ok = Sim.Work(s.questID) > 0 end
		if not ok then bad = bad + 1; if bad > 5 then break end end
	end
	return { yards = walked, turnins = turnins, moves = moves, left = #W.order, bad = bad, ms = cpu / math.max(moves, 1) * 1000, worst = worst * 1000, picks = picks }
end

local rows, tot = {}, { a = 0, b = 0, ta = 0, tb = 0, n = 0, win = 0, la = 0, lb = 0, bad = 0, worst = 0, ms = 0 }
for _, who in ipairs({ { "Human", "WARRIOR" }, { "Orc", "WARRIOR" } }) do
	for _, z in ipairs(ns.ZoneLevels) do
		local zone, m = z.mapID, { z.name }
		if zone and W.MAPS[zone] and (not want.zone or want.zone == zone) then
			local level = math.min(60, math.floor((z.min + z.max) / 2 + 1))
			local a = run(who[1], who[2], zone, level, false)
			if a then
				local b = run(who[1], who[2], zone, level, true, a.picks)
				rows[#rows + 1] = string.format("| %s %s | %d | %d | %d | %d | %+.0f%% | %d/%d | %d/%d | %.0f |", m[1], who[1]:sub(1, 1), level, #a.picks,
					a.yards, b.yards, (b.yards / math.max(a.yards, 1) - 1) * 100, a.turnins, b.turnins, a.left, b.left, b.worst)
				tot.n, tot.a, tot.b = tot.n + 1, tot.a + a.yards, tot.b + b.yards
				tot.ta, tot.tb, tot.la, tot.lb = tot.ta + a.turnins, tot.tb + b.turnins, tot.la + a.left, tot.lb + b.left
				if b.yards < a.yards then tot.win = tot.win + 1 end
				tot.bad = tot.bad + b.bad; tot.worst = math.max(tot.worst, b.worst); tot.ms = tot.ms + b.ms
			end
		end
	end
end
table.sort(rows)
print("| Zone | Level | Quests | Old yd | New yd | Change | Turn-ins | Left | Worst ms |\n|---|---|---|---|---|---|---|---|---|")
if not want.short then for _, r in ipairs(rows) do print(r) end end
print(string.format("| ALL %d (quests=%d seed=%d) | %d shorter | | %d | %d | %+.1f%% | %d/%d | %d/%d | %.0f (avg %.1f, no-ops %d) |", tot.n, want.quests, want.seed, tot.win, tot.a, tot.b,
	(tot.b / tot.a - 1) * 100, tot.ta, tot.tb, tot.la, tot.lb, tot.worst, tot.ms / tot.n, tot.bad))
