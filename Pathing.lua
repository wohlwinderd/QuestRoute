-- QuestRoute: Pathing.lua
-- Terrain-aware walking times (around cliffs, through tunnels and real zone
-- crossings). Prefers Shortest Path Forever's public walking API when that
-- addon is loaded, then Polestar's walking router, then a straight-line
-- estimate.
--
-- Credits / licence (GPL-3.0, same as QuestRoute):
--   Polestar Guides, Copyright (c) 2026 The Polestar authors (0xFitz / fitzforge),
--   https://github.com/fitzforge/polestar, GPL-3.0-or-later. Its walking router
--   (Polestar_Nav, global Polestar_NavEngine) started from Shortest Path Forever
--   v1.16.0, Copyright (C) 2026 Cillian Berragan,
--   https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later.
-- QuestRoute does not copy or ship Polestar's walking maps (about 38 MB, and
-- partly drawn from Leffe's private navigation maps, which Polestar may use but
-- we may not redistribute). It only calls the router's public calls
-- (Available, Resident, FindCost) on the copy Polestar itself has loaded.
-- QuestRoute never loads Polestar_Nav on its own, so it adds no memory.
--
-- Shortest Path Forever is called only through its documented public API
-- (ShortestPathForever.API, versions 1 and 2): EstimateWalks, and NavVersion
-- when present. Functions are checked before they are called; errors, combat,
-- a missing addon, a future API version, or a map the walk cannot start on
-- all fall through safely. Unique owners ("QuestRoute:<pair>") keep one search
-- from cancelling another.
--
-- Where no walk is known (neither addon is installed or its nav is off, a map
-- with no data, an unreachable answer, combat, or the answer still pending)
-- QuestRoute keeps its old straight-line estimate. Answers arrive a few frames
-- later; the route is then recomputed once so the times update.
local ADDON, ns = ...
local Pathing = {}
ns.Pathing = Pathing

local floor = math.floor

local BUCKET = 20          -- yards: ends this close share one answer
local MAX_PENDING = 12     -- searches queued at once
local MAX_REQUEST_YD = 3000 -- longer straight lines keep the estimate (flights/boats win there anyway)
local MAX_CACHE = 1500     -- answers kept before the cache is cleared
local MIN_RATIO = 0.95     -- a walk shorter than the straight line is a bad answer
local REFRESH_DELAY = 0.5
local PENDING_TIMEOUT = 30 -- seconds before an unanswered search is forgotten

local cache, cacheN = {}, 0  -- key -> yards (number) or false (no walk)
local pending, pendingN = {}, 0
local stats = { asked = 0, answered = 0, failed = 0, hits = 0 }
local refreshQueued = false

Pathing.BUCKET, Pathing.MAX_PENDING, Pathing.MAX_REQUEST_YD = BUCKET, MAX_PENDING, MAX_REQUEST_YD

local function enabled()
	return not (QuestRouteDB and QuestRouteDB.terrainPaths == false)
end
Pathing.Enabled = enabled

local function inCombat()
	return InCombatLockdown and InCombatLockdown() and true or false
end

-- The router Polestar has loaded, or nil. Checked each call (cheap), so it is
-- picked up whenever Polestar loads its nav, and dropped if it goes away.
function Pathing.Engine()
	local P = rawget(_G, "Polestar_NavEngine")
	if type(P) ~= "table" or type(P.FindCost) ~= "function" then return nil end
	return P
end

-- Shortest Path Forever public API (docs/api.md): versions 1 and 2 only.
-- Future versions are refused, as the API contract requires.
local lastNavVersion
function Pathing.SPF()
	local S = rawget(_G, "ShortestPathForever")
	local api = type(S) == "table" and S.API or nil
	if type(api) ~= "table" then return nil end
	local v = tonumber(api.version) or 0
	if v ~= 1 and v ~= 2 then return nil end
	if type(api.EstimateWalks) ~= "function" then return nil end
	if type(api.NavVersion) == "function" then
		local ok, ver = pcall(api.NavVersion)
		if ok and ver and ver ~= lastNavVersion then
			-- walking data changed: drop cached yards
			wipe(cache); cacheN = 0
			lastNavVersion = ver
		end
	end
	return api
end

local function playerInst()
	if not UnitPosition then return nil end
	local ok, _, _, _, inst = pcall(UnitPosition, "player")
	return ok and tonumber(inst) or nil
end

