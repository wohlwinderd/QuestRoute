-- QuestRoute: Zones.lua
-- Forever zone level ranges, difficulty setting, and the suggested-zone line.
-- Taint-safe: settings and lookups only; no protected frames or combat hooks.
local ADDON, ns = ...
local Zones = {}
ns.Zones = Zones

-- Explicit offsets from the player's level. Target = clamp(playerLevel + offset, 1, 60).
-- Relaxed is the default (about 3 levels below you), per the 1.12.0 request.
Zones.OFFSETS = { relaxed = -3, normal = -1, challenging = 1 }
Zones.ORDER = { "relaxed", "normal", "challenging" }
Zones.INFO = {
	relaxed = {
		id = "relaxed",
		label = "Relaxed",
		offset = -3,
		desc = "About 3 levels below you, so quests stay manageable to kill or complete.",
	},
	normal = {
		id = "normal",
		label = "Normal",
		offset = -1,
		desc = "About 1–2 levels below you, or at your level.",
	},
	challenging = {
		id = "challenging",
		label = "Challenging",
		offset = 1,
		desc = "At or a little above your level.",
	},
}

local ALIASES = {
	relaxed = "relaxed", relax = "relaxed", easy = "relaxed", casual = "relaxed",
	normal = "normal", standard = "normal", default = "normal",
	challenging = "challenging", challenge = "challenging", hard = "challenging",
}

-- Race id -> starting zone mapID (Classic / Forever starter zones).
local RACE_START = {
	[1] = 1429, -- Human, Elwynn
	[2] = 1411, -- Orc, Durotar
	[3] = 1426, -- Dwarf, Dun Morogh
	[4] = 1438, -- Night Elf, Teldrassil
	[5] = 1420, -- Undead, Tirisfal
	[6] = 1412, -- Tauren, Mulgore
	[7] = 1426, -- Gnome, Dun Morogh
	[8] = 1411, -- Troll, Durotar
	[95] = 2521, -- High Order Skyborne (Alliance), Zephras Isle
	[96] = 2521, -- Windshaper Skyborne (Horde), Zephras Isle
}

local function num(v)
	if ns.num then return ns.num(v) end
	v = tonumber(v)
	return v
end

local function str(v)
	if ns.str then return ns.str(v) end
	if type(v) == "string" then return v end
	if v == nil then return nil end
	return tostring(v)
end

local function safe(...)
	if ns.safe then return ns.safe(...) end
	local fn = ...
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(...)
	if ok then return a, b, c end
	return nil
end

local function db()
	return QuestRouteDB
end

function Zones.Normalize(name)
	if type(name) ~= "string" then return nil end
	local key = name:match("^%s*(.-)%s*$") or ""
	key = key:lower()
	return ALIASES[key]
end

function Zones.GetDifficulty()
	local d = db()
	local id = d and Zones.Normalize(d.difficulty) or "relaxed"
	if not Zones.INFO[id] then id = "relaxed" end
	return id
end

function Zones.SetDifficulty(name)
	local id = Zones.Normalize(name)
	if not id then return false end
	local d = db()
	if d then d.difficulty = id end
	return true
end

function Zones.Cycle()
	local cur = Zones.GetDifficulty()
	local nxt = "relaxed"
	for i, id in ipairs(Zones.ORDER) do
		if id == cur then
			nxt = Zones.ORDER[i + 1] or Zones.ORDER[1]
			break
		end
	end
	Zones.SetDifficulty(nxt)
	return nxt
end

function Zones.Info(name)
	return Zones.INFO[name and Zones.Normalize(name) or Zones.GetDifficulty()]
end

function Zones.Offset(name)
	local info = Zones.Info(name)
	return info and info.offset or -3
end

function Zones.PlayerLevel(level)
	if type(level) == "number" and level > 0 then return math.floor(level) end
	if ns.XP and ns.XP.PlayerLevel then
		local n = ns.XP.PlayerLevel()
		if type(n) == "number" and n > 0 then return n end
	end
	local n = num(safe(UnitLevel, "player"))
	return (n and n > 0) and n or 1
end

function Zones.PlayerFaction(faction)
	if faction == "Alliance" or faction == "Horde" then return faction end
	local f = str(safe(UnitFactionGroup, "player"))
	if f == "Alliance" or f == "Horde" then return f end
	return nil
end

