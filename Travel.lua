-- QuestRoute: Travel.lua
-- Built-in travel planner: walking, learned flights, boats, zeppelins, the tram,
-- lifts, portals and the hearthstone. No second addon is required.
-- Flight nodes come from the bundled Forever travel network (wago.tools DB2
-- 1.60.1.70862 via Shortest Path Forever) but only nodes this character has
-- learned (TAXIMAP_OPENED / C_TaxiMap) are used, and only if they match the
-- player's faction. Unknown flights are never suggested.
local ADDON, ns = ...
local Travel = {}
ns.Travel = Travel

local safe, num, str = ns.safe, ns.num, ns.str
local sqrt = math.sqrt

local RUN, MOUNT = 7.0, 11.2          -- yards per second (Classic run speed; 60% mount)
local FLY, FLY_OVERHEAD = 30.0, 20    -- taxi speed and take-off/landing time
local HEARTH_ITEM, HEARTH_CAST = 6948, 15
local SUGGEST_MIN_WALK, MIN_SAVING = 90, 30
local DETOUR = 1.3                    -- straight-line walk is optimistic
local VIA_ARRIVE_YD = 25
local INF = 1e12

function Travel.WalkSpeed()
	if IsMounted and safe(IsMounted) then return MOUNT end
	local lvl = UnitLevel and num(safe(UnitLevel, "player")) or 1
	if lvl >= 40 then return MOUNT end -- assume a mount from 40 (Forever's riding level)
	return RUN
end

local function cdb() QuestRouteCharDB = QuestRouteCharDB or {}; return QuestRouteCharDB end

-- TAXIMAP_OPENED: remember every node this character can fly to.
function Travel.LearnTaxi()
	if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes) then return 0 end
	local mapID = GetTaxiMapID and num(safe(GetTaxiMapID))
	if not mapID then
		local p = ns.Data.GetPlayerPos()
		mapID = p and p.contMap
	end
	if not mapID then return 0 end
	local nodes = safe(C_TaxiMap.GetAllTaxiNodes, mapID)
	if type(nodes) ~= "table" then return 0 end
	local d = cdb()
	d.taxi = d.taxi or {}
	local n = 0
	local unreachable = (Enum and Enum.FlightPathState and Enum.FlightPathState.Unreachable) or 2
	for _, node in ipairs(nodes) do
		local id, state = num(node.nodeID), num(node.state)
		local pos = node.position
		local x, y
		if type(pos) == "table" then
			if pos.GetXY then x, y = safe(pos.GetXY, pos) else x, y = pos.x, pos.y end
		end
		x, y = num(x), num(y)
		if id and x and y and state ~= unreachable then
			d.taxi[id] = { name = str(node.name) or ("Flight " .. id), mapID = mapID, x = x, y = y }
			n = n + 1
		end
	end
	return n
end

