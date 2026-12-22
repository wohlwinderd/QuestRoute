-- QuestRoute: Legs.lua (1.14.0)
-- Committed legs: the route plays like a hand-made guide instead of re-deciding
-- every few yards. A leg is one quest hub and the field around it:
--   1. hub phase  - turn in and pick up everything at the hub (town first),
--   2. field loop - the objectives around the hub in one efficient loop
--                   (nearest neighbour + bounded 2-opt, nearby areas grouped),
--                   ending back at the hub,
--   3. return     - the turn-ins that appear as you finish, slotted in by
--                   cheapest insertion (normally back at the hub).
-- Hysteresis: the NOW step does not change unless you make progress (accept,
-- finish an objective, turn in, skip, pick a quest) or leave the leg area.
-- New steps that appear without progress are inserted after NOW. When you
-- wander off, only the rest of the current leg is re-planned from where you are.
-- Built only from what the client and the shipped Forever data locate; no
-- third-party guide order is used.
local ADDON, ns = ...
local Legs = {}
ns.Legs = Legs

local sqrt = math.sqrt

local LEG_RADIUS = 700      -- objectives/steps within this of the hub belong to its leg
local LEAVE_YD = 900        -- this far from the hub ...
local NEAR_LEG_YD = 350     -- ... and from every remaining leg step = you left the leg
local GROUP_YD = 150        -- overlapping kill / collect areas are done together
local HUB_YD = 120          -- a hub is pick-ups / turn-ins within this of each other
local MAX_FIELD = 40        -- bounded field loop size
local OPT_BUDGET = 6000     -- bounded 2-opt pair checks per plan
local TOWN_MIN = 3          -- hub steps that make a hub worth binding at
local BIND_FAR_YD = 400     -- suggest setting your hearth when the bind is this far away
local ABOVE_DO = 2          -- field objectives up to player level + this join a leg
-- Tunables live in one table (tests and the simulator read them).
local T = {
	LEG_RADIUS = LEG_RADIUS, LEAVE_YD = LEAVE_YD, NEAR_LEG_YD = NEAR_LEG_YD, GROUP_YD = GROUP_YD, HUB_YD = HUB_YD,
	MAX_FIELD = MAX_FIELD, OPT_BUDGET = OPT_BUDGET, TOWN_MIN = TOWN_MIN, BIND_FAR_YD = BIND_FAR_YD, ABOVE_DO = ABOVE_DO,
	-- next-leg choice: (distance + ANCHOR_D0) / min(weight, ANCHOR_CAP); a ready turn-in weighs TURNIN_W
	ANCHOR_D0 = 150, ANCHOR_CAP = 6, TURNIN_W = 1,
}
Legs.T = T

local state = {}
Legs._state = state

function Legs.Reset()
	for k in pairs(state) do state[k] = nil end
end

function Legs.Enabled()
	return not (QuestRouteDB and QuestRouteDB.legs == false)
end