function Zones.PlayerMap(mapID)
	if type(mapID) == "number" and mapID > 0 then return mapID end
	if C_Map and C_Map.GetBestMapForUnit then
		local id = num(safe(C_Map.GetBestMapForUnit, "player"))
		if id and id > 0 then return id end
	end
	return nil
end

function Zones.RaceStartMap()
	local loc, eng, id
	if UnitRace then
		loc, eng, id = safe(UnitRace, "player")
	end
	id = num(id)
	if id and RACE_START[id] then return RACE_START[id] end
	local name = str(eng) or str(loc) or ""
	name = name:lower()
	if name:find("sky", 1, true) or name:find("zephras", 1, true) or name:find("skyborne", 1, true) then
		return 2521
	end
	return nil
end

function Zones.List()
	return ns.ZoneLevels or {}
end

-- Indexed lookups so ObjectiveZone / ForMap stay O(1) during a Refresh sort.
-- The ZoneLevels table is static at runtime; the parent-climb cache is wiped
-- when map data is reset (login / character switch), and negative results are
-- only stored when GetMapInfo actually answered (never cache a "data not ready" miss).
local byMap, byNameLower, forMapCache, forNameCache
local stats = { forMap = 0, forMapHits = 0, forName = 0, forNameHits = 0, byMapScan = 0, indexBuilds = 0 }

local function rebuildIndex()
	byMap, byNameLower = {}, {}
	for _, z in ipairs(Zones.List()) do
		if type(z) == "table" then
			local id = num(z.mapID)
			if id then byMap[id] = z end
			if type(z.name) == "string" and z.name ~= "" then
				byNameLower[z.name:lower()] = z
			end
		end
	end
	forMapCache, forNameCache = {}, {}
	stats.indexBuilds = (stats.indexBuilds or 0) + 1
end

local function ensureIndex()
	if not byMap then rebuildIndex() end
end

function Zones.ResetLookup()
	byMap, byNameLower, forMapCache, forNameCache = nil, nil, nil, nil
	local cc = Zones._chainCache
	if cc then for k in pairs(cc) do cc[k] = nil end end
	local sm = Zones._suggestMemo
	if sm then for k in pairs(sm) do sm[k] = nil end end
end

function Zones.ResetStats()
	stats = { forMap = 0, forMapHits = 0, forName = 0, forNameHits = 0, byMapScan = 0, indexBuilds = 0 }
end

function Zones.Stats()
	return stats
end

function Zones.ByMap(mapID)
	mapID = num(mapID)
	if not mapID then return nil end
	ensureIndex()
	return byMap[mapID]
end

