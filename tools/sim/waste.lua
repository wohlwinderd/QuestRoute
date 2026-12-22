-- tools/sim/waste.lua: where the simulated hours go. Same arguments as sim.lua.
--   lua5.1 tools/sim/waste.lua Orc WARRIOR 60 150
-- Charges every trip, work and turn-in to its quest, then lists time by step type, by trip
-- length and by quest colour, and the quests that paid least per hour.
SIM_LIBRARY = true
local Sim = assert(loadfile((W_ROOT or ".") .. "/tools/sim/sim.lua"))(...)
local W, ns = Sim.W, Sim.ns
local Q, by, len, big = {}, {}, {}, {}
local cur
local function q(id) Q[id] = Q[id] or { t = 0, w = 0, xp = 0, lv = W.level, trips = 0 }; return Q[id] end
local function add(t, k, s, x) t[k] = t[k] or { 0, 0, 0 }; t[k][1] = t[k][1] + s; t[k][2] = t[k][2] + 1; t[k][3] = t[k][3] + (x or 0) end
local move, work, turn, accept = Sim.MoveTo, Sim.Work, Sim.TurnIn, Sim.Accept
local pend, from = 0, nil
function Sim.MoveTo(m, x, y)
	from = W.pos.mapID
	local s = move(m, x, y); pend = pend + s
	add(len, s < 30 and "a <30s" or s < 120 and "b 30s-2m" or s < 300 and "c 2-5m" or s < 600 and "d 5-10m" or "e >10m", s)
	return s
end
local function charge(kind, id)
	add(by, kind .. " travel", pend); local r = q(id); r.t = r.t + pend; r.trips = r.trips + 1
	if pend > 240 then big[#big + 1] = { pend, kind, id, from, W.pos.mapID, W.level, W.time } end
	pend = 0
end
function Sim.Accept(id) charge("ACCEPT", id); return accept(id) end
function Sim.Work(id)
	charge("DO", id)
	local x0 = Sim.stats.killXP; local s = work(id); local r = q(id)
	r.w = r.w + s; r.xp = r.xp + Sim.stats.killXP - x0; add(by, "WORK", s, Sim.stats.killXP - x0); return s
end
local col = {}
function Sim.TurnIn(id)
	charge("TURNIN", id)
	local x0, lv, ql = Sim.stats.questXP, W.level, W.log[id] and W.log[id].level or 0
	local ok = turn(id); local r = q(id); local x = Sim.stats.questXP - x0
	r.xp = r.xp + x; r.done = ok; r.dl = lv - ql
	local d = lv - ql; add(col, d <= -3 and "a 3+ above you" or d <= 2 and "b within 2" or d <= 5 and "c 3-5 below" or d <= 8 and "d 6-8 below" or "e 9+ below", r.t + r.w, r.xp)
	return ok
end
local a = {}; for _, v in ipairs({ ... }) do if not v:match("^%-%-") then a[#a + 1] = v end end
Sim.Run(a[1] or "Human", a[2] or "WARRIOR", tonumber(a[3]) or 60, tonumber(a[4]) or 150)
print(Sim.Summary(a[1] or "Human", a[2] or "WARRIOR"))
local function dump(title, t)
	print(title); local k = {}; for n in pairs(t) do k[#k + 1] = n end; table.sort(k)
	for _, n in ipairs(k) do print(string.format("  %-18s %6.1f h  %5d x  %8d xp", n, t[n][1] / 3600, t[n][2], t[n][3])) end
end
dump("Time by step", by); dump("Trips by length", len); dump("Finished quests by level difference", col)
local list, never = {}, { 0, 0 }
for id, r in pairs(Q) do
	r.id = id; r.s = r.t + r.w; r.rate = r.xp / math.max(r.s, 1) * 3600; list[#list + 1] = r
	if not r.done then never[1] = never[1] + r.s; never[2] = never[2] + 1 end
end
print(string.format("Quests picked up but never turned in: %d, %.1f h", never[2], never[1] / 3600))
table.sort(list, function(x, y) return x.s - x.xp / 12000 * 3600 > y.s - y.xp / 12000 * 3600 end)
print("Most time lost against 12k xp/h")
for i = 1, math.min(25, #list) do local r = list[i]
	print(string.format("  L%-2d %-6d %-38s travel %4.0fm work %3.0fm %6d xp %5.1fk/h %s", r.lv, r.id, ((ns.Forever.Quest(r.id) or {}).n or "?"):sub(1, 38), r.t / 60, r.w / 60, r.xp, r.rate / 1000, r.done and "" or "NOT DONE"))
end
table.sort(big, function(x, y) return x[1] > y[1] end)
print("Longest trips")
local nm = function(m) return W.MAPS[m] and W.MAPS[m][1] or m end
for i = 1, math.min(20, #big) do local b = big[i]; print(string.format("  %4.0fm L%-2d %-6s %-6d %s -> %s", b[1] / 60, b[6], b[2], b[3], nm(b[4]), nm(b[5]))) end