local function dist(a, b) return (ns.Route.Dist(a, b)) end
-- Walking yards for ordering costs: the terrain walk (Pathing.lua, when Shortest Path
-- Forever or Polestar's router is loaded and terrainLegs is on), else the straight line.
-- Radii and grouping (LEG_RADIUS, HUB_YD, GROUP_YD) stay straight-line on purpose.
local function terrainOn()
	return QuestRouteDB and QuestRouteDB.terrainLegs == true and ns.Pathing and ns.Pathing.Yards
end
local function walk(a, b)
	if terrainOn() and a and b then
		local y = ns.Pathing.Yards(a, b, true)
		if y then return y end
	end
	return dist(a, b)
end
local function located(s) return s and ((s.wx and s.wy) or (s.mapID and s.x and s.y)) end
local function key(s)
	if ns.Steps and ns.Steps.Key then return ns.Steps.Key(s) end
	return (s.stepType or "DO") .. ":" .. tostring(s.questID or s.title or "?")
end
local function playerLevel() return (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0 end
local function qLevel(s)
	if s and s.level and s.level > 0 then return s.level end
	return playerLevel()
end
local function sameZone(a, b)
	if not (a and b) or not a.zoneID or not b.zoneID then return true end
	if a.zoneID == b.zoneID then return true end
	return ns.Data and ns.Data.SameZone and ns.Data.SameZone(a.zoneID, b.zoneID) or false
end
local function point(p)
	return { inst = p.inst, wx = p.wx, wy = p.wy, mapID = p.mapID, x = p.x, y = p.y,
		zoneID = p.zoneID, contMap = p.contMap, zoneName = p.zoneName }
end
local function hubKind(s)
	if s.stepType == "TURNIN" or s.stepType == "ACCEPT" then return true end
	return s.stepType == "DO" and ns.XP and ns.XP.IsTalkOnly and ns.XP.IsTalkOnly(s) or false
end
local function acceptCap(level)
	local cap = level
	if ns.Zones and ns.Zones.BandCutoff then
		local cut = ns.Zones.BandCutoff(level)
		if cut and cut > cap then cap = cut end
	end
	return cap
end
-- Group / elite / dungeon quests stay out of solo field loops (they keep their
-- normal place after the leg). Cached per session; the client tag never changes.
local function isGroupQuest(s)
	if not (s.questID and ns.XP and ns.XP.Classify) then return false end
	state.kind = state.kind or {}
	local k = state.kind[s.questID]
	if k == nil then
		local ok, v = pcall(ns.XP.Classify, s.questID)
		k = (ok and v) or false
		state.kind[s.questID] = k
	end
	return k == "group" or k == "elite" or k == "dungeon" or k == "raid"
end

-- The point a step is planned at. A kill / collect step with several areas is
-- planned at the area nearest the hub, and keeps that area for the whole leg,
-- so the order does not chase whichever area happens to be nearest you.
local function planPoint(s, anchor, leg)
	if s.stepType ~= "DO" or type(s.objPoints) ~= "table" or #s.objPoints == 0 or not anchor then return s end
	local k = key(s)
	local pp = leg and leg.pp
	local keep = pp and pp[k]
	if keep then
		for _, p in ipairs(s.objPoints) do
			if p.wx == keep.wx and p.wy == keep.wy and p.inst == keep.inst then return keep end
		end
	end
	local best, bd
	for _, p in ipairs(s.objPoints) do
		if located(p) then
			local d = dist(anchor, p)
			if not bd or d < bd then best, bd = p, d end
		end
	end
	best = best or s
	if pp then pp[k] = best end
	return best
end

-- Objective progress of a step (finished objective count), used to tell real
-- progress apart from steps that merely came into or went out of range.
local function progressToken(s)
	local n = 0
	if type(s.objectives) == "table" then
		for _, o in ipairs(s.objectives) do
			if type(o) == "table" and o.finished then n = n + 1 end
		end
	end
	return n
end

local function skippedCount()
	local n = 0
	local t = QuestRouteCharDB and QuestRouteCharDB.skipped
	if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
	return n
end

local function selectedID()
	if ns.Select and ns.Select.GetQuestID then
		local ok, v = pcall(ns.Select.GetQuestID)
		if ok then return v end
	end
	return nil
end

local SETTINGS = { "classFirst", "hubFirst", "difficulty", "routeBand", "showDungeon", "showRed", "zoneFilter",
	"acceptSteps", "maxOffers", "selectFirst", "colorFloor", "hideLowValue", "parkNoXP", "terrainLegs" }
local function settingsSig()
	local D = QuestRouteDB or {}
	local parts = {}
	for i, k in ipairs(SETTINGS) do parts[i] = tostring(D[k]) end
	return table.concat(parts, "|")
end

-- Progress = a quest in the log changed state (accepted, objective done, ready,
-- turned in or abandoned), a skip changed, or a picked quest changed.
local function detectProgress(list)
	local cur = {}
	for _, s in ipairs(list) do
		if s.questID and s.stepType ~= "ACCEPT" then
			cur[s.questID] = (s.stepType or "?") .. progressToken(s)
		end
	end
	-- A quest that only went out of view (its nearest area moved behind the zone
	-- filter) and came back is not progress; a turn-in that vanished is.
	local prog = false
	local old = state.work
	state.seen = state.seen or {}
	local seen = state.seen
	if old then
		for q, v in pairs(cur) do
			local o = old[q]
			if o ~= nil and o ~= v then prog = true; break end
			if o == nil and not seen[q] then prog = true; break end
			if o == nil and seen[q] and seen[q] ~= v then prog = true; break end
		end
		if not prog then
			for q, v in pairs(old) do
				if cur[q] == nil and v:sub(1, 6) == "TURNIN" then prog = true; break end
			end
		end
	end
	for q, v in pairs(cur) do seen[q] = v end
	local sk, sel, set = skippedCount(), selectedID(), settingsSig()
	if state.skipN ~= nil and (sk ~= state.skipN or sel ~= state.sel) then prog = true end
	-- a routing option changed: plan a fresh leg
	local fresh = state.settings ~= nil and set ~= state.settings
	state.work, state.skipN, state.sel, state.settings = cur, sk, sel, set
	return prog, fresh
end

-- Ordering helpers -----------------------------------------------------------

-- Nearest neighbour over plan points from start.
local function nearestOrder(start, items)
	local out, used = {}, {}
	local cur = start
	for _ = 1, #items do
		local bi, bd
		for i, it in ipairs(items) do
			if not used[i] then
				local d = cur and walk(cur, it.p) or 0
				if not bd or d < bd or (d == bd and (it.s.questID or 0) < (items[bi].s.questID or 0)) then bi, bd = i, d end
			end
		end
		used[bi] = true
		out[#out + 1] = items[bi]
		cur = items[bi].p
	end
	return out
end

-- Bounded 2-opt on a path from start, optionally closed back at home.
local function twoOpt(start, items, home)
	local n = #items
	if n < 2 or (n < 3 and not home) then return items, 0 end
	local budget = T.OPT_BUDGET
	local function P(i)
		if i == 0 then return start end
		if i == n + 1 then return home end
		return items[i].p
	end
	local function d(a, b)
		if not a or not b then return 0 end
		return walk(a, b)
	end
	local improved, checks = true, 0
	while improved and checks < budget do
		improved = false
		for i = 1, n - 1 do
			for j = i + 1, n do
				checks = checks + 1
				if checks >= budget then break end
				local a, b = P(i - 1), P(i)
				local c, e = P(j), (j < n or home) and P(j + 1) or nil
				local before = d(a, b) + (e and d(c, e) or 0)
				local after = d(a, c) + (e and d(b, e) or 0)
				if after + 0.5 < before then
					local lo, hi = i, j
					while lo < hi do items[lo], items[hi] = items[hi], items[lo]; lo, hi = lo + 1, hi - 1 end
					improved = true
				end
			end
			if checks >= budget then break end
		end
	end
	return items, checks
end

-- Pull stops that share an area (same zone, within T.GROUP_YD of the step just
-- placed) up behind it, so overlapping kill / collect areas are done together.
local function groupPass(items)
	local i = 1
	while i <= #items do
		local a = items[i]
		local pulled = {}
		for j = #items, i + 2, -1 do
			local b = items[j]
			if sameZone(a.s, b.s) and dist(a.p, b.p) <= T.GROUP_YD then
				table.remove(items, j)
				table.insert(pulled, 1, b)
			end
		end
		for k, b in ipairs(pulled) do table.insert(items, i + k, b) end
		i = i + 1 + #pulled
	end
	return items
end

local function stopsOf(items)
	local out = {}
	for i, it in ipairs(items) do out[i] = it.s end
	return out
end

-- Class steps first (same rule as Route), then prerequisites.
local function finishPhase(order, classSet)
	if classSet and next(classSet) and ns.Route._classLead then
		ns.Route._classLead(order, classSet)
	else
		ns.Route.HonorPrereqs(order)
	end
	return order
end

-- Order a set of leg members from the player: hub phase, then the field loop
-- back to the anchor. Returns stops.
-- Harder steps (an above-level pick-up, an objective more than ABOVE_DO levels
-- up) stay in the leg but never lead it: they go after the hub and the loop.
local ABOVE_PICKUP = 2 -- at the hub, pick-ups up to this many levels above the cap are taken last
local function isLate(s, level, cap)
	if s.stepType == "ACCEPT" and qLevel(s) > cap then return true end
	if s.stepType == "DO" and qLevel(s) > level + T.ABOVE_DO then return true end
	return false
end

local function planLeg(player, anchor, members, leg, classSet, hubAtAnchor)
	local level = playerLevel()
	local cap = acceptCap(level)
	local core, late = {}, {}
	for _, s in ipairs(members) do
		if isLate(s, level, cap) then late[#late + 1] = s else core[#core + 1] = s end
	end
	members = core
	local start = (player and (player.wx or player.x)) and player or anchor
	local hubSet = {}
	local hubFrom = start
	if hubAtAnchor then
		-- a fresh leg at a hub further away: its town steps come first
		hubFrom = point(anchor)
		hubFrom.zoneID = (player and player.zoneID) or anchor.zoneID
	end
	local hub, inHub = ns.Route.HubStops(hubFrom, members)
	inHub = inHub or {}
	local hubOrder = {}
	if #hub > 0 then
		hubOrder = ns.Route.NearestNeighbor(start, hub)
		if #hubOrder >= 3 then ns.Route.TwoOpt(start, hubOrder) end
		ns.Route.TownPass(hubOrder)
		finishPhase(hubOrder, classSet)
		for _, s in ipairs(hubOrder) do hubSet[s] = true end
	end
	do
		-- Pick up everything at the hub before heading out: slightly harder
		-- pick-ups standing here come last in the town part (never first), and
		-- their objectives come after the easier ones.
		local extra, keepLate = {}, {}
		for _, s in ipairs(late) do
			if s.stepType == "ACCEPT" and located(s) and qLevel(s) <= cap + ABOVE_PICKUP
				and sameZone(hubFrom, s) and dist(hubFrom, s) <= T.HUB_YD + 60 then
				extra[#extra + 1] = s
			else
				keepLate[#keepLate + 1] = s
			end
		end
		if #extra > 0 then
			local tail = ns.Route.NearestNeighbor(hubOrder[#hubOrder] or start, extra)
			ns.Route.HonorPrereqs(tail)
			for _, s in ipairs(tail) do hubOrder[#hubOrder + 1] = s; hubSet[s] = true end
			late = keepLate
		end
	end
	local field = {}
	for _, s in ipairs(members) do
		if not hubSet[s] and located(s) then field[#field + 1] = { s = s, p = planPoint(s, anchor, leg) } end
	end
	local from = hubOrder[#hubOrder] or start
	local items = nearestOrder(from, field)
	-- the loop ends back at the leg's hub (where its turn-ins usually are)
	local _, checks = twoOpt(from, items, anchor)
	state.lastChecks = checks
	groupPass(items)
	local fieldOrder = finishPhase(stopsOf(items), classSet)
	local out = {}
	for _, s in ipairs(hubOrder) do out[#out + 1] = s end
	for _, s in ipairs(fieldOrder) do out[#out + 1] = s end
	if #late > 0 then
		local lateItems = {}
		for _, s in ipairs(late) do if located(s) then lateItems[#lateItems + 1] = { s = s, p = planPoint(s, anchor, leg) } end end
		local lfrom = out[#out] or start
		lateItems = nearestOrder(lfrom, lateItems)
		twoOpt(lfrom, lateItems, nil)
		for _, s in ipairs(finishPhase(stopsOf(lateItems), classSet)) do out[#out + 1] = s end
	end
	for _, s in ipairs(members) do
		if not located(s) and not hubSet[s] then out[#out + 1] = s end
	end
	for _, s in ipairs(late) do
		if not located(s) then out[#out + 1] = s end
	end
	return out
end

-- May a stop join the leg anchored at anchor?
local function joins(s, anchor, level, cap, leg)
	if not located(s) or not sameZone(anchor, s) then return false end
	if s.stepType ~= "TURNIN" and isGroupQuest(s) then return false end
	return dist(anchor, planPoint(s, anchor, leg)) <= T.LEG_RADIUS
end

local function centroid(list)
	local wx, wy, n = 0, 0, 0
	local first
	for _, s in ipairs(list) do
		if s.wx and s.wy then wx, wy, n = wx + s.wx, wy + s.wy, n + 1; first = first or s end
	end
	if n == 0 then return list[1] and point(list[1]) or nil end
	local c = point(first)
	c.wx, c.wy = wx / n, wy / n
	-- map coords stay those of the first member (only used without world coords)
	return c
end

-- Where the next leg starts: the hub you stand in; field work around you;
-- otherwise the best hub with work (more steps, less walking).
local function chooseAnchor(player, list, level)
	local hub = ns.Route.HubStops(player, list)
	if #hub > 0 then return centroid(hub), "hub" end
	if player and (player.wx or player.x) then
		for _, s in ipairs(list) do
			if s.stepType == "DO" and located(s) and sameZone(player, s) and qLevel(s) <= level + T.ABOVE_DO
				and not isGroupQuest(s) and dist(player, planPoint(s, player, nil)) <= T.LEG_RADIUS then
				return point(player), "field"
			end
		end
	end
	-- Otherwise the best cluster of work: pick-ups / turn-ins, or objective areas
	-- (more steps in one place, less walking to get there).
	local cand = {}
	local cap = acceptCap(level)
	for _, s in ipairs(list) do
		if located(s) and sameZone(player, s) then
			if hubKind(s) and not (s.stepType == "ACCEPT" and qLevel(s) > cap) then
				cand[#cand + 1] = s
			elseif s.stepType == "DO" and qLevel(s) <= level + T.ABOVE_DO and not isGroupQuest(s) then
				cand[#cand + 1] = planPoint(s, player, nil)
			end
		end
	end
	if #cand > 0 then
		local best, bestScore
		for _, c in ipairs(ns.Route.Cluster(cand, T.HUB_YD)) do
			local d = (player and (player.wx or player.x)) and walk(player, c) or 0
			local w = 0
			for _, m in ipairs(c.members) do w = w + ((m.stepType == "TURNIN") and T.TURNIN_W or 1) end
			local sc = (d + T.ANCHOR_D0) / math.min(w, T.ANCHOR_CAP)
			if not bestScore or sc < bestScore then best, bestScore = c, sc end
		end
		if best then
			local isHub = false
			for _, m in ipairs(best.members) do if m.stepType and hubKind(m) then isHub = true end end
			return point(best), isHub and "hub" or "field"
		end
	end
	if player and (player.wx or player.x) then return point(player), "field" end
	local first
	for _, s in ipairs(list) do if located(s) then first = s; break end end
	return first and point(first) or nil, "field"
end

-- Cheapest insertion of s into order, never before position minPos.
local function insertCheap(order, s, minPos, start)
	local bestI, bestC
	for i = minPos, #order + 1 do
		local a = (i == 1) and start or order[i - 1]
		local b = order[i]
		local ca = (a and located(a)) and walk(a, s) or 0
		local cb = (b and located(b)) and walk(s, b) or 0
		local cab = (a and b and located(a) and located(b)) and walk(a, b) or 0
		local c = ca + cb - cab
		if not bestC or c < bestC - 0.5 then bestI, bestC = i, c end
	end
	table.insert(order, bestI or (#order + 1), s)
end

-- The rest (steps outside the leg) in the normal Route order, from the end of the leg.
local function restOrder(player, legOrder, rest, progressed)
	if #rest == 0 then state.rest = nil; return {} end
	local sig = {}
	for i, s in ipairs(rest) do sig[i] = key(s) end
	table.sort(sig)
	local sigStr = table.concat(sig, ",")
	local byKey = {}
	for _, s in ipairs(rest) do byKey[key(s)] = s end
	if state.rest and state.rest.sig == sigStr and not progressed then
		local out = {}
		for i, k in ipairs(state.rest.keys) do out[i] = byKey[k] end
		if #out == #rest then return out end
	end
	local last
	for i = #legOrder, 1, -1 do if located(legOrder[i]) then last = legOrder[i]; break end end
	local from = player
	if last then
		from = point(last)
		from.zoneID = player and player.zoneID or last.zoneID
	end
	local saveSel = ns.Route._lastSelectCount
	local saveSelect = ns.Select
	ns.Select = nil -- the picked quest is applied once, on the whole route
	local ok, order = pcall(ns.Route.Build, from, rest, nil)
	ns.Select = saveSelect
	ns.Route._lastSelectCount = saveSel
	if not ok or type(order) ~= "table" then order = rest end
	local keys = {}
	for i, s in ipairs(order) do keys[i] = key(s) end
	state.rest = { sig = sigStr, keys = keys }
	return order
end

-- Left the leg: you are well away from it and further from it than you have
-- been since the leg started (walking towards a far hub is not leaving it).
local function legArea(player, leg, present)
	if not (player and (player.wx or player.x)) then return true end
	local d = dist(player, leg.anchor)
	for _, s in ipairs(present) do
		if located(s) then
			local ds = dist(player, s)
			if ds < d then d = ds end
		end
	end
	if not leg.minD or d < leg.minD then leg.minD = d end
	if d <= T.NEAR_LEG_YD then return true end
	return d <= leg.minD + T.LEAVE_YD
end

-- Hearth tip: a town hub whose leg loops far out (you will come back to it, and
-- likely again for the next leg) while your hearth is bound somewhere else. The
-- next town step there says "set your hearth here".
local function applyHearthTip(player, leg, legOrder, opts)
	if not (leg and leg.town) then return end
	local bind = opts and opts.hearth
	if not bind or dist(bind, leg.anchor) <= T.BIND_FAR_YD then return end
	if not (player and (player.wx or player.x)) or dist(player, leg.anchor) > T.HUB_YD * 2 then return end
	local farthest = 0
	for _, s in ipairs(legOrder) do
		local d = dist(leg.anchor, planPoint(s, leg.anchor, leg))
		if d > farthest then farthest = d end
	end
	if farthest < T.BIND_FAR_YD then return end
	for _, s in ipairs(legOrder) do
		if hubKind(s) and dist(leg.anchor, s) <= T.HUB_YD then s.hearthTip = true; return end
	end
end

-- "Pick up everything at the hub": the route's own pick-ups are only the nearest
-- few (Discover.Steps, maxOffers), so a leg adds every other eligible pick-up
-- of this zone (Discover.AvailableInZone, the map-pin list) standing at its hub.
local function augment(list, byKey, anchor, offers)
	if T.AUGMENT == 0 or not (anchor and type(offers) == "table") then return 0 end
	local n = 0
	for _, o in ipairs(offers) do
		if located(o) and o.questID then
			local k = key(o)
			if not byKey[k] and sameZone(anchor, o) and dist(anchor, o) <= T.HUB_YD + 60 then
				byKey[k] = o
				list[#list + 1] = o
				o.hubOffer = true
				n = n + 1
			end
		end
	end
	return n
end

local function logSize(inLog)
	local n = 0
	if type(inLog) == "table" then for _ in pairs(inLog) do n = n + 1 end end
	return n
end

local function newLeg(player, list, level, opts, classSet, byKey, offers)
	local anchor, kind = chooseAnchor(player, list, level)
	if not anchor then return nil end
	if kind == "hub" then augment(list, byKey, anchor, offers) end
	local leg = { anchor = anchor, kind = kind, zoneID = (player and player.zoneID) or anchor.zoneID, pp = {}, member = {}, keys = {} }
	local cap = acceptCap(level)
	local members = {}
	local field = 0
	for _, s in ipairs(list) do
		if joins(s, anchor, level, cap, leg) then
			members[#members + 1] = s
		end
	end
	if #members == 0 then
		-- Only steps the leg rules leave out (harder or group quests) are left:
		-- commit to them anyway, nearest first, so the order still holds still.
		for _, s in ipairs(list) do if located(s) then members[#members + 1] = s end end
	end
	-- bounded: keep the nearest T.MAX_FIELD non-hub steps
	if #members > T.MAX_FIELD + 20 then
		table.sort(members, function(a, b) return dist(anchor, a) < dist(anchor, b) end)
		for i = #members, T.MAX_FIELD + 21, -1 do members[i] = nil end
	end
	local order = planLeg(player, anchor, members, leg, classSet, kind == "hub")
	local hubCount = 0
	for _, s in ipairs(order) do
		if hubKind(s) and dist(anchor, s) <= T.HUB_YD then hubCount = hubCount + 1 end
	end
	leg.town = kind == "hub" and hubCount >= T.TOWN_MIN
	for i, s in ipairs(order) do leg.keys[i] = key(s); leg.member[key(s)] = true end
	-- how close you are to the leg now (leaving = getting well further than this)
	if player and (player.wx or player.x) then
		local d = dist(player, anchor)
		for _, s in ipairs(order) do if located(s) then local ds = dist(player, s); if ds < d then d = ds end end end
		leg.minD = d
	end
	field = #order
	leg.size = field
	state.stats = state.stats or { legs = 0, replans = 0, keeps = 0 }
	state.stats.legs = state.stats.legs + 1
	return leg, order
end

-- Next hub when nothing is left nearby: the best cluster of this zone's
-- pick-ups (from the map pins list), as one accept step.
function Legs.NextHub(player, offers)
	if type(offers) ~= "table" or #offers == 0 then return nil end
	local level = playerLevel()
	local cap = acceptCap(level)
	local cand = {}
	for _, o in ipairs(offers) do
		if located(o) and qLevel(o) <= cap and (not player or sameZone(player, o)) then cand[#cand + 1] = o end
	end
	if #cand == 0 then for _, o in ipairs(offers) do if located(o) then cand[#cand + 1] = o end end end
	if #cand == 0 then return nil end
	local best, bestScore
	for _, c in ipairs(ns.Route.Cluster(cand, T.HUB_YD)) do
		local d = (player and (player.wx or player.x)) and walk(player, c) or 0
		local sc = (d + 300) / math.min(#c.members, 6)
		if not bestScore or sc < bestScore then best, bestScore = c, sc end
	end
	if not best then return nil end
	local pick, pd
	for _, m in ipairs(best.members) do
		local d = (player and (player.wx or player.x)) and dist(player, m) or 0
		if not pd or d < pd then pick, pd = m, d end
	end
	if pick then pick.nextHub = true end
	return pick
end

-- Build(player, stops, prevOrder, opts) -> order, total
-- opts.zoneOffers: this zone's pick-ups (map pins) for the next-hub step.
-- opts.hearth: your bind point, for the set-hearth tip.
function Legs.Build(player, stops, prevOrder, opts)
	opts = opts or {}
	local Route = ns.Route
	local level = playerLevel()
	local list, byKey = {}, {}
	for _, s in ipairs(stops or {}) do
		local k = key(s)
		if not byKey[k] then byKey[k] = s; list[#list + 1] = s end
		s.inLeg, s.hearthTip, s.nextHub = nil, nil, nil
	end
	state.stats = state.stats or { legs = 0, replans = 0, keeps = 0 }
	local progressed, fresh = detectProgress(list)
	-- No previous route (login, reset, a fresh session) or a routing option
	-- changed: start from a clean leg.
	if prevOrder == nil or fresh then state.leg, state.rest = nil, nil end
	-- This zone's pick-ups (also for the next-hub step): given (simulator, tests) or fetched lazily and cached
	-- until you make progress or change zone (bounded: never every frame).
	local offers = opts.zoneOffers
	if offers == nil and opts.zoneOffersFn then
		local z = player and player.zoneID
		-- 1.18.1: a quest accepted without a located step (no known objective area) is no
		-- progress to detectProgress, so the quest log's size is part of the cache key too.
		local nLog = logSize(opts.inLog)
		if state.offers == nil or progressed or state.offersZone ~= z or state.offersLog ~= nLog then
			local ok, v = pcall(opts.zoneOffersFn)
			state.offers = (ok and type(v) == "table") and v or {}
			state.offersZone, state.offersLog = z, nLog
		end
		offers = state.offers
	end
	-- Never offer a pick-up for a quest that is already in the log.
	if opts.inLog and type(offers) == "table" then
		local kept, drop = {}, false
		for _, o in ipairs(offers) do
			if o.questID and opts.inLog[o.questID] then drop = true else kept[#kept + 1] = o end
		end
		if drop then offers = kept end
		if drop then
			local l2 = {}
			for _, s in ipairs(list) do
				if s.stepType == "ACCEPT" and s.questID and opts.inLog[s.questID] then byKey[key(s)] = nil
				else l2[#l2 + 1] = s end
			end
			list = l2
		end
	end
	if #list == 0 then
		-- keep the leg: stepping over a zone border and back must not restart it.
		-- Nothing located nearby (or no data for this zone): point at the next hub
		-- from the zone's pick-ups instead of an empty guide.
		local nh = Legs.NextHub(player, offers)
		if nh then return Route.Annotate(player, { nh }) end
		return {}, 0
	end
	local leg = state.leg
	if leg and (not (player and player.zoneID and leg.zoneID) or sameZone(player, { zoneID = leg.zoneID })) then
		augment(list, byKey, leg.anchor, offers)
	end
	local classSet = Route.ClassFirstStops(player, list)
	for _, s in ipairs(list) do s.classFirst = classSet[s] or nil; s.selectFirst = nil end

	local legOrder
	local mode = "new"
	if leg then
		local present = {}
		for _, k in ipairs(leg.keys) do if byKey[k] then present[#present + 1] = byKey[k] end end
		local zoneOK = not (player and player.zoneID and leg.zoneID) or sameZone(player, { zoneID = leg.zoneID })
		if not zoneOK or #present == 0 then
			mode = "new"
			state.why = (not zoneOK) and "zone" or ("gone:" .. table.concat(leg.keys, ","))
		elseif not legArea(player, leg, present) then
			mode = "deviate"
		elseif progressed then
			mode = "replan"
		else
			mode = "keep"
		end
		if mode == "keep" then
			legOrder = present
			local cap = acceptCap(level)
			local start = (player and (player.wx or player.x)) and player or leg.anchor
			for _, s in ipairs(list) do
				local k = key(s)
				if not leg.member[k] and joins(s, leg.anchor, level, cap, leg) then
					if isLate(s, level, cap) then legOrder[#legOrder + 1] = s
					else insertCheap(legOrder, s, (#legOrder >= 1) and 2 or 1, start) end
					leg.member[k] = true
				end
			end
			state.stats.keeps = state.stats.keeps + 1
		elseif mode == "replan" or mode == "deviate" then
			if mode == "deviate" and player and (player.wx or player.x) then
				-- re-anchor the rest of the leg where you are now
				leg.anchor = point(player)
				leg.minD = nil
			end
			local cap = acceptCap(level)
			local members = {}
			for _, s in ipairs(present) do members[#members + 1] = s end
			local seen = {}
			for _, s in ipairs(present) do seen[s] = true end
			for _, s in ipairs(list) do
				if not seen[s] and joins(s, leg.anchor, level, cap, leg) then members[#members + 1] = s end
			end
			legOrder = planLeg(player, leg.anchor, members, leg, classSet)
			state.stats.replans = state.stats.replans + 1
		end
	end
	if mode == "new" then
		leg, legOrder = newLeg(player, list, level, opts, classSet, byKey, offers)
		if leg then
			classSet = Route.ClassFirstStops(player, list)
			for _, s in ipairs(list) do s.classFirst = classSet[s] or nil end
		end
		state.leg = leg
		if not leg then legOrder = {} end
	end
	if leg then
		leg.keys, leg.member = {}, leg.member or {}
		for i, s in ipairs(legOrder) do leg.keys[i] = key(s); leg.member[key(s)] = true end
		leg.mode = mode
	end
	applyHearthTip(player, leg, legOrder, opts)
	local inLeg = {}
	for _, s in ipairs(legOrder) do inLeg[s] = true; s.inLeg = true end
	local rest = {}
	for _, s in ipairs(list) do if not inLeg[s] then rest[#rest + 1] = s end end
	local order = {}
	for _, s in ipairs(legOrder) do order[#order + 1] = s end
	for _, s in ipairs(restOrder(player, legOrder, rest, progressed or mode ~= "keep")) do order[#order + 1] = s end

	-- The picked quest still wins (1.10.0).
	local nSelect = 0
	local qid = selectedID()
	if qid and Route._selectLead then order, nSelect = Route._selectLead(order, qid, level) end
	Route._lastSelectCount = nSelect
	state.mode = mode
	return Route.Annotate(player, order)
end

function Legs.Mode() return state.mode end
function Legs.Stats() return state.stats or { legs = 0, replans = 0, keeps = 0 } end