-- Climb parent maps so a city or subzone resolves to its ZoneLevels row.
function Zones.ForMap(mapID)
	mapID = num(mapID)
	if not mapID then return nil end
	ensureIndex()
	local cached = forMapCache[mapID]
	if cached ~= nil then
		stats.forMapHits = stats.forMapHits + 1
		return cached or nil
	end
	stats.forMap = stats.forMap + 1
	local seen, id, guard, found, ready = {}, mapID, 0, nil, true
	local chain = {}
	while id and id > 0 and not seen[id] and guard < 12 do
		seen[id] = true
		chain[#chain + 1] = id
		local hit = forMapCache[id]
		if hit ~= nil then
			found, ready = hit or nil, true
			break
		end
		local z = byMap[id]
		if z then found, ready = z, true; break end
		if ns.Data and ns.Data.ZoneOf then
			local zone = ns.Data.ZoneOf(id)
			if zone and zone ~= id then
				z = byMap[zone]
				if z then found, ready = z, true; break end
			end
		end
		local info
		if ns.Data and ns.Data.GetMapInfo then
			info = ns.Data.GetMapInfo(id)
		elseif C_Map and C_Map.GetMapInfo then
			info = safe(C_Map.GetMapInfo, id)
		end
		if not info then
			-- Map data can be missing right after login; do not cache a miss.
			ready = false
			break
		end
		id = num(info.parentMapID)
		guard = guard + 1
	end
	-- Cache every map we fully resolved. If the walk stopped because GetMapInfo
	-- was missing (login), leave that last id uncached so a later try can fill it.
	local last = #chain
	if not ready and last > 0 then last = last - 1 end
	for i = 1, last do
		forMapCache[chain[i]] = found or false
	end
	return found
end

function Zones.ForName(name)
	if type(name) ~= "string" or name == "" then return nil end
	local want = name:lower()
	ensureIndex()
	local cached = forNameCache[want]
	if cached ~= nil then
		stats.forNameHits = stats.forNameHits + 1
		return cached or nil
	end
	stats.forName = stats.forName + 1
	local exact = byNameLower[want]
	if exact then
		forNameCache[want] = exact
		return exact
	end
	local best
	for _, z in ipairs(Zones.List()) do
		if type(z) == "table" and type(z.name) == "string" then
			local n = z.name:lower()
			if n:find(want, 1, true) or want:find(n, 1, true) then
				best = z
				break
			end
		end
	end
	forNameCache[want] = best or false
	return best
end

function Zones.Contains(z, level)
	if not z or type(level) ~= "number" then return false end
	return level >= z.min and level <= z.max
end

function Zones.FitsFaction(z, faction)
	if not z then return false end
	if z.faction == "Contested" or z.faction == "Both" then return true end
	if not faction then return true end
	return z.faction == faction
end

-- Walk parent maps so a city or subzone counts as its questing zone. Map parents never
-- change in a session, so each chain is read once (1.15.0: real data has many more
-- giver points, and this ran per point per recompute).
local chainCache = {}
local function mapChain(mapID)
	local key = num(mapID)
	local hit = key and chainCache[key]
	if hit then return hit end
	local out, seen, id = {}, {}, key
	while id and id > 0 and not seen[id] do
		seen[id] = true
		out[#out + 1] = id
		local info = C_Map and C_Map.GetMapInfo and safe(C_Map.GetMapInfo, id)
		id = info and num(info.parentMapID) or nil
		if #out >= 8 then break end
	end
	if key and #out > 1 then chainCache[key] = out end
	return out
end
Zones._chainCache = chainCache

local function sameZone(a, b)
	a, b = num(a), num(b)
	if not a or not b then return false end
	if a == b then return true end
	for _, id in ipairs(mapChain(a)) do
		if id == b then return true end
	end
	for _, id in ipairs(mapChain(b)) do
		if id == a then return true end
	end
	return false
end
Zones.SameZone = sameZone

function Zones.TargetLevel(playerLevel, difficulty)
	local lvl = Zones.PlayerLevel(playerLevel)
	local off = Zones.Offset(difficulty)
	local t = lvl + off
	if t < 1 then t = 1 end
	if t > 60 then t = 60 end
	return t
end

-- First-band ceiling used by Route.Bands: prefer quests at or below the target.
Zones.BandCutoff = Zones.TargetLevel

-- Higher is better. nil if the zone does not contain the target (or, for the
-- zone you are standing in, the player's level) or the faction does not fit.
function Zones.Score(z, target, opts)
	opts = opts or {}
	if not z then return nil end
	local isCurrent = opts.mapID and z.mapID and sameZone(opts.mapID, z.mapID)
	local fitsTarget = Zones.Contains(z, target)
	local fitsPlayer = opts.playerLevel and Zones.Contains(z, opts.playerLevel)
	-- Relaxed target can sit just below a zone minimum (Hillsbrad 18-34, level 20
	-- target 17). Still consider the current zone if the player can quest there.
	if not fitsTarget and not (isCurrent and fitsPlayer) then return nil end
	if not Zones.FitsFaction(z, opts.faction) then return nil end
	if z.confidence == "unverified" and not opts.allowUnverified then
		return nil
	end
	local span = z.max - z.min
	local ideal = z.min + span * 0.35
	local scoreTarget = target
	if not fitsTarget and fitsPlayer then
		if target < z.min then scoreTarget = z.min end
		if target > z.max then scoreTarget = z.max end
	end
	local score = 100 - math.abs(ideal - scoreTarget) * 4
	if (z.max - scoreTarget) < 2 then score = score - 12 end
	if z.confidence == "player-reported" then score = score - 4 end
	if isCurrent then
		score = score + 25
	end
	if opts.startMap and z.mapID and z.mapID == opts.startMap then
		score = score + 12
	end
	return score
end

-- 1.20.0: which zone has the most quests left for you. Built once from the bundled QuestieDB
-- data (ns.QDBQuest): per zone, every solo quest's level and faction (class quests, dungeon
-- quests, PvP quests and unused <NYI> records left out). Counted per suggestion: quests from 3 levels
-- below you to the Difficulty's top (as PICK UP HERE), open to your faction, not yet turned
-- in by this character.
local zoneQuests -- [mapID] = { qid1, level1, side1, giver1, qid2, ... } (side: 1 Alliance, 2 Horde, 3 both)
local function hasBit(v, b) return math.floor(v / b) % 2 == 1 end
local function sideOf(r)
	r = tonumber(r)
	if not r or r <= 0 then return 3 end
	local low, high = r % 256, math.floor(r / 4294967296) % 4
	local a = hasBit(low, 1) or hasBit(low, 4) or hasBit(low, 8) or hasBit(low, 64) or high % 2 == 1
	local h = hasBit(low, 2) or hasBit(low, 16) or hasBit(low, 32) or hasBit(low, 128) or high >= 2
	if a and h then return 3 end
	return a and 1 or h and 2 or 3
end
local function buildZoneQuests()
	zoneQuests = {}
	for qid, raw in pairs(ns.QDBQuest or {}) do
		if type(raw) == "string" and raw:sub(1, 1) ~= "<" and not raw:find("\tc=") and not raw:find("\td=") and not raw:find("\tpv=") then
			local z, l = tonumber(raw:match("\tz=(%d+)")), tonumber(raw:match("\tl=(%d+)"))
			-- of quests that exclude each other (pick one), only the lowest id counts
			local x, alt = raw:match("\tx=([%d,]+)"), false
			if x then for id in x:gmatch("%d+") do if tonumber(id) < qid then alt = true end end end
			if z and l and not alt then
				local t = zoneQuests[z]
				if not t then t = {}; zoneQuests[z] = t end
				local giver = tonumber(raw:match("\tsn=(%d+)")) or -(tonumber(raw:match("\tso=(%d+)")) or 0)
				t[#t + 1] = qid; t[#t + 1] = l; t[#t + 1] = sideOf(raw:match("\tr=(%d+)")); t[#t + 1] = giver
			end
		end
	end
end
Zones._sideOf = sideOf
-- 1.20.0: true when handing in qid opens another quest of this zone that you can take now:
-- your faction, in your pick-up level window and not done yet.
local unlocks = {} -- [mapID] = { [prerequisite id] = { qid1, level1, side1, ... } }
function Zones.UnlocksHere(qid, mapID)
	if not (qid and mapID and ns.Forever and ns.Forever.Quest) then return false end
	if not zoneQuests then buildZoneQuests() end
	local c = unlocks[mapID]
	if not c then
		c = {}
		local t = zoneQuests[mapID] or {}
		for i = 1, #t, 4 do
			local f = ns.Forever.Quest(t[i])
			for _, key in ipairs({ "p", "g" }) do
				local v = f and f[key]
				if type(v) == "number" then v = { v } end
				for _, id in ipairs(type(v) == "table" and v or {}) do
					if type(id) == "number" and id > 0 and id ~= t[i] then
						local l = c[id]
						if not l then l = {}; c[id] = l end
						l[#l + 1] = t[i]; l[#l + 1] = t[i + 1]; l[#l + 1] = t[i + 2]
					end
				end
			end
		end
		unlocks[mapID] = c
	end
	local l = c[qid]
	if not l then return false end
	local fac = UnitFactionGroup and UnitFactionGroup("player")
	local want = fac == "Alliance" and 1 or fac == "Horde" and 2 or 3
	local DB = ns.QuestDB
	for i = 1, #l, 3 do
		if (want == 3 or l[i + 2] == 3 or l[i + 2] == want)
			and (not ns.PickupLevelOK or ns.PickupLevelOK(l[i + 1]))
			and not (DB and DB.IsDone and DB.IsDone(l[i])) then return true end
	end
	return false
end

function Zones.QuestsLeft(mapID, lo, hi, faction)
	if not mapID then return 0 end
	if not zoneQuests then buildZoneQuests() end
	local t = zoneQuests[mapID]
	if not t then return 0 end
	local want = faction == "Alliance" and 1 or faction == "Horde" and 2 or 3
	local DB = ns.QuestDB
	local n, per = 0, {}
	for i = 1, #t, 4 do
		local l, side, giver = t[i + 1], t[i + 2], t[i + 3]
		if l >= lo and l <= hi and (want == 3 or side == 3 or side == want) then
			-- one NPC handing out a long series (event missions) counts for a few quests only
			local c = per[giver] or 0
			if (giver == 0 or c < Zones.PER_GIVER) and not (DB and DB.IsDone and DB.IsDone(t[i])) then
				n = n + 1; per[giver] = c + 1
			end
		end
	end
	return n
end
-- the level window counted: as PICK UP HERE (3 below you up to the Difficulty's top)
function Zones.QuestWindow(lvl, difficulty)
	local below = tonumber(QuestRouteDB and QuestRouteDB.pickupBelow) or 3
	local above = tonumber(QuestRouteDB and QuestRouteDB.pickupMaxAbove)
	if not above then
		local d = Zones.Normalize(difficulty) or Zones.GetDifficulty()
		above = (ns.PICKUP_ABOVE and ns.PICKUP_ABOVE[d]) or ({ relaxed = 0, normal = 1, challenging = 2 })[d] or 0
	end
	return lvl - below, lvl + above
end
Zones.OTHER_CONTINENT = 0.75 -- quests in a zone on another continent count this much
Zones.PER_GIVER = 4    -- at most this many quests counted per quest giver
Zones.STAY_SHARE = 0.6 -- the zone you are in stays the pick while it has this share of the best's quests
Zones.MIN_LEFT = 5     -- fewer quests left than this: the zone is not worth a trip (or a stay)

local suggestMemo, suggestN = {}, 0
Zones._suggestMemo = suggestMemo
function Zones.InvalidateSuggest() wipe(suggestMemo); suggestN = 0 end
function Zones.Suggest(playerLevel, faction, difficulty, mapID)
	local target = Zones.TargetLevel(playerLevel, difficulty)
	local lvl = Zones.PlayerLevel(playerLevel)
	local fac = Zones.PlayerFaction(faction)
	local mid = Zones.PlayerMap(mapID)
	local startMap = Zones.RaceStartMap()
	-- Same inputs, same answer: QuestScore asks once per pick-up it sorts.
	local key = tostring(target) .. ":" .. tostring(lvl) .. ":" .. tostring(fac) .. ":" .. tostring(mid) .. ":" .. tostring(startMap)
	local memo = suggestMemo[key]
	if memo then return memo[1], target, memo[2], memo[3] end
	-- By quests left for you (the bundled data); the zone you are in stays the pick while it
	-- still has a fair share of the best zone's quests (no hopping for one or two quests).
	if ns.QDBQuest then
		local lo, hi = Zones.QuestWindow(lvl, difficulty)
		local cur = mid and Zones.ForMap(mid)
		local home = startMap and Zones.ForMap(startMap)
		local myCont = (cur and cur.continent) or (home and home.continent)
		local top, topN, topW, curN
		for _, z in ipairs(Zones.List()) do
			-- Zephras Isle is the Skyborne starting island: suggested only to Skyborne or there
			local okZ = z.mapID and z.confidence ~= "unverified"
				and (z.mapID ~= 2521 or startMap == 2521 or (cur and cur.mapID == 2521))
			if okZ then
				local n = Zones.QuestsLeft(z.mapID, lo, hi, fac)
				if cur and cur.mapID == z.mapID then curN = n end
				-- a boat or zeppelin away is worth it only for clearly more quests; your own
				-- starting zone first while you are low level
				local w = n
				if myCont and z.continent and z.continent ~= myCont then w = w * Zones.OTHER_CONTINENT end
				if startMap == z.mapID then
					if lvl <= 10 then w = w * 3 elseif lvl <= 12 then w = w * 1.5 end
				end
				if not topW or w > topW then top, topN, topW = z, n, w end
			end
		end
		if top and topN >= Zones.MIN_LEFT then
			local pick, pickN = top, topN
			if cur and curN and curN >= Zones.MIN_LEFT and curN >= topN * Zones.STAY_SHARE then pick, pickN = cur, curN end
			suggestN = suggestN + 1
			if suggestN > 64 then wipe(suggestMemo); suggestN = 0 end
			suggestMemo[key] = { pick, 100 + pickN, pickN }
			return pick, target, 100 + pickN, pickN
		end
	end
	-- No data (or nothing left at your level anywhere): by the zones' level ranges.
	local best, bestScore
	local function consider(allowUnverified)
		best, bestScore = nil, nil
		for _, z in ipairs(Zones.List()) do
			local s = Zones.Score(z, target, {
				faction = fac,
				mapID = mid,
				startMap = startMap,
				allowUnverified = allowUnverified,
				playerLevel = lvl,
			})
			if s and (not bestScore or s > bestScore) then
				best, bestScore = z, s
			end
		end
	end
	consider(false)
	if not best then consider(true) end
	suggestN = suggestN + 1
	if suggestN > 64 then wipe(suggestMemo); suggestN = 0 end
	suggestMemo[key] = { best, bestScore }
	return best, target, bestScore
end

function Zones.Format(z)
	if not z then return "" end
	return string.format("%s (%d-%d)", z.name, z.min, z.max)
end

-- "Duskwood (18-34) · 27 quests" when the count is known
function Zones.FormatLeft(z, n)
	if not z then return "" end
	if n and n > 0 then return string.format("%s · %d quest%s", Zones.Format(z), n, n == 1 and "" or "s") end
	return Zones.Format(z)
end

function Zones.Line(playerLevel, faction, difficulty, mapID)
	local z, target, _, n = Zones.Suggest(playerLevel, faction, difficulty, mapID)
	if not z then return "" end
	local info = Zones.Info(difficulty)
	local label = info and info.label or "Relaxed"
	return string.format("Suggested: %s  ·  %s", Zones.FormatLeft(z, n), label), z, target
end

-- 1.20.0: zone advice. Says something only when it matters: you have outlevelled the zone
-- you are in, or another zone fits your level clearly better (it beats this zone even after
-- the zone you stand in gets its +25). Worked out again when your level, your zone or the
-- difficulty changes, when you reach a quest hub (Core forces it), and otherwise at most
-- every ADVICE_SECS. Returns the line, or nil when the zone you are in is fine.
Zones.ADVICE_SECS = 300
local advice = { t = -1e9, key = nil, line = nil }
function Zones.ResetAdvice() advice.t, advice.key, advice.line = -1e9, nil, nil end
function Zones.AdviceLine(force)
	local now = (GetTime and num(safe(GetTime))) or 0
	local lvl = Zones.PlayerLevel()
	local mid = Zones.PlayerMap()
	local cur = mid and Zones.ForMap(mid)
	local diff = Zones.GetDifficulty()
	local key = tostring(lvl) .. ":" .. tostring(cur and cur.mapID) .. ":" .. tostring(diff)
	if not force and advice.key == key and now - advice.t < Zones.ADVICE_SECS then return advice.line end
	advice.t, advice.key = now, key
	local best, _, _, n = Zones.Suggest(lvl, nil, diff, mid)
	local line
	if best and not (cur and cur.mapID and best.mapID and sameZone(best.mapID, cur.mapID)) then
		local left
		if cur and cur.mapID and ns.QDBQuest then
			local lo, hi = Zones.QuestWindow(lvl, diff)
			left = Zones.QuestsLeft(cur.mapID, lo, hi, Zones.PlayerFaction())
		end
		if cur and ((cur.max and lvl > cur.max) or (left and left < Zones.MIN_LEFT)) then
			line = "Outlevelled here · try " .. Zones.FormatLeft(best, n)
		elseif cur then
			line = "Better for your level: " .. Zones.FormatLeft(best, n)
		else
			line = "Suggested: " .. Zones.FormatLeft(best, n)
		end
	end
	advice.line = line
	return line
end

-- Used when sorting nearby / discovered pick-ups. Higher is better.
function Zones.QuestScore(questLevel, mapID, playerLevel, difficulty)
	playerLevel = Zones.PlayerLevel(playerLevel)
	local target = Zones.TargetLevel(playerLevel, difficulty)
	local score = 50
	if type(questLevel) == "number" then
		if questLevel > playerLevel then
			-- Above you: always rank below on-level and below-target quests, even
			-- after a suggested-zone bonus. Relaxed (target player-3) must not
			-- prefer a 25 when a 21 or 24 is available.
			score = score - 25 - (questLevel - playerLevel) * 8
		elseif questLevel > playerLevel + 3 then
			score = score - 40
		elseif questLevel > playerLevel + 1 then
			score = score - 15
		else
			score = score - math.abs(questLevel - target) * 4
		end
		if questLevel <= playerLevel - 10 then
			score = score - 10
		end
	end
	local sug = Zones.Suggest(playerLevel, nil, difficulty, nil)
	if sug and mapID and sug.mapID and sameZone(mapID, sug.mapID) then
		-- Zone bonus only for quests you can reasonably do (at or below you,
		-- or at the Challenging target). It must not outrank a better-level quest.
		if type(questLevel) ~= "number" or questLevel <= math.max(playerLevel, target) then
			score = score + 20
		end
	end
	return score
end

return Zones
