-- QuestRoute: Data.lua
-- Reads the quest log and quest locations using only APIs the client provides.
-- Every API is nil-checked and pcall-wrapped so a missing/renamed function never errors.
local ADDON, ns = ...
local Data = {}
ns.Data = Data

local sqrt = math.sqrt

local function safeReturn(ok, ...)
	if ok then return ... end
end

-- Call fn(...) safely. Returns nothing if fn is missing or errors.
local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	return safeReturn(pcall(fn, ...))
end
ns.safe = safe

-- Midnight-era "secret values" also exist in Forever. Never do math on one.
local function isSecret(v)
	if type(issecretvalue) == "function" then
		local ok, res = pcall(issecretvalue, v)
		return ok and res and true or false
	end
	return false
end
local function num(v)
	if v == nil or isSecret(v) or type(v) ~= "number" then return nil end
	return v
end
local function str(v)
	if v == nil or isSecret(v) or type(v) ~= "string" then return nil end
	return v
end
ns.num, ns.str = num, str

local MT = (Enum and Enum.UIMapType) or { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4, Micro = 5, Orphan = 6 }
Data.MapType = MT

---------------------------------------------------------------------------
-- Map helpers
---------------------------------------------------------------------------
local mapInfoCache = {}
local zoneOfCache = {}
local dataStats = { zoneOf = 0, zoneOfHits = 0, getMapInfo = 0 }

function Data.ResetStats()
	dataStats = { zoneOf = 0, zoneOfHits = 0, getMapInfo = 0 }
end
function Data.Stats()
	return dataStats
end

function Data.GetMapInfo(mapID)
	if not mapID or not C_Map then return nil end
	local c = mapInfoCache[mapID]
	if dataStats then dataStats.getMapInfo = (dataStats.getMapInfo or 0) + 1 end
	if c == nil then
		-- 1.7.11: don't remember a miss. Right after a login / character switch the map
		-- data can be briefly unavailable; caching that "nothing" broke zone matching
		-- until the next loading screen.
		c = safe(C_Map.GetMapInfo, mapID)
		if type(c) ~= "table" then return nil end
		mapInfoCache[mapID] = c
	end
	return c
end