-- Inn / bind-point names returned by GetBindLocation(), with zone map
-- coordinates. Used when the live bind name does not match a saved snapshot
-- (or there isn't one). TravelNet taxi names fill in anything missing, in-game.
local INNS = {
	-- Kalimdor (Horde early + hubs)
	{ "Razor Hill", 1411, 0.515, 0.416 },
	{ "Bloodhoof Village", 1412, 0.467, 0.610 },
	{ "The Crossroads", 1413, 0.520, 0.298 },
	{ "Crossroads", 1413, 0.520, 0.298 },
	{ "Camp Taurajo", 1413, 0.456, 0.590 },
	{ "Ratchet", 1413, 0.623, 0.385 },
	{ "Orgrimmar", 1454, 0.540, 0.685 },
	{ "Thunder Bluff", 1456, 0.458, 0.646 },
	{ "Sun Rock Retreat", 1442, 0.473, 0.621 },
	{ "Splintertree Post", 1440, 0.737, 0.614 },
	{ "Zoram'gar Outpost", 1440, 0.122, 0.342 },
	{ "Freewind Post", 1441, 0.460, 0.515 },
	{ "Shadowprey Village", 1443, 0.240, 0.681 },
	{ "Brackenwall Village", 1445, 0.357, 0.306 },
	{ "Camp Mojache", 1444, 0.746, 0.449 },
	{ "Gadgetzan", 1446, 0.525, 0.279 },
	{ "Cenarion Hold", 1451, 0.488, 0.366 },
	{ "Everlook", 1452, 0.613, 0.387 },
	{ "Valormok", 1447, 0.219, 0.497 },
	{ "Moonglade", 1450, 0.448, 0.153 },
	{ "Nighthaven", 1450, 0.448, 0.153 },
	-- Eastern Kingdoms (Horde early + hubs)
	{ "Brill", 1420, 0.619, 0.521 },
	{ "Undercity", 1458, 0.676, 0.379 },
	{ "The Sepulcher", 1421, 0.431, 0.413 },
	{ "Sepulcher", 1421, 0.431, 0.413 },
	{ "Tarren Mill", 1424, 0.628, 0.191 },
	{ "Hammerfall", 1417, 0.738, 0.326 },
	{ "Grom'gol Base Camp", 1434, 0.315, 0.298 },
	{ "Grom'gol", 1434, 0.315, 0.298 },
	{ "Booty Bay", 1434, 0.271, 0.773 },
	{ "Kargath", 1418, 0.038, 0.470 },
	{ "Stonard", 1435, 0.454, 0.542 },
	{ "Revantusk Village", 1425, 0.782, 0.811 },
	{ "Light's Hope Chapel", 1423, 0.816, 0.580 },
	{ "Light's Hope", 1423, 0.816, 0.580 },
	-- Alliance starting towns and hubs (so a live bind is never swapped for a default)
	{ "Goldshire", 1429, 0.437, 0.658 },
	{ "Kharanos", 1426, 0.474, 0.525 },
	{ "Dolanaar", 1438, 0.556, 0.598 },
	{ "Stormwind", 1453, 0.526, 0.657 },
	{ "Stormwind City", 1453, 0.526, 0.657 },
	{ "Ironforge", 1455, 0.181, 0.515 },
	{ "Darnassus", 1457, 0.676, 0.156 },
	{ "Sentinel Hill", 1436, 0.529, 0.536 },
	{ "Thelsamar", 1432, 0.355, 0.485 },
	{ "Lakeshire", 1433, 0.268, 0.444 },
	{ "Darkshire", 1431, 0.739, 0.444 },
	{ "Menethil Harbor", 1437, 0.107, 0.609 },
	{ "Menethil", 1437, 0.107, 0.609 },
	{ "Southshore", 1424, 0.511, 0.589 },
	{ "Aerie Peak", 1425, 0.142, 0.452 },
	{ "Auberdine", 1439, 0.370, 0.441 },
	{ "Astranaar", 1440, 0.369, 0.493 },
	{ "Nijel's Point", 1443, 0.662, 0.067 },
	{ "Theramore", 1445, 0.663, 0.452 },
	{ "Theramore Isle", 1445, 0.663, 0.452 },
	{ "Feathermoon Stronghold", 1444, 0.309, 0.433 },
	{ "Feathermoon", 1444, 0.309, 0.433 },
	{ "Chillwind Camp", 1422, 0.426, 0.840 },
	{ "Chillwind", 1422, 0.426, 0.840 },
	{ "Nethergarde Keep", 1419, 0.652, 0.194 },
	{ "Rut'theran Village", 1438, 0.554, 0.881 },
}

local function normName(s)
	s = tostring(s or ""):lower()
	s = s:gsub("['`]", "")
	s = s:gsub("[^%w%s]", " ")
	s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	s = s:gsub("^the ", "")
	return s
end

local function namesMatch(a, b)
	a, b = normName(a), normName(b)
	if a == "" or b == "" then return false end
	if a == b then return true end
	local lo, hi = a, b
	if #lo > #hi then lo, hi = hi, lo end
	return hi:sub(1, #lo) == lo and (hi:sub(#lo + 1, #lo + 1) == "" or hi:sub(#lo + 1, #lo + 1) == " ")
end

local innByNorm = {}
for _, inn in ipairs(INNS) do
	innByNorm[normName(inn[1])] = inn
end

local function liveBindName()
	local n = str(GetBindLocation and safe(GetBindLocation))
	if n and n ~= "" then return n end
	return nil
end

-- Find map coordinates for a bind name. Never guesses a different inn.
local function resolveBind(name)
	if not name or name == "" then return nil end
	local authored = innByNorm[normName(name)]
	if not authored then
		for key, inn in pairs(innByNorm) do
			if namesMatch(name, key) then authored = inn; break end
		end
	end
	if authored then
		return { mapID = authored[2], x = authored[3], y = authored[4], name = name }
	end
	-- Learned taxi nodes (already in this character's map space).
	for _, rec in pairs(cdb().taxi or {}) do
		if rec and rec.x and rec.mapID and namesMatch(name, rec.name) then
			return { mapID = rec.mapID, x = rec.x, y = rec.y, name = name }
		end
	end
	-- Bundled travel network, in-game only (the test toy world cannot place these).
	local net = ns.TravelNet
	for _, rec in pairs((net and net.taxi) or {}) do
		if rec and rec.n and namesMatch(name, rec.n) then
			local p = netPoint(rec.i, rec.x, rec.y, rec.n)
			if p and p.x then return { mapID = p.mapID, x = p.x, y = p.y, name = name } end
		end
	end
	for _, rec in pairs((net and net.docks) or {}) do
		if rec and rec.n and namesMatch(name, rec.n) then
			local p
			if rec.mapID and rec.mx and rec.my then
				p = { mapID = rec.mapID, x = rec.mx, y = rec.my, name = name }
			else
				p = netPoint(rec.i, rec.x, rec.y, rec.n)
			end
			if p and p.x then
				return { mapID = p.mapID, x = p.x, y = p.y, name = name }
			end
		end
	end
	return nil
end
Travel.ResolveBind = resolveBind
Travel.BindNamesMatch = namesMatch

function Travel.BindName()
	return liveBindName() or (cdb().hearth and cdb().hearth.name) or nil
end

-- HEARTHSTONE_BOUND (or /qroute hearth here): you are standing at the innkeeper.
function Travel.SetHearthHere()
	local p = ns.Data.GetPlayerPos()
	if not (p and p.x) then return false end
	cdb().hearth = { mapID = p.mapID, x = p.x, y = p.y, name = liveBindName() or p.zoneName }
	return true
end

-- Re-read GetBindLocation(). Drops a snapshot whose name no longer matches
-- the live bind (the old bug: a Razor Hill save survived a later Tarren Mill bind).
-- opts.here: snapshot the player's current position (they just bound).
-- opts.hereIfChanged: snapshot only if the live name is new or we have no coords
-- (CONFIRM_BINDER after the player may have confirmed; ignore a cancelled dialog).
function Travel.SyncBind(opts)
	opts = opts or {}
	local live = liveBindName()
	local d = cdb()
	local h = d.hearth
	if live and h and h.name and not namesMatch(h.name, live) then
		d.hearth, h = nil, nil
	end
	if opts.here then
		return Travel.SetHearthHere()
	end
	if opts.hereIfChanged and live and (not h or not h.x) then
		return Travel.SetHearthHere()
	end
	if live and not h then
		local r = resolveBind(live)
		if r then
			d.hearth = { mapID = r.mapID, x = r.x, y = r.y, name = live }
		else
			d.hearth = { name = live }
		end
	elseif live and h then
		h.name = live
	end
	return live ~= nil or (h and h.name) ~= nil
end


local decorated = {}
local function point(t)
	if not t then return nil end
	local key = (t.mapID or 0) .. ":" .. (t.x or 0) .. ":" .. (t.y or 0)
	local p = decorated[key]
	if not p then
		p = ns.Data.Decorate({ mapID = t.mapID, x = t.x, y = t.y, name = t.name })
		decorated[key] = p
	end
	return p
end

function Travel.Hearth()
	-- Always prefer the live bind name so a stale snapshot cannot rename the inn.
	local live = liveBindName()
	local cached = cdb().hearth
	if live and cached and cached.name and not namesMatch(cached.name, live) then
		cached = nil
	end
	local name = live or (cached and cached.name)
	if not name then return nil end
	local src
	if cached and cached.mapID and cached.x then
		src = { mapID = cached.mapID, x = cached.x, y = cached.y, name = name }
	else
		src = resolveBind(name)
		if src then src.name = name end
	end
	if not (src and src.mapID and src.x) then return nil end
	local p = point(src)
	if p then p.name = name end
	return p
end

function Travel.HearthReady(withinSecs)
	local start, dur
	if C_Container and C_Container.GetItemCooldown then start, dur = safe(C_Container.GetItemCooldown, HEARTH_ITEM)
	elseif GetItemCooldown then start, dur = safe(GetItemCooldown, HEARTH_ITEM) end
	start, dur = num(start), num(dur)
	if not start or start == 0 or not dur or dur == 0 then return true end
	local left = start + dur - ((GetTime and GetTime()) or 0)
	return left <= (withinSecs or 0)
end

local function knownFromChar(contMap)
	local out = {}
	for _, t in pairs(cdb().taxi or {}) do
		local p = point(t)
		if p and (not contMap or p.contMap == contMap or p.mapID == contMap) then out[#out + 1] = p end
	end
	return out
end
Travel.KnownNodes = knownFromChar

-- Project a bundled world-yard point onto a client map. Returns nil when the
-- live map API cannot place it (the test harness uses a toy world, so real
-- Forever coordinates are ignored there and do not pollute those tests).
local function netPoint(inst, wx, wy, name)
	if not (inst and wx and wy) then return nil end
	if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local mapID, pos = safe(C_Map.GetMapPosFromWorldPos, inst, CreateVector2D(wx, wy))
	mapID = num(mapID)
	if not (mapID and type(pos) == "table" and pos.GetXY) then return nil end
	if ns.Data.GetMapInfo and not ns.Data.GetMapInfo(mapID) then return nil end
	local x, y = safe(pos.GetXY, pos)
	x, y = num(x), num(y)
	if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	local p = ns.Data.Decorate({ mapID = mapID, x = x, y = y, name = name })
	if p then p.name = name or p.name end
	return p
end

local function factionOK(fac)
	if not fac or fac == "" then return true end
	local mine = UnitFactionGroup and str(safe(UnitFactionGroup, "player"))
	if not mine then return true end
	return fac == mine
end

local function landId(p)
	if not (p and p.inst and p.wx) then return p and p.inst and ("m" .. p.inst) or "unk" end
	local net = ns.TravelNet
	for i, box in ipairs((net and net.land) or {}) do
		if box.i == p.inst and p.wx >= box.a and p.wx <= box.b and p.wy >= box.c and p.wy <= box.d then
			return "L" .. i
		end
	end
	return "m" .. p.inst
end

local function canWalk(a, b)
	if not a or not b then return false end
	if a.inst and b.inst and a.inst == b.inst and a.wx and b.wx then
		return landId(a) == landId(b)
	end
	if a.mapID and a.mapID == b.mapID then return true end
	if a.contMap and b.contMap and a.contMap == b.contMap then return true end
	return false
end

-- Terrain walk (Pathing.lua, Polestar's router) when known; else the
-- straight line padded by DETOUR, as before.
local function pathYards(a, b, request)
	local P = ns.Pathing
	return P and P.Yards and P.Yards(a, b, request) or nil
end

local function walkSecs(a, b, speed, request)
	if not canWalk(a, b) then return nil end
	local yards = pathYards(a, b, request)
	if yards then return yards / speed end
	local d = ns.Route.Dist(a, b)
	if d >= ns.Route.OTHER_CONTINENT then return nil end
	return d * DETOUR / speed
end
Travel.WalkSecs = walkSecs

local function shortName(p)
	if not p then return "?" end
	local n = p.name or p.zoneName or "?"
	-- "Crossroads, The Barrens" -> "Crossroads"
	local cut = n:find(",", 1, true)
	if cut then n = n:sub(1, cut - 1) end
	return n
end

local function addEdge(edges, a, b, secs, mode, text, at)
	if not a or not b or not secs or secs < 0 then return end
	edges[a] = edges[a] or {}
	edges[a][#edges[a] + 1] = { to = b, secs = secs, mode = mode, text = text, at = at }
end

-- Cached static travel graph (learned taxis, docks, portals + edges between them).
-- Rebuilt only when WalkSpeed, learned taxis, faction, TravelNet, or C_Map changes.
local baseGraph
local function taxiSignature(taxis)
	if not taxis then return "0" end
	local n, sum = 0, 0
	for id, rec in pairs(taxis) do
		n = n + 1
		if type(id) == "number" then sum = sum + id * 31 end
		if type(rec) == "table" and rec.mapID then sum = sum + rec.mapID end
	end
	return n .. ":" .. sum
end

local function getBaseGraph(net, speed)
	local taxis = cdb().taxi
	local fac = (UnitFactionGroup and str(safe(UnitFactionGroup, "player"))) or ""
	local tsig = taxiSignature(taxis)
	local mapFn = C_Map and C_Map.GetMapPosFromWorldPos
	if baseGraph and baseGraph.net == net and baseGraph.speed == speed
		and baseGraph.fac == fac and baseGraph.taxis == taxis
		and baseGraph.tsig == tsig and baseGraph.mapFn == mapFn then
		return baseGraph
	end

	local nodeOf, keys, edges = {}, {}, {}
	local function addNode(key, p)
		if not p or nodeOf[key] then return end
		nodeOf[key] = p
		keys[#keys + 1] = key
	end

	-- Learned taxis only (unknown flights excluded).
	local taxiPts = {}
	for id, rec in pairs(taxis or {}) do
		local p = point(rec)
		if p then
			local meta = net.taxi and net.taxi[id]
			if meta and meta.n and not rec.name then p.name = meta.n end
			local key = "T" .. id
			addNode(key, p)
			taxiPts[id] = key
		end
	end

	-- Flight edges: bundled durations, else straight-line estimate.
	for id, key in pairs(taxiPts) do
		local row = net.paths and net.paths[id]
		for id2, key2 in pairs(taxiPts) do
			if id ~= id2 then
				local secs = row and row[id2]
				if not secs then
					local dd = ns.Route.Dist(nodeOf[key], nodeOf[key2])
					if dd < ns.Route.OTHER_CONTINENT then
						secs = FLY_OVERHEAD + dd * 1.25 / FLY
					end
				else
					secs = secs + FLY_OVERHEAD
				end
				if secs then
					addEdge(edges, key, key2, secs, "fly", "Fly to " .. shortName(nodeOf[key2]), nodeOf[key])
				end
			end
		end
	end

	-- Docks and rides (boats, zeps, tram, lifts)
	local dockKey = {}
	for id, dk in pairs(net.docks or {}) do
		local p
		if dk.mapID and dk.mx and dk.my then
			p = point({ mapID = dk.mapID, x = dk.mx, y = dk.my, name = dk.n })
		else
			p = netPoint(dk.i, dk.x, dk.y, dk.n)
		end
		if p then
			local key = "K" .. id
			addNode(key, p)
			dockKey[id] = key
		end
	end
	for _, r in ipairs(net.rides or {}) do
		if factionOK(r.f) and dockKey[r.a] and dockKey[r.b] then
			local secs = (r.s or 60) + (r.w or 20)
			addEdge(edges, dockKey[r.a], dockKey[r.b], secs, r.k or "ship", r.t, nodeOf[dockKey[r.a]])
		end
	end

	-- Portals / passages
	for i, pt in ipairs(net.portals or {}) do
		if factionOK(pt.f) then
			local aP = netPoint(pt.i0, pt.x0, pt.y0, pt.n)
			local bP = netPoint(pt.i1, pt.x1, pt.y1, pt.n)
			if aP and bP then
				local ka, kb = "R" .. i, "S" .. i
				addNode(ka, aP)
				addNode(kb, bP)
				addEdge(edges, ka, kb, pt.s or 5, pt.k or "portal", pt.n, aP)
			end
		end
	end

	-- Static-to-static walk edges (computed once per base graph, never per Suggest call).
	for i = 1, #keys do
		local ka = keys[i]
		local pa = nodeOf[ka]
		for j = i + 1, #keys do
			local kb = keys[j]
			local pb = nodeOf[kb]
			local secs = walkSecs(pa, pb, speed, false)
			if secs then
				addEdge(edges, ka, kb, secs, "walk", "Walk to " .. shortName(pb), pb)
				addEdge(edges, kb, ka, secs, "walk", "Walk to " .. shortName(pa), pa)
			end
		end
	end

	baseGraph = {
		net = net, speed = speed, fac = fac, taxis = taxis, tsig = tsig, mapFn = mapFn,
		nodeOf = nodeOf, keys = keys, edges = edges,
	}
	return baseGraph
end

-- Dijkstra over the cached base graph plus dynamic P (player), D (goal), and optional H (hearth).
-- Zero static edge copies and zero per-relaxation tables.
local function dijkstraDynamic(base, a, b, h, speed)
	local baseKeys = base.keys
	local baseNodeOf = base.nodeOf
	local baseEdges = base.edges
	local nBase = #baseKeys

	local dist = { P = 0, D = INF }
	local prevFrom, prevEdge, prevWalkSecs, used = {}, {}, {}, {}
	for i = 1, nBase do dist[baseKeys[i]] = INF end
	if h then dist.H = INF end

	local function relaxEdge(u, e)
		local to = e.to
		local nd = dist[u] + e.secs
		if nd < dist[to] then
			dist[to] = nd
			prevFrom[to] = u
			prevEdge[to] = e
			prevWalkSecs[to] = nil
		end
	end

	local function relaxWalk(u, to, secs)
		if not secs or secs < 0 then return end
		local nd = dist[u] + secs
		if nd < dist[to] then
			dist[to] = nd
			prevFrom[to] = u
			prevEdge[to] = nil
			prevWalkSecs[to] = secs
		end
	end

	while true do
		local u, best
		if not used.P and dist.P < INF then u, best = "P", dist.P end
		if not used.D and dist.D < INF and (not best or dist.D < best) then u, best = "D", dist.D end
		if h and not used.H and dist.H < INF and (not best or dist.H < best) then u, best = "H", dist.H end
		for i = 1, nBase do
			local k = baseKeys[i]
			local dk = dist[k]
			if not used[k] and dk < INF and (not best or dk < best) then
				u, best = k, dk
			end
		end
		if not u or u == "D" then break end
		used[u] = true

		if u == "P" then
			relaxWalk("P", "D", walkSecs(a, b, speed, true))
			for i = 1, nBase do
				local k = baseKeys[i]
				relaxWalk("P", k, walkSecs(a, baseNodeOf[k], speed, true))
			end
			if h then
				local nd = HEARTH_CAST
				if nd < dist.H then
					dist.H = nd
					prevFrom.H = "P"
					prevEdge.H = { to = "H", secs = HEARTH_CAST, mode = "hearth", text = "Hearth to " .. (h.name or "your inn"), at = h }
					prevWalkSecs.H = nil
				end
			end
		elseif u == "H" then
			relaxWalk("H", "D", walkSecs(h, b, speed, true))
			for i = 1, nBase do
				local k = baseKeys[i]
				relaxWalk("H", k, walkSecs(h, baseNodeOf[k], speed, false))
			end
		else
			local elist = baseEdges[u]
			if elist then
				for i = 1, #elist do relaxEdge(u, elist[i]) end
			end
			-- Dynamic walk edge from static node u to destination D.
			if best < dist.D then
				relaxWalk(u, "D", walkSecs(baseNodeOf[u], b, speed, true))
			end
		end
	end

	if not dist.D or dist.D >= INF then return nil end
	local steps, via = {}, nil
	local k = "D"
	while prevFrom[k] do
		local e = prevEdge[k]
		if not e then
			local targetPt = (k == "D") and b or (k == "H" and h) or baseNodeOf[k]
			e = { to = k, secs = prevWalkSecs[k], mode = "walk", text = "Walk to " .. shortName(targetPt), at = targetPt }
		end
		steps[#steps + 1] = e
		k = prevFrom[k]
	end
	for i = 1, math.floor(#steps / 2) do
		steps[i], steps[#steps - i + 1] = steps[#steps - i + 1], steps[i]
	end
	for _, e in ipairs(steps) do
		if e.mode ~= "walk" and e.at then via = e.at; break end
	end
	if not via then
		for _, e in ipairs(steps) do
			if e.at then via = e.at; break end
		end
	end
	return dist.D, steps, via
end

function Travel.Suggest(a, b, opts)
	local speed = Travel.WalkSpeed()
	local d = ns.Route.Dist(a, b)
	local pathed = (d < ns.Route.OTHER_CONTINENT) and pathYards(a, b, true) or nil
	local rawWalk = pathed and (pathed / speed) or ((d < ns.Route.OTHER_CONTINENT) and (d / speed) or nil)
	local best = { mode = "walk", secs = rawWalk, pathed = pathed and true or nil, walkYards = pathed }

	if d >= ns.Route.OTHER_CONTINENT and not (QuestRouteDB and QuestRouteDB.travel ~= false) then
		return { mode = "ship", secs = nil, text = "boat / zeppelin to " .. (b.zoneName or "the next continent") }
	end
	if not (QuestRouteDB and QuestRouteDB.travel ~= false) then return best end
	-- 1.14.1: an island (Teldrassil, Zephras Isle) and the mainland are not a
	-- walk, however short the straight line over the water looks.
	local blocked = a and b and a.inst and a.inst == b.inst and a.wx and b.wx and not canWalk(a, b)
	if rawWalk and rawWalk < SUGGEST_MIN_WALK and not blocked then return best end

	local net = ns.TravelNet or {}
	local base = getBaseGraph(net, speed)
	local h = Travel.Hearth()
	if not (h and not (opts and opts.hearthUsed) and Travel.HearthReady(rawWalk or 0)) then
		h = nil
	end

	local total, steps, via = dijkstraDynamic(base, a, b, h, speed)
	if not total or not steps then
		if d >= ns.Route.OTHER_CONTINENT then
			return { mode = "ship", secs = nil, text = "boat / zeppelin to " .. (b.zoneName or "the next continent") }
		end
		return best
	end

	-- Collapse walk-only plans; require a saving over raw walking when walking is possible.
	local useful = false
	for _, e in ipairs(steps) do
		if e.mode ~= "walk" then useful = true; break end
	end
	if not useful then return best end
	if rawWalk and not blocked and total + MIN_SAVING >= rawWalk then return best end

	-- Prefer a human-readable summary of the first useful hop, plus later hops.
	local texts, mode = {}, "walk"
	for _, e in ipairs(steps) do
		if e.mode ~= "walk" then
			texts[#texts + 1] = e.text
			if mode == "walk" then mode = e.mode end
		end
	end
	-- If the first hop is a walk to a flight master / dock, mention it.
	if steps[1] and steps[1].mode == "walk" and steps[2] and steps[2].mode ~= "walk" then
		-- "Walk to Razor Hill" then "Fly to Far Point" — keep both, arrow via = FM
		table.insert(texts, 1, steps[1].text)
	end
	local text = table.concat(texts, "; ")
	-- Existing tests look for the departure taxi name ("Razor Hill") in fly text.
	if mode == "fly" and steps[1] and steps[1].mode == "walk" and steps[1].at and steps[1].at.name then
		if not text:find(shortName(steps[1].at), 1, true) then
			text = "Fly " .. shortName(steps[1].at) .. " > " .. (texts[#texts] or shortName(b))
		end
	end

	local outSteps = {}
	for _, e in ipairs(steps) do
		if e.mode ~= "walk" or (#outSteps == 0 and steps[2] and steps[2].mode ~= "walk") then
			outSteps[#outSteps + 1] = { mode = e.mode, text = e.text, secs = e.secs }
		end
	end

	return {
		mode = mode,
		secs = total,
		text = text,
		steps = outSteps,
		via = via,
	}
end

function Travel.ViaTarget(stop, player)
	if not stop or not stop.travel or not stop.travel.via then return nil end
	local via = stop.travel.via
	if player and ns.Route.Dist(player, via) <= VIA_ARRIVE_YD then return nil end
	-- 1.7.7: the hint was planned from the previous step. If you are already closer to the
	-- step itself than to the flight master / dock / inn, just point at the step.
	if player and (player.wx or player.x) and ns.Route.Dist(player, stop) <= ns.Route.Dist(player, via) then return nil end
	return via
end

function Travel.Reset() wipe(decorated); baseGraph = nil end
