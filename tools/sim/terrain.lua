-- Terrain walking for the simulator: A* over the coarse grids bake_terrain.py writes
-- (tools/sim/terrain/0.bin, 1.bin) from Shortest Path Forever's walking maps.
-- Coordinates are world yards in UnitPosition's frame (x north, y west), as W.ToWorld gives.
local T = { maps = {}, stats = { asked = 0, found = 0, none = 0, cached = 0, expanded = 0 } }

local floor, sqrt, byte = math.floor, math.sqrt, string.byte
local DX = { [0] = 1, -1, 0, 0, 1, 1, -1, -1 }
local DY = { [0] = 0, 0, 1, -1, 1, -1, 1, -1 }
local STEP = { [0] = 1, 1, 1, 1, sqrt(2), sqrt(2), sqrt(2), sqrt(2) }
local WATER = 1.5      -- swimming is about two thirds of running speed
local SNAP = 3         -- cells searched for a walkable cell near an end
local MAX_EXPAND = 250000
local BUCKET = 32

local function i32(s, p)
	local a, b, c, d = byte(s, p, p + 3)
	local v = a + b * 256 + c * 65536 + d * 16777216
	if v >= 2147483648 then v = v - 4294967296 end
	return v
end

local function f64(s, p)
	-- little-endian IEEE double
	local b = { byte(s, p, p + 7) }
	local sign = b[8] >= 128 and -1 or 1
	local exp = (b[8] % 128) * 16 + floor(b[7] / 16)
	local mant = b[7] % 16
	for i = 6, 1, -1 do mant = mant * 256 + b[i] end
	if exp == 0 then return sign * mant * 2 ^ -1074 end
	return sign * (1 + mant / 2 ^ 52) * 2 ^ (exp - 1023)
end

function T.Load(dir)
	for _, inst in ipairs({ 0, 1 }) do
		local fh = io.open(dir .. "/" .. inst .. ".bin", "rb")
		if fh then
			local s = fh:read("*a"); fh:close()
			assert(s:sub(1, 4) == "QRT1", "not a terrain grid: " .. inst)
			local GX, GY = i32(s, 5), i32(s, 9)
			local x0, y0, cs = f64(s, 13), f64(s, 21), f64(s, 29)
			local n = GX * GY
			T.maps[inst] = { GX = GX, GY = GY, x0 = x0, y0 = y0, cs = cs,
				mask = s:sub(37, 36 + n), flag = s:sub(37 + n, 36 + 2 * n), cache = {} }
		end
	end
	return next(T.maps) ~= nil
end

function T.Has(inst) return T.maps[inst] ~= nil end

local function cellOf(m, x, y)
	return floor((x - m.x0) / m.cs), floor((y - m.y0) / m.cs)
end

local function walkable(m, gx, gy)
	if gx < 0 or gy < 0 or gx >= m.GX or gy >= m.GY then return false end
	return byte(m.flag, gx * m.GY + gy + 1) % 2 == 1
end

-- nearest walkable cell within SNAP cells, and its distance in cells
local function snap(m, gx, gy)
	if walkable(m, gx, gy) then return gx, gy, 0 end
	local best, bx, by
	for r = 1, SNAP do
		for dx = -r, r do
			for dy = -r, r do
				if (dx == -r or dx == r or dy == -r or dy == r) and walkable(m, gx + dx, gy + dy) then
					local d = sqrt(dx * dx + dy * dy)
					if not best or d < best then best, bx, by = d, gx + dx, gy + dy end
				end
			end
		end
		if best then return bx, by, best end
	end
	return nil
end

-- binary heap of node ids keyed by f
local function push(h, f, id, key)
	local n = #h + 1
	h[n], key[n] = id, f
	while n > 1 do
		local p = floor(n / 2)
		if key[p] <= key[n] then break end
		h[p], h[n], key[p], key[n] = h[n], h[p], key[n], key[p]
		n = p
	end
end
local function pop(h, key)
	local top, n = h[1], #h
	h[1], key[1] = h[n], key[n]
	h[n], key[n] = nil, nil
	n = n - 1
	local i = 1
	while true do
		local l, r, s = 2 * i, 2 * i + 1, i
		if l <= n and key[l] < key[s] then s = l end
		if r <= n and key[r] < key[s] then s = r end
		if s == i then break end
		h[s], h[i], key[s], key[i] = h[i], h[s], key[i], key[s]
		i = s
	end
	return top
end

-- Walking yards from (ax, ay) to (bx, by) on instance inst, or nil (no grid, an end off
-- the map, or no walk found).
function T.Yards(inst, ax, ay, bx, by)
	local m = T.maps[inst]
	if not m then return nil end
	T.stats.asked = T.stats.asked + 1
	local k = floor(ax / BUCKET) .. ":" .. floor(ay / BUCKET) .. ">" .. floor(bx / BUCKET) .. ":" .. floor(by / BUCKET)
	local c = m.cache[k]
	if c ~= nil then T.stats.cached = T.stats.cached + 1; return c or nil end
	local sx, sy, sd = snap(m, cellOf(m, ax, ay))
	local tx, ty, td = snap(m, cellOf(m, bx, by))
	local result
	if sx and tx then
		local GY = m.GY
		local start, goal = sx * GY + sy, tx * GY + ty
		local g, closed = { [start] = 0 }, {}
		local heap, key = {}, {}
		local function hcost(id)
			local x, y = floor(id / GY), id % GY
			local dx, dy = math.abs(x - tx), math.abs(y - ty)
			return (dx > dy) and (dx + 0.41421356 * dy) or (dy + 0.41421356 * dx)
		end
		push(heap, hcost(start), start, key)
		local expanded = 0
		while #heap > 0 do
			local id = pop(heap, key)
			if id == goal then result = g[id]; break end
			if not closed[id] then
				closed[id] = true
				expanded = expanded + 1
				if expanded > MAX_EXPAND then break end
				local x, y = floor(id / GY), id % GY
				local mask = byte(m.mask, id + 1)
				local gid = g[id]
				for d = 0, 7 do
					if floor(mask / 2 ^ d) % 2 == 1 then
						local nx, ny = x + DX[d], y + DY[d]
						if walkable(m, nx, ny) then
							local nid = nx * GY + ny
							local cost = STEP[d]
							if byte(m.flag, nid + 1) >= 2 then cost = cost * WATER end
							local ng = gid + cost
							if not closed[nid] and (not g[nid] or ng < g[nid]) then
								g[nid] = ng
								push(heap, ng + hcost(nid), nid, key)
							end
						end
					end
				end
			end
		end
		T.stats.expanded = T.stats.expanded + expanded
		if result then result = (result + sd + td) * m.cs end
	end
	-- never shorter than the straight line
	if result then
		local straight = sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
		if result < straight then result = straight end
		T.stats.found = T.stats.found + 1
	else
		T.stats.none = T.stats.none + 1
	end
	m.cache[k] = result or false
	return result
end

return T
