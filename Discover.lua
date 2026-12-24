-- QuestRoute: Discover.lua
-- Quests you could pick up nearby, from two location sources merged by quest ID:
--   1. Blizzard's own quest-offer map data (C_QuestLine), most trustworthy for Forever
--   2. bundled Forever giver coordinates (QuestieDB Forever data, then the older traces)
--   3. the learned cache (quest givers you or your other characters have seen)
-- No Classic / Era coordinates are bundled or used. When it is enabled, it still
-- filters by level, race, class and prerequisites, and supplies a title or level if
-- the game didn't give one. Grey quests are hidden; the colour filter and red-quest
-- switch are in the options.
local ADDON, ns = ...
local Discover = {}
ns.Discover = Discover

local safe, num, str = ns.safe, ns.num, ns.str

local NEAR_YD = 900 -- learned givers further than this aren't offered as steps

local function titleOf(qid)
	local t = C_QuestLog and C_QuestLog.GetTitleForQuestID and str(safe(C_QuestLog.GetTitleForQuestID, qid))
	if t then return t end
	local e = ns.Learn and ns.Learn.Get(qid)
	if e and e.t then return e.t end
	local f = ns.Forever and ns.Forever.Quest(qid)
	return (f and str(f.n)) or ("Quest " .. qid)
end

local function levelOf(qid, fallback)
	if fallback and fallback > 0 then return fallback end
	local e = ns.Learn and ns.Learn.Get(qid)
	if e and e.l then return e.l end
	local f = ns.Forever and ns.Forever.Quest(qid)
	local l = f and num(f.l)
	if l and l > 0 then return l end
	return nil
end

-- Already turned in on this character (before or after installing QuestRoute)?
local function completed(qid)
	if ns.QuestDB and ns.QuestDB.Completed then return ns.QuestDB.Completed(qid) end
	return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and safe(C_QuestLog.IsQuestFlaggedCompleted, qid) == true
end
Discover._completed = completed

local function trivial(qid)
	return C_QuestLog and C_QuestLog.IsQuestTrivial and safe(C_QuestLog.IsQuestTrivial, qid) == true
end

local function nearestPoint(pts, player)
	local best, bd
	for _, p in ipairs(pts or {}) do
		local dp = ns.Data.Point(p.mapID, p.x, p.y)
		local d = player and ns.Route.Dist(player, dp) or 0
		if not bd or d < bd then best, bd = dp, d end
	end
	return best, bd
end

-- Is this point on mapID? Same map, or a convertible world position inside 0..1.
local function onMap(point, mapID)
	if not (point and mapID) then return nil end
	if point.mapID == mapID and point.x then return point end
	if point.inst and point.wx and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
		local _, pos = ns.safe(C_Map.GetMapPosFromWorldPos, point.inst, CreateVector2D(point.wx, point.wy), mapID)
		if type(pos) == "table" and pos.GetXY then
			local x, y = ns.safe(pos.GetXY, pos)
			x, y = ns.num(x), ns.num(y)
			if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
				return ns.Data.Decorate({ mapID = mapID, x = x, y = y })
			end
		end
	end
	return nil
end
Discover._onMap = onMap

