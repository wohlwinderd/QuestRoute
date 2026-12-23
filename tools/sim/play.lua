-- tools/sim/play.lua: play the default guide (log-only route) from level 1 and check it at
-- every update. The character follows the NOW step, takes the quests PICK UP HERE lists where
-- it turns in, and when the zone is done goes to the zone most of its log is for, else to a
-- quest giver on the map, else to the suggested zone.
--   luajit tools/sim/play.lua RACE CLASS [maxLevel] [--seed=N] [--trace] [--noui] [--now]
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
local race, class, maxLevel = pos[1] or "Human", pos[2] or "WARRIOR", tonumber(pos[3]) or 60
Sim.stats = { steps = 0, turnins = 0, accepts = 0, yards = 0, travelSecs = 0, workSecs = 0, questXP = 0, killXP = 0,
	continentHops = 0, mapChanges = 0, taxisLearned = 0, rides = {}, rideSecs = 0, hearths = 0, binds = 0, enemyCity = 0,
	straightYards = 0, terrainYards = 0, offMesh = 0, noop = 0, logFull = 0, levelAt = {} }
Sim.Reset(race, class)
QuestRouteDB.acceptSteps, QuestRouteDB.trips = false, false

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
	local seen, open = {}, false
	for i, s in ipairs(st.route) do
		if s.stepType == "ACCEPT" then problem("pick-up in the route", name(s)) end
		if seen[key(s)] then problem("step listed twice", name(s)) end
		seen[key(s)] = true
		local q = W.log[s.questID]
		if not q then problem("step for a quest not in the log", name(s))
		elseif (s.stepType == "TURNIN") ~= (q.complete and true or false) then problem("wrong kind of step", name(s)) end
		if s.parked then open = open or s elseif open and not s.selectFirst then problem("parked step above an open one", name(open) .. " above " .. name(s)); open = false end
	end
	local box = {}
	for _, s in ipairs(st.pickups or {}) do
		if box[s.questID] then problem("box lists a quest twice", name(s)) end
		box[s.questID] = true
		if W.log[s.questID] or W.done[s.questID] then problem("box lists a quest you have or did", name(s))
		elseif not ns.QuestDB.CanTake(s.questID, W.level) then problem("box lists a quest you cannot take", name(s)) end
	end
	if #W.order >= 20 and next(box) then problem("box shown with a full log", #(st.pickups) .. " rows") end
	-- everything in the log that can be done here has to be in the list
	for _, st_ in ipairs(st.unknown or {}) do seen[key(st_)] = true; seen["Q" .. tostring(st_.questID)] = true end
	for _, id in ipairs(W.order) do
		local q = W.log[id]
		local k = (q.complete and "TURNIN:" or "DO:") .. id
		if not seen[k] and not seen["Q" .. id] and not ns.XP.IsInstanceQuest(id) and not ns.QuestDB.IsPvP(id) then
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
		for i = 1, 3 do
			W.pos = { mapID = at.mapID, x = at.x + (target.x - at.x) * i / 4, y = at.y + (target.y - at.y) * i / 4 }
			W.time = W.time + d / 28
			local st = update()
			local n = st and st.route[1]
			if n and key(n) ~= key(s) then
				problem("next step changed while walking", string.format("%s -> %s (%d yd walk)", name(s), name(n), d))
				return false
			end
			if n and n.mapID and yards(n, target) and yards(n, target) > 300 then problem("target moved while walking", string.format("%s by %d yd", name(s), yards(n, target))); return false end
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

local bad, idle, tried, steps, lastKey, same = {}, 0, {}, 0, nil, 0
local flips = 0
while W.level < maxLevel and steps < 6000 do
	steps = steps + 1
	W.time = W.time + 2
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
			if s.stepType == "TURNIN" then ok = Sim.TurnIn(s.questID) else local t = Sim.Work(s.questID); W.time = W.time + t; ok = t > 0 end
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