-- All zone names -> mapID (for /qroute way <x> <y> <zone>).
function Data.FindZoneByName(name, fromMapID)
	if not name or name == "" then return nil end
	name = name:lower()
	local prefix
	for _, id in ipairs(Data.GetAllZones(fromMapID)) do
		local n = Data.MapName(id)
		if n then
			n = n:lower()
			if n == name then return id end
			if not prefix and n:sub(1, #name) == name then prefix = id end
		end
	end
	return prefix
end

function Data.MapName(mapID)
	local info = Data.GetMapInfo(mapID)
	return info and str(info.name) or nil
end

-- Climb from a micro/dungeon/orphan map up to the zone that contains it.
function Data.ZoneOf(mapID)
	local key = num(mapID) or mapID
	if key == nil then return nil end
	local cached = zoneOfCache[key]
	if cached ~= nil then
		dataStats.zoneOfHits = dataStats.zoneOfHits + 1
		return cached
	end
	dataStats.zoneOf = dataStats.zoneOf + 1
	local id, guard, ready = mapID, 0, true
	while id and guard < 10 do
		local info = Data.GetMapInfo(id)
		if not info then ready = false; break end
		local typ, parent = num(info.mapType), num(info.parentMapID)
		if not typ or typ <= MT.Zone or not parent or parent <= 0 then
			if ready and key ~= nil then zoneOfCache[key] = id end
			return id
		end
		local pinfo = Data.GetMapInfo(parent)
		if not pinfo then ready = false; break end
		if (num(pinfo.mapType) or 0) < MT.Zone then
			if ready and key ~= nil then zoneOfCache[key] = id end
			return id
		end
		id = parent
		guard = guard + 1
	end
	local out = id or mapID
	if ready and key ~= nil then zoneOfCache[key] = out end
	return out
end

-- Walk this map and its parents, stopping before a continent or world map.
-- fn(mapID) is called at each step; a true return stops the walk and
-- EachAncestor returns true. Used so a Zone-type subzone (Peak) still
-- counts as its parent zone without collapsing true cities (Orgrimmar
-- stays itself because its parent is the continent).
function Data.EachAncestor(mapID, fn)
	local id, guard = mapID, 0
	while id and guard < 10 do
		if fn(id) then return true end
		local info = Data.GetMapInfo(id)
		if not info then return false end
		local t, parent = num(info.mapType), num(info.parentMapID)
		if not parent or parent <= 0 then return false end
		local pinfo = Data.GetMapInfo(parent)
		if not pinfo or (num(pinfo.mapType) or 0) < MT.Zone then return false end
		id = parent
		guard = guard + 1
	end
	return false
end

function Data.IsAncestor(ancestor, child)
	if not (ancestor and child) then return false end
	if ancestor == child then return true end
	return Data.EachAncestor(child, function(id) return id == ancestor end)
end

-- True when two maps are the same zone, or one is a subzone/cave of the other.
function Data.SameZone(a, b)
	if not a or not b then return false end
	if a == b then return true end
	local za, zb = Data.ZoneOf(a), Data.ZoneOf(b)
	if za and zb and za == zb then return true end
	return Data.IsAncestor(a, b) or Data.IsAncestor(b, a)
end

-- The zone name a player is in (GetZoneText stays "Stonetalon Mountains"
-- inside Peak). Falls back to the highest Zone-type ancestor's name.
function Data.PlayerZoneText(player)
	if type(GetZoneText) == "function" then
		local z = str(safe(GetZoneText))
		if z and z ~= "" then return z end
	end
	if not player then return nil end
	local name
	Data.EachAncestor(player.mapID or player.zoneID, function(id)
		local info = Data.GetMapInfo(id)
		if info and num(info.mapType) == MT.Zone then name = str(info.name) end
	end)
	return name or player.zoneName
end

-- uiMapID of the continent a map belongs to (nil if not found).
function Data.ContinentOf(mapID)
	local id, guard = mapID, 0
	while id and id > 0 and guard < 12 do
		local info = Data.GetMapInfo(id)
		if not info then return nil end
		local t = num(info.mapType)
		if t == MT.Continent then return id end
		if t and t < MT.Continent then return nil end
		id = num(info.parentMapID)
		guard = guard + 1
	end
	return nil
end

-- Map-normalized (0..1) -> world yards. Returns instanceID, worldX, worldY.
function Data.WorldPos(mapID, x, y)
	if not (mapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	local inst, pos = safe(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
	if type(pos) ~= "table" or not pos.GetXY then return nil end
	local wx, wy = safe(pos.GetXY, pos)
	wx, wy = num(wx), num(wy)
	if not wx or not wy then return nil end
	return num(inst), wx, wy
end

-- Map width/height in yards (fallback when world coordinates are unavailable).
local sizeCache = {}
function Data.MapSize(mapID)
	if not mapID then return nil end
	local c = sizeCache[mapID]
	if c == nil then
		c = false
		if C_Map and C_Map.GetMapWorldSize then
			local w, h = safe(C_Map.GetMapWorldSize, mapID)
			w, h = num(w), num(h)
			if w and h and w > 0 and h > 0 then c = { w, h } end
		end
		if c then sizeCache[mapID] = c end
	end
	if c then return c[1], c[2] end
	return nil
end

-- Fill zone / continent / world fields on a point that has mapID,x,y.
function Data.Decorate(p)
	if not p or not p.mapID then return p end
	p.zoneID = Data.ZoneOf(p.mapID)
	p.zoneName = Data.MapName(p.zoneID) or Data.MapName(p.mapID)
	p.contMap = Data.ContinentOf(p.mapID)
	if p.x and p.y then
		p.inst, p.wx, p.wy = Data.WorldPos(p.mapID, p.x, p.y)
	end
	return p
end

-- Decorated point cache: learned points are reused across recomputes.
local pointCache, pointCount = {}, 0
function Data.Point(mapID, x, y)
	-- 1.7.12: only real numbers get in (a bad source can't break the route any more)
	mapID, x, y = num(mapID), num(x), num(y)
	if not (mapID and x and y) then return nil end
	local key = mapID .. ":" .. x .. ":" .. y
	local p = pointCache[key]
	if not p then
		if pointCount > 6000 then wipe(pointCache); pointCount = 0 end
		p = Data.Decorate({ mapID = mapID, x = x, y = y })
		-- only keep fully decorated points (map data may not be ready yet at login)
		if p.zoneName then
			pointCache[key] = p
			pointCount = pointCount + 1
		end
	end
	return p
end

local lastPosMap, lastPosX, lastPosY, lastPosTable, lastPosTime
function Data.GetPlayerPos()
	if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
	local nowT = GetTime and GetTime() or nil
	if lastPosTable and nowT and lastPosTime and nowT > lastPosTime and (nowT - lastPosTime) < 0.04 then
		return lastPosTable
	end
	local mapID = num(safe(C_Map.GetBestMapForUnit, "player"))
	if not mapID then return nil end
	local x, y
	local pos = safe(C_Map.GetPlayerMapPosition, mapID, "player")
	if type(pos) == "table" and pos.GetXY then
		local rx, ry = safe(pos.GetXY, pos)
		x, y = num(rx), num(ry)
	end
	if lastPosTable and mapID == lastPosMap and x == lastPosX and y == lastPosY then
		lastPosTime = nowT
		return lastPosTable
	end
	local p = Data.Decorate({ mapID = mapID, x = x, y = y })
	lastPosMap, lastPosX, lastPosY, lastPosTable, lastPosTime = mapID, x, y, p, nowT
	return p
end

function Data.IsDeadOrGhost()
	if UnitIsDeadOrGhost then
		local v = safe(UnitIsDeadOrGhost, "player")
		if v then return true end
	end
	if UnitIsGhost then
		local v = safe(UnitIsGhost, "player")
		if v then return true end
	end
	if UnitIsDead then
		local v = safe(UnitIsDead, "player")
		if v then return true end
	end
	return false
end

-- Corpse position on a map, or nil. Cached briefly so the arrow's OnUpdate
-- does not hammer the API. A deep scan of known zones runs at most once per
-- cache invalidation (death / zone change).
local corpseCache, corpseReason, corpseAt, corpseDeep
local CORPSE_TTL = 1.0

function Data.ResetCorpseCache()
	corpseCache, corpseReason, corpseAt, corpseDeep = nil, nil, nil, false
end

local function corpseXY(pos)
	if not pos then return nil end
	local x, y
	if type(pos) == "table" and pos.GetXY then
		x, y = safe(pos.GetXY, pos)
	elseif type(pos) == "table" then
		x, y = pos.x, pos.y
	end
	x, y = num(x), num(y)
	if x and y then return x, y end
	return nil
end

local function tryCorpseMap(mapID)
	if not (mapID and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return nil end
	local x, y = corpseXY(safe(C_DeathInfo.GetCorpseMapPosition, mapID))
	if not (x and y) then return nil end
	local p = Data.Decorate({ mapID = mapID, x = x, y = y })
	p.corpse = true
	p.title = "Your corpse"
	p.stepType = "CORPSE"
	return p
end

function Data.GetCorpsePos()
	local now = (GetTime and safe(GetTime)) or 0
	if type(now) ~= "number" then now = 0 end
	if corpseAt and (now - corpseAt) < CORPSE_TTL and corpseAt >= 0 then
		return corpseCache, corpseReason
	end
	corpseCache, corpseReason, corpseAt = nil, "other-zone", now
	if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then
		corpseReason = "unavailable"
		return nil, corpseReason
	end
	local maps, seen = {}, {}
	local function add(id)
		id = num(id)
		if id and not seen[id] then seen[id] = true; maps[#maps + 1] = id end
	end
	local player = Data.GetPlayerPos()
	if player then
		add(player.mapID)
		add(player.zoneID)
		add(player.contMap)
	end
	if C_Map and C_Map.GetBestMapForUnit then
		add(safe(C_Map.GetBestMapForUnit, "player"))
	end
	for _, id in ipairs(maps) do
		local p = tryCorpseMap(id)
		if p then corpseCache, corpseReason = p, nil; return p, nil end
	end
	-- One deeper scan of known zones, only if the shallow look found nothing.
	if not corpseDeep then
		corpseDeep = true
		for _, id in ipairs(Data.GetAllZones(player and player.mapID)) do
			if not seen[id] then
				local p = tryCorpseMap(id)
				if p then corpseCache, corpseReason = p, nil; return p, nil end
			end
		end
	end
	return nil, corpseReason
end

-- Every zone-type map in the world (cached), so quests in other zones are found too.
local zoneList
function Data.ResetCaches()
	zoneList = nil
	lastPosMap, lastPosX, lastPosY, lastPosTable, lastPosTime = nil, nil, nil, nil, nil
	wipe(mapInfoCache)
	wipe(zoneOfCache)
	wipe(sizeCache)
	wipe(pointCache); pointCount = 0
	Data.ResetCorpseCache()
	if ns.Zones and ns.Zones.ResetLookup then ns.Zones.ResetLookup() end
end

function Data.GetAllZones(fromMapID)
	if zoneList then return zoneList end
	local list, seen = {}, {}
	if not (fromMapID and C_Map and C_Map.GetMapChildrenInfo) then return list end
	local top, id, guard = nil, fromMapID, 0
	while id and id > 0 and guard < 12 do
		local info = Data.GetMapInfo(id)
		if not info then break end
		top = id
		if (num(info.mapType) or 0) <= MT.World then break end
		id = num(info.parentMapID)
		guard = guard + 1
	end
	if top then
		local kids = safe(C_Map.GetMapChildrenInfo, top, MT.Zone, true)
		if type(kids) == "table" then
			for _, k in ipairs(kids) do
				local mid = num(k.mapID)
				if mid and not seen[mid] then seen[mid] = true; list[#list + 1] = mid end
			end
		end
	end
	if #list > 0 then zoneList = list end
	return list
end

---------------------------------------------------------------------------
-- Quest log
---------------------------------------------------------------------------
function Data.IsQuestComplete(questID, legacyFlag)
	if C_QuestLog then
		local r = safe(C_QuestLog.ReadyForTurnIn, questID)
		if r == true then return true end
		r = safe(C_QuestLog.IsComplete, questID)
		if r == true then return true end
		if C_QuestLog.IsComplete then return false end
	end
	if IsQuestComplete then
		local r = safe(IsQuestComplete, questID)
		if r == true or r == 1 then return true end
	end
	return legacyFlag == 1 or legacyFlag == true
end

-- Failed (timer ran out, escort died): still in the log, but only abandoning it helps.
function Data.IsQuestFailed(questID, logIndex)
	if C_QuestLog and C_QuestLog.IsFailed and questID and questID > 0 then
		local r = safe(C_QuestLog.IsFailed, questID)
		if r ~= nil and not isSecret(r) then return r == true end
	end
	if GetQuestLogTitle and logIndex and logIndex > 0 then
		local _, _, _, _, _, c = safe(GetQuestLogTitle, logIndex)
		return num(c) == -1
	end
	return false
end

-- 1.7.7: Forever hides some values in combat (secret values). A quest-log scan that runs
-- while you are fighting can read blank objective text / counts. Keep the last plain values
-- per quest objective and mark the scan "stale" so Core re-reads the log when combat ends.
local lastObj = {}   -- questID -> { [i] = objective }
local staleRead = false
function Data.TakeStale() local s = staleRead; staleRead = false; return s end
function Data.ResetObjectiveCache() wipe(lastObj) end

local function objectivesModern(questID)
	local out = {}
	local list = C_QuestLog and safe(C_QuestLog.GetQuestObjectives, questID)
	if type(list) == "table" then
		local prev = lastObj[questID]
		for i, o in ipairs(list) do
			local text, have, need = str(o.text), num(o.numFulfilled), num(o.numRequired)
			local fin = o.finished
			if fin ~= nil and isSecret(fin) then fin = nil end
			if text == nil or (o.numFulfilled ~= nil and have == nil) or fin == nil then
				-- part of this objective is hidden right now
				staleRead = true
				local p = prev and prev[i]
				if p then
					out[#out + 1] = { text = text or p.text, finished = (fin == nil) and p.finished or (fin == true),
						have = have or p.have, need = need or p.need, kind = str(o.type) or p.kind }
				else
					out[#out + 1] = { text = text or "", finished = fin == true, have = have, need = need, kind = str(o.type) }
				end
			else
				out[#out + 1] = { text = text, finished = fin == true, have = have, need = need, kind = str(o.type) }
			end
		end
		if #out > 0 then lastObj[questID] = out end
	end
	return out
end

local function objectivesLegacy(logIndex)
	local out = {}
	if not (logIndex and logIndex > 0 and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard) then return out end
	local n = num(safe(GetNumQuestLeaderBoards, logIndex)) or 0
	for j = 1, n do
		local text, _, finished = safe(GetQuestLogLeaderBoard, j, logIndex)
		if text ~= nil and isSecret(text) then staleRead = true end
		text = str(text) or ""
		local have, need = text:match("(%d+)%s*/%s*(%d+)")
		out[#out + 1] = { text = text, finished = finished == true or finished == 1, have = tonumber(have), need = tonumber(need) }
	end
	return out
end

-- Modern objectives when the client gives any, else the log leaderboard. (Before 1.7.7 an
-- empty modern list was used as-is, so a client without GetQuestObjectives data never
-- showed counts or progress.)
local function objectivesFor(qid, logIndex)
	if qid > 0 then
		local m = objectivesModern(qid)
		if #m > 0 then return m end
	end
	local l = objectivesLegacy(logIndex)
	-- a quest that had objectives a moment ago still has them: read the log again soon
	if #l == 0 and lastObj[qid] then staleRead = true; return lastObj[qid] end
	return l
end

-- True only for a real true/1 flag. Secret values (Midnight-style, also present
-- on Forever) must not be used in `if` / `not` — they can error, or be truthy
-- and make `not info.isHidden` drop every quest.
local function flag(v)
	if v == nil or isSecret(v) then return false end
	return v == true or v == 1
end

local function logLength()
	local n, nq = 0, 0
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
		local a, b = safe(C_QuestLog.GetNumQuestLogEntries)
		n, nq = num(a) or 0, num(b) or 0
	end
	if n == 0 and GetNumQuestLogEntries then
		local a, b = safe(GetNumQuestLogEntries)
		n, nq = num(a) or 0, num(b) or nq
	end
	return n, nq
end

-- One log row. Prefers C_QuestLog.GetInfo (table or GetQuestLogTitle-shaped
-- multi-returns), then fills gaps from GetQuestLogTitle / GetQuestIDForLogIndex.
local function rowAt(i)
	local title, level, isHeader, isCollapsed, isComplete, isHidden, questID
	if C_QuestLog and C_QuestLog.GetInfo then
		local a, b, c, d, e, f, g, h = safe(C_QuestLog.GetInfo, i)
		if type(a) == "table" then
			title = str(a.title)
			level = num(a.level)
			isHeader, isCollapsed = flag(a.isHeader), flag(a.isCollapsed)
			isHidden, isComplete = flag(a.isHidden), flag(a.isComplete)
			questID = num(a.questID)
		elseif type(a) == "string" then
			title = str(a)
			level = num(b)
			isHeader, isCollapsed = flag(d), flag(e)
			isComplete, questID = f, num(h)
		end
	end
	if GetQuestLogTitle then
		local t, lv, _, ih, icol, icom, _, qid = safe(GetQuestLogTitle, i)
		if not title then title = str(t) end
		if not level then level = num(lv) end
		if ih ~= nil then isHeader = flag(ih) end
		if icol ~= nil then isCollapsed = flag(icol) end
		if icom ~= nil then isComplete = icom end
		if not (questID and questID > 0) then questID = num(qid) end
	end
	if not (questID and questID > 0) and C_QuestLog and C_QuestLog.GetQuestIDForLogIndex then
		questID = num(safe(C_QuestLog.GetQuestIDForLogIndex, i))
	end
	if (not title or title == "") and C_QuestLog and C_QuestLog.GetTitleForLogIndex then
		title = str(safe(C_QuestLog.GetTitleForLogIndex, i))
	end
	return {
		title = title, level = level, isHeader = isHeader, isCollapsed = isCollapsed,
		isComplete = isComplete, isHidden = isHidden, questID = questID,
	}
end

function Data.CollectQuests()
	local quests = {}
	local stats = { entries = 0, quests = 0, headers = 0, hidden = 0, noID = 0, collapsed = 0, numQuests = 0 }
	local n, nq = logLength()
	stats.entries, stats.numQuests = n, nq or 0
	local header
	for i = 1, n do
		local row = rowAt(i)
		if row.isHeader then
			header = row.title
			stats.headers = stats.headers + 1
			if row.isCollapsed then stats.collapsed = stats.collapsed + 1 end
		elseif row.isHidden then
			stats.hidden = stats.hidden + 1
		elseif row.title or (row.questID and row.questID > 0) then
			local qid = (row.questID and row.questID > 0) and row.questID or -i
			if not (row.questID and row.questID > 0) then stats.noID = stats.noID + 1 end
			local complete
			if row.questID and row.questID > 0 then
				complete = Data.IsQuestComplete(row.questID, row.isComplete)
			else
				complete = flag(row.isComplete)
			end
			quests[#quests + 1] = {
				questID = qid,
				title = row.title or ("Quest " .. qid),
				header = header,
				level = row.level,
				logIndex = i,
				complete = complete,
				failed = not complete and Data.IsQuestFailed(qid, i) or nil,
				objectives = objectivesFor(qid, i),
			}
		end
	end
	-- 1.7.11: quests the log scan could not see. A collapsed quest-log header hides its
	-- quests from the scan (after a relog / character switch the client can bring headers
	-- back collapsed), which emptied the guide ("No quests in this zone") while the quests
	-- were still in the log. Recover them from the tracker's watch list and from the quest
	-- IDs this character had in its log last time, but only when the game confirms you
	-- are still on the quest.
	local have, titles = {}, {}
	for _, q in ipairs(quests) do
		if q.questID and q.questID > 0 then have[q.questID] = true end
		if q.title then titles[q.title] = true end
	end
	local recovered = Data.RecoverHidden(have, titles)
	for _, q in ipairs(recovered) do quests[#quests + 1] = q end
	stats.recovered = #recovered
	stats.quests = #quests
	Data.RememberLog(quests)
	return quests, stats
end

-- Per character: questID -> quest-log header, refreshed by every scan.
local function charLog()
	QuestRouteCharDB = QuestRouteCharDB or {}
	QuestRouteCharDB.logQuests = QuestRouteCharDB.logQuests or {}
	return QuestRouteCharDB.logQuests
end

-- Is the player on this quest, per the game? true / false / nil (can't tell).
function Data.IsOnQuest(qid)
	if not (qid and qid > 0) then return false end
	if C_QuestLog and C_QuestLog.IsOnQuest then
		local r = safe(C_QuestLog.IsOnQuest, qid)
		if r == true then return true end
		if r == false then return false end
	end
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local i = num(safe(C_QuestLog.GetLogIndexForQuestID, qid))
		if i and i > 0 then return true end
	end
	if GetQuestLogIndexByID then
		local i = num(safe(GetQuestLogIndexByID, qid))
		if i and i > 0 then return true end
	end
	return nil
end

local function watchedIDs()
	local out = {}
	if C_QuestLog and C_QuestLog.GetNumQuestWatches and C_QuestLog.GetQuestIDForQuestWatchIndex then
		local n = num(safe(C_QuestLog.GetNumQuestWatches)) or 0
		for i = 1, math.min(n, 50) do
			local id = num(safe(C_QuestLog.GetQuestIDForQuestWatchIndex, i))
			if id and id > 0 then out[#out + 1] = id end
		end
	end
	return out
end

function Data.RecoverHidden(have, titles)
	titles = titles or {}
	local out = {}
	local log = charLog()
	local cands, seen = {}, {}
	for _, id in ipairs(watchedIDs()) do if not seen[id] then seen[id] = true; cands[#cands + 1] = id end end
	for id in pairs(log) do if type(id) == "number" and not seen[id] then seen[id] = true; cands[#cands + 1] = id end end
	table.sort(cands)
	for _, qid in ipairs(cands) do
		if not have[qid] and Data.IsOnQuest(qid) == true then
			local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and str(safe(C_QuestLog.GetTitleForQuestID, qid))
			local rec = type(log[qid]) == "table" and log[qid] or {}
			title = title or rec.t
			-- a quest the scan already listed by title only (no ID) is not a hidden one
			if title and not titles[title] then
				local level = (C_QuestLog and C_QuestLog.GetQuestDifficultyLevel and num(safe(C_QuestLog.GetQuestDifficultyLevel, qid))) or rec.l
				out[#out + 1] = {
					questID = qid, title = title, header = rec.h, level = level,
					complete = Data.IsQuestComplete(qid), objectives = objectivesFor(qid, 0),
					recovered = true,
				}
				have[qid] = true
			end
		end
	end
	return out
end

-- Remember this scan's quests for the next login, and forget quests the game says are gone.
function Data.RememberLog(quests)
	local log = charLog()
	local now = {}
	for _, q in ipairs(quests or {}) do
		if q.questID and q.questID > 0 then
			now[q.questID] = true
			local prev = type(log[q.questID]) == "table" and log[q.questID] or {}
			log[q.questID] = { t = q.title, h = q.header or prev.h, l = q.level or prev.l }
		end
	end
	for id in pairs(log) do
		if not now[id] and Data.IsOnQuest(id) ~= true then log[id] = nil end
	end
end
function Data.ForgetLogQuest(qid) local log = charLog(); if qid then log[qid] = nil; lastObj[qid] = nil end end

---------------------------------------------------------------------------
-- Locations
---------------------------------------------------------------------------
local function validXY(x, y) return x and y and x > 0 and y > 0 and x < 1 and y < 1 end

-- Ask the client where each quest's POI is on every zone map.
function Data.ScanPOIs(zones, wanted)
	local found = {}
	if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then return found end
	for _, mapID in ipairs(zones) do
		local list = safe(C_QuestLog.GetQuestsOnMap, mapID)
		if type(list) == "table" then
			for _, p in ipairs(list) do
				local qid, x, y = num(p.questID), num(p.x), num(p.y)
				if qid and wanted[qid] and not found[qid] and validXY(x, y) then
					found[qid] = { mapID = mapID, x = x, y = y }
				end
			end
		end
	end
	return found
end

local function firstOpenObjective(q)
	for _, o in ipairs(q.objectives or {}) do
		if not o.finished and o.text ~= "" then return o.text end
	end
	return nil
end

---------------------------------------------------------------------------
-- Choosing a location from several sources
--   forever : Forever-verified mob / object / item-drop spawns from bundled traces/fixes
--   learned : where this account saw the objective tick, or the giver/turn-in NPC
--   game    : Blizzard's quest POI, waypoint, or shaded-area centre
-- For an in-progress kill / collect / gather quest, spawn and learned points for
-- incomplete objectives are preferred (nearest cluster to the player). The game's
-- marker or POI centre is used only when no spawn is known. Finished quests still
-- prefer the game's turn-in marker, then Forever / learned finishers.
-- Classic / CMaNGOS coordinates are never used. If no source has a point, the
-- quest stays "no location". Points are grouped into clusters ~150 yd wide; the
-- route goes to the cluster with the best mix of closeness and evidence, and to
-- the member point nearest you inside it.
---------------------------------------------------------------------------
local CLUSTER_YD = 150
local W_FOREVER = 3

local function addCands(cands, pts, src, weightFn, sameZoneAs)
	for _, pt in ipairs(pts or {}) do
		local p = Data.Point(pt.mapID, pt.x, pt.y)
		if p and (not sameZoneAs or Data.SameZone(p.zoneID, sameZoneAs)) then
			cands[#cands + 1] = { p = p, w = weightFn(pt), src = src }
		end
	end
end

function Data.PickCluster(cands, player)
	if #cands == 0 then return nil end
	local dist = ns.Route.Dist
	local clusters = {}
	for _, c in ipairs(cands) do
		local home
		for _, k in ipairs(clusters) do
			if dist(k.anchor, c.p) <= CLUSTER_YD then home = k; break end
		end
		if not home then
			home = { anchor = c.p, w = 0, members = {}, src = {} }
			clusters[#clusters + 1] = home
		end
		home.w = home.w + c.w
		home.members[#home.members + 1] = c
		home.src[c.src] = (home.src[c.src] or 0) + c.w
	end
	local havePos = player and (player.wx or player.x)
	local best, bestScore
	for _, k in ipairs(clusters) do
		local score
		if havePos then
			score = dist(player, k.anchor) / (1 + 0.15 * math.min(k.w, 12))
		else
			score = -k.w
		end
		if not bestScore or score < bestScore then best, bestScore = k, score end
	end
	-- the member nearest the player (or the heaviest one when we don't know where we are)
	local target, td, src
	for _, m in ipairs(best.members) do
		local d = havePos and dist(player, m.p) or -m.w
		if not td or d < td then target, td, src = m.p, d, m.src end
	end
	-- report the strongest source in the chosen cluster
	local top, topW = src, -1
	for s_, w in pairs(best.src) do if w > topW then top, topW = s_, w end end
	return target, top, #clusters
end

local function blizzLocation(q, found, player)
	local loc = q.questID and found[q.questID]
	if not loc and q.questID and q.questID > 0 and C_QuestLog and C_QuestLog.GetNextWaypoint then
		-- Blizzard's own "next waypoint" (used when the target is in another zone).
		local wm, wx, wy = safe(C_QuestLog.GetNextWaypoint, q.questID)
		wm, wx, wy = num(wm), num(wx), num(wy)
		if wm and validXY(wx, wy) then loc = { mapID = wm, x = wx, y = wy, waypoint = true } end
	end
	if not loc and q.questID and q.questID > 0 and C_QuestLog and C_QuestLog.GetNextWaypointForMap and player and player.mapID then
		local wx, wy = safe(C_QuestLog.GetNextWaypointForMap, q.questID, player.mapID)
		wx, wy = num(wx), num(wy)
		if validXY(wx, wy) then loc = { mapID = player.mapID, x = wx, y = wy, waypoint = true } end
	end
	if not loc and q.questID and q.questID > 0 and QuestPOIGetIconInfo and player and player.mapID then
		-- Legacy POI API (Classic-era clients). Coordinates are for the player's current map.
		local _, px, py = safe(QuestPOIGetIconInfo, q.questID)
		px, py = num(px), num(py)
		if validXY(px, py) then loc = { mapID = player.mapID, x = px, y = py } end
	end
	return loc
end

local function countW(pt) return math.min(pt.count or 1, 6) end

-- Where should a quest-log quest send you? Returns point, source, areas, waypoint.
-- Locations come only from Blizzard POIs/waypoints and from what this account has learned.
local function foreverCands(qid, kind)
	local F = ns.Forever
	if not (F and qid and qid > 0) then return end
	if kind == "f" then return F.FinisherPoints(qid) end
	if kind == "o" then return F.ObjectivePoints(qid) end
	return F.StarterPoints(qid)
end

local function wForever(pt) return W_FOREVER end

local function candPoints(cands)
	local out = {}
	for _, c in ipairs(cands) do out[#out + 1] = c.p end
	return out
end

-- The route is this zone's (a capital and its zone are one area), so a spot here wins over a
-- nearer or better known one somewhere else.
local function preferHere(cands, player)
	if not (ns.Loop and ns.Loop.Enabled() and player and player.zoneID) then return cands end
	local here, zones = {}, {}
	for _, c in ipairs(cands) do
		local z = c.p.zoneID or 0
		if zones[z] == nil then zones[z] = Data.InCurrentZone({ zoneID = c.p.zoneID, mapID = c.p.mapID }, player) and true or false end
		if zones[z] then here[#here + 1] = c end
	end
	return #here > 0 and here or cands
end

function Data.ChooseLocation(q, found, player)
	local blizz = blizzLocation(q, found, player)
	local qid = q.questID
	local learned = ns.Learn and qid and qid > 0
	local blizzP = blizz and Data.Point(blizz.mapID, blizz.x, blizz.y)

	if q.complete then
		if blizzP then return blizzP, "game", 1, blizz.waypoint end
		local cands = {}
		addCands(cands, foreverCands(qid, "f"), "forever", wForever)
		if learned then addCands(cands, ns.Learn.Points(qid, "f"), "learned", countW) end
		local p, src, areas = Data.PickCluster(preferHere(cands, player), player)
		return p, src, areas
	end

	-- In-progress: nearest spawn / node / drop for incomplete objectives first.
	-- The game's shaded-area marker is only a fallback when no spawn is known.
	local cands = {}
	local zoneLock = blizzP and blizzP.zoneID or nil
	local spawnPts
	if ns.Forever and ns.Forever.IncompleteObjectivePoints then
		spawnPts = ns.Forever.IncompleteObjectivePoints(qid, q.objectives)
	else
		spawnPts = foreverCands(qid, "o")
	end
	addCands(cands, spawnPts, "forever", wForever, zoneLock)
	for i, o in ipairs(q.objectives or {}) do
		if not o.finished then
			if learned then addCands(cands, ns.Learn.Points(qid, "o", i), "learned", countW, zoneLock) end
		end
	end
	cands = preferHere(cands, player)
	local p, src, areas = Data.PickCluster(cands, player)
	if p then return p, src, areas, nil, candPoints(cands) end
	if blizzP then return blizzP, "game", 1, blizz and blizz.waypoint end
	return nil
end

-- Returns stops (with a location), unknown (no location) and skipped.
function Data.Locate(quests, player)
	Data.locateErrors, Data.lastLocateError = 0, nil
	local wanted = {}
	for _, q in ipairs(quests) do if q.questID and q.questID > 0 then wanted[q.questID] = true end end

	-- Scan the player's map and zone first so they win ties, then every zone in the world.
	local zones, seen = {}, {}
	local function add(id) if id and not seen[id] then seen[id] = true; zones[#zones + 1] = id end end
	if player then add(player.mapID); add(player.zoneID) end
	for _, id in ipairs(Data.GetAllZones(player and player.mapID)) do add(id) end

	local found = Data.ScanPOIs(zones, wanted)
	local stops, unknown, skipped = {}, {}, {}

	for _, q in ipairs(quests) do
		local s = {
			questID = q.questID, title = q.title, header = q.header, level = q.level,
			complete = q.complete, objectives = q.objectives, logIndex = q.logIndex,
			stepType = q.complete and "TURNIN" or "DO", failed = q.failed,
		}
		s.objText = q.complete and "Turn in" or firstOpenObjective(q) or "In progress"
		s.colour = ns.XP and ns.XP.Colour(q.level, nil, q.questID) or nil

		if ns.Steps and ns.Steps.IsSkipped(s) then
			skipped[#skipped + 1] = s
		else
			-- 1.7.12: one bad quest can't abort the whole pass; it is listed without a location
			local okLoc, p, src, areas, waypoint, objPoints = pcall(Data.ChooseLocation, q, found, player)
			if not okLoc then
				Data.locateErrors = (Data.locateErrors or 0) + 1
				Data.lastLocateError = "quest " .. tostring(q.questID) .. ": " .. tostring(p)
				p = nil
			end
			if p then
				s.mapID, s.x, s.y, s.waypoint = p.mapID, p.x, p.y, waypoint
				s.source, s.areas, s.objPoints = src, areas, objPoints
				Data.Decorate(s)
				stops[#stops + 1] = s
			else
				if q.questID and q.questID > 0 and C_QuestLog and C_QuestLog.GetDistanceSqToQuest then
					local d2, onCont = safe(C_QuestLog.GetDistanceSqToQuest, q.questID)
					d2 = num(d2)
					if d2 and d2 >= 0 then s.distOnly = sqrt(d2); s.onContinent = onCont end
				end
				unknown[#unknown + 1] = s
			end
		end
	end

	-- "Accept" steps: quests you could pick up nearby (game offers and learned givers).
	if ns.Discover then
		local okD, offers = pcall(ns.Discover.Steps, player, wanted)
		if okD and type(offers) == "table" then
			for _, o in ipairs(offers) do stops[#stops + 1] = o end
		elseif not okD then
			Data.locateErrors = (Data.locateErrors or 0) + 1
			Data.lastLocateError = "pick-ups: " .. tostring(offers)
		end
	end

	table.sort(unknown, function(a, b)
		if a.distOnly and b.distOnly then return a.distOnly < b.distOnly end
		if a.distOnly or b.distOnly then return a.distOnly ~= nil end
		return (a.title or "") < (b.title or "")
	end)
	return stops, unknown, skipped
end

---------------------------------------------------------------------------
-- Quest offers: ask the client to load questline data for a map once per zone visit
---------------------------------------------------------------------------
local requested = {}
function Data.RequestOffers(mapID)
	if not mapID or requested[mapID] then return end
	requested[mapID] = true
	if C_QuestLine and C_QuestLine.RequestQuestLinesForMap then safe(C_QuestLine.RequestQuestLinesForMap, mapID) end
end
function Data.ResetOfferRequests() wipe(requested) end

---------------------------------------------------------------------------
-- Quest item (the "special item" Blizzard shows in the objective tracker)
---------------------------------------------------------------------------
function Data.GetQuestItem(stop)
	if not stop then return nil end
	-- An item id written on the step / route data wins when present.
	local raw = stop.itemID or stop.itemId or stop.useItem or stop.item
	if type(raw) == "table" then raw = raw.id or raw.itemID or raw[1] end
	raw = num(raw)
	if raw and raw > 0 then
		local name, link, tex
		if GetItemInfo then
			local ok, n, l, _, _, _, _, _, _, texture = pcall(GetItemInfo, raw)
			if ok then name, link, tex = n, l, texture end
		end
		if (not tex) and C_Item and C_Item.GetItemIconByID then
			local ok, t = pcall(C_Item.GetItemIconByID, raw)
			if ok then tex = t end
		end
		if (not name) and C_Item and C_Item.GetItemNameByID then
			local ok, n = pcall(C_Item.GetItemNameByID, raw)
			if ok then name = n end
		end
		local charges
		if GetItemCount then
			local ok, n = pcall(GetItemCount, raw, false, true)
			if ok then charges = num(n) end
		end
		return { id = raw, link = str(link) or ("item:" .. raw), name = str(name), texture = tex, charges = charges }
	end
	if not stop.questID or stop.questID <= 0 or stop.stepType == "ACCEPT" then return nil end
	if not GetQuestLogSpecialItemInfo then return nil end
	local logIndex = stop.logIndex
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		logIndex = num(safe(C_QuestLog.GetLogIndexForQuestID, stop.questID)) or logIndex
	end
	if not logIndex then return nil end
	local link, tex, charges, showWhenComplete = safe(GetQuestLogSpecialItemInfo, logIndex)
	link = str(link)
	if not link then return nil end
	if stop.complete and not showWhenComplete then return nil end
	return { link = link, texture = tex, charges = num(charges), logIndex = logIndex, id = num(link:match("item:(%d+)")) }
end

function Data.StepWantsHearth(stop)
	if not stop or type(stop.travel) ~= "table" then return false end
	if stop.travel.mode == "hearth" then return true end
	for _, st in ipairs(stop.travel.steps or {}) do
		if st.mode == "hearth" then return true end
	end
	return false
end

---------------------------------------------------------------------------
-- Current-zone filter
---------------------------------------------------------------------------
-- A step belongs to a zone if its objective/turn-in location is in that zone,
-- or, when it has no location, if the quest-log header names that zone.
-- Subzones and caves count as the parent zone: Micro/Dungeon/Orphan maps
-- climb through ZoneOf, and a Zone-type child map (e.g. Stonetalon Peak)
-- still matches its parent via SameZone / GetZoneText. Missing coordinates
-- never hide a log quest that belongs to this zone; it is listed as unknown.
function Data.ZoneIDFromHeader(header, player)
	if not header or header == "" then return nil end
	local h = header:lower()
	local start = player and (player.mapID or player.zoneID)
	if start then
		local hit
		Data.EachAncestor(start, function(id)
			local n = Data.MapName(id)
			if n and n:lower() == h then hit = id; return true end
		end)
		if hit then return hit end
	end
	local zt = Data.PlayerZoneText(player)
	if zt and zt:lower() == h then
		return player and (player.zoneID or player.mapID)
	end
	return Data.FindZoneByName(header, player and (player.mapID or player.zoneID))
end

function Data.StepZoneID(s, player)
	if not s then return nil end
	if s.zoneID then return s.zoneID end
	if s.mapID then return Data.ZoneOf(s.mapID) end
	return Data.ZoneIDFromHeader(s.header, player)
end

-- 1.14.1: a capital and the zone it sits in are one questing area for the
-- zone filter (Undercity/Brill, Thunder Bluff/Mulgore, Darnassus/Teldrassil,
-- Ironforge/Dun Morogh, Stormwind/Elwynn, Orgrimmar/Durotar). The client
-- parents these cities to the continent, so without this the guide went empty
-- in Undercity while every quest was out in Tirisfal (and back).
local CITY_HOME = { [1453] = 1429, [1454] = 1411, [1455] = 1426, [1456] = 1412, [1457] = 1438, [1458] = 1420 }
Data.CITY_HOME = CITY_HOME
local function cityPair(a, b)
	local ha, hb = CITY_HOME[a], CITY_HOME[b]
	return (ha and Data.SameZone(ha, b)) or (hb and Data.SameZone(hb, a)) or false
end

-- Inside a dungeon, raid or battleground.
function Data.InInstance()
	if not IsInInstance then return false end
	local inside, kind = safe(IsInInstance)
	return inside and kind ~= "none" and true or false
end

function Data.InCurrentZone(s, player)
	if not s then return false end
	local pz = player and player.zoneID
	-- An instance has no map we know, or none at all: only the quests filed under its name
	-- belong here, not the whole log.
	if Data.InInstance() and not (pz and ns.Zones and ns.Zones.ForMap and ns.Zones.ForMap(pz)) then
		local sz, zt = Data.StepZoneID(s, player), Data.PlayerZoneText(player)
		if pz and sz and sz == pz then return true end
		return zt and s.header and s.header:lower() == zt:lower() or false
	end
	if not pz then return true end -- don't hide anything if we don't know where the player is
	-- 1.7.11: same when the client can't (yet) tell us what that map is, or it is a
	-- continent / world map (seen briefly after a login or character switch)
	local pinfo = Data.GetMapInfo(pz)
	local pt = pinfo and num(pinfo.mapType)
	if not pinfo or (pt and pt < MT.Zone) then
		-- 1.20.0: the map you stand on is unreadable or not a zone (seen in Alterac
		-- Mountains). When the zone name is one we know, filter by that zone instead of
		-- letting every quest in the log through; otherwise keep everything (1.7.11).
		local zt = Data.PlayerZoneText(player)
		local zi = zt and ns.Zones and ns.Zones.ForName and ns.Zones.ForName(zt)
		local zid = zi and num(zi.mapID)
		if not zid or zid == pz then return true end
		pz = zid
	end
	local sz = Data.StepZoneID(s, player)
	if sz and Data.SameZone(sz, pz) then return true end
	if sz and cityPair(sz, pz) then return true end
	local zt = Data.PlayerZoneText(player)
	if zt then
		local zl = zt:lower()
		if sz then
			local n = Data.MapName(sz)
			if n and n:lower() == zl then return true end
		end
		if s.header and s.header:lower() == zl then return true end
	end
	-- a quest-log header naming the city's home zone (or the city, from its zone)
	local home = CITY_HOME[pz]
	if not home then
		for city, h in pairs(CITY_HOME) do if Data.SameZone(h, pz) then home = city; break end end
	end
	if home and s.header then
		local n = Data.MapName(home)
		if n and n:lower() == s.header:lower() then return true end
	end
	return false
end

function Data.FilterByZone(stops, unknown, player)
	local kept, keptU, hidden = {}, {}, 0
	for _, s in ipairs(stops or {}) do
		if Data.InCurrentZone(s, player) then kept[#kept + 1] = s else hidden = hidden + 1 end
	end
	for _, s in ipairs(unknown or {}) do
		if Data.InCurrentZone(s, player) then keptU[#keptU + 1] = s else hidden = hidden + 1 end
	end
	return kept, keptU, hidden
end

---------------------------------------------------------------------------
-- Area / blob objectives (shaded regions on the map)
---------------------------------------------------------------------------
-- Forever's own new-player tutorial uses GetQuestPOIBlobCount(questID) > 0
-- to decide whether a quest is drawn as a shaded area rather than a point.
-- Returns true, false, or nil when the API is missing or errors (callers
-- should then keep normal arrow behaviour).
function Data.IsAreaObjective(s)
	if not s or s.manual then return false end
	if s.stepType == "TURNIN" or s.stepType == "ACCEPT" or s.stepType == "WAY" then return false end
	if s.waypoint then return false end -- GetNextWaypoint is a specific travel point
	local qid = s.questID
	if not qid or qid <= 0 then return nil end
	if type(GetQuestPOIBlobCount) ~= "function" then return nil end
	local ok, n = pcall(GetQuestPOIBlobCount, qid)
	if not ok or type(n) ~= "number" then return nil end
	return n > 0
end

-- 1.7.3: a shaded area no longer hides the arrow while you are in that zone.
-- The arrow points at the nearest spawn or, if none is known, the POI centre.
-- Kept so callers still have a safe predicate; it always returns false.
function Data.SuppressAreaArrow(s, player)
	return false
end

