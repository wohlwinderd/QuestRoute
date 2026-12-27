-- QuestRoute: Resync.lua (1.17.0)
-- Three focused, isolated route-feel helpers on top of 1.16.2's core router:
--   1. CatchUpPark: parks reduced-XP quests (6+ levels below player) whose
--      detour exceeds 60s, protecting prereqs, turn-ins, class quests, and
--      the user's selected quest.
--   2. MidZoneSnap: on login/reload/zone entry, prefers already-started nearby
--      work in the current zone over dragging the player back to a distant intro.
--   3. ApplyHysteresis: sticky active-step guard so MOVE_REROUTE never whips
--      the arrow on marginal distance ties while walking.
local ADDON, ns = ...
local Resync = {}
ns.Resync = Resync

Resync.CATCHUP_LEVEL_GAP = 6      -- 6+ levels below player = reduced XP
Resync.CATCHUP_DETOUR_SECS = 60   -- park when detour > 60s
Resync.RUN_SPEED = 7              -- yd/s unmounted base run speed
Resync.HYSTERESIS_YD = 60         -- new step must beat previous active step by >=60 yd
Resync.MIDZONE_NEAR_YD = 250      -- nearby active work for mid-zone placement

local function db() return QuestRouteDB or {} end

local function stepKey(s)
	if not s then return nil end
	return tostring(s.questID or s.title or "") .. ":" .. tostring(s.stepType or "") .. ":" .. tostring(s.objIndex or 0)
end

local function dist(a, b)
	if ns.Route and ns.Route.Dist then return ns.Route.Dist(a, b) end
	if not (a and b and a.x and a.y and b.x and b.y) then return math.huge end
	local dx, dy = (a.x - b.x) * 1000, (a.y - b.y) * 1000
	return math.sqrt(dx * dx + dy * dy)
end

-- Build set of questIDs that are prerequisites of any quest currently in route.
local function prereqSet(route)
	local req = {}
	local F = ns.Forever
	if not (F and F.Quest) then return req end
	for _, s in ipairs(route or {}) do
		local qid = s.questID
		if qid then
			local fq = F.Quest(qid)
			if fq then
				for _, k in ipairs({ "p", "g" }) do
					local v = fq[k]
					if type(v) == "number" then
						req[math.abs(v)] = true
					elseif type(v) == "table" then
						for _, id in ipairs(v) do
							if type(id) == "number" then req[math.abs(id)] = true end
						end
					end
				end
			end
		end
	end
	return req
end

local function isClassQuest(s)
	if s.classFirst then return true end
	if s.questID and ns.Forever and ns.Forever.Quest then
		local fq = ns.Forever.Quest(s.questID)
		if fq and fq.c and fq.c ~= 0 then return true end
	end
	return false
end

-- Estimate detour seconds for visiting step s between prevPos and nextPos.
local function detourSecs(prevPos, s, nextPos)
	if not (prevPos and s and s.x and s.y) then return 0 end
	local d1 = dist(prevPos, s)
	if d1 >= 1e6 then return 0 end
	local detourYd
	if nextPos and nextPos.x and nextPos.y and prevPos.mapID == nextPos.mapID and prevPos.mapID == s.mapID then
		local direct = dist(prevPos, nextPos)
		local via = d1 + dist(s, nextPos)
		detourYd = math.max(0, via - direct)
	else
		detourYd = d1
	end
	return detourYd / Resync.RUN_SPEED
end

