-- QuestRoute: Loop.lua (1.21.0)
-- The route when "quests to pick up" is off (the default): only the quests in your log, only
-- the zone you are in, in one loop that is as short as it can make it.
--
-- Every open objective is a visit that can be made at any of its known spots, and every quest
-- has a turn-in visit that comes after its objectives, even while the quest is unfinished, so
-- the walk back is part of the plan. The order is built by cheapest insertion, improved by
-- moving and reversing stretches, and the spots are re-chosen for the order found.
-- The plan is kept while you follow it and only replaced when that saves real distance.
local ADDON, ns = ...
local Loop = {}
ns.Loop = Loop

local sqrt, huge = math.sqrt, math.huge
local T = {
	SPOT_YD = 120,     -- spawns this close together are one spot
	MAX_SPOTS = 10,    -- spots kept per objective (nearest to you and to the turn-in)
	THIN_YD = 40,      -- extra yards charged to a spot with a single known spawn
	REFINE = 60,       -- improvement tries after the first plan (in game: a few per frame)
	SLICE_MS = 4,      -- time per frame for them
	KEEP_YD = 60,      -- a new plan must save this much ...
	KEEP_FRAC = 0.04,  -- ... and this share of the walk to replace the one you are following
	AHEAD = 12,        -- follow-up quests the plan allows for (never shown as steps)
	AHEAD_YD = 60,     -- they start this close to where the quest before is turned in
	MAX_VISITS = 48,   -- visits planned at once
	RETRY_SECS = 20,   -- after leaving the plan's path, at most one new plan per this many seconds
	STRAY_YD = 150,    -- walking this much away from the plan counts as leaving it
	JUMP_YD = 300,     -- this much farther all at once: you flew, used the hearth or left a dungeon
}
Loop.T = T

local kept   -- the plan being followed: { sig, zone, order = { visit keys }, at, low }
local cached -- the visits of the last pass, reused while nothing changed: { sig, visits, away, at }
local job    -- background search
local plans = {} -- zone -> its last plan, for when you step over a border and back
function Loop.Reset() kept, cached, job, plans = nil, nil, nil, {} end

function Loop.Enabled()
	local D = QuestRouteDB
	return not Loop.off and D ~= nil and not D.acceptSteps and D.zoneFilter ~= false
end

local function yards(a, b)
	if a.wx and b.wx and a.inst == b.inst then
		local dx, dy = a.wx - b.wx, a.wy - b.wy
		return sqrt(dx * dx + dy * dy)
	end
	return (ns.Route.Dist(a, b))
end

