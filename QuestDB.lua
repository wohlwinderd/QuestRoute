-- QuestRoute: QuestDB.lua
-- Quest eligibility and metadata: recommended and minimum levels, race/class limits,
-- giver faction, prerequisites, exclusive groups and dungeon flags. The data is the
-- bundled Forever data (Data/QDB_*.lua from QuestieDB's Forever flavor, then the older
-- Data/Forever_*.lua traces) read through ns.Forever. DB.Register is kept for tests and
-- the optional zone files of older builds; 1.15.0 ships none (no Classic data).
local ADDON, ns = ...
local DB = {}
ns.QuestDB = DB

local safe, num, str = ns.safe, ns.num, ns.str
local floor = math.floor

local quests = {}      -- questID -> raw entry
local zoneOf = {}      -- questID -> registered zone key
local hintMap = {}     -- zone key -> uiMapID used as a projection hint (0 = none)
local zones = {}       -- ordered zone keys
local weakV = { __mode = "v" }
local cache = setmetatable({}, weakV)       -- questID -> converted record
local pointCache = setmetatable({}, weakV)  -- "cont:x:y" -> {mapID, x, y}

-- Entry field indices
local NAME, QLEVEL, MINLEVEL, RACES, CLASSES, PREV, STARTERS, ENDERS, OBJECTIVES, CONF = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
DB.CONFIDENCE = { [1] = "Classic 1.12 data (cmangos classic-db), not yet seen in Forever", [2] = "confirmed in Forever" }

