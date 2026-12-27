-- QuestRoute: Route.lua
-- Finishes the town / quest hub you stand in first (turn-ins and pick-ups), then
-- orders located stops easiest to hardest, loosened into level bands, then builds
-- an efficient path inside each band: cluster nearby stops, nearest-neighbour
-- from where you are, and a 2-opt pass to cut crossing legs. Ready turn-ins
-- that you are already near can slot in. The order stays stable so a few yards
-- of movement does not reshuffle the list.
local ADDON, ns = ...
local Route = {}
ns.Route = Route

local sqrt, huge = math.sqrt, math.huge

-- Rough yards per 1.0 of map-normalized space, used only when world coordinates are unavailable.
local MAP_SCALE = 1000
local SAME_CONTINENT_UNKNOWN = 3000
local OTHER_CONTINENT = 50000
local TOWN_YD = 60
-- Quests within this many levels of each other form a band (and everything at or
-- below the player's level is one band). Tunable via QuestRouteDB.routeBand.
local SIMILAR_LEVELS = 2
-- Ready turn-ins within this many yards of where we are can jump the queue.
local TURNIN_SLOT_YD = 150
-- Keep a previous route unless a new one is at least this much shorter.
local STICKY_YD = 40

-- Distance in yards between two points. Second return = true if it is an estimate.
function Route.Dist(a, b)
	if not a or not b then return 0, true end
	if a.wx and b.wx and a.inst and a.inst == b.inst then
		local dx, dy = a.wx - b.wx, a.wy - b.wy
		return sqrt(dx * dx + dy * dy), false
	end
	if a.mapID and a.mapID == b.mapID and a.x and b.x then
		local w, h = ns.Data.MapSize(a.mapID)
		local dx, dy = (a.x - b.x) * (w or MAP_SCALE), (a.y - b.y) * (h or MAP_SCALE)
		return sqrt(dx * dx + dy * dy), true
	end
	if a.contMap and a.contMap == b.contMap then return SAME_CONTINENT_UNKNOWN, true end
	return OTHER_CONTINENT, true
end
local dist = Route.Dist
Route.OTHER_CONTINENT = OTHER_CONTINENT
Route.SIMILAR_LEVELS = SIMILAR_LEVELS
Route.TURNIN_SLOT_YD = TURNIN_SLOT_YD
Route.TOWN_YD = TOWN_YD

function Route.BandWidth()
	local n = QuestRouteDB and tonumber(QuestRouteDB.routeBand)
	if n and n >= 0 and n <= 10 then return math.floor(n) end
	return SIMILAR_LEVELS
end

local function qLevel(s)
	if s and s.level and s.level > 0 then return s.level end
	return (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
end

local function located(s)
	return s and ((s.wx and s.wy) or (s.mapID and s.x and s.y))
end

local STEP_RANK = { TURNIN = 0, DO = 1, ACCEPT = 2 }

local function stopKey(s)
	if ns.Steps and ns.Steps.Key then return ns.Steps.Key(s) end
	return (s.stepType or "DO") .. ":" .. tostring(s.questID or s.title or "?")
end

local function prevId(s)
	if not s then return nil end
	if s.prevQuest and s.prevQuest ~= 0 then
		local n = tonumber(s.prevQuest)
		if n then return n < 0 and -n or n end
	end
	if s.questID and ns.QuestDB and ns.QuestDB.Prev then
		return ns.QuestDB.Prev(s.questID)
	end
	return nil
end

-- Keep stops that share a spot together: after stop i, pull up any later stop in the same
-- zone within TOWN_YD.
function Route.TownPass(order)
	local i = 1
	while i <= #order do
		local a = order[i]
		local pulled = {}
		for j = #order, i + 2, -1 do
			local b = order[j]
			if b and a and ((not a.zoneID and not b.zoneID) or b.zoneID == a.zoneID) and dist(a, b) <= TOWN_YD then
				table.remove(order, j)
				table.insert(pulled, 1, b)
			end
		end
		for k, b in ipairs(pulled) do
			table.insert(order, i + k, b)
		end
		i = i + 1
	end
	return order
end

local function absDiff(a, b) return a > b and (a - b) or (b - a) end

-- Better candidate: closer, then lower level, then turn-in before do/accept, then quest id.
local function better(a, b, cur)
	if not b then return true end
	if not a then return false end
	local da = cur and dist(cur, a) or 0
	local db_ = cur and dist(cur, b) or 0
	if absDiff(da, db_) > 0.5 then return da < db_ end
	local la, lb = qLevel(a), qLevel(b)
	if la ~= lb then return la < lb end
	local ra, rb = STEP_RANK[a.stepType] or 9, STEP_RANK[b.stepType] or 9
	if ra ~= rb then return ra < rb end
	return (a.questID or 0) < (b.questID or 0)
end

function Route.TourLength(start, order)
	local total, prev = 0, start
	for _, s in ipairs(order) do
		if located(s) then
			local d = (prev and (prev.wx or prev.x)) and dist(prev, s) or 0
			if d >= OTHER_CONTINENT then d = 0 end
			total = total + d
			prev = s
		end
	end
	return total
end

-- Group stops that sit at the same hub (same zone, within radius) into clusters.
function Route.Cluster(stops, radius)
	radius = radius or TOWN_YD
	local n, assigned, clusters = #stops, {}, {}
	for i = 1, n do
		if not assigned[i] then
			local members = { stops[i] }
			assigned[i] = true
			local changed = true
			while changed do
				changed = false
				for j = 1, n do
					if not assigned[j] then
						local b = stops[j]
						for _, a in ipairs(members) do
							if (not a.zoneID or not b.zoneID or a.zoneID == b.zoneID) and dist(a, b) <= radius then
								members[#members + 1] = b
								assigned[j] = true
								changed = true
								break
							end
						end
					end
				end
			end
			local wx, wy, inst, nx, ny, nxy = 0, 0, members[1].inst, 0, 0, 0
			local nw = 0
			for _, m in ipairs(members) do
				if m.wx and m.wy then wx, wy, nw = wx + m.wx, wy + m.wy, nw + 1 end
				if m.x and m.y then nx, ny, nxy = nx + m.x, ny + m.y, nxy + 1 end
			end
			table.sort(members, function(a, b)
				local ra, rb = STEP_RANK[a.stepType] or 9, STEP_RANK[b.stepType] or 9
				if ra ~= rb then return ra < rb end
				local la, lb = qLevel(a), qLevel(b)
				if la ~= lb then return la < lb end
				return (a.questID or 0) < (b.questID or 0)
			end)
			local c = {
				members = members,
				cluster = true,
				mapID = members[1].mapID,
				zoneID = members[1].zoneID,
				contMap = members[1].contMap,
				inst = inst,
				level = qLevel(members[1]),
				stepType = members[1].stepType,
				questID = members[1].questID,
			}
			if nw > 0 then c.wx, c.wy = wx / nw, wy / nw end
			if nxy > 0 then c.x, c.y = nx / nxy, ny / nxy end
			clusters[#clusters + 1] = c
		end
	end
	return clusters
end

local function prereqPending(s, used, pool)
	local pre = prevId(s)
	if not pre then return false end
	for _, other in ipairs(pool) do
		if other ~= s and not used[other] then
			if other.cluster then
				for _, m in ipairs(other.members) do
					if m.questID == pre then return true end
				end
			elseif other.questID == pre then
				return true
			end
		end
	end
	return false
end

-- Open-tour 2-opt. start is fixed (the player, or the last stop of the previous band).
function Route.TwoOpt(start, order)
	local n = #order
	if n < 3 then return order end
	local improved, guard = true, 0
	while improved and guard < 24 do
		improved = false
		guard = guard + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				local prev = (i == 1) and start or order[i - 1]
				local a, b = order[i], order[j]
				local nxt = order[j + 1]
				local before = dist(prev, a) + (nxt and dist(b, nxt) or 0)
				local after = dist(prev, b) + (nxt and dist(a, nxt) or 0)
				if after + 0.5 < before then
					local l, r = i, j
					while l < r do
						order[l], order[r] = order[r], order[l]
						l, r = l + 1, r - 1
					end
					improved = true
				end
			end
		end
	end
	return order
end

-- Classic nearest-neighbour open tour (no 2-opt). Used by Build and by tests as a baseline.
function Route.NearestNeighbor(start, stops)
	local used, order, cur = {}, {}, start
	for _ = 1, #stops do
		local pick
		for _, s in ipairs(stops) do
			if not used[s] and not prereqPending(s, used, stops) then
				if better(s, pick, cur) then pick = s end
			end
		end
		if not pick then
			for _, s in ipairs(stops) do if not used[s] then pick = s; break end end
		end
		if not pick then break end
		used[pick] = true
		order[#order + 1] = pick
		if located(pick) then cur = pick end
	end
	return order
end

-- If B lists A as a prerequisite and A is later in the order, move A in front of B.
function Route.HonorPrereqs(order)
	local guard = 0
	local i = 1
	while i <= #order and guard < (#order * #order + 4) do
		guard = guard + 1
		local pre = prevId(order[i])
		if pre then
			local j
			for k = i + 1, #order do
				if order[k].questID == pre then j = k; break end
			end
			if j then
				local p = table.remove(order, j)
				table.insert(order, i, p)
				-- re-check this slot (now the prereq)
			else
				i = i + 1
			end
		else
			i = i + 1
		end
	end
	return order
end

-- Split stops into bands: everything at or below firstCeiling (the difficulty
-- target when called from Build) is one band; then, if midCeiling is higher
-- (the actual player level under Relaxed/Normal), quests at or below the
-- player; then groups of `width` recommended levels (default 2), lowest first.
-- A 4th argument is optional: existing callers of Bands(stops, playerLevel, width)
-- keep the original two-step split.
function Route.Bands(stops, playerLevel, width, midCeiling)
	width = width or Route.BandWidth()
	local remaining = {}
	for i, s in ipairs(stops) do remaining[i] = s end
	local bands = {}
	local function takeUpTo(ceiling)
		if not ceiling or ceiling <= 0 then return end
		local band, rest = {}, {}
		for _, s in ipairs(remaining) do
			if qLevel(s) <= ceiling then band[#band + 1] = s else rest[#rest + 1] = s end
		end
		if #band > 0 then bands[#bands + 1] = band end
		remaining = rest
	end
	takeUpTo(playerLevel)
	if midCeiling and midCeiling > (playerLevel or 0) then
		takeUpTo(midCeiling)
	end
	while #remaining > 0 do
		local minL = huge
		for _, s in ipairs(remaining) do
			local l = qLevel(s)
			if l < minL then minL = l end
		end
		local band, rest = {}, {}
		for _, s in ipairs(remaining) do
			if qLevel(s) <= minL + width then band[#band + 1] = s else rest[#rest + 1] = s end
		end
		bands[#bands + 1] = band
		remaining = rest
	end
	return bands
end

local function copyOrder(src)
	local t = {}
	for i, s in ipairs(src) do t[i] = s end
	return t
end

local function tourBand(start, band)
	local withLoc, noLoc = {}, {}
	for _, s in ipairs(band) do
		if located(s) then withLoc[#withLoc + 1] = s else noLoc[#noLoc + 1] = s end
	end
	-- Tour the real points (not cluster centroids) so 2-opt can only shorten
	-- the path relative to nearest-neighbour. Then pull hub-mates together.
	local walked = Route.NearestNeighbor(start, withLoc)
	if start and (start.wx or start.x) and #walked >= 3 then
		Route.TwoOpt(start, walked)
	end
	local grouped = copyOrder(walked)
	if #grouped >= 2 then
		Route.TownPass(grouped)
		if start and (start.wx or start.x) and #grouped >= 3 then
			Route.TwoOpt(start, grouped)
		end
		if Route.TourLength(start, grouped) <= Route.TourLength(start, walked) + 0.5 then
			walked = grouped
		end
	end
	local order = walked
	table.sort(noLoc, function(a, b)
		if a.distOnly and b.distOnly then return a.distOnly < b.distOnly end
		if a.distOnly or b.distOnly then return a.distOnly ~= nil end
		return (a.title or "") < (b.title or "")
	end)
	for _, s in ipairs(noLoc) do order[#order + 1] = s end
	Route.HonorPrereqs(order)
	return order
end

---------------------------------------------------------------------------
-- Town / quest-hub first (1.7.7). When you stand in a town, village or camp with
-- turn-ins or pick-ups around you, finish all of them before the route sends you
-- into the field. A hub is every turn-in, pick-up or talk-only step within HUB_YD of
-- you, plus any more of those chained within HUB_LINK_YD of one already in it (never
-- further than HUB_MAX_YD from you). Everything else keeps the easiest-first bands.
---------------------------------------------------------------------------
local HUB_YD, HUB_LINK_YD, HUB_MAX_YD = 120, 80, 250
Route.HUB_YD, Route.HUB_LINK_YD, Route.HUB_MAX_YD = HUB_YD, HUB_LINK_YD, HUB_MAX_YD

local function sameZone(a, b)
	if not a.zoneID or not b.zoneID then return true end
	if a.zoneID == b.zoneID then return true end
	return ns.Data and ns.Data.SameZone and ns.Data.SameZone(a.zoneID, b.zoneID) or false
end

local function hubKind(s)
	if s.stepType == "TURNIN" or s.stepType == "ACCEPT" then return true end
	if s.stepType == "DO" and ns.XP and ns.XP.IsTalkOnly and ns.XP.IsTalkOnly(s) then return true end
	return false
end

function Route.HubStops(player, stops)
	local hub, inHub = {}, {}
	if not (player and (player.wx or player.x)) then return hub end
	if QuestRouteDB and QuestRouteDB.hubFirst == false then return hub end
	local cand = {}
	local lvl = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
	local acceptCap = lvl
	if ns.Zones and ns.Zones.BandCutoff then
		local cut = ns.Zones.BandCutoff(lvl)
		if cut and cut > acceptCap then acceptCap = cut end
	end
	for _, s in ipairs(stops) do
		if located(s) and hubKind(s) and sameZone(player, s) then
			-- Above-level pick-ups stay out of the hub: Relaxed/Normal must not
			-- lead with a harder accept just because you are standing in town.
			-- (Challenging allows accepts up to the target, player+1.)
			-- Ready turn-ins and talk steps are still finished while you are here.
			if s.stepType == "ACCEPT" and qLevel(s) > acceptCap then
				-- skip
			else
				local d = dist(player, s)
				if d <= HUB_MAX_YD then cand[#cand + 1] = { s = s, d = d } end
			end
		end
	end
	for _, c in ipairs(cand) do
		if c.d <= HUB_YD then hub[#hub + 1] = c.s; inHub[c.s] = true end
	end
	if #hub == 0 then return hub end
	local grew = true
	while grew do
		grew = false
		for _, c in ipairs(cand) do
			if not inHub[c.s] then
				for _, m in ipairs(hub) do
					if dist(m, c.s) <= HUB_LINK_YD then
						hub[#hub + 1] = c.s; inHub[c.s] = true; grew = true
						break
					end
				end
			end
		end
	end
	-- A pick-up whose prerequisite is still out in the field waits for it.
	local pending = {}
	for _, s in ipairs(stops) do
		if not inHub[s] and s.questID then pending[s.questID] = true end
	end
	local changed = true
	while changed do
		changed = false
		for i = #hub, 1, -1 do
			local pre = prevId(hub[i])
			if pre and pending[pre] then
				local s = table.remove(hub, i)
				inHub[s] = nil
				if s.questID then pending[s.questID] = true end
				changed = true
			end
		end
	end
	return hub, inHub
end

---------------------------------------------------------------------------
-- Class quests first (1.7.13). A step of a quest for your class leads the route when
-- it is in the zone you are in and you can do it: already in your log, or a pick-up
-- you meet the level for (and whose prerequisites are done). It never pulls you out of
-- the zone, and in a town it only goes first among the town's own steps.
---------------------------------------------------------------------------
local function strictSameZone(player, s)
	if not (player and player.zoneID and s.zoneID) then return false end
	if player.zoneID == s.zoneID then return true end
	return ns.Data and ns.Data.SameZone and ns.Data.SameZone(player.zoneID, s.zoneID) or false
end

function Route.IsClassFirst(player, s, playerLevel)
	if not (s and s.questID and s.questID > 0 and located(s)) then return false end
	local DB = ns.QuestDB
	if not (DB and DB.IsMyClassQuest and DB.IsMyClassQuest(s.questID, s.header)) then return false end
	if not strictSameZone(player, s) then return false end
	if s.stepType == "ACCEPT" then
		local minL = DB.MinLevel and DB.MinLevel(s.questID)
		if minL and minL > (playerLevel or 0) then return false end
		if DB.Completed and DB.Completed(s.questID) then return false end
		if DB.PrereqsMet and not DB.PrereqsMet(s.questID) then return false end
	end
	if ns.Steps and ns.Steps.IsSkipped and ns.Steps.IsSkipped(s) then return false end
	-- 1.15.2: class quests above your level never lead (Brutal Armor, level 30, at 21).
	if qLevel(s) > (playerLevel or 0) + 2 then return false end
	return true
end

function Route.ClassFirstStops(player, stops)
	local set, n = {}, 0
	if QuestRouteDB and QuestRouteDB.classFirst == false then return set, 0 end
	if not (player and player.zoneID and (player.wx or player.x)) then return set, 0 end
	local lvl = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
	for _, s in ipairs(stops) do
		if Route.IsClassFirst(player, s, lvl) then set[s] = true; n = n + 1 end
	end
	return set, n
end

-- Class steps to the front, everything else in the same relative order; then chains.
local function classLead(order, set)
	local a, b = {}, {}
	for _, s in ipairs(order) do if set[s] then a[#a + 1] = s else b[#b + 1] = s end end
	for _, s in ipairs(b) do a[#a + 1] = s end
	Route.HonorPrereqs(a)
	for i = 1, #a do order[i] = a[i] end
	return order
end
Route._classLead = classLead

-- Selected-quest first (1.10.0). The player's picked quest (quest log, tracker,
-- Questie tracker, or super-track) leads the route, including out of the zone.
-- Class and level rules still apply; HonorPrereqs still runs so a missing
-- prerequisite in the list stays in front.
local function selectLead(order, qid, playerLevel)
	if not qid then return order, 0 end
	local best, bestRank
	for i, s in ipairs(order) do
		s.selectFirst = nil
		if s.questID == qid and ns.Select and ns.Select.IsEligible and ns.Select.IsEligible(s, playerLevel) then
			local rank = (s.stepType == "TURNIN" and 1) or (s.stepType == "DO" and 2) or 3
			if not best or rank < bestRank then best, bestRank = i, rank end
		end
	end
	if not best then return order, 0 end
	local s = table.remove(order, best)
	s.selectFirst = true
	table.insert(order, 1, s)
	Route.HonorPrereqs(order)
	return order, 1
end
Route._selectLead = selectLead

-- player may be nil (loading screen, instance). stops = located (and optional
-- no-location) stops. prevOrder, if given, is the last computed route; used
-- only to keep the list stable.
function Route.Build(player, stops, prevOrder)
	local order = {}
	if #stops == 0 then return order end

	local byKey = {}
	for _, s in ipairs(stops) do byKey[stopKey(s)] = s end

	local cur = (player and (player.wx or player.x)) and player or nil
	local taken = {}

	local classSet, nClass = Route.ClassFirstStops(player, stops)
	for _, s in ipairs(stops) do s.classFirst = classSet[s] or nil end
	for _, s in ipairs(stops) do s.selectFirst = nil end

	-- Hub first: tour the nearby turn-ins / pick-ups (turn-ins before pick-ups at the same NPC).
	local hub, inHub = Route.HubStops(player, stops)
	inHub = inHub or {}
	local nHub = #hub
	if nHub > 0 then
		local hubOrder = Route.NearestNeighbor(cur, hub)
		if #hubOrder >= 3 then Route.TwoOpt(cur, hubOrder) end
		Route.TownPass(hubOrder)
		Route.HonorPrereqs(hubOrder)
		if nClass > 0 then classLead(hubOrder, classSet) end
		for _, s in ipairs(hubOrder) do
			taken[s] = true
			order[#order + 1] = s
			cur = s
		end
		local rest = {}
		for _, s in ipairs(stops) do if not inHub[s] then rest[#rest + 1] = s end end
		stops = rest
	end

	-- Class steps out in this zone come next, before the easiest-first bands.
	if nClass > 0 then
		local lead, rest = {}, {}
		for _, s in ipairs(stops) do if classSet[s] then lead[#lead + 1] = s else rest[#rest + 1] = s end end
		if #lead > 0 then
			local part = Route.NearestNeighbor(cur, lead)
			if #part >= 3 then Route.TwoOpt(cur, part) end
			for _, s in ipairs(part) do
				taken[s] = true
				order[#order + 1] = s
				cur = s
			end
			stops = rest
		end
	end

	local playerLevel = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
	-- 1.12.0 / 1.12.4: first band is quests at or below the difficulty target
	-- (Relaxed = player-3). Then quests at or below the player, so an above-level
	-- quest (e.g. a 25 at level 24 Relaxed) cannot lead when a 24 or easier remains.
	-- Selected-quest-first and class-first still run after this and still win.
	local bandLevel = playerLevel
	if ns.Zones and ns.Zones.BandCutoff then
		bandLevel = ns.Zones.BandCutoff(playerLevel) or playerLevel
	end
	local bands = Route.Bands(stops, bandLevel, Route.BandWidth(), playerLevel)
	for _, band in ipairs(bands) do
		-- Steal ready turn-ins from later bands when we are already standing next to them.
		if cur then
			for bi = 1, #bands do
				local other = bands[bi]
				if other ~= band then
					local k = 1
					while k <= #other do
						local s = other[k]
						if not taken[s] and s.stepType == "TURNIN" and located(s) and dist(cur, s) <= TURNIN_SLOT_YD then
							table.remove(other, k)
							band[#band + 1] = s
						else
							k = k + 1
						end
					end
				end
			end
		end
		local leftover = {}
		for _, s in ipairs(band) do
			if not taken[s] then leftover[#leftover + 1] = s end
		end
		if #leftover > 0 then
			local part = tourBand(cur, leftover)
			for _, s in ipairs(part) do
				if not taken[s] then
					taken[s] = true
					order[#order + 1] = s
					if located(s) then cur = s end
				end
			end
		end
	end
	-- Anything missed (shouldn't happen) goes on the end.
	for _, s in ipairs(stops) do
		if not taken[s] then
			order[#order + 1] = s
			taken[s] = true
		end
	end

	-- Prerequisites inside the field part only (the hub part was ordered on its own).
	if nHub > 0 then
		local tail = {}
		for i = nHub + 1, #order do tail[#tail + 1] = order[i] end
		Route.HonorPrereqs(tail)
		for i, s in ipairs(tail) do order[nHub + i] = s end
	else
		Route.HonorPrereqs(order)
	end

	-- Keep the previous order when the new tour is not clearly shorter, as long as it
	-- still starts with the same hub stops.
	if prevOrder and #prevOrder == #order then
		local remapped, ok, seen = {}, true, {}
		for i, s in ipairs(prevOrder) do
			local now = byKey[stopKey(s)]
			if not now or seen[now] then ok = false; break end
			seen[now] = true
			remapped[i] = now
		end
		if ok and (nHub > 0 or nClass > 0) then
			-- same lead: hub class steps, other hub steps, then class steps in the field
			local function rank(s)
				if inHub[s] then return classSet[s] and 1 or 2 end
				return classSet[s] and 3 or 4
			end
			for i = 1, #order do
				if rank(remapped[i]) ~= rank(order[i]) then ok = false; break end
			end
		end
		if ok then
			local start = (player and (player.wx or player.x)) and player or nil
			local oldLen = Route.TourLength(start, remapped)
			local newLen = Route.TourLength(start, order)
			if newLen + 0.5 >= oldLen - STICKY_YD then
				order = remapped
			end
		end
	end

	-- Selected quest (1.10.0): after hub, class-first and sticky order, the picked
	-- quest still wins, including when it is out of the zone.
	local nSelect = 0
	if ns.Select and ns.Select.GetQuestID then
		local qid = ns.Select.GetQuestID()
		if qid then
			local lvl = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
			order, nSelect = selectLead(order, qid, lvl)
		end
	end
	Route._lastSelectCount = nSelect
	return Route.Annotate(player, order)
end

-- Leg distances, cumulative distance and travel suggestions for a finished
-- order (shared by Route.Build and Legs.Build). Returns order, total yards.
function Route.Annotate(player, order)
	local prev, total, hearthUsed = player, 0, false
	for _, s in ipairs(order) do
		local d = (prev and located(s) and (prev.wx or prev.x)) and dist(prev, s) or 0
		s.newContinent, s.travel = nil, nil
		if d >= OTHER_CONTINENT then
			s.newContinent, d = true, 0 -- boat/zeppelin/flight: not counted in yards
		end
		total = total + d
		s.leg, s.cum = d, total
		s.legSecs = 0
		if ns.Travel and prev and (prev.wx or prev.x) and located(s) then
			local okSug, sug = pcall(ns.Travel.Suggest, prev, s, { hearthUsed = hearthUsed })
			if okSug and type(sug) == "table" then
				s.legSecs = sug.secs or 0
				if sug.mode ~= "walk" then s.travel = sug end
				if sug.mode == "hearth" then hearthUsed = true end
			end
		end
		if located(s) then prev = s end
	end
	return order, total
end

---------------------------------------------------------------------------
-- 1.18.0: batch order. Do every objective in the log first, then turn everything in,
-- then pick up the next quests, then repeat. This is the last word on order (it runs
-- after Legs, Settle and Resync), so nothing re-slots a turn-in the moment its quest
-- finishes. Inside each phase the planner's own nearest-first order is kept.
--   0 the quest you picked   1 objectives   2 turn-ins   3 pick-ups   4 parked
-- Steps in your own zone come before steps in other zones, phase by phase.
---------------------------------------------------------------------------
function Route.Batch(player, order)
	if type(order) ~= "table" or #order < 2 then return order, false end
	local zone = player and player.zoneID
	local buckets = {}
	for _, s in ipairs(order) do
		local ph
		if s.selectFirst then ph = 0
		elseif s.parked then ph = 4
		elseif s.stepType == "TURNIN" then ph = 2
		elseif s.stepType == "ACCEPT" then ph = 3
		else ph = 1 end
		local away = (ph >= 1 and ph <= 3 and zone and s.zoneID and s.zoneID ~= zone) and 1 or 0
		local k = ph * 2 + away
		buckets[k] = buckets[k] or {}
		table.insert(buckets[k], s)
	end
	local out, changed = {}, false
	for k = 0, 9 do
		for _, s in ipairs(buckets[k] or {}) do out[#out + 1] = s end
	end
	for i, s in ipairs(out) do if order[i] ~= s then changed = true; break end end
	return out, changed
end

---------------------------------------------------------------------------
-- 1.15.2: final ordering pass (both planners), applied once per recompute.
--   * Red (way over level) in-log DO / ACCEPT steps are parked at the bottom.
--   * Item-collection quests with no drop source in the data ("gather separately")
--     are parked too.
--   * Class quests above your level, and class lead-ins handed on to a much harder
--     class quest at the same NPC, don't lead (and class-first ignores them).
--   * A ready turn-in in your zone near you or at the same hub as another turn-in
--     goes before starting a new objective.
--   * The quest you selected yourself always stays first.
---------------------------------------------------------------------------
local function stepColour(s, level)
	if s.colour and s.stepType ~= "ACCEPT" then return s.colour end
	if ns.XP and ns.XP.Colour then return ns.XP.Colour(qLevel(s), level, s.questID) end
	return "yellow"
end

local function isClassStep(s)
	local DB = ns.QuestDB
	return s.questID and s.questID > 0 and DB and DB.IsMyClassQuest and DB.IsMyClassQuest(s.questID, s.header) or false
end

function Route.ParkReason(s, level)
	if not s or not s.questID then return nil end
	local F = ns.Forever
	if s.stepType ~= "TURNIN" and stepColour(s, level) == "red" then return "red" end
	if s.stepType == "DO" and F and F.UnsourcedItems and F.UnsourcedItems(s.questID) then return "gather" end
	if isClassStep(s) then
		if qLevel(s) > level + 2 then return "class" end
		if s.stepType == "ACCEPT" and F and F.HandoffLevel then
			local h = F.HandoffLevel(s.questID)
			if h and h >= level + 5 then return "class" end
		end
	end
	return nil
end

-- 1.16.2: order the kept steps nearest-first, then take the crossings out. Steps within
-- CLUSTER_YD of each other (linked) are one place. Start at the step nearest you, finish a
-- place before leaving it, then go to the nearest remaining place. Among steps about equally
-- near, a turn-in comes before an objective and an objective before a pick-up. A local search
-- (reverse a stretch, move or swap steps) then takes out the crossings in the lines the map
-- draws from you through the next steps; where it cannot, a step-by-step search builds a walk
-- that never draws a line over an earlier one. Every change keeps a quest's pick-up, objective
-- and turn-in in that order, keeps each place in one piece, and keeps the first step close to
-- the nearest (a little farther only when that is the only way to avoid a crossing, and never
-- past 250 yd while something is within 100 yd, or past 400 yd while something is within 250 yd).
-- Steps with no position stay at the end.
local CLUSTER_YD = 300
local TIE_YD = 25
local TWO_OPT_GAIN_YD = 8
local TWO_OPT_MAX = 70
local FIRST_SLACK_YD = 60
local FIRST_SLACK_FRAC = 0.15
local CROSS_WINDOW = 12
local NEAR_FREE_YD = 250
local NOW_LIMIT_YD = 400
local SEARCH_ALL_MAX = 24
local SEARCH_BUDGET = 1500
local CONSTRUCT_NODES = 4000
local SEARCH_RESTARTS = 30
local CROSS_MIN_YD = 25
local STEP_ORDER = { ACCEPT = 0, DO = 1, TURNIN = 2 }
local function segmentsCross(ax, ay, bx, by, cx, cy, dx, dy)
	local lab = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	local lcd = math.sqrt((dx - cx) ^ 2 + (dy - cy) ^ 2)
	if lab <= CROSS_MIN_YD or lcd <= CROSS_MIN_YD then return false end
	local o1 = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
	local o2 = (bx - ax) * (dy - ay) - (by - ay) * (dx - ax)
	local o3 = (dx - cx) * (ay - cy) - (dy - cy) * (ax - cx)
	local o4 = (dx - cx) * (by - cy) - (dy - cy) * (bx - cx)
	return o1 * o2 < 0 and o3 * o4 < 0 and math.abs(o1) / lab > CROSS_MIN_YD and math.abs(o2) / lab > CROSS_MIN_YD
		and math.abs(o3) / lcd > CROSS_MIN_YD and math.abs(o4) / lcd > CROSS_MIN_YD
end

local function nearestFirst(player, keep)
	local pts, rest = {}, {}
	for _, s in ipairs(keep) do
		if located(s) then pts[#pts + 1] = s else rest[#rest + 1] = s end
	end
	local n = #pts
	if n < 2 or n > 120 then return keep end
	local D = {}
	for i = 0, n do D[i] = {}; D[i][i] = 0 end
	local hasPlayer = player and (player.wx or player.x) and true or false
	if hasPlayer then
		for i = 1, n do
			local d = dist(player, pts[i])
			D[0][i] = d; D[i][0] = d
		end
	end
	for i = 1, n do
		for j = i + 1, n do
			local d = dist(pts[i], pts[j])
			D[i][j] = d; D[j][i] = d
		end
	end
	local root = {}
	for i = 1, n do root[i] = i end
	local function find(i) while root[i] ~= i do root[i] = root[root[i]]; i = root[i] end return i end
	for i = 1, n do
		for j = i + 1, n do
			if D[i][j] <= CLUSTER_YD then root[find(i)] = find(j) end
		end
	end
	local cluster, left = {}, {}
	for i = 1, n do local r = find(i); cluster[i] = r; left[r] = (left[r] or 0) + 1 end
	-- must-come-before lists: a quest's pick-up, then its objective, then its turn-in; and
	-- every step of a prerequisite quest before a step of the quest that needs it.
	local preds = {}
	for i = 1, n do
		local si = pts[i]
		local list = {}
		local pre = prevId(si)
		for j = 1, n do
			local sj = pts[j]
			if j ~= i and si.questID and sj.questID then
				if sj.questID == si.questID then
					local oi, oj = STEP_ORDER[si.stepType], STEP_ORDER[sj.stepType]
					if oi and oj and oj < oi then list[#list + 1] = j end
				elseif pre and sj.questID == pre then
					list[#list + 1] = j
				end
			end
		end
		preds[i] = list
	end
	local used = {}
	local function ready(i)
		for _, j in ipairs(preds[i]) do if not used[j] then return false end end
		return true
	end
	local from = hasPlayer and 0 or 1
	local path, cur = {}, nil
	for _ = 1, n do
		local function pick(inCluster, needReady)
			local cand, bestD = {}, nil
			for i = 1, n do
				if not used[i] and (not inCluster or cluster[i] == cur) and (not needReady or ready(i)) then
					local d = D[from][i]
					cand[#cand + 1] = { i, d }
					if not bestD or d < bestD then bestD = d end
				end
			end
			local best
			for _, c in ipairs(cand) do
				if c[2] <= bestD + TIE_YD then
					local rank = STEP_RANK[pts[c[1]].stepType] or 1
					if not best or rank < best[3] or (rank == best[3] and c[2] < best[2]) then best = { c[1], c[2], rank } end
				end
			end
			return best
		end
		local best = (cur and left[cur] > 0 and pick(true, true)) or pick(false, true) or pick(false, false)
		local i = best[1]
		used[i] = true
		path[#path + 1] = i
		cur = cluster[i]
		left[cur] = left[cur] - 1
		from = i
	end
	-- Local search while that shortens the walk or takes a crossing out of the lines the map
	-- draws (you, then the next CROSS_WINDOW steps). Moves: reverse a stretch (2-opt), move one to
	-- three steps elsewhere (or-opt), swap two steps. A change is kept only if every quest keeps
	-- its pick-up, objective, turn-in order, no place is split, and the first step stays within
	-- a little of the nearest one. Crossings count before length: a longer walk with no crossing
	-- beats a shorter walk with one.
	if n >= 3 and n <= TWO_OPT_MAX then
		local dmin
		if hasPlayer then
			for i = 1, n do if not dmin or D[0][i] < dmin then dmin = D[0][i] end end
		end
		-- nothing within NEAR_FREE_YD of you: any first step up to twice the nearest is fine
		local firstLimit = dmin and (dmin > NEAR_FREE_YD and 2 * dmin or (dmin + math.max(FIRST_SLACK_YD, FIRST_SLACK_FRAC * dmin))) or nil
		local refInst = (hasPlayer and player.wx) and player.inst or pts[1].inst
		local function transitions(pp)
			local c = 0
			for k = 1, #pp - 1 do if cluster[pp[k]] ~= cluster[pp[k + 1]] then c = c + 1 end end
			return c
		end
		local function length(pp)
			local s, prev = 0, hasPlayer and 0 or pp[1]
			for k = hasPlayer and 1 or 2, #pp do s = s + D[prev][pp[k]]; prev = pp[k] end
			return s
		end
		local cxs, cys = {}, {}
		local function crossings(pp)
			local m = 0
			local withPlayer = hasPlayer and player.wx and player.wy
			if withPlayer then m = 1; cxs[1], cys[1] = player.wx, player.wy end
			local maxM = CROSS_WINDOW + (withPlayer and 1 or 0)
			for k = 1, n do
				if m >= maxM then break end
				local s = pts[pp[k]]
				if s.wx and s.wy and s.inst == refInst then m = m + 1; cxs[m], cys[m] = s.wx, s.wy end
			end
			local count = 0
			for i = 1, m - 1 do
				for k = i + 2, m - 1 do
					if segmentsCross(cxs[i], cys[i], cxs[i + 1], cys[i + 1], cxs[k], cys[k], cxs[k + 1], cys[k + 1]) then count = count + 1 end
				end
			end
			return count
		end
		local first0 = path[1]
		local transCap
		local vpos = {}
		local function valid(pp)
			if firstLimit and D[0][pp[1]] > firstLimit and pp[1] ~= first0 then return false end
			for k = 1, n do vpos[pp[k]] = k end
			for k = 1, n do
				local pi = preds[pp[k]]
				for p_ = 1, #pi do if vpos[pi[p_]] > k then return false end end
			end
			return transitions(pp) <= transCap
		end
		local trans = transitions(path)
		transCap = trans
		local curLen, curCross = length(path), crossings(path)
		-- try a candidate: take it when it removes a crossing, or shortens the walk by enough
		-- without adding one. np is a reused scratch array; copy only on accept.
		local evals = 0
		local scratchNp = {}
		local function consider(np)
			evals = evals + 1
			if evals > SEARCH_BUDGET then return false end
			-- shortening the walk alone never changes the first step; removing a crossing may
			if curCross == 0 and np[1] ~= path[1] then return false end
			local len = length(np)
			if curCross == 0 and curLen - len <= TWO_OPT_GAIN_YD then return false end
			local c = crossings(np)
			if c > curCross then return false end
			if c == curCross and curLen - len <= TWO_OPT_GAIN_YD then return false end
			if not valid(np) then return false end
			local accepted = {}
			for idx = 1, n do accepted[idx] = np[idx] end
			path, curLen, curCross = accepted, len, c
			return true
		end
		-- only the front of a long walk is searched: that is what the map draws and what you do next
		local reach = n > SEARCH_ALL_MAX and (CROSS_WINDOW + 3) or n
		local function descend()
			for _ = 1, 6 do
				if evals >= SEARCH_BUDGET then return end
				local improved = false
				for i = hasPlayer and 1 or 2, math.min(n - 1, reach) do
					if evals >= SEARCH_BUDGET then return end
					for j = i + 1, n do
						if evals >= SEARCH_BUDGET then return end
						for k = 1, i - 1 do scratchNp[k] = path[k] end
						for k = i, j do scratchNp[k] = path[i + j - k] end
						for k = j + 1, n do scratchNp[k] = path[k] end
						if consider(scratchNp) then improved = true end
					end
				end
				for seglen = 1, 3 do
					if evals >= SEARCH_BUDGET then return end
					for k = 1, n - seglen + 1 do
						if evals >= SEARCH_BUDGET then return end
						if k > 1 or hasPlayer then
							local kEnd = k + seglen - 1
							for m = hasPlayer and 0 or 1, n - seglen do
								if evals >= SEARCH_BUDGET then return end
								if m ~= k - 1 and math.min(k, m + 1) <= reach then
									-- Write or-opt move directly into scratchNp with zero temp tables.
									local w = 0
									local rCount = 0
									for q = 1, n do
										if q < k or q > kEnd then
											rCount = rCount + 1
											if rCount <= m then w = w + 1; scratchNp[w] = path[q] end
										end
									end
									for q = k, kEnd do w = w + 1; scratchNp[w] = path[q] end
									rCount = 0
									for q = 1, n do
										if q < k or q > kEnd then
											rCount = rCount + 1
											if rCount > m then w = w + 1; scratchNp[w] = path[q] end
										end
									end
									if consider(scratchNp) then improved = true; break end
								end
							end
						end
					end
				end
				for i = hasPlayer and 1 or 2, math.min(n - 1, reach) do
					if evals >= SEARCH_BUDGET then return end
					for j = i + 1, n do
						if evals >= SEARCH_BUDGET then return end
						for k = 1, n do scratchNp[k] = path[k] end
						scratchNp[i], scratchNp[j] = scratchNp[j], scratchNp[i]
						if consider(scratchNp) then improved = true end
					end
				end
				if not improved then break end
			end
		end
		descend()
		-- shake the order up a few times (same seed every time, so the same situation always gives
		-- the same route) and keep the best result found
		local function shake(rounds)
			local best, bestLen, bestCross = path, curLen, curCross
			local seed = 7919 + n
			local function rnd(m) seed = (seed * 1103515245 + 12345) % 2147483648; return 1 + math.floor(seed / 2147483648 * m) end
			local top = math.min(n, reach + 2)
			for _ = 1, rounds do
				if bestCross == 0 then break end
				local np = {}
				for k = 1, n do np[k] = best[k] end
				for _ = 1, 1 + rnd(3) do
					local i, j = rnd(top), rnd(n)
					if i ~= j then
						local kind = rnd(3)
						if kind == 1 then np[i], np[j] = np[j], np[i]
						elseif kind == 2 then
							local x = table.remove(np, i); table.insert(np, j, x)
						else
							local lo, hi = math.min(i, j), math.max(i, j)
							while lo < hi do np[lo], np[hi] = np[hi], np[lo]; lo = lo + 1; hi = hi - 1 end
						end
					end
				end
				if valid(np) then
					path, curLen, curCross = np, length(np), crossings(np)
					evals = 0
					descend()
					if curCross < bestCross or (curCross == bestCross and curLen < bestLen - 1) then
						best, bestLen, bestCross = path, curLen, curCross
					end
				end
			end
			path, curLen, curCross = best, bestLen, bestCross
		end
		-- build a walk from scratch, step by step, never drawing a line over an earlier one
		local placeOpen = false
		local function construct()
			local usedC, seq, nodes = {}, {}, 0
			local leftC = {}
			for i = 1, n do leftC[cluster[i]] = (leftC[cluster[i]] or 0) + 1 end
			local px, py = {}, {}
			local m = 0
			local withPlayer = hasPlayer and player.wx and player.wy
			if withPlayer then m = 1; px[1], py[1] = player.wx, player.wy end
			local candRow, candCurC
			local ranks = {}
			for i = 1, n do ranks[i] = STEP_RANK[pts[i].stepType] or 1 end
			local function cmpCand(u, v)
				if placeOpen and candCurC and (cluster[u] == candCurC) ~= (cluster[v] == candCurC) then
					return cluster[u] == candCurC
				end
				local du, dv = candRow[u], candRow[v]
				if math.abs(du - dv) > TIE_YD then return du < dv end
				local ru, rv = ranks[u], ranks[v]
				if ru ~= rv then return ru < rv end
				return du < dv
			end
			local function candidates(last, curC)
				local list = {}
				for i = 1, n do
					if not usedC[i] and (not curC or placeOpen or leftC[curC] == 0 or cluster[i] == curC) then
						local ok = true
						local pi = preds[i]
						for p_ = 1, #pi do if not usedC[pi[p_]] then ok = false; break end end
						if ok then list[#list + 1] = i end
					end
				end
				if #list > 1 then
					candRow, candCurC = D[last], curC
					table.sort(list, cmpCand)
				end
				return list
			end
			local function dfs(last, curC, depth)
				if #seq == n then return true end
				nodes = nodes + 1
				if nodes > CONSTRUCT_NODES then return false end
				local list = candidates(last, curC)
				for ci = 1, #list do
					local i = list[ci]
					local s = pts[i]
					local ok = true
					if #seq == 0 and firstLimit and hasPlayer and D[0][i] > firstLimit then ok = false end
					local added = false
					if ok and depth < CROSS_WINDOW and s.wx and s.wy and s.inst == refInst then
						if m >= 2 then
							for k = 1, m - 2 do
								if segmentsCross(px[k], py[k], px[k + 1], py[k + 1], px[m], py[m], s.wx, s.wy) then ok = false; break end
							end
						end
					end
					if ok then
						if depth < CROSS_WINDOW and s.wx and s.wy and s.inst == refInst then m = m + 1; px[m], py[m] = s.wx, s.wy; added = true end
						usedC[i] = true; seq[#seq + 1] = i; leftC[cluster[i]] = leftC[cluster[i]] - 1
						if dfs(i, cluster[i], depth + 1) then return true end
						usedC[i] = nil; seq[#seq] = nil; leftC[cluster[i]] = leftC[cluster[i]] + 1
						if added then px[m], py[m] = nil, nil; m = m - 1 end
					end
				end
				return false
			end
			if dfs(hasPlayer and 0 or 1, nil, 0) then return seq end
			return nil
		end
		local function tryConstruct()
			local seq = construct()
			if seq and crossings(seq) < curCross and valid(seq) then
				path, curLen, curCross = seq, length(seq), crossings(seq)
				evals = 0
				descend()
			end
		end
		-- Still crossing, in order: build a walk step by step instead; let the first step be a
		-- little farther away (never past NOW_LIMIT_YD while something is within 250 yd, never past
		-- 250 yd while something is within 100 yd); and last, only if that all fails, allow
		-- leaving a place and coming back to it, as few times as possible.
		local strictFirst = firstLimit
		local relaxedFirst = dmin and (dmin > NEAR_FREE_YD and math.huge or (dmin <= 100 and 250 or NOW_LIMIT_YD)) or firstLimit
		local function attempt()
			if curCross > 0 then shake(SEARCH_RESTARTS) end
			if curCross > 0 then tryConstruct() end
		end
		attempt()
		if curCross > 0 then firstLimit = relaxedFirst; attempt() end
		for _, extra in ipairs({ 1, 2, 4 }) do
			if curCross == 0 then break end
			placeOpen, transCap = true, trans + extra
			firstLimit = strictFirst; attempt()
			if curCross > 0 then firstLimit = relaxedFirst; attempt() end
		end
	end
	local out = {}
	for _, i in ipairs(path) do out[#out + 1] = pts[i] end
	for _, s in ipairs(rest) do out[#out + 1] = s end
	Route.HonorPrereqs(out)
	return out
end

function Route.Settle(player, order)
	if type(order) ~= "table" or #order == 0 then return order end
	local level = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
	local sel
	if ns.Select and ns.Select.GetQuestID then local ok, v = pcall(ns.Select.GetQuestID); if ok then sel = v end end
	local head, keep, parked, lead = {}, {}, {}, {}
	for _, s in ipairs(order) do
		s.parked = nil
		if sel and s.questID == sel then
			head[#head + 1] = s
		else
			local why = Route.ParkReason(s, level)
			if why then s.parked = why; parked[#parked + 1] = s else keep[#keep + 1] = s end
		end
	end
	if not (keep[1] and keep[1].classFirst) then
		keep = nearestFirst(player, keep)
	else
	-- 1.16.1: group the route into places. Steps within CLUSTER_YD of each other (linked)
	-- are one place. Places are grouped so a
	-- far place (e.g. a turn-in across the zone) is done in ONE trip together with the
	-- other steps there. Inside a place the planner's order is kept.
	local located_ = {}
	local clusterOf = {}
	for _, s in ipairs(keep) do if located(s) and s.wx and s.wy then located_[#located_ + 1] = s end end
	if #located_ >= 2 and #located_ <= 80 then
		local parent = {}
		for i = 1, #located_ do parent[i] = i end
		local function find(i) while parent[i] ~= i do parent[i] = parent[parent[i]]; i = parent[i] end return i end
		for i = 1, #located_ do
			for j = i + 1, #located_ do
				local a, b = located_[i], located_[j]
				if a.inst == b.inst and dist(a, b) <= CLUSTER_YD then parent[find(i)] = find(j) end
			end
		end
		local clusters, order_ = {}, {}
		for i, s in ipairs(located_) do
			local r = find(i)
			if not clusters[r] then clusters[r] = { members = {} }; order_[#order_ + 1] = clusters[r] end
			table.insert(clusters[r].members, s)
			clusterOf[s] = r
		end
		if #order_ > 1 then
			local function pdist(m)
				if not (player and player.wx and m.wx) or m.inst ~= player.inst then return math.huge end
				return dist(player, m)
			end
			-- The place you start with: the one holding the first step (keeps the planner's
			-- and class-first choices), unless it is far from you while another place has a
			-- step near you.
			local first = clusters[find(1)]
			local function nearestIn(c) local d = math.huge; for _, m in ipairs(c.members) do local dm = pdist(m); if dm < d then d = dm end end return d end
			local start = first
			if not located_[1].classFirst and player and player.wx and nearestIn(first) > 250 then
				local bd = nearestIn(first)
				for _, c in ipairs(order_) do local d = nearestIn(c); if d <= 250 and d < bd then start, bd = c, d end end
			end
			-- Other places keep the planner's order (by first appearance); their steps are
			-- gathered together, so each place is one trip.
			local seq = { start }
			for _, c in ipairs(order_) do if c ~= start then seq[#seq + 1] = c end end
			local regrouped, placed = {}, {}
			for _, c in ipairs(seq) do
				for _, s in ipairs(c.members) do regrouped[#regrouped + 1] = s; placed[s] = true end
			end
			-- unlocated steps keep their place at the end
			for _, s in ipairs(keep) do if not placed[s] then regrouped[#regrouped + 1] = s end end
			keep = regrouped
		end
	end
	-- 1.16.1: steps close to you (within NEAR_STEP_YD) come before steps farther away, unless
	-- the route leads with a class-first step. Only the nearby steps themselves move up;
	-- the farther steps keep their places grouped, in their order.
	local NEAR_STEP_YD = 300
	if player and player.wx and not (keep[1] and keep[1].classFirst) then
		local a, b = {}, {}
		for _, s in ipairs(keep) do
			local isNear = located(s) and s.wx and s.inst == player.inst and dist(player, s) <= NEAR_STEP_YD
			-- a step of the same place, close to one of those nearby steps, stays with them
			if not isNear and located(s) and s.wx and s.inst == player.inst and clusterOf[s] then
				for _, n in ipairs(keep) do
					if n ~= s and clusterOf[n] == clusterOf[s] and n.inst == player.inst and dist(player, n) <= NEAR_STEP_YD
						and dist(n, s) <= NEAR_STEP_YD then isNear = true; break end
				end
			end
			if isNear then a[#a + 1] = s else b[#b + 1] = s end
		end
		if #a > 0 and #b > 0 then
			-- regroup the farther steps by place (stable: places by first appearance)
			local groups, seen = {}, {}
			for _, s in ipairs(b) do
				local c = clusterOf[s]
				if c and not seen[c] then
					seen[c] = true
					for _, m in ipairs(b) do if clusterOf[m] == c then groups[#groups + 1] = m end end
				elseif not c then
					groups[#groups + 1] = s
				end
			end
			for _, s in ipairs(groups) do a[#a + 1] = s end
			keep = a
		end
	end
	-- Ready turn-ins first, only if near you or in the place you start with (1.15.2 rule,
	-- limited in 1.16.1: a far turn-in stays with the other steps at its destination).
	if keep[1] and keep[1].stepType ~= "TURNIN" then
		local anchor = keep[1]
		-- is there work near you? then a farther ready turn-in waits for its own place
		local nearWork = false
		if player and player.wx then
			for _, s in ipairs(keep) do
				if located(s) and s.wx and s.inst == player.inst and dist(player, s) <= 250 then nearWork = true; break end
			end
		end
		local rest = {}
		for _, s in ipairs(keep) do
			local near = player and located(s) and player.wx and s.wx and player.inst == s.inst and dist(player, s) <= 250
			-- same place = same cluster (linked within CLUSTER_YD), not just close to the first step
			local samePlace
			-- directly within CLUSTER_YD of the step that leads (a linked chain can stretch far),
			-- and not far from you
			samePlace = located(s) and located(anchor) and s.inst == anchor.inst and dist(anchor, s) <= CLUSTER_YD
				and (not (player and player.wx) or (s.inst == player.inst and dist(player, s) <= NEAR_STEP_YD + CLUSTER_YD))
			-- or no farther from you than the step that would lead instead, as long as it is not
			-- clearly far (keeps the 1.15.2 Barrens case, not a trip across the zone)
			local notFarther = player and located(s) and located(anchor) and player.wx and s.wx and anchor.wx
				and s.inst == player.inst and anchor.inst == player.inst and dist(player, s) <= dist(player, anchor)
				and not nearWork
			if s.stepType == "TURNIN" and (not player or sameZone(player, s)) and (near or samePlace or notFarther) then
				lead[#lead + 1] = s
			else
				rest[#rest + 1] = s
			end
		end
		keep = rest
	end
	end
	local out = {}
	for _, l in ipairs({ head, lead, keep, parked }) do for _, s in ipairs(l) do out[#out + 1] = s end end
	for i = 1, #order do order[i] = out[i] end
	return order
end

---------------------------------------------------------------------------
-- 1.20.0: the loop planner (the default; /qroute planner classic restores the old chain of
-- Legs, Settle, Resync and Batch passes). The route is built from the quests in your log:
--   1. hub      ready turn-ins where you stand (and a quest you picked yourself) go first,
--   2. loop     every objective in the zone as ONE trip: nearby objectives form an area, the
--               areas are visited in a loop that starts where you are and ends back at the
--               hub, so the field is crossed once,
--   3. back     the turn-ins, together, at the end of the loop.
-- A finished quest's turn-in waits for the end of the loop unless it is on the way (less than
-- LOOP.ON_WAY_YD of detour). The loop is kept while you play: finishing an objective only
-- removes it. It is planned again when the quests in your log change (accept, abandon, turn
-- in), when you change zone, or when you walk far from everything left in it.
-- Steps in other zones follow, then steps with no location, then parked steps (red, items with
-- no source, class quests above you: Route.ParkReason).
-- Reuses Route.Dist, Route.Cluster, Route.ParkReason, Route.HonorPrereqs and the select rule.
---------------------------------------------------------------------------
local LOOP = {
	AREA_YD = 150,     -- objectives this close together are done as one area
	HUB_YD = 150,      -- turn-in spots this close together are one hub
	AT_NPC_YD = 40,    -- a ready turn-in this close to you is handed in first (you are there)
	ON_WAY_YD = 100,   -- a turn-in costing less than this detour is handed in on the way
	LEAVE_YD = 600,    -- this far from every step left in the loop and from the hub: replan
	CROSS_ZONE_YD = 2500, -- a turn-in this close counts for the hub even over a zone border
	OPT_ROUNDS = 30,   -- 2-opt passes over the areas
	LEVEL_ORDER = true, -- 1.20.0: easiest quests first (areas by level), then the shortest walk
	REPLAN_GAIN_YD = 300, REPLAN_GAIN_SHARE = 0.2, -- a fresh plan replaces the kept one when it saves this much
	NEAR_FIRST_YD = 150, -- an area within AREA_YD of you is done first when that adds at most this
	FINISH = "hub",    -- the loop ends at the hub you hand most quests in at ("start", "open": tests)
	LATE_READY = false, -- true: a hub with only ready turn-ins waits for the end of the loop (tested: longer)
	TURN_YD = 60,      -- start a loop at its nearer end when that costs at most this much more
}
Route.LOOP = LOOP

local loop = { keys = nil, qset = nil, zone = nil, why = nil, plans = 0, base = nil, at = nil }
Route._loop = loop
function Route.CommitLoop()
	local f = loop.pending
	loop.pending = nil
	if f then f() end
end
function Route.ResetLoop()
	loop.keys, loop.qset, loop.zone, loop.why, loop.pending, loop.base, loop.at = nil, nil, nil, "reset", nil, nil, nil
end

local function posOf(p)
	if not p then return nil end
	return { wx = p.wx, wy = p.wy, inst = p.inst, mapID = p.mapID, zoneID = p.zoneID, contMap = p.contMap, x = p.x, y = p.y }
end

-- Length of start -> seq[1] -> ... -> seq[n] -> finish (finish optional).
local function pathLen(start, seq, finish)
	local total, prev = 0, start
	for _, s in ipairs(seq) do
		if prev then total = total + dist(prev, s) end
		prev = s
	end
	if finish and prev then total = total + dist(prev, finish) end
	return total
end

-- Areas in a loop from `start` back to `finish`: nearest neighbour, then 2-opt with both ends
-- fixed (reverse any stretch that shortens the loop).
local function loopOrder(start, finish, nodes)
	local left, seq, cur = {}, {}, start
	for i, n in ipairs(nodes) do left[i] = n end
	while #left > 0 do
		local bi, bd = 1, huge
		for i, n in ipairs(left) do
			local d = cur and dist(cur, n) or 0
			if d < bd then bi, bd = i, d end
		end
		cur = table.remove(left, bi)
		seq[#seq + 1] = cur
	end
	local n = #seq
	if n < 3 then
		-- two areas: pick the direction that is shorter back to the hub
		if n == 2 and finish and pathLen(start, { seq[2], seq[1] }, finish) + 0.5 < pathLen(start, seq, finish) then
			seq[1], seq[2] = seq[2], seq[1]
		end
		return seq
	end
	for _ = 1, LOOP.OPT_ROUNDS do
		local improved = false
		for i = 1, n - 1 do
			for j = i + 1, n do
				local a, b = (i == 1) and start or seq[i - 1], seq[i]
				local c, d = seq[j], seq[j + 1] or finish
				local before = (a and dist(a, b) or 0) + (d and dist(c, d) or 0)
				local after = (a and dist(a, c) or 0) + (d and dist(b, d) or 0)
				if after + 0.5 < before then
					local l, r = i, j
					while l < r do seq[l], seq[r] = seq[r], seq[l]; l, r = l + 1, r - 1 end
					improved = true
				end
			end
		end
		if not improved then break end
	end
	-- A loop back to (near) where you stand is about as long either way round: start with the
	-- nearer end when going round the other way costs at most LOOP.TURN_YD more.
	if start and n >= 2 and dist(start, seq[n]) + 0.5 < dist(start, seq[1]) then
		local rev = {}
		for i = 1, n do rev[i] = seq[n + 1 - i] end
		if pathLen(start, rev, finish) <= pathLen(start, seq, finish) + LOOP.TURN_YD then seq = rev end
	end
	return seq
end

-- Steps of one area, nearest first from where you enter it.
local function areaWalk(entry, members)
	local left, out, cur = {}, {}, entry
	for i, m in ipairs(members) do left[i] = m end
	while #left > 0 do
		local bi, bd = 1, huge
		for i, m in ipairs(left) do
			local d = cur and dist(cur, m) or 0
			if d < bd or (d == bd and (m.questID or 0) < (left[bi].questID or 0)) then bi, bd = i, d end
		end
		cur = table.remove(left, bi)
		out[#out + 1] = cur
	end
	return out
end

-- Nearest-first open path (turn-ins, other zones).
local function nearestPath(start, steps)
	local left, out, cur = {}, {}, start
	for i, s in ipairs(steps) do left[i] = s end
	while #left > 0 do
		local bi, bd = 1, huge
		for i, s in ipairs(left) do
			local d = cur and dist(cur, s) or 0
			if d < bd then bi, bd = i, d end
		end
		cur = table.remove(left, bi)
		out[#out + 1] = cur
	end
	return out
end

local function questSet(steps)
	local ids = {}
	for _, s in ipairs(steps) do
		if s.questID and s.stepType ~= "ACCEPT" then ids[#ids + 1] = s.questID end
	end
	table.sort(ids)
	local out, last = {}, nil
	for _, id in ipairs(ids) do if id ~= last then out[#out + 1] = tostring(id); last = id end end
	return table.concat(out, ",")
end

-- Put each turn-in into the loop where it costs less than ON_WAY_YD of detour; return the rest.
local function slotOnTheWay(start, seq, turnins)
	local rest = {}
	for _, t in ipairs(turnins) do
		local bestI, bestCost = nil, LOOP.ON_WAY_YD
		for i = 1, #seq do
			local a = (i == 1) and start or seq[i - 1]
			local b = seq[i]
			if a then
				local cost = dist(a, t) + dist(t, b) - dist(a, b)
				if cost < bestCost then bestI, bestCost = i, cost end
			end
		end
		if bestI then table.insert(seq, bestI, t) else rest[#rest + 1] = t end
	end
	return seq, rest
end

-- Where a quest in your log is turned in: the step's own value (tests), else the bundled
-- finisher NPC / object nearest to its objective, in the same zone. Cached per quest.
local turninCache = {}
function Route.ResetTurninCache() for k in pairs(turninCache) do turninCache[k] = nil end end
local function turninPoint(s)
	if s.turninAt then return s.turninAt end
	local qid = s.questID
	if not (qid and qid > 0) then return nil end
	local c = turninCache[qid]
	if c ~= nil then return c or nil end
	local best, bd = nil, huge
	local F = ns.Forever
	local pts = F and F.FinisherPoints and F.FinisherPoints(qid) or {}
	for _, p in ipairs(pts) do
		if located(p) and (sameZone(s, p) or dist(s, p) <= LOOP.CROSS_ZONE_YD) then
			local d = dist(s, p)
			if d < bd then best, bd = p, d end
		end
	end
	turninCache[qid] = best or false
	return best
end
Route._turninPoint = turninPoint

-- The tour over a zone: each objective area is a stop, each turn-in hub (turn-in spots within
-- HUB_YD of each other) is a stop. A hub comes after every area whose quests are turned in
-- there, so a hub is visited once, with everything to hand in. Built by visiting the areas as
-- a loop and putting each hub after its last area where it costs least, then shortened by
-- moving single stops and reversing stretches as long as every hub stays after its areas.
local function tourCost(start, seq)
	local total, prev = 0, start
	for _, n in ipairs(seq) do
		if prev then total = total + dist(prev, n) end
		prev = n
	end
	return total
end

local function tourValid(seq)
	local seen = {}
	for _, n in ipairs(seq) do
		if n.feeders then
			for a in pairs(n.feeders) do if not seen[a] then return false end end
		end
		seen[n] = true
	end
	return true
end

local function insertHub(start, seq, h)
	local first = 1
	for i, n in ipairs(seq) do if h.feeders and h.feeders[n] then first = i + 1 end end
	local bi, bc = #seq + 1, huge
	for i = first, #seq + 1 do
		local a = (i == 1) and start or seq[i - 1]
		local b = seq[i]
		local c = (a and dist(a, h) or 0) + (b and dist(h, b) or 0) - ((a and b) and dist(a, b) or 0)
		if c < bc then bi, bc = i, c end
	end
	table.insert(seq, bi, h)
end

local function improveTour(start, seq)
	local n = #seq
	if n < 2 then return seq end
	local best = tourCost(start, seq)
	for _ = 1, LOOP.OPT_ROUNDS do
		local improved = false
		-- move one stop
		for i = 1, n do
			for j = 1, n do
				if i ~= j then
					local cand = {}
					for k, x in ipairs(seq) do cand[k] = x end
					local x = table.remove(cand, i)
					table.insert(cand, j, x)
					if tourValid(cand) then
						local c = tourCost(start, cand)
						if c + 0.5 < best then seq, best, improved = cand, c, true end
					end
				end
			end
		end
		-- reverse a stretch
		for i = 1, n - 1 do
			for j = i + 1, n do
				local cand = {}
				for k, x in ipairs(seq) do cand[k] = x end
				local l, r = i, j
				while l < r do cand[l], cand[r] = cand[r], cand[l]; l, r = l + 1, r - 1 end
				if tourValid(cand) then
					local c = tourCost(start, cand)
					if c + 0.5 < best then seq, best, improved = cand, c, true end
				end
			end
		end
		if not improved then break end
	end
	return seq
end

local function nodeAt(list)
	local wx, wy, nw, x, y, nxy = 0, 0, 0, 0, 0, 0
	for _, m in ipairs(list) do
		if m.wx and m.wy then wx, wy, nw = wx + m.wx, wy + m.wy, nw + 1 end
		if m.x and m.y then x, y, nxy = x + m.x, y + m.y, nxy + 1 end
	end
	local f = list[1]
	local n = { inst = f.inst, mapID = f.mapID, zoneID = f.zoneID, contMap = f.contMap }
	if nw > 0 then n.wx, n.wy = wx / nw, wy / nw end
	if nxy > 0 then n.x, n.y = x / nxy, y / nxy end
	return n
end

-- Group / elite / dungeon objectives stay out of the solo loop (1.14.0 rule): they come
-- after it. Cached per session; a quest's kind never changes.
local groupKind = {}
local function isGroupDo(s)
	if s.stepType ~= "DO" or not s.questID or not (ns.XP and ns.XP.Classify) then return false end
	local k = groupKind[s.questID]
	if k == nil then
		local ok, v = pcall(ns.XP.Classify, s.questID)
		k = (ok and v) or false
		groupKind[s.questID] = k
	end
	-- 1.20.0: group and elite quests join the loop; only dungeon and raid quests stay out
	return k == "dungeon" or k == "raid"
end
local function isEliteDo(s)
	if not isGroupDo(s) and s.questID then
		local k = groupKind[s.questID]
		return k == "group" or k == "elite"
	end
	return false
end
-- 1.20.0: how hard a step is: its quest level, an elite / group one just after the solo
-- quests of the same level
local function hardness(s)
	return qLevel(s) + (isEliteDo(s) and 0.5 or 0)
end

function Route.Plan(player, stops, opts)
	opts = opts or {}
	local level = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 0
	local sel = opts.selectID
	-- 1.7.13 rule kept: your class quests in this zone, at your level, lead (after a quest
	-- you selected yourself). Route.IsClassFirst holds the level, chain and skip rules.
	local classSet = Route.ClassFirstStops and select(1, Route.ClassFirstStops(player, stops or {})) or {}
	local head, lead, here, away, unlocated, parked, groupDos = {}, {}, {}, {}, {}, {}, {}
	for _, s in ipairs(stops or {}) do
		s.parked, s.selectFirst, s.classFirst, s.inLeg, s.nextHub = nil, nil, nil, nil, nil
		if sel and s.questID == sel and (not ns.Select or not ns.Select.IsEligible or ns.Select.IsEligible(s, level)) then
			s.selectFirst = true
			head[#head + 1] = s
		elseif classSet[s] then
			s.classFirst = true
			lead[#lead + 1] = s
		else
			local why = Route.ParkReason(s, level)
			if why then s.parked = why; parked[#parked + 1] = s
			elseif not located(s) then unlocated[#unlocated + 1] = s
			elseif player and not sameZone(player, s) then away[#away + 1] = s
			elseif isGroupDo(s) then groupDos[#groupDos + 1] = s
			else here[#here + 1] = s end
		end
	end
	table.sort(head, function(a, b) return (STEP_RANK[a.stepType] or 9) < (STEP_RANK[b.stepType] or 9) end)

	local dos, turnins, accepts = {}, {}, {}
	for _, s in ipairs(here) do
		if s.stepType == "TURNIN" then turnins[#turnins + 1] = s
		elseif s.stepType == "ACCEPT" then accepts[#accepts + 1] = s
		else dos[#dos + 1] = s end
	end
	local start = posOf(player)
	local hasPos = start and (start.wx or start.x)

	-- Keep the plan, or make it again?
	local qset = questSet(stops or {})
	local zone = player and player.zoneID
	local why
	if not loop.keys then why = loop.why or "new"
	elseif loop.zone ~= zone then why = "zone"
	elseif not LOOP.LEVEL_ORDER and hasPos and #dos > 0 then
		local near = false
		for _, s in ipairs(dos) do if dist(start, s) <= LOOP.LEAVE_YD then near = true; break end end
		for _, s in ipairs(turnins) do if near then break end; if dist(start, s) <= LOOP.LEAVE_YD then near = true end end
		if not near then why = "left" end
	end
	-- 1.20.0: a quest picked up while you are out goes to the end of the route instead of
	-- changing it. Quests picked up together at a hub are planned together: the hub is where the
	-- loop was planned or where you last handed one of its quests in (loop.at). When only new
	-- quests are left, they become the next loop.
	local base, hubAt, isNew = loop.base or {}, loop.at, {}
	if not why then
		local IsDone = ns.QuestDB and ns.QuestDB.IsDone
		local present, anyOld, anyNew = {}, false, false
		for _, s in ipairs(stops or {}) do
			if s.questID and s.stepType ~= "ACCEPT" then
				present[s.questID] = true
				if base[s.questID] then
					if s.stepType == "DO" then anyOld = true end
				else
					isNew[s.questID] = true; anyNew = true
				end
			end
		end
		if hasPos and IsDone then
			local b = {}
			for id, v in pairs(base) do
				if v == true and not present[id] and IsDone(id) then hubAt = start; v = "done" end
				b[id] = v
			end
			base = b
		end
		if anyNew and (not anyOld or (hasPos and hubAt and dist(start, hubAt) <= LOOP.HUB_YD)) then why = "quests" end
	end
	if why then
		base, isNew, hubAt = {}, {}, hasPos and start or nil
		for _, s in ipairs(stops or {}) do if s.questID and s.stepType ~= "ACCEPT" then base[s.questID] = true end end
	end
	local rank = {}
	if not why then for i, k in ipairs(loop.keys) do rank[k] = i end end

	local out, cur = {}, start
	for _, s in ipairs(head) do out[#out + 1] = s end
	-- turn-ins where you stand go first
	local hubNow, laterT = {}, {}
	-- 1.20.0: at a hub, grab everything before heading out: the hub's pick-ups (and its
	-- turn-ins first) come before the loop, so one trip covers old and new quests.
	local hubAcc, restAcc = {}, {}
	for _, a in ipairs(accepts) do
		if hasPos and dist(start, a) <= LOOP.HUB_YD then hubAcc[#hubAcc + 1] = a else restAcc[#restAcc + 1] = a end
	end
	local hubR = (#hubAcc > 0) and LOOP.HUB_YD or LOOP.AT_NPC_YD
	for _, t in ipairs(turnins) do
		if hasPos and dist(start, t) <= hubR then hubNow[#hubNow + 1] = t else laterT[#laterT + 1] = t end
	end
	for _, t in ipairs(nearestPath(cur, hubNow)) do out[#out + 1] = t; cur = t end
	for _, a in ipairs(nearestPath(cur, hubAcc)) do out[#out + 1] = a; cur = a end
	accepts = restAcc
	-- 1.20.0: a ready turn-in that opens another quest of this zone is handed in first
	if ns.Zones and ns.Zones.UnlocksHere and player then
		local zm = zone or player.mapID
		local pre, rest = {}, {}
		for _, t in ipairs(laterT) do
			local okU, u = pcall(ns.Zones.UnlocksHere, t.questID, zm)
			if okU and u then pre[#pre + 1] = t else rest[#rest + 1] = t end
		end
		if #pre > 0 then
			for _, t in ipairs(nearestPath(cur, pre)) do out[#out + 1] = t; cur = t end
			laterT = rest
		end
	end
	for _, s in ipairs(nearestPath(cur, lead)) do out[#out + 1] = s; cur = s end
	-- pick-ups only reach the route when there is nothing else to do (the next hub to go to)
	if #dos == 0 and #turnins == 0 and #head == 0 and #lead == 0 and #hubAcc == 0 then
		for _, s in ipairs(nearestPath(cur, accepts)) do out[#out + 1] = s; cur = s end
		-- 1.14.1 rule kept: nothing at all here -> point at the zone's next quest hub
		if #accepts == 0 and #groupDos == 0 and opts.zoneOffersFn and ns.Legs and ns.Legs.NextHub then
			local okO, offers = pcall(opts.zoneOffersFn)
			if okO and type(offers) == "table" then
				local fit = {}
				for _, o in ipairs(offers) do
					if not ns.PickupLevelOK or ns.PickupLevelOK(o.level) then fit[#fit + 1] = o end
				end
				local okH, hub = pcall(ns.Legs.NextHub, player, fit)
				if okH and hub then out[#out + 1] = hub; cur = hub end
			end
		end
	end

	-- Stops: objective areas and turn-in hubs.
	local areas = {}
	for _, c in ipairs(Route.Cluster(dos, LOOP.AREA_YD)) do
		local a = nodeAt(c.members)
		a.members, a.isArea = c.members, true
		local allNew = #c.members > 0
		local lv = huge
		for _, m in ipairs(c.members) do
			if not (m.questID and isNew[m.questID]) then allNew = false end
			local l = hardness(m); if l < lv then lv = l end
		end
		a.isNew, a.level = allNew or nil, lv
		areas[#areas + 1] = a
	end
	local areaOf = {}
	for _, a in ipairs(areas) do for _, m in ipairs(a.members) do areaOf[m] = a end end
	local spots = {}
	for _, t in ipairs(laterT) do spots[#spots + 1] = { wx = t.wx, wy = t.wy, inst = t.inst, mapID = t.mapID, zoneID = t.zoneID, x = t.x, y = t.y, contMap = t.contMap, ref = t } end
	for _, d in ipairs(dos) do
		local p = turninPoint(d)
		-- the turn-in can be just over a zone border (Alterac objectives, Tarren Mill turn-ins)
		if p and located(p) and (sameZone(d, p) or dist(d, p) <= LOOP.CROSS_ZONE_YD) then
			spots[#spots + 1] = { wx = p.wx, wy = p.wy, inst = p.inst, mapID = p.mapID, zoneID = p.zoneID, x = p.x, y = p.y, contMap = p.contMap, ref = d, future = true }
		end
	end
	local hubs = {}
	for _, c in ipairs(Route.Cluster(spots, LOOP.HUB_YD)) do
		local h = nodeAt(c.members)
		h.turnins, h.feeders = {}, {}
		for _, m in ipairs(c.members) do
			if m.future then h.feeders[areaOf[m.ref]] = true else table.insert(h.turnins, m.ref) end
		end
		if next(h.feeders) == nil then h.feeders = nil end
		hubs[#hubs + 1] = h
	end

	-- Order the stops. Planning: areas as a loop back to the hub you stand in (or to where you
	-- are), hubs after their areas, then shorten. Keeping: areas in the order they had, hubs
	-- placed after their areas where they cost least.
	-- 1.17.1 rule kept: areas holding a quest on your watch list are swept first.
	local watched
	if QuestRouteDB and QuestRouteDB.watchedFirst ~= false and ns.Resync and ns.Resync.WatchedQuestSet then
		local okW, set, nW = pcall(ns.Resync.WatchedQuestSet, dos)
		if okW and type(set) == "table" and (nW or 0) > 0 then watched = set end
	end
	-- A hub that waits for objectives out here goes after them, where it costs least. A hub with
	-- only ready turn-ins (nothing else of yours is handed in there) waits for the end of the
	-- loop when LOOP.LATE_READY; its turn-ins are handed in earlier only when the walk passes
	-- them (slotOnTheWay).
	local fedHubs, lateHubs = {}, {}
	for _, h in ipairs(hubs) do
		if h.feeders or not LOOP.LATE_READY or #areas == 0 then fedHubs[#fedHubs + 1] = h else lateHubs[#lateHubs + 1] = h end
	end
	-- Where the loop of objective areas ends: the hub you will hand most quests in at
	-- (ready now or after the objectives out here), nearest on a tie; else where you stand.
	local finish = cur
	if LOOP.FINISH ~= "start" then
		local home, homeN, homeD
		for _, h in ipairs(hubs) do
			local nf = 0
			if h.feeders then for _ in pairs(h.feeders) do nf = nf + 1 end end
			local nh = #h.turnins + nf
			local dh = hasPos and dist(cur, h) or 0
			if not home or nh > homeN or (nh == homeN and dh < homeD) then home, homeN, homeD = h, nh, dh end
		end
		if LOOP.FINISH == "open" then finish = nil else finish = home or cur end
	end
	-- level order: hubs that wait for objectives go after them where they cost least; a hub
	-- with only ready turn-ins goes on the way (under ON_WAY_YD of detour), else to the end
	local function placeHubs(seq)
		for _, h in ipairs(fedHubs) do if h.feeders then insertHub(cur, seq, h) end end
		local rest = {}
		for _, h in ipairs(fedHubs) do
			if not h.feeders then
				local at -- the first place on the way
				for i = 1, #seq do
					local p, q = (i == 1) and cur or seq[i - 1], seq[i]
					if p and dist(p, h) + dist(h, q) - dist(p, q) < LOOP.ON_WAY_YD then at = i; break end
				end
				if at then table.insert(seq, at, h) else rest[#rest + 1] = h end
			end
		end
		for _, h in ipairs(nearestPath(seq[#seq] or cur, rest)) do seq[#seq + 1] = h end
	end
	local function freshSeq()
		local seq = {}
		local wA, uA = {}, {}
		for _, a in ipairs(areas) do
			local w = false
			if watched then for _, d in ipairs(a.members) do if d.questID and watched[d.questID] then w = true; break end end end
			if w then wA[#wA + 1] = a else uA[#uA + 1] = a end
		end
		if #wA > 0 and #uA > 0 then
			seq = loopOrder(cur, nil, wA)
			for _, a in ipairs(loopOrder(seq[#seq] or cur, finish, uA)) do seq[#seq + 1] = a end
			for _, h in ipairs(fedHubs) do insertHub(cur, seq, h) end
		elseif LOOP.LEVEL_ORDER then
			-- 1.20.0: easiest first. Areas by the level of their easiest quest (elite just after
			-- solo); areas of the same level in the shortest walk; the loop ends at the hub.
			local byL, levels = {}, {}
			for _, a in ipairs(areas) do
				local l = a.level or 0
				if not byL[l] then byL[l] = {}; levels[#levels + 1] = l end
				table.insert(byL[l], a)
			end
			table.sort(levels)
			local from = cur
			for i, l in ipairs(levels) do
				for _, a in ipairs(loopOrder(from, (i == #levels) and finish or nil, byL[l])) do seq[#seq + 1] = a end
				from = seq[#seq] or from
			end
			placeHubs(seq)
		else
			seq = loopOrder(cur, finish, areas)
			for _, h in ipairs(fedHubs) do insertHub(cur, seq, h) end
			seq = improveTour(cur, seq)
			-- the same loop the other way round often costs about the same: then start with
			-- the nearer area (you are standing next to it) instead of walking past it
			if #areas >= 2 and hasPos then
				local firstA, lastA
				for _, n in ipairs(seq) do if n.isArea then firstA = firstA or n; lastA = n end end
				if firstA and lastA and dist(cur, lastA) + 0.5 < dist(cur, firstA) then
					local rev = {}
					for i = #seq, 1, -1 do if seq[i].isArea then rev[#rev + 1] = seq[i] end end
					for _, h in ipairs(fedHubs) do insertHub(cur, rev, h) end
					if tourValid(rev) and tourCost(cur, rev) <= tourCost(cur, seq) + LOOP.TURN_YD then seq = rev end
				end
			end
			-- an area right next to you is done now, not left for the end of the loop, when that
			-- costs about the same (Mulgore: Kyle's Gone Missing in the village came last)
			if hasPos and #seq >= 2 and not (seq[1].isArea and dist(cur, seq[1]) <= LOOP.AREA_YD) then
				local base = tourCost(cur, seq)
				local bestSeq, bestC
				for i = 2, #seq do
					if seq[i].isArea and dist(cur, seq[i]) <= LOOP.AREA_YD then
						local cand = { seq[i] }
						for k, x in ipairs(seq) do if k ~= i then cand[#cand + 1] = x end end
						if tourValid(cand) then
							local c = tourCost(cur, cand)
							if c <= base + LOOP.NEAR_FIRST_YD and (not bestC or c < bestC) then bestSeq, bestC = cand, c end
						end
					end
				end
				if bestSeq then seq = bestSeq end
			end
		end
		return seq
	end
	local function keptSeq()
		local seq = {}
		for _, a in ipairs(areas) do
			local r = huge
			for _, d in ipairs(a.members) do local k = rank[stopKey(d)]; if k and k < r then r = k end end
			a._rank = r
		end
		local ranked = {}
		for i, a in ipairs(areas) do ranked[i] = a end
		table.sort(ranked, function(x, y) return x._rank < y._rank end)
		-- an area whose objectives are new (rank huge) goes where it adds the least walking;
		-- 1.20.0: one from a quest picked up since the plan goes to the end
		local tail = {}
		for _, a in ipairs(ranked) do
			if a.isNew then
				tail[#tail + 1] = a
			elseif a._rank == huge then
				local bi, bc = #seq + 1, huge
				for i = 1, #seq + 1 do
					local p, q = (i == 1) and cur or seq[i - 1], seq[i]
					local c = (p and dist(p, a) or 0) + (q and dist(a, q) or 0) - ((p and q) and dist(p, q) or 0)
					if c < bc then bi, bc = i, c end
				end
				table.insert(seq, bi, a)
			else
				seq[#seq + 1] = a
			end
		end
		table.sort(tail, function(x, y)
			if x._rank ~= y._rank then return x._rank < y._rank end
			if x.level ~= y.level then return x.level < y.level end
			return (x.members[1].questID or 0) < (y.members[1].questID or 0)
		end)
		for _, a in ipairs(tail) do seq[#seq + 1] = a end
		-- a hub keeps its place too: after the areas that came before its turn-ins last time
		-- (placing it by cost again would flip the next step back and forth as you walk)
		for _, h in ipairs(fedHubs) do
			local r = huge
			for _, t in ipairs(h.turnins) do local k = rank[stopKey(t)]; if k and k < r then r = k end end
			if LOOP.LEVEL_ORDER and not h.feeders then
				-- placed below, like in a fresh plan
			elseif r == huge then
				insertHub(cur, seq, h)
			else
				local at = 1
				for i, n in ipairs(seq) do
					if (n.isArea and n._rank < r) or (h.feeders and h.feeders[n]) then at = i + 1 end
				end
				table.insert(seq, at, h)
			end
		end
		if LOOP.LEVEL_ORDER then
			local fed = fedHubs
			fedHubs = {}
			for _, h in ipairs(fed) do if not h.feeders then fedHubs[#fedHubs + 1] = h end end
			placeHubs(seq)
			fedHubs = fed
		end
		-- objective spots move as you walk (each quest's nearest spot is picked again): when an
		-- area further down the list is now right next to you and cheaper to do first, do it
		-- first (only next to you: changing the target halfway across the zone is worse)
		if hasPos and #seq >= 2 and dist(cur, seq[1]) > LOOP.AREA_YD then
			local base = tourCost(cur, seq)
			local bestSeq, bestC = nil, base - LOOP.ON_WAY_YD
			for i = 2, #seq do
				if seq[i].isArea and not seq[i].isNew and not LOOP.LEVEL_ORDER and dist(cur, seq[i]) <= LOOP.AREA_YD then
					local cand = { seq[i] }
					for k, x in ipairs(seq) do if k ~= i then cand[#cand + 1] = x end end
					if tourValid(cand) then
						local c = tourCost(cur, cand)
						if c < bestC then bestSeq, bestC = cand, c end
					end
				end
			end
			if bestSeq then seq = bestSeq end
		end
		return seq
	end
	local seq
	if why then
		seq = freshSeq()
	else
		seq = keptSeq()
		-- 1.20.0: the kept order was planned from where you were then. When a plan made from
		-- where you stand now walks clearly less (you flew in, or the objectives moved), take it.
		if hasPos and #seq >= 2 then
			local f = freshSeq()
			local anyNew = false
			for _, n in ipairs(f) do if n.isNew then anyNew = true; break end end
			if anyNew then
				local old, new = {}, {}
				for _, n in ipairs(f) do if n.isNew then new[#new + 1] = n else old[#old + 1] = n end end
				for _, n in ipairs(new) do old[#old + 1] = n end
				f = old
			end
			local kc, fc = tourCost(cur, seq), tourCost(cur, f)
			if tourValid(f) and fc < kc - math.max(LOOP.REPLAN_GAIN_YD, kc * LOOP.REPLAN_GAIN_SHARE) then
				seq, why = f, "better"
			end
		end
	end
	for _, h in ipairs(nearestPath(seq[#seq] or cur, lateHubs)) do seq[#seq + 1] = h end

	-- Expand: an area's objectives nearest-first from where you enter it (or in the kept order);
	-- a hub's turn-ins nearest-first. A hub with nothing ready yet adds no step.
	local keys = {}
	local steps = {}
	local entry = cur
	for _, n in ipairs(seq) do
		if n.isArea then
			local walk
			if why then
				walk = areaWalk(entry, n.members)
				if LOOP.LEVEL_ORDER then
					local at = {}
					for i, d in ipairs(walk) do at[d] = i end
					table.sort(walk, function(x, y)
						local hx, hy = hardness(x), hardness(y)
						if hx ~= hy then return hx < hy end
						return at[x] < at[y]
					end)
				end
			else
				walk = {}
				for i, d in ipairs(n.members) do walk[i] = d end
				table.sort(walk, function(x, y)
					local rx, ry = rank[stopKey(x)] or huge, rank[stopKey(y)] or huge
					if rx ~= ry then return rx < ry end
					return (x.questID or 0) < (y.questID or 0)
				end)
			end
			for _, d in ipairs(walk) do steps[#steps + 1] = d; keys[#keys + 1] = stopKey(d); entry = d end
		else
			local ready = n.turnins
			if (n.feeders or LOOP.LATE_READY) and #steps > 0 then
				-- this hub still waits for objectives: a ready turn-in here is handed in earlier
				-- only when the walk already passes it (less than ON_WAY_YD of detour)
				local _, rest = slotOnTheWay(cur, steps, ready)
				ready = rest
				entry = steps[#steps] or entry
			end
			for _, t in ipairs(nearestPath(entry, ready)) do steps[#steps + 1] = t; entry = t end
		end
	end
	for _, s in ipairs(steps) do out[#out + 1] = s end
	cur = steps[#steps] or cur
	for _, s in ipairs(nearestPath(cur, groupDos)) do out[#out + 1] = s; cur = s end
	for _, s in ipairs(nearestPath(cur, away)) do out[#out + 1] = s end
	for _, s in ipairs(unlocated) do out[#out + 1] = s end
	for _, s in ipairs(parked) do out[#out + 1] = s end

	-- opts.dry: a trial plan (the low-value pass); Route.CommitLoop keeps it if it is final
	local commit = function()
		if why then loop.plans = loop.plans + 1 end
		loop.keys, loop.qset, loop.zone, loop.why = keys, qset, zone, nil
		loop.base, loop.at = base, hubAt
		Route._lastLoopWhy = why
	end
	if opts.dry then loop.pending = commit else loop.pending = nil; commit() end
	Route.HonorPrereqs(out)
	return out
end