-- Known points -> spots in the current zone. A spot is a real spawn position (the one with
-- the most others around it), never an average that could be inside a mountain.
local function spots(list, player, home)
	local pts, inZone = {}, {}
	for _, p in ipairs(list or {}) do
		local d = p.zoneID and p or ns.Data.Point(p.mapID, p.x, p.y)
		if d then
			local z = d.zoneID or 0
			if inZone[z] == nil then inZone[z] = ns.Data.InCurrentZone(d, player) and true or false end
			if inZone[z] then pts[#pts + 1] = d end
		end
	end
	local near = {}
	for i = 1, #pts do near[i] = 0 end
	for i = 1, #pts do
		for j = i + 1, #pts do
			if yards(pts[i], pts[j]) <= T.SPOT_YD then near[i], near[j] = near[i] + 1, near[j] + 1 end
		end
	end
	local out, used = {}, {}
	while true do
		local best
		for i = 1, #pts do if not used[i] and (not best or near[i] > near[best]) then best = i end end
		if not best then break end
		local spot = { p = pts[best], extra = T.THIN_YD / (near[best] + 1), all = {} }
		for i = 1, #pts do
			if not used[i] and yards(pts[best], pts[i]) <= T.SPOT_YD then used[i] = true; spot.all[#spot.all + 1] = pts[i] end
		end
		out[#out + 1] = spot
	end
	if #out > T.MAX_SPOTS then
		for _, s in ipairs(out) do
			s.rank = math.min(yards(player, s.p), home and yards(home, s.p) or huge) + s.extra
		end
		table.sort(out, function(a, b) return a.rank < b.rank end)
		for i = #out, T.MAX_SPOTS + 1, -1 do out[i] = nil end
	end
	return out
end

-- Can this step be done in the zone you are in? (A quest-log header alone does not count.)
local function here(s, player)
	return ns.Data.InCurrentZone({ zoneID = s.zoneID, mapID = s.mapID }, player)
end

-- Visits for the located steps: { key, stop, spots, quest, turnin, text }
local function visitsFor(player, stops)
	local out = {}
	for _, s in ipairs(stops) do
		local id = tostring(s.questID or s.title)
		if s.stepType == "DO" then
			local home = spots(ns.Forever and ns.Forever.FinisherPoints(s.questID) or {}, player)
			local n, away = 0, false
			local open = ns.Forever and ns.Forever.OpenObjectives and ns.Forever.OpenObjectives(s.questID, s.objectives) or {}
			for _, o in ipairs(open) do
				local list = o.points
				if ns.Learn and o.index then
					local all = {}
					for _, p in ipairs(list) do all[#all + 1] = p end
					for _, p in ipairs(ns.Learn.Points(s.questID, "o", o.index) or {}) do all[#all + 1] = p end
					list = all
				end
				local sp = spots(list, player, home[1] and home[1].p)
				if #sp == 0 and #list > 0 then away = true end
				if #sp > 0 then
					n = n + 1
					out[#out + 1] = { key = "D" .. id .. ":" .. (o.index or 0), stop = s, spots = sp, quest = id, text = o.text }
				end
			end
			if n == 0 and not here(s, player) then
				s.parked = "away"
			elseif n == 0 then
				local sp = spots(s.objPoints, player, home[1] and home[1].p)
				if #sp == 0 then sp = { { p = s, extra = 0 } } end
				out[#out + 1] = { key = "D" .. id .. ":0", stop = s, spots = sp, quest = id }
			end
			-- an objective in another zone is still open afterwards: no turn-in to plan for yet
			if #home > 0 and not away and not s.parked then
				for _, h in ipairs(home) do h.extra = 0 end
				out[#out + 1] = { key = "T" .. id, spots = home, quest = id, turnin = true }
			end
		elseif not here(s, player) then
			s.parked = "away"
		else
			out[#out + 1] = { key = "T" .. id, stop = s, spots = { { p = s, extra = 0 } }, quest = id, turnin = true }
		end
	end
	return out
end

-- Turning a quest in often hands you the next one of its chain. Quests that follow one in
-- your log, start where it is turned in and are done in this zone are planned for as visits
-- without a step, so the loop comes back for them at the right time.
local chains = {} -- zone -> { [quest] = { following quest, ... } }
local function followers(zone)
	local c = chains[zone]
	if c then return c end
	c = {}
	for _, qid in ipairs(ns.Forever.GiversOnMap(zone)) do
		local rec = ns.Forever.Quest(qid)
		for _, p in ipairs(rec and rec.p or {}) do
			c[p] = c[p] or {}
			table.insert(c[p], qid)
		end
	end
	chains[zone] = c
	return c
end
local function lookAhead(player, stops, visits)
	local F, DB = ns.Forever, ns.QuestDB
	if T.AHEAD <= 0 or not (F and F.GiversOnMap and DB and player.zoneID) then return end
	local level = ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel() or 0
	local next_, added, have = followers(player.zoneID), 0, {}
	for _, s in ipairs(stops) do have[s.questID or 0] = true end
	local turn = {}
	for _, v in ipairs(visits) do if v.turnin then turn[v.quest] = v end end
	for _, s in ipairs(stops) do
		local after = turn[tostring(s.questID)]
		for _, qid in ipairs(after and next_[s.questID] or {}) do
			local rec = F.Quest(qid)
			if added >= T.AHEAD or #visits + 4 > T.MAX_VISITS then return end
			if not have[qid] and rec and (rec.l or 0) <= level + 2 and DB.CanTake(qid, level, false, true) then
				have[qid] = true
				local starts = false
				for _, p in ipairs(F.StarterPoints(qid)) do
					local d = ns.Data.Point(p.mapID, p.x, p.y)
					if d and yards(d, after.spots[1].p) <= T.AHEAD_YD then starts = true; break end
				end
				local home = starts and spots(F.FinisherPoints(qid), player) or {}
				if #home > 0 then
					for _, h in ipairs(home) do h.extra = 0 end
					local id, n = tostring(qid), 0
					local function add(points)
						local sp = #points > 0 and n < 3 and spots(points, player, home[1].p) or {}
						if #sp > 0 then n = n + 1; visits[#visits + 1] = { key = "d" .. id .. ":" .. n, spots = sp, quest = id, after = after.quest } end
					end
					for _, m in ipairs(rec.on or {}) do add(F.NPCSpawns(m)) end
					for _, m in ipairs(rec.oi or {}) do add(F.ItemDropPoints(m)) end
					for _, m in ipairs(rec.oo or {}) do add(F.ObjectSpawns(m)) end
					if n > 0 or yards(home[1].p, after.spots[1].p) > T.AHEAD_YD then
						visits[#visits + 1] = { key = "t" .. id, spots = home, quest = id, turnin = true, after = after.quest }
						added = added + 1
					end
				end
			end
		end
	end
end

-- Distances between spots, remembered per spot (a spot never moves).
local function D(a, b)
	local m = a.m
	if not m then m = {}; a.m = m end
	local d = m[b]
	if not d then d = yards(a.p, b.p); m[b] = d end
	return d
end

local function pathCost(from, order)
	local c, prev = 0, from
	for _, v in ipairs(order) do
		c = c + D(prev, v.at) + v.at.extra
		prev = v.at
	end
	return c
end

-- Best spot for every visit of a fixed order (shortest path through the layers).
local function chooseSpots(from, order)
	local n = #order
	if n == 0 then return 0 end
	local cost, back = {}, {}
	local before = { from }
	local prevCost = { 0 }
	for i = 1, n do
		local v = order[i]
		local c, b = {}, {}
		for k, sp in ipairs(v.spots) do
			local bc, bk = huge, 1
			for j, q in ipairs(before) do
				local x = prevCost[j] + D(q, sp)
				if x < bc then bc, bk = x, j end
			end
			c[k], b[k] = bc + sp.extra, bk
		end
		back[i], before, prevCost = b, v.spots, c
	end
	local bk, bc = 1, huge
	for k, c in ipairs(prevCost) do if c < bc then bc, bk = c, k end end
	for i = n, 1, -1 do
		order[i].at = order[i].spots[bk]
		bk = back[i][bk]
	end
	return bc
end

-- A turn-in never comes before an objective of the same quest, nor a follow-up before the
-- turn-in that hands it out.
local function legal(order)
	local turned = {}
	for _, v in ipairs(order) do
		if v.after and not turned[v.after] then return false end
		if v.turnin then turned[v.quest] = true elseif turned[v.quest] then return false end
	end
	return true
end

-- Put a visit where it adds the least. False when the turn-in it waits for is not in yet.
local function insert(from, order, v)
	local lo, hi, ready = 1, #order + 1, not v.after
	for p, o in ipairs(order) do
		if v.after and o.turnin and o.quest == v.after then ready = true; if p + 1 > lo then lo = p + 1 end end
		if v.turnin and o.after == v.quest and p < hi then hi = p end
		if o.quest == v.quest then
			if v.turnin then if p + 1 > lo then lo = p + 1 end elseif o.turnin and p < hi then hi = p end
		end
	end
	if not ready then return false end
	local bc, bpos, bsp = huge
	for pos = lo, hi do
		local a, b = pos == 1 and from or order[pos - 1].at, order[pos] and order[pos].at
		local ab = b and D(a, b) or 0
		for _, sp in ipairs(v.spots) do
			local c = D(a, sp) + sp.extra + (b and D(sp, b) or 0) - ab
			if c < bc then bc, bpos, bsp = c, pos, sp end
		end
	end
	if not bpos then return false end
	v.at = bsp
	table.insert(order, bpos, v)
	return true
end
local function insertAll(from, order, list)
	local left = list
	while #left > 0 do
		local wait = {}
		for _, v in ipairs(left) do if not insert(from, order, v) then wait[#wait + 1] = v end end
		if #wait == #left then return false end
		left = wait
	end
	return true
end

-- Move a stretch of 1-3 visits, or reverse a stretch, while that shortens the walk.
local function improve(from, order, passes)
	local n = #order
	local function d(i, j)
		if i < 0 or j > n or i > n then return 0 end
		return D(i == 0 and from or order[i].at, order[j].at)
	end
	for _ = 1, passes do
		local changed = false
		for len = 1, math.min(3, n - 1) do
			for i = 1, n - len + 1 do
				local j = i + len - 1
				local cut = d(i - 1, i) + d(j, j + 1) - (j < n and d(i - 1, j + 1) or 0)
				if cut > 0.5 then
					local gain, best = 0.5
					for k = 0, n do -- between k and k + 1
						if k < i - 1 or k > j then
							local add = D(k == 0 and from or order[k].at, order[i].at) + (k < n and D(order[j].at, order[k + 1].at) - d(k, k + 1) or 0)
							if cut - add > gain then
								local try = {}
								if k == 0 then for y = i, j do try[#try + 1] = order[y] end end
								for x = 1, n do
									if x < i or x > j then try[#try + 1] = order[x] end
									if x == k then for y = i, j do try[#try + 1] = order[y] end end
								end
								if legal(try) then gain, best = cut - add, try end
							end
						end
					end
					if best then for x = 1, n do order[x] = best[x] end; changed = true end
				end
			end
		end
		for i = 1, n - 1 do
			for j = i + 1, n do
				local gain = d(i - 1, i) + d(j, j + 1) - D(i == 1 and from or order[i - 1].at, order[j].at) - (j < n and D(order[i].at, order[j + 1].at) or 0)
				if gain > 0.5 then
					local try = {}
					for x = 1, n do try[x] = order[(x >= i and x <= j) and (i + j - x) or x] end
					if legal(try) then for x = 1, n do order[x] = try[x] end; changed = true end
				end
			end
		end
		if not changed then return end
	end
end

local function snapshot(order, cost)
	local s = { cost = cost, order = {}, at = {} }
	for i, v in ipairs(order) do s.order[i], s.at[i] = v, v.at end
	return s
end
local function restore(s)
	local order = {}
	for i, v in ipairs(s.order) do order[i] = v; v.at = s.at[i] end
	return order
end

-- First plan: one insertion pass and a local clean-up.
local function quick(from, visits)
	local order, list = {}, {}
	for i, v in ipairs(visits) do list[i] = v end
	insertAll(from, order, list)
	improve(from, order, 3)
	return snapshot(order, chooseSpots(from, order))
end

-- One improvement try: take a few neighbouring visits out and put them back where they are
-- cheapest now. Returns the better of the two plans.
local function try(from, best, rng)
	local n = #best.order
	if n < 3 then return best end
	local function random(k) rng.s = (rng.s * 16807) % 2147483647; return rng.s % k + 1 end
	local order = restore(best)
	local seed = order[random(n)]
	local near = {}
	for i, v in ipairs(order) do near[i] = { v = v, d = D(seed.at, v.at) * (0.5 + random(100) / 100) } end
	table.sort(near, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.v.key < b.v.key end)
	local out, list = {}, {}
	for i = 1, math.min(n, 2 + random(math.max(2, math.min(8, math.floor(n / 2))))) do out[near[i].v] = true; list[i] = near[i].v end
	for i = #list, 2, -1 do local j = random(i); list[i], list[j] = list[j], list[i] end
	local rest = {}
	for _, v in ipairs(order) do if not out[v] then rest[#rest + 1] = v end end
	if not insertAll(from, rest, list) then return best end
	improve(from, rest, 1)
	local cost = chooseSpots(from, rest)
	if cost < best.cost - 0.5 then return snapshot(rest, cost) end
	return best
end

-- Group, elite and dungeon objectives wait until the solo loop is done.
local function needsGroup(s)
	if s.stepType ~= "DO" or not (s.questID and ns.XP and ns.XP.Classify) then return false end
	local k = ns.XP.Classify(s.questID)
	return k == "group" or k == "elite" or k == "dungeon" or k == "raid"
end

-- Objectives you have outlevelled (grey: a tenth of the XP) wait below the ones worth doing.
-- Turn-ins stay in the route, and class quests are for their reward, not the XP.
local function outlevelled(s)
	if s.stepType ~= "DO" or not (s.level and s.level > 0) or not (ns.XP and ns.XP.Colour) then return false end
	if ns.XP.Colour(s.level, nil, s.questID) ~= "grey" then return false end
	local DB = ns.QuestDB
	return not (DB and DB.IsMyClassQuest and DB.IsMyClassQuest(s.questID, s.header))
end

local function park(player, stops)
	local level = ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel() or 0
	local sel = ns.Select and ns.Select.GetQuestID and ns.Select.GetQuestID() or nil
	local go, parked, lead = {}, {}, nil
	for _, s in ipairs(stops) do
		s.parked, s.selectFirst = nil, nil
		if sel and s.questID == sel and not lead then
			lead, s.selectFirst = s, true
		else
			s.parked = ns.Route.ParkReason(s, level) or (needsGroup(s) and "group")
				or (outlevelled(s) and "low") or nil
			if s.parked then parked[#parked + 1] = s else go[#go + 1] = s end
		end
	end
	-- nothing better to do here: plan them like any other quest
	if #go == 0 and not lead then
		local rest = {}
		for _, s in ipairs(parked) do
			if s.parked == "low" then s.parked = nil; go[#go + 1] = s else rest[#rest + 1] = s end
		end
		parked = rest
	end
	return go, parked, lead
end

-- Try a list of quests without touching the plan being followed.
function Loop.Probe(player, stops)
	local k, c, j, p = kept, cached, job, plans
	kept, plans = nil, {}
	local ok, route = pcall(Loop.Build, player, stops)
	kept, cached, job, plans = k, c, j, p
	return ok and route or stops
end

-- Keep improving a new plan: at once in tests, a few milliseconds per frame in game. A plan
-- you were already following is only replaced for a real saving.
local worker
function Loop.Refine(start, best, sig, standing)
	job = { start = start, first = best.cost, best = best, sig = sig, left = #best.order > 3 and T.REFINE or 0,
		rng = { s = 48271 + #best.order }, need = standing and math.max(T.KEEP_YD, best.cost * T.KEEP_FRAC) or 1 }
	local function finish()
		local j = job
		job = nil
		if not (j and kept and kept.sig == j.sig and j.best.cost < j.first - j.need) then return nil end
		kept.order, kept.low = {}, math.min(kept.low, j.best.cost)
		for i, v in ipairs(j.best.order) do kept.order[i] = v.key end
		return j.best
	end
	local function step() job.best = try(job.start, job.best, job.rng); job.left = job.left - 1 end
	if Loop.now or not (CreateFrame and debugprofilestop) then
		while job.left > 0 do step() end
		Loop.ready = finish()
		return
	end
	worker = worker or CreateFrame("Frame")
	worker:SetScript("OnUpdate", function(self)
		if job and kept and kept.sig == job.sig then
			local t0 = debugprofilestop()
			while job.left > 0 and debugprofilestop() - t0 < T.SLICE_MS do step() end
			if job.left > 0 then return end
			if finish() then ns.RequestUpdate(0, true) end
		end
		job = nil
		self:SetScript("OnUpdate", nil)
	end)
end

function Loop.Build(player, stops)
	local go, parked, lead = park(player, stops)
	local out = {}
	if not (player and (player.wx or player.x)) then
		if lead then out[1] = lead end
		for _, s in ipairs(go) do out[#out + 1] = s end
		for _, s in ipairs(parked) do out[#out + 1] = s end
		return ns.Route.Annotate(player, out)
	end
	-- nothing to plan (or the log not readable for a moment): the plan stays as it is
	if #go == 0 then
		if lead then out[1] = lead end
		for _, s in ipairs(parked) do out[#out + 1] = s end
		return ns.Route.Annotate(player, out)
	end
	-- the quest you picked leads; the loop starts where it is
	local from = player
	if lead then
		out[1] = lead
		if lead.wx or lead.x then from = lead end
	end
	local t = GetTime and ns.num(ns.safe(GetTime)) or 0
	-- what the plan depends on: the quests, which objectives are open, the zone and your level
	local keys = {}
	for i, s in ipairs(go) do
		local k = (s.stepType or "") .. tostring(s.questID or s.title) .. ":" .. #(s.objPoints or {})
		for _, o in ipairs(s.objectives or {}) do k = k .. (o.finished and "1" or "0") end
		if s.stepType == "TURNIN" or not s.objPoints then k = k .. string.format("@%s,%.3f,%.3f", tostring(s.mapID), s.x or 0, s.y or 0) end
		keys[i] = k
	end
	table.sort(keys)
	local sig = tostring(player.zoneID) .. "|" .. (lead and lead.questID or "") .. "|"
		.. (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel() or 0) .. "|" .. table.concat(keys, ",")
	local byID = {}
	for _, s in ipairs(go) do byID[(s.stepType == "DO" and "D" or "T") .. tostring(s.questID or s.title)] = s end
	local visits
	if cached and cached.sig == sig then
		visits = cached.visits
		for _, v in ipairs(visits) do if v.stopKey then v.stop = byID[v.stopKey] end end
		for k in pairs(cached.away) do if byID[k] then byID[k].parked = "away" end end
	else
		visits = visitsFor(from, go)
		lookAhead(from, go, visits)
		local away = {}
		for k, s in pairs(byID) do if s.parked then away[k] = true end end
		for _, v in ipairs(visits) do if v.stop then v.stopKey = (v.turnin and "T" or "D") .. v.quest end end
		cached = { sig = sig, visits = visits, away = away }
	end
	for _, s in ipairs(go) do if s.parked then parked[#parked + 1] = s end end
	local start = { p = from, extra = 0 }

	-- the plan being followed, without the visits already made
	local old, oldCost
	if player.zoneID and not (kept and kept.zone == player.zoneID) then
		if kept and kept.zone then plans[kept.zone] = kept end
		kept = plans[player.zoneID]
	end
	if kept and kept.zone == player.zoneID then
		local byKey, seen = {}, {}
		for _, v in ipairs(visits) do byKey[v.key] = v end
		old = {}
		for _, k in ipairs(kept.order) do local v = byKey[k]; if v then old[#old + 1] = v; seen[k] = true end end
		for _, v in ipairs(visits) do if not seen[v.key] then old = nil; break end end
		if old then oldCost = chooseSpots(start, old) end
	end
	local order
	local changed = not (old and kept.sig == sig)
	-- Off the plan: at once after a jump (flight, hearth, out of a dungeon), after a while when
	-- walking away from it, and never while you are getting closer.
	local strayed = false
	if not changed and oldCost > kept.low + T.STRAY_YD then
		local was = kept.cost or oldCost
		strayed = oldCost > was + T.JUMP_YD or (oldCost > was - 1 and t - kept.at >= T.RETRY_SECS)
	end
	if not changed and oldCost < kept.low then kept.low = oldCost end
	if changed or strayed then
		local best = old and snapshot(old, oldCost)
		local new = quick(start, visits)
		if not best or new.cost < best.cost - math.max(T.KEEP_YD, best.cost * T.KEEP_FRAC) then best = new end
		order = restore(best)
		kept = { sig = sig, zone = player.zoneID, at = t, low = best.cost, order = {} }
		for i, v in ipairs(order) do kept.order[i] = v.key end
		Loop.Refine(start, best, sig, old ~= nil)
		-- a search run at once (tests) has moved the visits' spots around: set them again
		if Loop.ready or Loop.now then order = restore(Loop.ready or best); Loop.ready = nil end
	else
		order = old
		-- of two places about as good, hold on to the one you are walking to
		local v, aim = order[1], kept.aim
		if v and aim and kept.aimKey == v.key and v.at ~= aim then
			local mine = false
			for _, sp in ipairs(v.spots) do if sp == aim then mine = true; break end end
			if mine then
				local rest = {}
				for i = 2, #order do rest[i - 1] = order[i] end
				if D(start, aim) + aim.extra + chooseSpots(aim, rest) <= oldCost + T.KEEP_YD then v.at = aim
				else chooseSpots(start, order) end
			end
		end
	end
	kept.cost = pathCost(start, order)
	kept.aim, kept.aimKey = order[1] and order[1].at, order[1] and order[1].key
	Loop.last = { visits = #visits, yards = kept.cost }

	local placed, prev = {}, from
	for _, v in ipairs(order) do
		local s = v.stop
		if s and not placed[s] then
			placed[s] = true
			local p = v.at.p
			if p ~= s then
				-- start at the edge of the spot you reach first
				for _, m in ipairs(v.at.all or {}) do if yards(prev, m) < yards(prev, p) then p = m end end
				s.mapID, s.x, s.y, s.waypoint = p.mapID, p.x, p.y, nil
				s.wx, s.wy, s.inst, s.zoneID = nil, nil, nil, nil
				ns.Data.Decorate(s)
			end
			if v.text and v.text ~= "" then s.objText = v.text end
			out[#out + 1] = s
			prev = s
		end
	end
	for _, s in ipairs(parked) do out[#out + 1] = s end
	return ns.Route.Annotate(player, out)
end