function DB.Register(zoneKey, uiMapID, list)
	if type(list) ~= "table" then return end
	if not hintMap[zoneKey] then zones[#zones + 1] = zoneKey end
	hintMap[zoneKey] = uiMapID or 0
	for qid, e in pairs(list) do
		if type(qid) == "number" and type(e) == "table" and type(e[NAME]) == "string" then
			quests[qid], zoneOf[qid] = e, zoneKey
		end
	end
end

-- Eligibility-only class / race / min-level masks (Data/ClassMasks.lua). No coordinates.
local classMasks = {} -- qid -> { c, r, m }
function DB.RegisterMasks(list)
	if type(list) ~= "table" then return end
	for qid, e in pairs(list) do
		if type(qid) == "number" and type(e) == "table" then
			classMasks[qid] = {
				c = num(e[1] or e.c) or 0,
				r = num(e[2] or e.r) or 0,
				m = num(e[3] or e.m) or 0,
			}
		end
	end
end

function DB.Enabled() return not QuestRouteDB or QuestRouteDB.useQuestDB ~= false end
function DB.Count()
	local n, per = 0, {}
	for qid in pairs(quests) do n = n + 1; local z = zoneOf[qid]; per[z] = (per[z] or 0) + 1 end
	return n, per
end
function DB.Zones() return zones end
function DB.Raw(qid) return quests[qid] end
function DB.Reset() wipe(cache); wipe(pointCache) end

---------------------------------------------------------------------------
-- World -> map. The axis order of the world vector is checked against the zone hint the
-- first few times (a point should land inside its own zone), then remembered.
---------------------------------------------------------------------------
local swap        -- nil = undecided; false = (x, y); true = (y, x)
local votes = { [false] = 0, [true] = 0 }

local function project(cont, a, b, override)
	if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local m, pos = safe(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(a, b), override)
	m = num(m)
	if not (m and type(pos) == "table" and pos.GetXY) then return nil end
	local x, y = safe(pos.GetXY, pos)
	x, y = num(x), num(y)
	if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return m, x, y
end

local function toMap(cont, wx, wy, hint)
	local key = cont .. ":" .. wx .. ":" .. wy
	local c = pointCache[key]
	if c ~= nil then return c or nil end
	local function try(s)
		local a, b = wx, wy
		if s then a, b = wy, wx end
		local m, x, y
		if hint and hint > 0 then m, x, y = project(cont, a, b, hint) end
		if not m then m, x, y = project(cont, a, b, nil) end
		return m, x, y
	end
	local m, x, y
	if swap == nil then
		local m1, x1, y1 = try(false)
		local m2, x2, y2 = try(true)
		if m1 then votes[false] = votes[false] + 1 end
		if m2 then votes[true] = votes[true] + 1 end
		if votes[false] + votes[true] >= 8 and votes[false] ~= votes[true] then swap = votes[true] > votes[false] end
		if m1 and (not m2 or votes[false] >= votes[true]) then m, x, y = m1, x1, y1 else m, x, y = m2, x2, y2 end
	else
		m, x, y = try(swap)
	end
	c = m and { mapID = m, x = x, y = y } or false
	pointCache[key] = c
	return c or nil
end
DB._toMap = toMap
function DB._resetAxis() swap = nil; votes[false], votes[true] = 0, 0 end

local function convert(list, hint, out, weight)
	out = out or {}
	for _, p in ipairs(type(list) == "table" and list or {}) do
		local cont, wx, wy, n = num(p[1]), num(p[2]), num(p[3]), num(p[4])
		if cont and wx and wy then
			local pt = toMap(cont, wx, wy, hint)
			if pt then
				out[#out + 1] = { mapID = pt.mapID, x = pt.x, y = pt.y, count = weight and math.min(n or 1, weight) or (n or 1) }
			end
		end
	end
	return out
end

local function giverPoints(list, hint)
	local pts, names = {}, {}
	for _, g in ipairs(type(list) == "table" and list or {}) do
		if g[1] ~= "I" then convert(g[4], hint, pts) end
		names[#names + 1] = g[3]
	end
	return pts, names
end

-- Same shape the rest of the addon uses: { name, level, reqLevel, starters, finishers, groups, conf }
-- groups: { name (lower case), kind "monster"|"object"|"item", npcs = {ids}, items = {ids}, points }
function DB.Quest(qid)
	if not (qid and qid > 0 and DB.Enabled()) then return nil end
	local c = cache[qid]
	if c ~= nil then return c or nil end
	c = false
	local e = quests[qid]
	local f = not e and ns.Forever and ns.Forever.Quest(qid)
	if f then
		-- bundled Forever record: objective groups by creature / item name (for nameplates
		-- and tooltips). Locations stay in Forever.lua.
		local F = ns.Forever
		local groups = {}
		for _, id in ipairs(f.on or {}) do
			local n = F.NpcName and F.NpcName(id)
			groups[#groups + 1] = { kind = "monster", name = n and n:lower() or nil, npcs = { id }, items = {}, points = {} }
		end
		for _, id in ipairs(f.oi or {}) do
			local n = F.ItemName and F.ItemName(id)
			local g = { kind = "item", name = n and n:lower() or nil, npcs = {}, items = { id }, points = {} }
			local drop = F.Item and F.Item(id)
			for _, nid in ipairs(drop and drop.n or {}) do g.npcs[#g.npcs + 1] = nid end
			groups[#groups + 1] = g
		end
		c = { name = f.n, level = num(f.l), reqLevel = num(f.m), starters = {}, finishers = {},
			starterNames = {}, enderNames = {}, groups = groups, conf = 2, zone = f.z }
	end
	if e then
		local hint = hintMap[zoneOf[qid]]
		local starters, starterNames = giverPoints(e[STARTERS], hint)
		local finishers, enderNames = giverPoints(e[ENDERS], hint)
		local groups = {}
		for _, o in ipairs(type(e[OBJECTIVES]) == "table" and e[OBJECTIVES] or {}) do
			local kind = (o[1] == "M" and "monster") or (o[1] == "O" and "object") or "item"
			local g = { kind = kind, name = str(o[3]) and o[3]:lower() or nil, npcs = {}, items = {}, count = num(o[4]),
				points = convert(o[5], hint, nil, 6) }
			if o[1] == "M" then g.npcs[1] = o[2] end
			if o[1] == "I" then
				g.items[1] = o[2]
				for _, id in ipairs(type(o[6]) == "table" and o[6] or {}) do g.npcs[#g.npcs + 1] = id end
			end
			groups[#groups + 1] = g
		end
		c = {
			name = e[NAME], level = num(e[QLEVEL]), reqLevel = num(e[MINLEVEL]),
			starters = starters, finishers = finishers, starterNames = starterNames, enderNames = enderNames,
			groups = groups, conf = num(e[CONF]) or 1, zone = zoneOf[qid],
		}
	end
	cache[qid] = c
	return c or nil
end

-- Which objective group does an in-game objective line belong to? (longest name contained in it)
function DB.MatchGroup(groups, text)
	if not (groups and text) then return nil end
	local t = text:lower()
	local best, bestLen
	for _, g in ipairs(groups) do
		if g.name and g.name ~= "" and t:find(g.name, 1, true) and (not bestLen or #g.name > bestLen) then
			best, bestLen = g, #g.name
		end
	end
	return best
end

---------------------------------------------------------------------------
-- Eligibility for quests not yet picked up
---------------------------------------------------------------------------
-- Classic race bits are 2^(raceID-1) for raceIDs 1-8.
-- Forever Skyborne bits are not 2^(raceID-1). ChrRaces in the Forever client
-- (build 1.60.1): High Order (Alliance Skyborne) is raceID 95 and mask bit 32
-- (2^32); Windshaper (Horde Skyborne) is raceID 96 and mask bit 33 (2^33).
-- Observed quest masks: 4294967373 = Alliance classic + bit 32,
-- 8589934770 = Horde classic + bit 33, 12884901888 = bits 32+33 (Skyborne-only).
-- Lua 5.1 doubles stay exact through 2^53, so 2^32 and 2^33 are safe.
-- Do not use bit.band: WoW's bit library is 32-bit.
local BIT_HIGH_ORDER = 4294967296  -- 2^32
local BIT_WINDSHAPER = 8589934592  -- 2^33
local SKYBORNE_BITS = BIT_HIGH_ORDER + BIT_WINDSHAPER  -- 12884901888
local RACE_BIT = {
	[1] = 1, [2] = 2, [3] = 4, [4] = 8, [5] = 16, [6] = 32, [7] = 64, [8] = 128,
	[95] = BIT_HIGH_ORDER, -- High Order Skyborne (Alliance)
	[96] = BIT_WINDSHAPER, -- Windshaper Skyborne (Horde)
}
local HORDE, ALLIANCE = 2 + 16 + 32 + 128, 1 + 4 + 8 + 64
local CLASSIC_RACE_BITS = { 1, 2, 4, 8, 16, 32, 64, 128 }

local function hasBit(mask, bit)
	if not mask or not bit or bit == 0 then return false end
	return floor(mask / bit) % 2 == 1
end

local function raceToken(s)
	if type(s) ~= "string" then return "" end
	return string.lower((s:gsub("[^%a]", "")))
end

-- Name fallback when the raceID is missing or not in RACE_BIT.
local function skyborneBit(loc, eng, faction)
	local t = raceToken(eng)
	if t == "" then t = raceToken(loc) end
	if t:find("windshaper", 1, true) then return BIT_WINDSHAPER end
	if t:find("highorder", 1, true) then return BIT_HIGH_ORDER end
	if t:find("skyborne", 1, true) or t:find("skyborn", 1, true) then
		if faction == "Alliance" then return BIT_HIGH_ORDER end
		if faction == "Horde" then return BIT_WINDSHAPER end
		return SKYBORNE_BITS
	end
	return nil
end

local function playerRaceMatches(p, races)
	local bit = (p.raceID and RACE_BIT[p.raceID]) or skyborneBit(p.raceLoc, p.raceEng, p.faction)
	if bit then
		if bit == SKYBORNE_BITS then
			return hasBit(races, BIT_HIGH_ORDER) or hasBit(races, BIT_WINDSHAPER)
		end
		return hasBit(races, bit)
	end
	-- Unknown race: allow classic same-faction quests only. Skyborne-only
	-- masks (bits 32/33 with no classic bits) stay hidden.
	if p.faction == "Horde" or p.faction == "Alliance" then
		local mine = (p.faction == "Horde") and HORDE or ALLIANCE
		for i = 1, #CLASSIC_RACE_BITS do
			local b = CLASSIC_RACE_BITS[i]
			if hasBit(mine, b) and hasBit(races, b) then return true end
		end
		return false
	end
	return true
end

local me
local function player()
	if me then return me end
	me = {}
	if UnitRace then
		local loc, eng, id = safe(UnitRace, "player")
		me.raceLoc, me.raceEng, me.raceID = str(loc), str(eng), num(id)
	end
	if UnitClass then
		local loc, tok, id = safe(UnitClass, "player")
		me.classID, me.classLoc, me.classTok = num(id), str(loc), str(tok)
	end
	if UnitFactionGroup then me.faction = str((safe(UnitFactionGroup, "player"))) end
	return me
end
function DB.ResetPlayer() me = nil end

-- Has this character ever turned the quest in (on any day, with or without QuestRoute)?
-- The server's completed-quest flags first; then the full completed list
-- (C_QuestLog.GetAllCompletedQuestIDs / GetQuestsCompleted), read once and kept in sync
-- with QUEST_TURNED_IN; then the quests we saw turned in this session.
local doneSet, turnedIn = nil, {}
local function completedSet()
	if doneSet then return doneSet end
	doneSet = {}
	if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
		local list = safe(C_QuestLog.GetAllCompletedQuestIDs)
		if type(list) == "table" then
			for _, id in ipairs(list) do id = num(id); if id then doneSet[id] = true end end
		end
	end
	if next(doneSet) == nil and GetQuestsCompleted then
		local t = safe(GetQuestsCompleted)
		if type(t) == "table" then
			for id, v in pairs(t) do if num(id) and v then doneSet[id] = true end end
		end
	end
	return doneSet
end
local function completed(qid)
	if not qid or qid <= 0 then return false end
	if turnedIn[qid] then return true end
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		local r = safe(C_QuestLog.IsQuestFlaggedCompleted, qid)
		if r == true then return true end
	elseif IsQuestFlaggedCompleted then
		local r = safe(IsQuestFlaggedCompleted, qid)
		if r == true or r == 1 then return true end
	end
	return completedSet()[qid] == true
end
-- PvP quests (battleground and Darkspear Islands quests, Field of Honor; flagged by the generator)
-- are left out of pick-ups, zone suggestions and the route.
function DB.IsPvP(qid)
	local f = qid and ns.Forever and ns.Forever.Quest(qid)
	return f and f.pv == 1 or false
end
DB.IsDone = completed -- turned in by this character (server flags, the completed list, this session)
function DB.MarkTurnedIn(qid) qid = num(qid); if qid then turnedIn[qid] = true; if doneSet then doneSet[qid] = true end end end
function DB.ResetCompleted() doneSet = nil end
-- 1.20.0: how many quests the server says this character has turned in (the setup check).
function DB.CompletedCount()
	local n = 0
	for _ in pairs(completedSet()) do n = n + 1 end
	for id in pairs(turnedIn) do if not doneSet[id] then n = n + 1 end end
	return n
end
local function inLog(qid)
	if not (C_QuestLog and C_QuestLog.GetLogIndexForQuestID) then return false end
	local i = num(safe(C_QuestLog.GetLogIndexForQuestID, qid))
	return i ~= nil and i > 0
end
DB.Completed = completed

-- A class-log header ("Warlock") or a well-known class-quest title.
local CLASS_BITS = {
	warrior = 1, paladin = 2, hunter = 4, rogue = 8, priest = 16,
	deathknight = 32, ["death knight"] = 32, shaman = 64, mage = 128,
	warlock = 256, monk = 512, druid = 1024, demonhunter = 2048,
	["demon hunter"] = 2048, evoker = 4096,
}
local TITLE_CLASS = {
	["the binding"] = 256, ["beginnings"] = 256, ["the stolen tome"] = 256,
	["taming the beast"] = 4, ["training the beast"] = 4,
	["call of earth"] = 64, ["call of fire"] = 64, ["call of water"] = 64, ["call of air"] = 64,
	["in favor of the light"] = 16, ["in favor of darkness"] = 16,
	["moonglade"] = 1024, ["child of nature"] = 1024,
	["tome of divinity"] = 2, ["tome of valor"] = 2, ["tome of nobility"] = 2,
	["a warrior's training"] = 1, ["veteran uzzek"] = 1,
}
local maskCache = {} -- the same titles are asked about on every pick-up search
local maskOf
local function maskFromText(s)
	if type(s) ~= "string" or s == "" then return 0 end
	local m = maskCache[s]
	if not m then m = maskOf(s); maskCache[s] = m end
	return m
end
function maskOf(s)
	local t = s:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if TITLE_CLASS[t] then return TITLE_CLASS[t] end
	if CLASS_BITS[t] then return CLASS_BITS[t] end
	-- "Warlock Training" and similar, but not a class name buried in a longer title
	for name, bit in pairs(CLASS_BITS) do
		if t:find("^" .. name .. " ", 1, true) then return bit end
	end
	return 0
end
DB._maskFromText = maskFromText

function DB.Eligible(qid, level)
	return DB.CanTake(qid, level)
end

---------------------------------------------------------------------------
-- Class quests (1.7.13)
---------------------------------------------------------------------------
-- Class mask from the Forever record first, then the built-in data (0 = any class).
function DB.ClassMask(qid)
	local f = ns.Forever and ns.Forever.Quest(qid)
	local e = quests[qid]
	local official = (f and num(f.c)) or (e and num(e[CLASSES])) or 0
	if official > 0 then return official end
	-- Overlay only when this id is not in the built-in/test DB (a registered
	-- class of 0 means "not class-restricted", and must not be overwritten).
	if not e then
		local ov = qid and classMasks[qid]
		if ov and ov.c and ov.c > 0 then return ov.c end
	end
	local learned = ns.Learn and ns.Learn.Get and ns.Learn.Get(qid)
	if type(learned) == "table" then
		local fromHeader = maskFromText(learned.h)
		if fromHeader > 0 then return fromHeader end
		-- learned.c is only a class restriction when the quest-log header (or title)
		-- marked it as a class quest — never "the first alt to pick this up was a Warlock"
		if learned.cq and num(learned.c) and learned.c > 0 then return learned.c end
		local fromTitle = maskFromText(learned.t)
		if fromTitle > 0 then return fromTitle end
	end
	if f and f.n then
		local fromName = maskFromText(f.n)
		if fromName > 0 then return fromName end
	end
	if e and type(e[NAME]) == "string" then
		local fromName = maskFromText(e[NAME])
		if fromName > 0 then return fromName end
	end
	return 0
end

-- Lowest level you can pick the quest up at, when a source knows it.
function DB.MinLevel(qid)
	local f = ns.Forever and ns.Forever.Quest(qid)
	local e = quests[qid]
	local m = (f and num(f.m)) or (e and num(e[MINLEVEL]))
	if m and m > 0 then return m end
	if not e then
		local ov = qid and classMasks[qid]
		if ov and ov.m and ov.m > 0 then return ov.m end
	end
	return nil
end

function DB.RaceMask(qid)
	local f = ns.Forever and ns.Forever.Quest(qid)
	local e = quests[qid]
	local r = (f and num(f.r)) or (e and num(e[RACES])) or 0
	if r > 0 then return r end
	if not e then
		local ov = qid and classMasks[qid]
		if ov and ov.r and ov.r > 0 then return ov.r end
	end
	return 0
end

-- Professions (skill line -> rank), re-read every few seconds. nil when the client cannot say.
local profs, profsAt
local function professions()
	if not (GetProfessions and GetProfessionInfo) then return nil end
	local now = GetTime and num(safe(GetTime)) or 0
	if profs and now - profsAt < 5 and now >= profsAt then return profs end
	profs, profsAt = {}, now
	local slots = { safe(GetProfessions) } -- empty slots are nil, so count by position
	for i = 1, 10 do
		if slots[i] then
			local _, _, rank, _, _, _, line = safe(GetProfessionInfo, slots[i])
			if num(line) then profs[num(line)] = num(rank) or 1 end
		end
	end
	return profs
end
local function standing(faction)
	if C_Reputation and C_Reputation.GetFactionDataByID then
		local d = safe(C_Reputation.GetFactionDataByID, faction)
		return type(d) == "table" and num(d.currentStanding) or nil
	end
	if GetFactionInfoByID then
		local _, _, _, _, _, bar = safe(GetFactionInfoByID, faction)
		return num(bar)
	end
end
-- Unreleased: profession rank and reputation the quest giver asks for (Data/QDB_Req.lua), for
-- example Wild Leather Armor (Leatherworking). What the client cannot tell counts as met.
function DB.RequirementsMet(qid)
	local sk = ns.QDBSkill and ns.QDBSkill[qid]
	if sk then
		local p = professions()
		if p and (p[sk[1]] or 0) < math.max(sk[2], 1) then return false, "skill" end
	end
	local lo, hi = ns.QDBMinRep and ns.QDBMinRep[qid], ns.QDBMaxRep and ns.QDBMaxRep[qid]
	if lo then local v = standing(lo[1]); if v and v < lo[2] then return false, "rep" end end
	if hi then local v = standing(hi[1]); if v and v >= hi[2] then return false, "rep" end end
	return true
end

-- Unreleased: you talked to the giver and the game did not offer the quest, so something the
-- data does not know is missing. Kept off the route until the giver offers it, you level or
-- log in again. Only quests that looked available at that moment are marked, so a follow-up
-- opened later by a turn-in is not held back.
local notOffered = {}
function DB.NotOffered(qid) return notOffered[qid] == true end
function DB.ResetNotOffered(qid) if qid then notOffered[qid] = nil else wipe(notOffered) end end
-- npc: the giver's id; offered: set of quest ids in its window. Returns how many were marked.
function DB.NoteOffers(npc, offered, maps)
	local F, n = ns.Forever, 0
	if not (npc and F and F.GiversOnMap) then return 0 end
	local level = ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel() or 1
	for qid in pairs(offered) do notOffered[qid] = nil end
	for _, m in ipairs(maps) do
		for _, qid in ipairs(F.GiversOnMap(m)) do
			local rec = not offered[qid] and not notOffered[qid] and F.Quest(qid)
			for _, id in ipairs(rec and rec.sn or {}) do
				if id == npc then
					if DB.CanTake(qid, level) then notOffered[qid] = true; n = n + 1 end
					break
				end
			end
		end
	end
	return n
end

-- Can this character pick the quest up? offeredByGame: the client itself shows the quest as
-- available, which settles skill, reputation and "not offered". Used for suggested, Nearby, zone pins and
-- route accept steps, including pickups stored in the account-wide learned cache.
function DB.CanTake(qid, level, offeredByGame, ignorePrereqs)
	qid = num(qid)
	if not qid or qid <= 0 then return false end
	if completed(qid) or inLog(qid) then return false end
	if DB.IsOtherClassQuest(qid) then return false end
	if not offeredByGame and (notOffered[qid] or not DB.RequirementsMet(qid)) then return false end
	local minL = DB.MinLevel(qid)
	if minL and minL > (level or 1) then return false end
	local races = DB.RaceMask(qid)
	local p = player()
	if races > 0 and not playerRaceMatches(p, races) then return false end
	if races == 0 then
		local L = ns.Learn and ns.Learn.Get and ns.Learn.Get(qid)
		local fac = L and L.fac
		if type(fac) == "string" and (fac == "Alliance" or fac == "Horde") and p.faction and p.faction ~= fac then
			return false
		end
		-- 1.15.0: no race mask, but every bundled giver is one faction's NPC
		local gf = ns.Forever and ns.Forever.GiverFaction and ns.Forever.GiverFaction(qid)
		if gf and p.faction and (p.faction == "Alliance" or p.faction == "Horde") and gf ~= p.faction
			and not (fac == "Both" or fac == p.faction) then
			return false
		end
	end
	if not ignorePrereqs and (quests[qid] or (ns.Forever and ns.Forever.Quest and ns.Forever.Quest(qid))) and not DB.PrereqsMet(qid) then
		return false
	end
	return true
end

local function bitCount(mask)
	local n = 0
	for i = 0, 15 do if hasBit(mask, 2 ^ i) then n = n + 1 end end
	return n
end

-- Restricted to classes that don't include yours.
function DB.IsOtherClassQuest(qid)
	local mask = qid and qid > 0 and DB.ClassMask(qid) or 0
	local p = player()
	if mask <= 0 or not (p.classID and p.classID > 0) then return false end
	return not hasBit(mask, 2 ^ (p.classID - 1))
end

-- A quest for your class: its class mask names your class (and only a few classes, so
-- "every class" masks don't count), or it sits under your class's quest-log header
-- (the game files class quests under "Warrior", "Rogue", ...). Never another class's quest.
function DB.IsMyClassQuest(qid, header)
	local p = player()
	local mask = (qid and qid > 0) and DB.ClassMask(qid) or 0
	if mask > 0 and p.classID and p.classID > 0 then
		if not hasBit(mask, 2 ^ (p.classID - 1)) then return false end
		if bitCount(mask) <= 3 then return true end
	end
	if type(header) == "string" and header ~= "" then
		local h = header:lower()
		if p.classLoc and h == p.classLoc:lower() then return true end
		if p.classTok and h == p.classTok:lower() then return true end
		local names = { LOCALIZED_CLASS_NAMES_MALE, LOCALIZED_CLASS_NAMES_FEMALE }
		for _, t in ipairs(names) do
			local n = type(t) == "table" and p.classTok and t[p.classTok]
			if type(n) == "string" and n:lower() == h then return true end
		end
	end
	return false
end

-- Prerequisites (1.7.7). Forever data: p = preQuestSingle (any ONE of them done; a single
-- number is the same thing), g = preQuestGroup (ALL of them done). A negative CMaNGOS
-- PrevQuestId means "must be in the log (or done)". A quest that lists itself (Forever
-- breadcrumb groups like {1516,1519,...}) ignores its own id.
function DB.PrereqsMet(qid)
	local f = ns.Forever and ns.Forever.Quest(qid)
	local e = quests[qid]
	-- exclusiveTo (bundled Forever data): one of these done or in the log closes this quest
	if f and type(f.x) == "table" then
		for _, id in ipairs(f.x) do
			if type(id) == "number" and id > 0 and id ~= qid and (completed(id) or inLog(id)) then return false end
		end
	end
	if f and (f.p ~= nil or f.g ~= nil) then
		local single = f.p
		if type(single) == "number" then single = { single } end
		local selfListed = false
		if type(single) == "table" then
			for _, id in ipairs(single) do if id == qid then selfListed = true end end
		end
		if selfListed then
			-- not a prerequisite list but a pick-one group (breadcrumbs / class variants):
			-- once another quest of the group is done, this one is gone
			for _, id in ipairs(single) do
				if type(id) == "number" and id > 0 and id ~= qid and completed(id) then return false end
			end
			single = nil
		end
		if type(single) == "table" then
			local any, met = false, false
			for _, id in ipairs(single) do
				if type(id) == "number" and id ~= qid and id ~= 0 then
					any = true
					local pid = id < 0 and -id or id
					if completed(pid) or (id < 0 and inLog(pid)) then met = true; break end
				end
			end
			if any and not met then return false end
		end
		if type(f.g) == "table" then
			for _, id in ipairs(f.g) do
				if type(id) == "number" and id > 0 and id ~= qid and not completed(id) then return false end
			end
		end
		return true
	end
	local prev = e and num(e[PREV]) or 0
	if prev > 0 and not completed(prev) then return false end
	if prev < 0 and not (inLog(-prev) or completed(-prev)) then return false end
	return true
end

function DB.All() return quests end

-- Classic quest type (81 dungeon, 62/88/89 raid, 1 group, ...) when the generator stored it.
function DB.Type(qid)
	local e = quests[qid]
	if e and num(e[11]) then return num(e[11]) end
	local f = ns.Forever and ns.Forever.Quest(qid)
	if f and f.d then return 81 end -- quest sorted under a dungeon zone (bundled Forever data)
	return nil
end

function DB.Level(qid)
	local f = ns.Forever and ns.Forever.Quest(qid)
	if f and f.l then return f.l end
	local e = quests[qid]
	return e and num(e[QLEVEL]) or nil
end

-- Prerequisite quest ID, if the database lists one. Negative CMaNGOS values
-- ("must have in log") are returned as the positive id.
function DB.Prev(qid)
	local f = ns.Forever and ns.Forever.Quest(qid)
	if f then
		if type(f.p) == "number" and f.p > 0 then return f.p end
		if type(f.p) == "table" then
			local self_
			for _, id in ipairs(f.p) do if id == qid then self_ = true end end
			if not self_ and type(f.p[1]) == "number" then return f.p[1] end
		end
		if type(f.g) == "table" and type(f.g[1]) == "number" then return f.g[1] end
	end
	local e = quests[qid]
	if not e then return nil end
	local prev = num(e[PREV]) or 0
	if prev == 0 then return nil end
	return prev < 0 and -prev or prev
end

-- 1 = Classic-derived only; 2 = seen in Forever (this account learned something for the quest).
function DB.Confidence(qid)
	if ns.Forever and ns.Forever.HasLocation and ns.Forever.HasLocation(qid) then return 2 end
	if ns.Forever and ns.Forever.Quest(qid) then return 2 end
	local e = quests[qid]
	if not e then return nil end
	local l = ns.Learn and ns.Learn.Get(qid)
	if l and (l.s or l.f or l.o) then return 2 end
	return num(e[CONF]) or 1
end

-- Quest giver windows: compare what the game offers with what the route expected here.
local function giverID()
	local guid = UnitGUID and safe(UnitGUID, "npc")
	if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end
	local kind, id = guid:match("^(%a+)%-.-%-.-%-.-%-.-%-(%d+)%-")
	return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end
local function windowOffers(event)
	local set = {}
	if event == "GOSSIP_SHOW" then
		local list = C_GossipInfo and C_GossipInfo.GetAvailableQuests and safe(C_GossipInfo.GetAvailableQuests)
		if type(list) ~= "table" then return nil end
		for _, q in ipairs(list) do
			local id = num(q.questID)
			if not id then return nil end
			set[id] = true
		end
	else
		local n = GetNumAvailableQuests and num(safe(GetNumAvailableQuests))
		if not (n and GetAvailableQuestInfo) then return nil end
		for i = 1, n do
			local id = num((select(5, safe(GetAvailableQuestInfo, i))))
			if not id or id <= 0 then return nil end
			set[id] = true
		end
	end
	return set
end
function DB.OnGiverEvent(event, a1, a2)
	if event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then
		local npc, offered = giverID(), windowOffers(event)
		local p = npc and offered and ns.Data and ns.Data.GetPlayerPos and ns.Data.GetPlayerPos()
		if not p then return end
		local maps = { p.mapID }
		if p.zoneID ~= p.mapID then maps[2] = p.zoneID end
		if DB.NoteOffers(npc, offered, maps) > 0 then
			if ns.Legs then ns.Legs.Reset() end
			if ns.Trips then ns.Trips.Reset() end
			ns.RequestUpdate(0, true)
		end
	elseif event == "PLAYER_LEVEL_UP" then
		DB.ResetNotOffered()
	else -- accepted or abandoned: the giver may offer it again
		DB.ResetNotOffered(num(a2) or num(a1) or 0)
	end
end
if CreateFrame then
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "PLAYER_LEVEL_UP", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do pcall(f.RegisterEvent, f, e) end
	f:SetScript("OnEvent", function(_, ...) pcall(DB.OnGiverEvent, ...) end)
end
