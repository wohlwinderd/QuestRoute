-- QuestRoute: Trips.lua
-- Where to go when the current zone has nothing left to do. Every zone with something for
-- you is scored by the XP waiting there (ready turn-ins, open objectives, pick-ups) over the
-- time it takes: the trip (Travel.Suggest: walk, fly, boat, hearth) plus the work. The best
-- one leads the guide until you get there or your quest log changes, so passing through
-- another zone does not change the plan. /qroute trips off goes back to "No quests in this zone".
local ADDON, ns = ...
local Trips = {}
ns.Trips = Trips

local T = {
	DO_W = 0.7,        -- share of a quest's XP an open objective is worth (its turn-in is still to come)
	PICK_W = 0.5,      -- and a pick-up
	STEP_SECS = 60,    -- moving about inside the zone, per step
	PICK_SECS = 180,   -- pick-up: finding and doing the objectives
	MAX_PICKS = 12,    -- pick-ups counted per zone
	FAR_SECS = 1500,   -- a trip nothing is known about (another continent, no route)
}
Trips.T = T

local cache = {}
function Trips.Reset() cache = {} end
function Trips.Enabled() return not (QuestRouteDB and QuestRouteDB.trips == false) end

local function located(s) return s and s.mapID and s.x and s.y end
local function zoneOf(s) return s.zoneID or (ns.Data.ZoneOf and ns.Data.ZoneOf(s.mapID)) or s.mapID end
local function usable(s) return located(s) and not ns.Route.ParkReason(s, ns.XP.PlayerLevel()) end

local function travelSecs(player, s)
	local ok, t = pcall(ns.Travel.Suggest, player, s)
	if ok and type(t) == "table" and t.secs then return t.secs end
	return T.FAR_SECS
end

-- Your quests by state: the plan is kept while this is the same.
local function signature(player, stops)
	local k = {}
	for _, s in ipairs(stops) do
		if s.questID and s.stepType ~= "ACCEPT" then k[#k + 1] = s.questID .. s.stepType end
	end
	table.sort(k)
	local D = QuestRouteDB or {}
	for _, o in ipairs({ "difficulty", "showDungeon", "showRed", "colorFloor", "parkNoXP", "parkFar", "acceptSteps" }) do k[#k + 1] = tostring(D[o]) end
	return ns.XP.PlayerLevel() .. "|" .. table.concat(k, ",")
end

local function logSize(inLog)
	local n = 0
	for _ in pairs(inLog or {}) do n = n + 1 end
	return n
end

-- Zones worth looking at for pick-ups: level range and faction fit you.
local function pickZones()
	local out, Z = {}, ns.Zones
	local level, fac = Z.PlayerLevel(), Z.PlayerFaction()
	for _, z in ipairs(Z.List()) do
		if z.mapID and Z.Contains(z, level) and Z.FitsFaction(z, fac) then out[z.mapID] = z end
	end
	return out
end

-- Best trip: { zone, entry, steps, secs, rate } or nil.
local function find(player, stops, inLog)
	local zones = {}
	local function zone(id)
		zones[id] = zones[id] or { id = id, steps = {}, xp = 0, secs = 0 }
		return zones[id]
	end
	for _, s in ipairs(stops) do
		if s.stepType ~= "ACCEPT" and usable(s) and not ns.Data.InCurrentZone(s, player) then
			local z = zone(zoneOf(s))
			z.steps[#z.steps + 1] = s
			local xp = ns.XP.ForStop(s) or 0
			if s.stepType == "TURNIN" then z.xp, z.secs = z.xp + xp, z.secs + T.STEP_SECS
			else z.xp, z.secs = z.xp + xp * T.DO_W, z.secs + T.STEP_SECS + ns.XP.WorkSecs(s) end
		end
	end
	local free = 20 - logSize(inLog)
	if free > 0 then
		for id in pairs(pickZones()) do
			if not ns.Data.SameZone(id, player.zoneID) then
				local offers = {}
				for _, o in ipairs(ns.ZoneOfferStops(player, inLog, id)) do
					if usable(o) then offers[#offers + 1] = o end
				end
				local hub = ns.Legs.NextHub(nil, offers)
				if hub then
					local z = zone(id)
					hub.nextHub = nil
					z.hub = hub
					local xps = {}
					for _, o in ipairs(offers) do xps[#xps + 1] = ns.XP.ForStop(o) or 0 end
					table.sort(xps, function(a, b) return a > b end)
					for i = 1, math.min(#xps, free, T.MAX_PICKS) do
						z.xp, z.secs = z.xp + xps[i] * T.PICK_W, z.secs + T.PICK_SECS
					end
				end
			end
		end
	end
	local best
	for _, z in pairs(zones) do
		if z.hub then z.steps[#z.steps + 1] = z.hub end
		for _, s in ipairs(z.steps) do
			local t = travelSecs(player, s)
			if not z.travel or t < z.travel or (t == z.travel and (s.questID or 0) < (z.entry.questID or 0)) then z.travel, z.entry = t, s end
		end
		z.rate = z.xp / (z.travel + z.secs)
		if not best or z.rate > best.rate or (z.rate == best.rate and z.id < best.id) then best = z end
	end
	return best
end

local function stepKey(s) return (s.stepType or "?") .. ":" .. tostring(s.questID) end

-- Lead(player, route, stops, inLog) -> route, trip. stops: every step QuestRoute can locate,
-- before the zone filter. The trip leads when the zone has nothing left (parked steps do not
-- count) and until you arrive; the zone's own steps stay listed after it.
function Trips.Lead(player, route, stops, inLog)
	if not (Trips.Enabled() and player and player.zoneID) then return route, nil end
	if route[1] and route[1].selectFirst then return route, nil end
	local fresh = {}
	for _, s in ipairs(stops) do fresh[stepKey(s)] = s; s.trip = nil end
	-- a step of the plan still stands: not skipped, and a pick-up not taken
	local function valid(s)
		if s.stepType ~= "ACCEPT" then return fresh[stepKey(s)] ~= nil end
		return not (inLog and inLog[s.questID]) and not (ns.QuestDB and ns.QuestDB.NotOffered(s.questID)) and not (ns.Steps and ns.Steps.IsSkipped and ns.Steps.IsSkipped(s))
	end
	local sig = signature(player, stops)
	local trip = cache.trip
	if trip and (cache.sig ~= sig or ns.Data.SameZone(trip.id, player.zoneID) or not valid(trip.entry)) then trip = nil end
	if not trip then
		cache.trip = nil
		for _, s in ipairs(route) do if located(s) and not s.parked then return route, nil end end
		-- nothing found last time from here with the same quests: do not search again
		if cache.none == sig .. "@" .. player.zoneID then return route, nil end
		trip = find(player, stops, inLog)
		if not trip then cache.none = sig .. "@" .. player.zoneID; return route, nil end
		cache.trip, cache.sig, cache.none = trip, sig, nil
	end
	-- the current copies of the trip's steps (positions and objective counts move on)
	local out, used = {}, {}
	local function add(s)
		local k = stepKey(s)
		if used[k] then return end
		used[k] = true
		s = fresh[k] or s
		s.parked, s.trip = nil, true
		out[#out + 1] = s
	end
	add(trip.entry)
	for _, s in ipairs(trip.steps) do if valid(s) then add(s) end end
	for _, s in ipairs(route) do if not used[stepKey(s)] then out[#out + 1] = s end end
	return out, trip
end

return Trips