-- May the router search this map now? (Polestar's own rule: its data is in
-- memory, or it is the player's continent and loads with the first search.)
local function canSearch(P, inst)
	if P.Available then
		local ok, yes = pcall(P.Available, inst)
		if not ok or not yes then return false end
	end
	if P.Resident then
		local ok, yes = pcall(P.Resident, inst)
		if ok and yes then return true end
		return playerInst() == inst
	end
	return true
end

local function key(a, b)
	return a.inst .. ":" .. floor(a.wx / BUCKET) .. ":" .. floor(a.wy / BUCKET) .. ">"
		.. floor(b.wx / BUCKET) .. ":" .. floor(b.wy / BUCKET)
end

local function store(k, v)
	if cache[k] == nil then
		cacheN = cacheN + 1
		if cacheN > MAX_CACHE then wipe(cache); cacheN = 1 end
	end
	cache[k] = v
end

local function queueRefresh()
	if refreshQueued or not ns.RequestUpdate then return end
	refreshQueued = true
	local function run()
		refreshQueued = false
		ns.RequestUpdate(0)
	end
	if C_Timer and C_Timer.After then C_Timer.After(REFRESH_DELAY, run) else run() end
end

local function faction()
	local f = UnitFactionGroup and UnitFactionGroup("player")
	if f == "Alliance" or f == "Horde" then return f end
	return nil
end

-- Walking yards from a to b along the terrain, or nil when unknown (caller
-- keeps its straight-line estimate). With request, an unknown pair is asked
-- for; its answer is used from the next recompute on.
function Pathing.Yards(a, b, request)
	if not (a and b and a.inst and a.inst == b.inst and a.wx and a.wy and b.wx and b.wy) then return nil end
	if not enabled() then return nil end
	local k = key(a, b)
	local v = cache[k]
	if v ~= nil then
		if v then stats.hits = stats.hits + 1; return v end
		return nil
	end
	if not request or pending[k] or inCombat() then return nil end
	if pendingN >= MAX_PENDING then
		-- drop searches that never answered (cancelled by the router, or lost on a reload)
		local now = GetTime and GetTime() or 0
		for pk, t in pairs(pending) do
			if now - t > PENDING_TIMEOUT then pending[pk], pendingN = nil, pendingN - 1 end
		end
		if pendingN >= MAX_PENDING then return nil end
	end
	local dx, dy = a.wx - b.wx, a.wy - b.wy
	local straight = math.sqrt(dx * dx + dy * dy)
	if straight < BUCKET or straight > MAX_REQUEST_YD then return nil end
	pending[k], pendingN = (GetTime and GetTime() or 0), pendingN + 1
	stats.asked = stats.asked + 1

	local function finish(yards)
		if pending[k] then pending[k], pendingN = nil, pendingN - 1 end
		if type(yards) == "number" and yards >= straight * MIN_RATIO then
			store(k, yards)
			stats.answered = stats.answered + 1
		else
			store(k, false)
			stats.failed = stats.failed + 1
		end
		queueRefresh()
	end

	-- 1) Shortest Path Forever public EstimateWalks (same uiMap, 0-1 coords).
	local api = Pathing.SPF()
	if api and a.mapID and a.x and b.mapID and b.x and a.mapID == b.mapID then
		local from = { map = a.mapID, x = a.x, y = a.y }
		local targets = { { map = b.mapID, x = b.x, y = b.y } }
		local ok, err = pcall(function()
			api.EstimateWalks("QuestRoute:" .. k, from, targets, function(costs, reason)
				local yards
				if type(costs) == "table" then
					local c = costs[1]
					if c == false then yards = nil else yards = tonumber(c) end
				end
				finish(yards)
			end, { waterWalking = false })
		end)
		if not ok then
			finish(nil)
			return nil
		end
		return cache[k] or nil
	end

	-- 2) Polestar walking router (world coordinates, same instance).
	local P = Pathing.Engine()
	if not P or not canSearch(P, a.inst) then
		if pending[k] then pending[k], pendingN = nil, pendingN - 1 end
		stats.asked = stats.asked - 1
		return nil
	end
	local function done(cost, reason, job)
		local yards = job and tonumber(job.yards) or tonumber(cost)
		if type(cost) ~= "number" then yards = yards or nil end
		finish(yards)
	end
	local ok = pcall(P.FindCost, a.inst, { x = a.wx, y = a.wy }, { x = b.wx, y = b.wy }, done,
		{ waterWalking = false, profile = faction() })
	if not ok then
		finish(nil)
		return nil
	end
	return cache[k] or nil -- a synchronous engine may already have answered
end

function Pathing.Status()
	local P = Pathing.Engine()
	local state
	if not enabled() then state = "off"
	elseif Pathing.SPF() then state = "on (Shortest Path Forever walking API found)"
	elseif P then state = "on (Polestar walking router found)"
	else state = "on, but no walking addon is loaded: straight-line estimates" end
	return state, cacheN, pendingN, stats
end

function Pathing.Reset()
	wipe(cache); wipe(pending)
	cacheN, pendingN, refreshQueued = 0, 0, false
	lastNavVersion = nil
	stats.asked, stats.answered, stats.failed, stats.hits = 0, 0, 0, 0
end