-- Best point from a list, optionally limited to one map and/or a yard cap.
local function pickPoint(pts, player, mapID, limitYards)
	local mapped = {}
	for _, p in ipairs(pts or {}) do
		local dp = ns.Data.Point(p.mapID, p.x, p.y) or p
		if mapID then
			dp = onMap(dp, mapID)
		end
		if dp then mapped[#mapped + 1] = dp end
	end
	local best, bd = nearestPoint(mapped, player)
	if best and limitYards and bd and bd > limitYards then return nil, bd end
	return best, bd
end

-- Shared pick-up list. opts.limitYards (e.g. 900) keeps only nearby givers;
-- opts.mapID keeps only points on that zone map, with no yard cap.
-- Discover.Steps uses Nearby (yard cap) only: a far zone pin must never join the route.
-- 1.14.1: a giver from the Forever traces or the learned cache with no race
-- mask, standing in the other faction's starting zone (or its city), is that
-- faction's quest: never offer it. Game offers (C_QuestLine) are already
-- filtered by the server.
local function otherFactionStart(point)
	if not (point and ns.Zones and ns.Zones.ForMap) then return false end
	local fac = UnitFactionGroup and str((safe(UnitFactionGroup, "player")))
	if fac ~= "Horde" and fac ~= "Alliance" then return false end
	local z = ns.Zones.ForMap(point.zoneID or point.mapID)
	if not z or z.min ~= 1 then return false end
	return (z.faction == "Horde" or z.faction == "Alliance") and z.faction ~= fac
end
Discover._otherFactionStart = otherFactionStart

function Discover.Candidates(player, inLog, opts)
	opts = opts or {}
	local limitYards, mapID = opts.limitYards, opts.mapID
	local out, seen = {}, {}
	inLog = inLog or {}
	local level = ns.XP.PlayerLevel()
	local function consider(qid, point, source, lvl, title)
		if seen[qid] or inLog[qid] or not point then return end
		-- 1.7.7: never route a pick-up for a quest this character already turned in, from any
		-- source and even when the quest is not in the bundled data (e.g. Mulgore).
		if completed(qid) then return end
		if ns.Steps and ns.Steps.IsSkipped({ stepType = "ACCEPT", questID = qid }) then return end
		-- Class, race, faction, level and prerequisites: current character only, including
		-- pickups stored in the account-wide learned cache. Works with the built-in data off.
		if ns.QuestDB and ns.QuestDB.CanTake and not ns.QuestDB.CanTake(qid, level, source == "game") then return end
		-- 1.15.2: a class lead-in handed on at its turn-in NPC to a class quest that is red
		-- for you (Speak with Thun'grim -> Brutal Armor, level 30) is held back.
		local DB = ns.QuestDB
		if DB and DB.IsMyClassQuest and DB.IsMyClassQuest(qid) and ns.Forever and ns.Forever.HandoffLevel then
			local h = ns.Forever.HandoffLevel(qid)
			if h and h >= level + 5 then return end
		end
		-- PvP quests (battlemasters and PvP givers in the cities) are never suggested.
		if DB and DB.IsPvP and DB.IsPvP(qid) then return end
		-- Dungeon/raid pick-ups stay off the list unless the player turned that toggle on.
		if ns.XP and ns.XP.IsInstanceQuest and ns.XP.IsInstanceQuest(qid) and not (QuestRouteDB and QuestRouteDB.showDungeon) then
			return
		end
		local ql = levelOf(qid, lvl)
		local colour = ns.XP.Colour(ql, level, qid)
		if trivial(qid) then colour = "grey" end
		if not ns.XP.Allowed(colour) then return end
		if source ~= "game" and not (ns.QuestDB and ns.QuestDB.RaceMask and ns.QuestDB.RaceMask(qid) > 0) then
			-- a faction the learned cache saw take it wins over where the giver stands
			local L = ns.Learn and ns.Learn.Get and ns.Learn.Get(qid)
			local lf = L and L.fac
			if lf ~= "Alliance" and lf ~= "Horde" and lf ~= "Both" and otherFactionStart(point) then return end
		end
		seen[qid] = true
		out[#out + 1] = {
			questID = qid, title = title or titleOf(qid), level = ql, colour = colour, source = source,
			point = point, dist = player and ns.Route.Dist(player, point) or nil,
		}
	end

	-- 1. Blizzard quest offers
	if C_QuestLine and C_QuestLine.GetAvailableQuestLines then
		local maps = {}
		if mapID then
			maps[1] = mapID
		elseif player then
			maps[1], maps[2] = player.zoneID, player.mapID
		end
		for _, mid in ipairs(maps) do
			if mid and ns.Data and ns.Data.RequestOffers then ns.Data.RequestOffers(mid) end
			local list = mid and safe(C_QuestLine.GetAvailableQuestLines, mid)
			for _, o in ipairs(type(list) == "table" and list or {}) do
				local qid, x, y = num(o.questID), num(o.x), num(o.y)
				if qid and qid > 0 and not o.isHidden and x and y and x > 0 and y > 0 and x < 1 and y < 1 then
					local pt = ns.Data.Decorate({ mapID = mid, x = x, y = y })
					if mapID and not onMap(pt, mapID) then pt = nil end
					-- Nearby / Steps: a far game offer must not join the route.
					if pt and limitYards and player then
						local d = ns.Route.Dist(player, pt)
						if d and d > limitYards then pt = nil end
					end
					if pt then consider(qid, pt, "game", nil, str(o.questName)) end
				end
			end
		end
	end

	-- 2. Bundled Forever quest givers (QuestieDB Forever data first, then the older
	-- traces), looked up through a per-map index: only this zone's givers (and the
	-- city / home zone next to it) are checked, never the whole database.
	if ns.Forever and ns.Forever.GiversOnMap then
		local maps, mseen = {}, {}
		local function addMap(m)
			if m and not mseen[m] then mseen[m] = true; maps[#maps + 1] = m end
		end
		local function addWithCity(m)
			addMap(m)
			local home = ns.Data and ns.Data.CITY_HOME
			if home and m then
				if home[m] then addMap(home[m]) end
				for city, h in pairs(home) do if h == m then addMap(city) end end
			end
		end
		if mapID then
			addWithCity(mapID)
			if ns.Data and ns.Data.ZoneOf then addWithCity(ns.Data.ZoneOf(mapID)) end
		elseif player then
			addWithCity(player.zoneID); addWithCity(player.mapID)
		end
		local DB = ns.QuestDB
		local canTake = DB and DB.CanTake
		local isInst = ns.XP and ns.XP.IsInstanceQuest
		local showDung = QuestRouteDB and QuestRouteDB.showDungeon
		for _, m in ipairs(maps) do
			for _, qid in ipairs(ns.Forever.GiversOnMap(m)) do
				if not seen[qid] and not inLog[qid] and not completed(qid) then
					if (not canTake or canTake(qid, level))
						and (showDung or not isInst or not isInst(qid)) then
						local rec = ns.Forever.Quest(qid)
						if rec then
							local rl = num(rec.l)
							local okCol = true
							if rl and rl > 0 then
								local col = ns.XP.Colour(rl, level, qid)
								if trivial(qid) then col = "grey" end
								okCol = ns.XP.Allowed(col)
							end
							if okCol then
								local p = pickPoint(ns.Forever.StarterPoints(qid), player, mapID, limitYards)
								if p then consider(qid, p, "forever", rec.l, rec.n) end
							end
						end
					end
				end
			end
		end
	end

	-- 3. learned quest givers
	local d = QuestRouteLearnDB
	if d and d.q then
		for qid, e in pairs(d.q) do
			if e.s and not seen[qid] and not inLog[qid] then
				local p = pickPoint(ns.Learn.Points(qid, "s"), player, mapID, limitYards)
				if p then consider(qid, p, "learned", e.l, e.t) end
			end
		end
	end

	if ns.Zones and ns.Zones.QuestScore then
		local qscore = ns.Zones.QuestScore
		for i = 1, #out do
			local c = out[i]
			c._qscore = qscore(c.level, c.point and c.point.mapID, level)
		end
		table.sort(out, function(a, b)
			if a._qscore ~= b._qscore then return a._qscore > b._qscore end
			return (a.dist or 1e9) < (b.dist or 1e9)
		end)
	else
		table.sort(out, function(a, b)
			return (a.dist or 1e9) < (b.dist or 1e9)
		end)
	end
	return out
end

-- Nearby pick-ups for the route and the Nearby window: within ~900 yards only.
function Discover.Nearby(player, inLog, limit)
	local out = Discover.Candidates(player, inLog, { limitYards = NEAR_YD })
	if limit then for i = #out, limit + 1, -1 do out[i] = nil end end
	return out
end

-- Optional map pins: every eligible pick-up in this zone, including ones too far
-- to join the route. Never passed to Discover.Steps.
function Discover.AvailableInZone(player, inLog, mapID)
	mapID = mapID or (player and (player.zoneID or player.mapID))
	if not mapID then return {} end
	return Discover.Candidates(player, inLog, { mapID = mapID })
end

-- Accept steps for the route.
function Discover.Steps(player, inLog)
	local steps = {}
	if not (QuestRouteDB and QuestRouteDB.acceptSteps) then return steps end
	for _, c in ipairs(Discover.Nearby(player, inLog, QuestRouteDB.maxOffers or 8)) do
		-- fresh table: c.point may be a shared cached point (Data.Point)
		local s = ns.Data.Decorate({ mapID = c.point.mapID, x = c.point.x, y = c.point.y })
		s.stepType, s.questID, s.title = "ACCEPT", c.questID, c.title
		s.objText, s.objectives, s.level, s.colour, s.source = "Accept", {}, c.level, c.colour, c.source
		steps[#steps + 1] = s
	end
	return steps
end