-- 1. Detour-based catch-up parking.
-- Returns (newRoute, parkedCount). Does not mutate input list.
function Resync.CatchUpPark(player, route, playerLevel)
	if not route or #route <= 1 then return route, 0 end
	if db().catchUpPark == false then return route, 0 end
	local lvl = playerLevel or (UnitLevel and UnitLevel("player")) or 0
	if lvl <= Resync.CATCHUP_LEVEL_GAP then return route, 0 end

	local prereqs = prereqSet(route)
	local active, parked = {}, {}
	local nParked = 0

	for i, s in ipairs(route) do
		local qLvl = s.level or s.questLevel
		if not qLvl and s.questID and ns.Forever and ns.Forever.Quest then
			local fq = ns.Forever.Quest(s.questID)
			qLvl = fq and fq.l
		end
		local reducedXP = (type(qLvl) == "number") and ((lvl - qLvl) >= Resync.CATCHUP_LEVEL_GAP)
		local protected = (s.stepType == "TURNIN")
			or s.selectFirst
			or isClassQuest(s)
			or (s.questID and prereqs[s.questID])
			or (s.parked ~= nil)

		local shouldPark = false
		if reducedXP and not protected then
			local prevPos = (i == 1) and player or route[i - 1]
			local nextPos = route[i + 1]
			if detourSecs(prevPos, s, nextPos) > Resync.CATCHUP_DETOUR_SECS then
				shouldPark = true
			end
		end

		if shouldPark then
			s.parked = "catchup"
			parked[#parked + 1] = s
			nParked = nParked + 1
		else
			active[#active + 1] = s
		end
	end

	if nParked == 0 then return route, 0 end
	for _, s in ipairs(parked) do active[#active + 1] = s end
	return active, nParked
end

-- 2. Mid-zone resync / placement.
-- When the player logs in, reloads, or enters a zone with already-active quest
-- progress nearby (DO / TURNIN within MIDZONE_NEAR_YD), prefer that local step
-- over a distant intro ACCEPT step. Never overrides selectFirst.
function Resync.MidZoneSnap(player, route)
	if not (player and route and #route >= 2) then return route, false end
	if db().midZoneResync == false then return route, false end
	local cur = route[1]
	if not cur or cur.selectFirst or cur.stepType ~= "ACCEPT" then return route, false end
	local curDist = dist(player, cur)
	if curDist <= Resync.MIDZONE_NEAR_YD then return route, false end

	local bestIdx, bestDist
	for i = 2, #route do
		local s = route[i]
		if not s.parked and (s.stepType == "DO" or s.stepType == "TURNIN") and s.mapID == player.mapID then
			local d = dist(player, s)
			if d <= Resync.MIDZONE_NEAR_YD and (not bestDist or d < bestDist) then
				bestIdx, bestDist = i, d
			end
		end
	end
	if not bestIdx then return route, false end

	local out = { route[bestIdx] }
	for i, s in ipairs(route) do
		if i ~= bestIdx then out[#out + 1] = s end
	end
	return out, true
end

-- 3. Sticky active-step hysteresis on live MOVE_REROUTE replans.
-- Keeps prevRoute[1] at index 1 if it is still unparked in newRoute and the new
-- top step doesn't beat it by at least HYSTERESIS_YD (unless selectFirst or
-- an immediate turn-in at the player's feet).
function Resync.ApplyHysteresis(player, prevRoute, newRoute)
	if not (player and prevRoute and prevRoute[1] and newRoute and #newRoute >= 2) then
		return newRoute, false
	end
	if db().antiThrash == false then return newRoute, false end

	local prevCur = prevRoute[1]
	local newCur = newRoute[1]
	if not newCur or newCur.selectFirst or prevCur.selectFirst then return newRoute, false end
	local pk = stepKey(prevCur)
	if pk == stepKey(newCur) then return newRoute, false end

	-- Find prevCur in newRoute
	local prevIdx
	for i = 2, #newRoute do
		local s = newRoute[i]
		if not s.parked and stepKey(s) == pk then
			prevIdx = i
			break
		end
	end
	if not prevIdx then return newRoute, false end

	local dPrev = dist(player, newRoute[prevIdx])
	local dNew = dist(player, newCur)
	-- Never hold back an immediate turn-in right at the player's feet
	if newCur.stepType == "TURNIN" and dNew <= 45 then return newRoute, false end
	-- Only switch if newCur is clearly closer by at least HYSTERESIS_YD
	if (dPrev - dNew) < Resync.HYSTERESIS_YD then
		local out = { newRoute[prevIdx] }
		for i, s in ipairs(newRoute) do
			if i ~= prevIdx then out[#out + 1] = s end
		end
		return out, true
	end
	return newRoute, false
end

-- 4. Stay in current zone & eliminate cross-zone zig-zag.
-- Keeps all steps physically in the player's current zone first (in their
-- optimized order), then batches any out-of-zone quest steps contiguously by
-- destination zone so the route never bounces Zone A -> Zone B -> Zone A.
-- Respects selectFirst (user-pinned quest) and keeps parked steps at the end.
local function stepPhysicalZone(s)
	if not s then return nil end
	local Data = ns.Data
	if s.mapID then
		return (Data and Data.ZoneOf and Data.ZoneOf(s.mapID)) or s.mapID
	end
	if s.zoneID then return s.zoneID end
	return nil
end

function Resync.ZoneStay(player, route)
	if not (player and route and #route >= 2) then return route, false end
	if db().zoneStay == false then return route, false end
	local Data = ns.Data
	local pz = player.zoneID or (player.mapID and Data and Data.ZoneOf and Data.ZoneOf(player.mapID)) or player.mapID
	if not pz then return route, false end
	-- Skip if player is reported on a world/continent map
	if pz == 946 or pz == 947 or pz == 1414 or pz == 1415 then return route, false end
	if Data and Data.GetMapInfo then
		local info = Data.GetMapInfo(pz)
		if type(info) == "table" and type(info.mapType) == "number" and info.mapType < 3 then
			return route, false
		end
	end

	local function isLocal(sz)
		if not sz then return true end
		if sz == pz then return true end
		if Data and Data.SameZone and Data.SameZone(sz, pz) then return true end
		return false
	end

	local pinned, localSteps, parked = {}, {}, {}
	local remoteOrder, remoteBuckets = {}, {}
	local hasRemote = false

	for _, s in ipairs(route) do
		if s.parked then
			parked[#parked + 1] = s
		elseif s.selectFirst then
			pinned[#pinned + 1] = s
		else
			local sz = stepPhysicalZone(s)
			if isLocal(sz) then
				localSteps[#localSteps + 1] = s
			else
				hasRemote = true
				local b = remoteBuckets[sz]
				if not b then
					b = {}
					remoteBuckets[sz] = b
					remoteOrder[#remoteOrder + 1] = sz
				end
				b[#b + 1] = s
			end
		end
	end

	if not hasRemote then return route, false end

	local out = {}
	for _, s in ipairs(pinned) do out[#out + 1] = s end
	for _, s in ipairs(localSteps) do out[#out + 1] = s end
	for _, zid in ipairs(remoteOrder) do
		for _, s in ipairs(remoteBuckets[zid]) do out[#out + 1] = s end
	end
	for _, s in ipairs(parked) do out[#out + 1] = s end

	local changed = false
	for i = 1, #out do
		if out[i] ~= route[i] then changed = true; break end
	end
	return out, changed
end

-- 5. Tracked (watched) quests first (1.17.1).
-- Steps of quests on the game's quest watch list lead the other steps, but only
-- inside their own part of the route:
--   * the explicitly selected quest (selectFirst) stays first;
--   * watched steps in the current zone lead the current-zone steps;
--   * out-of-zone steps stay after the current zone (ZoneStay); destination-zone
--     groups that hold a watched step come first, and watched steps lead inside
--     their group, so zones are never split (no zig-zag);
--   * parked steps stay at the end;
--   * Route.HonorPrereqs runs last so a quest never comes before its prerequisite.
-- Relative order is otherwise kept. The watch list is read once per call.
local watchedQuestSet
function Resync.WatchedQuestSet(route) return watchedQuestSet(route) end
watchedQuestSet = function(route)
	local set, n = {}, 0
	local O = ns.Objectives
	if O and O.WatchedSet and C_QuestLog and C_QuestLog.GetNumQuestWatches and C_QuestLog.GetQuestIDForQuestWatchIndex then
		local ok, s = pcall(O.WatchedSet)
		if ok and type(s) == "table" then
			for id in pairs(s) do set[id] = true; n = n + 1 end
		end
	elseif ns.Compat and ns.Compat.IsQuestWatched then
		-- no watch-list API: ask once per distinct quest on the route
		for _, s in ipairs(route) do
			local id = s.questID
			if id and set[id] == nil then
				local ok, w = pcall(ns.Compat.IsQuestWatched, id)
				set[id] = (ok and w) and true or false
				if set[id] then n = n + 1 end
			end
		end
	end
	return set, n
end

function Resync.WatchedFirst(player, route)
	if not (route and #route >= 2) then return route, false end
	if db().watchedFirst == false then return route, false end
	local watched, nWatched = watchedQuestSet(route)
	if nWatched == 0 then return route, false end
	local Data = ns.Data
	local pz
	if db().zoneStay ~= false and player then
		pz = player.zoneID or (player.mapID and Data and Data.ZoneOf and Data.ZoneOf(player.mapID)) or player.mapID
		if pz == 946 or pz == 947 or pz == 1414 or pz == 1415 then pz = nil end
		if pz and Data and Data.GetMapInfo then
			local info = Data.GetMapInfo(pz)
			if type(info) == "table" and type(info.mapType) == "number" and info.mapType < 3 then pz = nil end
		end
	end
	local function isLocal(s)
		if not pz then return true end
		local sz = stepPhysicalZone(s)
		if not sz or sz == pz then return true end
		if Data and Data.SameZone and Data.SameZone(sz, pz) then return true end
		return false
	end
	local function isWatched(s) return s.questID ~= nil and watched[s.questID] == true end

	local pinned, localW, localU, parked = {}, {}, {}, {}
	local groups, groupOf = {}, {}
	for _, s in ipairs(route) do
		if s.parked then
			parked[#parked + 1] = s
		elseif s.selectFirst then
			pinned[#pinned + 1] = s
		elseif isLocal(s) then
			if isWatched(s) then localW[#localW + 1] = s else localU[#localU + 1] = s end
		else
			local sz = stepPhysicalZone(s) or 0
			local g = groupOf[sz]
			if not g then g = { w = {}, u = {}, watched = false }; groupOf[sz] = g; groups[#groups + 1] = g end
			if isWatched(s) then g.w[#g.w + 1] = s; g.watched = true else g.u[#g.u + 1] = s end
		end
	end

	local out = {}
	local function add(list) for _, s in ipairs(list) do out[#out + 1] = s end end
	add(pinned); add(localW); add(localU)
	for _, g in ipairs(groups) do if g.watched then add(g.w); add(g.u) end end
	for _, g in ipairs(groups) do if not g.watched then add(g.w); add(g.u) end end
	add(parked)

	local changed = false
	for i = 1, #out do
		if out[i] ~= route[i] then changed = true; break end
	end
	if changed and ns.Route and ns.Route.HonorPrereqs then ns.Route.HonorPrereqs(out) end
	return out, changed
end

-- 6. Finish the batch before turning in (1.17.3, reworked in 1.17.4).
-- When a quest completes out in the field, its turn-in used to jump to the front
-- and send you back to the hub while other work in the zone was still open.
-- 1.17.3 moved such a turn-in behind the last open objective (DO), but:
--   * pick-ups (ACCEPT) did not count as open work, so a turn-in could sit in
--     front of, or between, pick-ups that belong to the same field batch;
--   * pick-ups standing at the turn-in hub (Freewind Post) were left where the
--     planner put them, so the route could visit the hub for a pick-up, leave
--     for a field objective, and come back to the same hub to turn in;
--   * the steps were not planned again, so an order built around the turn-in
--     stayed as it was.
-- 1.17.4: while open field work in your zone is left (objectives, and pick-ups
-- that are not at the turn-in hub), a ready turn-in in your zone that is not
-- right next to you waits, together with the pick-ups at its hub. The field work
-- is planned again from where you stand; then the hub batch (those pick-ups and
-- the turn-ins) follows, planned from the end of the field work, so the hub is
-- visited once, at the end.
-- When you are already at the hub (a ready turn-in within BATCH_NEAR_YD), the
-- hub batch comes first instead, kept together, and the field work follows.
-- A turn-in is not batched when:
--   * you selected that quest yourself (selectFirst),
--   * it is a class-first step (class quests lead, 1.7.13).
-- With no ready turn-in in your zone, or no open field work, nothing changes.
-- A turn-in that another step needs first is put back before that step by
-- HonorPrereqs. Steps outside your zone keep their places after your zone's
-- steps; parked steps stay at the bottom. Returns route, changed.
Resync.BATCH_NEAR_YD = 60
Resync.BATCH_HUB_YD = 120 -- pick-ups this close to a ready turn-in belong to its hub
Resync.BATCH_HUB_AREA_YD = 250 -- a ready turn-in this close: you are at its hub, hub steps may lead

local function batchNearHub(player, route)
	if not (player and (player.wx or player.x) and route and #route >= 2) then return route, false end
	if db().batchTurnIns == false then return route, false end
	local Data = ns.Data
	local pz = player.zoneID or (player.mapID and Data and Data.ZoneOf and Data.ZoneOf(player.mapID)) or player.mapID
	local function isLocal(s)
		if not pz then return true end
		local sz = stepPhysicalZone(s)
		if not sz or sz == pz then return true end
		if Data and Data.SameZone and Data.SameZone(sz, pz) then return true end
		return false
	end
	local lastDO
	for i, s in ipairs(route) do
		if not s.parked and s.stepType == "DO" and isLocal(s) then lastDO = i end
	end
	if not lastDO or lastDO < 2 then return route, false end
	local sel
	if ns.Select and ns.Select.GetQuestID then local ok, v = pcall(ns.Select.GetQuestID); if ok then sel = v end end
	local keep, deferred = {}, {}
	for i, s in ipairs(route) do
		local defer = false
		if i < lastDO and s.stepType == "TURNIN" and not s.parked and not s.selectFirst
			and not (sel and s.questID == sel) and isLocal(s)
			-- class-first steps keep their lead (1.7.13 rule)
			and not s.classFirst then
			-- a turn-in that another step needs first is put back just before that
			-- step by HonorPrereqs below (only as far forward as that step)
			local d = dist(player, s)
			if d > Resync.BATCH_NEAR_YD then defer = true end
		end
		if defer then deferred[#deferred + 1] = s else keep[#keep + 1] = s end
	end
	if #deferred == 0 then return route, false end
	local at
	for i, s in ipairs(keep) do
		if not s.parked and s.stepType == "DO" and isLocal(s) then at = i end
	end
	local out = {}
	for i, s in ipairs(keep) do
		out[#out + 1] = s
		if i == at then for _, t in ipairs(deferred) do out[#out + 1] = t end end
	end
	if ns.Route and ns.Route.HonorPrereqs then ns.Route.HonorPrereqs(out) end
	local changed = false
	for i = 1, #out do if out[i] ~= route[i] then changed = true; break end end
	return out, changed
end

function Resync.BatchTurnIns(player, route)
	if not (player and (player.wx or player.x) and route and #route >= 2) then return route, false end
	if db().batchTurnIns == false then return route, false end
	local Data = ns.Data
	local pz = player.zoneID or (player.mapID and Data and Data.ZoneOf and Data.ZoneOf(player.mapID)) or player.mapID
	local function isLocal(s)
		if not pz then return true end
		local sz = stepPhysicalZone(s)
		if not sz or sz == pz then return true end
		if Data and Data.SameZone and Data.SameZone(sz, pz) then return true end
		return false
	end
	local sel
	if ns.Select and ns.Select.GetQuestID then local ok, v = pcall(ns.Select.GetQuestID); if ok then sel = v end end
	local function batchableTurnIn(s)
		return not s.parked and not s.selectFirst and s.stepType == "TURNIN"
			and not (sel and s.questID == sel) and isLocal(s) and not s.classFirst
	end

	local hubTurns, atHub = {}, false
	for _, s in ipairs(route) do
		if batchableTurnIn(s) then
			hubTurns[#hubTurns + 1] = s
			if dist(player, s) <= Resync.BATCH_HUB_AREA_YD then atHub = true end
		end
	end
	if #hubTurns == 0 then return route, false end
	-- Near the hub (a ready turn-in within 250 yd): keep the 1.17.3 rule, which
	-- leaves a hub visit you are already on alone.
	if atHub then return batchNearHub(player, route) end

	local function hubPickup(s)
		if s.parked or s.selectFirst or s.stepType ~= "ACCEPT" or not isLocal(s) or s.classFirst then return false end
		for _, t in ipairs(hubTurns) do
			if dist(t, s) <= Resync.BATCH_HUB_YD then return true end
		end
		return false
	end
	local function isField(s)
		if s.parked or s.selectFirst or not isLocal(s) then return false end
		if s.stepType == "DO" then return true end
		if s.stepType == "ACCEPT" then return not hubPickup(s) end
		return false
	end

	local anyField = false
	for _, s in ipairs(route) do if isField(s) then anyField = true; break end end
	if not anyField then return route, false end

	local pinned, lead, field, hub, remote, parked = {}, {}, {}, {}, {}, {}
	local watched = watchedQuestSet(route)
	for _, s in ipairs(route) do
		if s.parked then
			parked[#parked + 1] = s
		elseif s.selectFirst then
			pinned[#pinned + 1] = s
		elseif batchableTurnIn(s) or hubPickup(s) then
			hub[#hub + 1] = s
		elseif isLocal(s) then
			if s.classFirst then lead[#lead + 1] = s else field[#field + 1] = s end
		else
			remote[#remote + 1] = s
		end
	end

	-- Keep the planner's own order inside each part (it already avoids crossings
	-- and keeps places together); only the parts are arranged. Tracked quests keep
	-- their lead inside the field part and inside the hub batch (1.17.1).
	local function watchedFirst(list)
		local w, u = {}, {}
		for _, s in ipairs(list) do
			if s.questID and watched[s.questID] then w[#w + 1] = s else u[#u + 1] = s end
		end
		for _, s in ipairs(u) do w[#w + 1] = s end
		return w
	end
	field, hub = watchedFirst(field), watchedFirst(hub)
	local planned = {}
	for _, s in ipairs(lead) do planned[#planned + 1] = s end
	if atHub then
		-- standing at the hub: finish everything there first, together
		for _, s in ipairs(hub) do planned[#planned + 1] = s end
		for _, s in ipairs(field) do planned[#planned + 1] = s end
	else
		-- field work first; the hub batch (pick-ups there + turn-ins) after it
		for _, s in ipairs(field) do planned[#planned + 1] = s end
		for _, s in ipairs(hub) do planned[#planned + 1] = s end
	end

	local out = {}
	local function add(list) for _, s in ipairs(list) do out[#out + 1] = s end end
	add(pinned); add(planned); add(remote); add(parked)
	if #out ~= #route then return route, false end
	if ns.Route and ns.Route.HonorPrereqs then ns.Route.HonorPrereqs(out) end
	local changed = false
	for i = 1, #out do if out[i] ~= route[i] then changed = true; break end end
	return out, changed
end
