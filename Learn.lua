-- QuestRoute: Learn.lua
-- Self-learning location cache, shared by every character on the account (QuestRouteLearnDB).
-- It records where you pick up and hand in quests, where quest objectives tick up (where the
-- mob died or the item was looted), and which quests NPCs offer. New Forever quests with no
-- data anywhere get better the more you (and guildmates, via export/import) play.
local ADDON, ns = ...
local Learn = {}
ns.Learn = Learn

local safe, num, str = ns.safe, ns.num, ns.str
local floor, sqrt = math.floor, math.sqrt

local MERGE_YD = 40       -- points closer than this are the same spot
local CAP = { s = 6, f = 6, o = 16 }
local IMPORT_WEIGHT = 2   -- an imported point never counts more than 2 of your own sightings
local VERSION = 1

local function db()
	QuestRouteLearnDB = QuestRouteLearnDB or {}
	local d = QuestRouteLearnDB
	d.v = d.v or VERSION
	d.q = d.q or {}
	return d
end
Learn.DB = db

local function enabled() return QuestRouteDB and QuestRouteDB.learn ~= false end

local function round(v) return floor(v * 10000 + 0.5) / 10000 end

local function close(a, m, x, y)
	if a[1] ~= m then return false end
	local w, h = ns.Data.MapSize(m)
	local dx, dy = (a[2] - x) * (w or 4000), (a[3] - y) * (h or 4000)
	return sqrt(dx * dx + dy * dy) <= MERGE_YD
end

local function entry(qid, create)
	local d = db()
	local e = d.q[qid]
	if not e and create then e = {}; d.q[qid] = e end
	return e
end

-- Add one sighting; merges into a nearby point (moving it toward the new sighting).
local function addPoint(list, cap, m, x, y, weight)
	weight = weight or 1
	for _, p in ipairs(list) do
		if close(p, m, x, y) then
			local c = p[4] or 1
			p[2] = round((p[2] * c + x * weight) / (c + weight))
			p[3] = round((p[3] * c + y * weight) / (c + weight))
			p[4] = math.min(c + weight, 999)
			return
		end
	end
	list[#list + 1] = { m, round(x), round(y), weight }
	if #list > cap then
		table.sort(list, function(a, b) return (a[4] or 1) > (b[4] or 1) end)
		for i = #list, cap + 1, -1 do list[i] = nil end
	end
end

local function here()
	local p = ns.Data.GetPlayerPos()
	if not (p and p.mapID and p.x and p.y and p.x > 0 and p.y > 0) then return nil end
	return p
end

-- Remember who learned this and, when we know it, that it is a class quest.
-- Class is only treated as a restriction when the quest-log header (or title)
-- names a class — not merely because the first alt to see the giver was a Warlock.
local function playerTags()
	local tags = {}
	if UnitClass then
		local loc, tok, id = ns.safe(UnitClass, "player")
		tags.classLoc, tags.classTok, tags.classID = ns.str(loc), ns.str(tok), ns.num(id)
		if tags.classID and tags.classID > 0 then tags.classMask = 2 ^ (tags.classID - 1) end
	end
	if UnitRace then
		local loc, eng, id = ns.safe(UnitRace, "player")
		tags.raceLoc, tags.raceEng, tags.raceID = ns.str(loc), ns.str(eng), ns.num(id)
	end
	if UnitFactionGroup then
		local fac = ns.str((ns.safe(UnitFactionGroup, "player")))
		if fac == "Alliance" or fac == "Horde" then tags.faction = fac end
	end
	return tags
end

local function isClassHeader(s)
	if type(s) ~= "string" or s == "" then return false end
	local t = s:lower():gsub("^%s+", ""):gsub("%s+$", "")
	local names = {
		warrior=true, paladin=true, hunter=true, rogue=true, priest=true,
		shaman=true, mage=true, warlock=true, druid=true, monk=true, evoker=true,
		deathknight=true, ["death knight"]=true, demonhunter=true, ["demon hunter"]=true,
	}
	if names[t] then return true end
	if ns.QuestDB and ns.QuestDB._maskFromText and ns.QuestDB._maskFromText(s) > 0 then
		-- only exact class names count as a header, not "The Binding"
		return names[t] == true
	end
	return false
end

function Learn.Tag(qid, extra, create)
	if not qid or qid <= 0 then return nil end
	local e = entry(qid, create)
	if not e then return nil end
	if extra then
		if extra.title then e.t = extra.title end
		if extra.level and extra.level > 0 then e.l = extra.level end
		if type(extra.header) == "string" and extra.header ~= "" then e.h = extra.header end
	end
	local tags = playerTags()
	if tags.faction then
		if e.fac and e.fac ~= tags.faction and e.fac ~= "Both" then e.fac = "Both" else e.fac = e.fac or tags.faction end
	end
	if isClassHeader(e.h) then
		e.cq = true
		if tags.classMask then e.c = tags.classMask end
	end
	return e
end

-- bucket: "s" (start), "f" (finish), "o" (objective, with index)
function Learn.Record(qid, bucket, idx, extra)
	if not enabled() or not qid or qid <= 0 then return false end
	local p = here()
	if not p then return false end
	local e = Learn.Tag(qid, extra, true)
	if not e then return false end
	if bucket == "o" then
		e.o = e.o or {}
		e.o[idx] = e.o[idx] or {}
		addPoint(e.o[idx], CAP.o, p.mapID, p.x, p.y)
	else
		e[bucket] = e[bucket] or {}
		addPoint(e[bucket], CAP[bucket], p.mapID, p.x, p.y)
	end
	return true
end

function Learn.SetXP(qid, xp, atLevel)
	if not enabled() or not qid or not xp or xp <= 0 then return end
	local e = entry(qid, true)
	e.xp, e.xl = xp, atLevel
end

function Learn.Get(qid) local d = QuestRouteLearnDB; return d and d.q and d.q[qid] end

-- One saved point {mapID, x, y, count}, or nil if it is not that shape.
local function validPoint(p)
	if type(p) ~= "table" then return nil end
	local m, x, y, c = p[1], p[2], p[3], p[4]
	if type(m) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
	if m <= 0 or m > 100000 or x <= 0 or x >= 1 or y <= 0 or y >= 1 or x ~= x or y ~= y then return nil end
	if c ~= nil and type(c) ~= "number" then c = nil end
	return m, x, y, c
end
Learn._validPoint = validPoint

-- Points as {mapID, x, y, count} tables, for routing.
-- 1.7.12: before this, asking for an objective with no learned points of its own
-- (bucket "o", e.o[idx] == nil) fell through a Lua `a and b or c` to e.o itself, the
-- table of ALL objectives' point lists. Each "point" was then a whole list, so x / y were
-- tables and the locate pass died ("attempt to concatenate local 'y' (a table value)").
-- It hit quests like Drive Them Out once the learned objectives were finished and only
-- one with no learned points (Herak's Head) was left.
function Learn.Points(qid, bucket, idx)
	local e = Learn.Get(qid)
	if type(e) ~= "table" then return nil end
	local list
	if bucket == "o" then
		list = type(e.o) == "table" and idx ~= nil and e.o[idx] or nil
	else
		list = e[bucket]
	end
	if type(list) ~= "table" or #list == 0 then return nil end
	local out = {}
	for _, p in ipairs(list) do
		local m, x, y, c = validPoint(p)
		if m then out[#out + 1] = { mapID = m, x = x, y = y, count = c or 1 } end
	end
	if #out == 0 then return nil end
	return out
end

-- Drop anything in the saved cache that isn't the shape QuestRoute writes, so a damaged
-- or hand-edited QuestRouteLearnDB recovers on its own (no need to delete it). Returns the
-- number of entries removed.
function Learn.Sanitize()
	local d = db()
	local removed = 0
	local function cleanList(list)
		if type(list) ~= "table" then removed = removed + 1; return nil end
		local kept = {}
		for _, p in ipairs(list) do
			local m, x, y, c = validPoint(p)
			if m then kept[#kept + 1] = { m, x, y, c or 1 } else removed = removed + 1 end
		end
		for k in pairs(list) do if type(k) ~= "number" or k > #list then removed = removed + 1 end end
		if #kept == 0 then return nil end
		return kept
	end
	for qid, e in pairs(d.q) do
		if type(qid) ~= "number" or type(e) ~= "table" then
			d.q[qid] = nil; removed = removed + 1
		else
			for _, b in ipairs({ "s", "f" }) do
				if e[b] ~= nil then e[b] = cleanList(e[b]) end
			end
			if e.o ~= nil then
				if type(e.o) ~= "table" then
					e.o = nil; removed = removed + 1
				else
					local o = {}
					for i, l in pairs(e.o) do
						if type(i) == "number" and i >= 1 and i <= 20 and i == math.floor(i) then
							o[i] = cleanList(l)
						else
							removed = removed + 1
						end
					end
					e.o = next(o) and o or nil
				end
			end
			if e.t ~= nil and type(e.t) ~= "string" then e.t = nil end
			if e.h ~= nil and type(e.h) ~= "string" then e.h = nil end
			if e.fac ~= nil and e.fac ~= "Alliance" and e.fac ~= "Horde" and e.fac ~= "Both" then e.fac = nil end
			if e.c ~= nil and type(e.c) ~= "number" then e.c = nil end
			if e.r ~= nil and type(e.r) ~= "number" then e.r = nil end
			if e.cq ~= nil then e.cq = e.cq and true or nil end
			if e.l ~= nil and type(e.l) ~= "number" then e.l = nil end
			if e.xp ~= nil and type(e.xp) ~= "number" then e.xp = nil end
		end
	end
	return removed
end

function Learn.Stats()
	local d = db()
	local quests, pts = 0, 0
	for _, e in pairs(d.q) do
		quests = quests + 1
		for _, b in ipairs({ "s", "f" }) do pts = pts + (e[b] and #e[b] or 0) end
		for _, l in pairs(e.o or {}) do pts = pts + #l end
	end
	return quests, pts
end

function Learn.Clear() QuestRouteLearnDB = { v = VERSION, q = {} } end

---------------------------------------------------------------------------
-- Observers
---------------------------------------------------------------------------
-- objective progress snapshot: [questID][index] = highest numFulfilled seen
local snap = {}

-- Called after each quest-log scan. Records the player's position when a count goes up.
function Learn.ObserveObjectives(quests)
	if not enabled() then return 0 end
	local recorded, present = 0, {}
	for _, q in ipairs(quests or {}) do
		local qid = q.questID
		if qid and qid > 0 then
			present[qid] = true
			-- Only tag a quest we already learned a location for — never create
			-- an empty entry just because the quest is in the log.
			if Learn.Get(qid) and (q.header or q.title or q.level) then
				Learn.Tag(qid, { title = q.title, level = q.level, header = q.header })
			end
			local prev = snap[qid]
			-- A count the game does not give right now is unknown, not 0: read as 0, its return
			-- looked like progress made here and a wrong spot was learned.
			local cur = {}
			for i, v in pairs(prev or {}) do cur[i] = v end
			for i, o in ipairs(q.objectives or {}) do
				if o.have and (not cur[i] or o.have > cur[i]) then cur[i] = o.have end
				if prev and prev[i] and cur[i] > prev[i] then
					if Learn.Record(qid, "o", i, { title = q.title, level = q.level }) then recorded = recorded + 1 end
				end
			end
			snap[qid] = cur -- first sight of a quest only takes a snapshot
		end
	end
	for qid in pairs(snap) do if not present[qid] then snap[qid] = nil end end
	return recorded
end

local function questIDHere()
	return num(GetQuestID and safe(GetQuestID))
end
local function atNPC() return UnitExists and safe(UnitExists, "npc") and true or false end

function Learn.OnEvent(event, a1, a2)
	if not enabled() then return end
	if event == "QUEST_DETAIL" then
		-- item-started quests open this too; only record when a real quest giver is in front of us
		local qid = questIDHere()
		if qid and atNPC() then Learn.Record(qid, "s", nil, { title = str(GetTitleText and safe(GetTitleText)) }) end
	elseif event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
		local qid = questIDHere()
		if qid and atNPC() then Learn.Record(qid, "f") end
	elseif event == "GOSSIP_SHOW" then
		if not C_GossipInfo then return end
		local avail = safe(C_GossipInfo.GetAvailableQuests)
		for _, q in ipairs(type(avail) == "table" and avail or {}) do
			local qid = num(q.questID)
			if qid then Learn.Record(qid, "s", nil, { title = str(q.title), level = num(q.questLevel) }) end
		end
		local active = safe(C_GossipInfo.GetActiveQuests)
		for _, q in ipairs(type(active) == "table" and active or {}) do
			local qid = num(q.questID)
			if qid and q.isComplete then Learn.Record(qid, "f") end
		end
	elseif event == "QUEST_TURNED_IN" then
		local qid, xp = num(a1), num(a2)
		local lvl = UnitLevel and num(safe(UnitLevel, "player"))
		if qid and xp then Learn.SetXP(qid, xp, lvl) end
	end
end

---------------------------------------------------------------------------
-- Export / import (one line of plain text, safe to paste into chat or Discord)
-- QRL1#<questID>;s=m,x,y,c/m,x,y,c;f=...;o1=...;o2=...#...#k<checksum>
-- x and y are stored as 0..10000 integers.
---------------------------------------------------------------------------
local function enc(list)
	local parts = {}
	for _, p in ipairs(list) do
		parts[#parts + 1] = string.format("%d,%d,%d,%d", p[1], floor(p[2] * 10000 + 0.5), floor(p[3] * 10000 + 0.5), math.min(p[4] or 1, 999))
	end
	return table.concat(parts, "/")
end

local function checksum(s)
	local sum = 0
	for i = 1, #s do sum = (sum * 31 + s:byte(i)) % 65521 end
	return sum
end

function Learn.Export()
	local d = db()
	local ids = {}
	for qid in pairs(d.q) do ids[#ids + 1] = qid end
	table.sort(ids)
	local chunks = { "QRL" .. VERSION }
	for _, qid in ipairs(ids) do
		local e = d.q[qid]
		local f = { tostring(qid) }
		if e.s and #e.s > 0 then f[#f + 1] = "s=" .. enc(e.s) end
		if e.f and #e.f > 0 then f[#f + 1] = "f=" .. enc(e.f) end
		local idxs = {}
		for i in pairs(e.o or {}) do idxs[#idxs + 1] = i end
		table.sort(idxs)
		for _, i in ipairs(idxs) do
			if #e.o[i] > 0 then f[#f + 1] = "o" .. i .. "=" .. enc(e.o[i]) end
		end
		if #f > 1 then chunks[#chunks + 1] = table.concat(f, ";") end
	end
	local body = table.concat(chunks, "#")
	return body .. "#k" .. checksum(body), #chunks - 1
end

-- Returns quests, points merged; or nil, error message. Never errors on bad input.
function Learn.Import(text)
	if type(text) ~= "string" then return nil, "nothing to import" end
	text = text:gsub("%s+", "")
	local body, sum = text:match("^(QRL%d+#?.-)#k(%d+)$")
	if not body then return nil, "not a QuestRoute location string" end
	if body:sub(1, 4) ~= "QRL" .. VERSION then return nil, "made by a newer QuestRoute version" end
	if tonumber(sum) ~= checksum(body) then return nil, "the text is incomplete or was changed (checksum mismatch)" end
	local quests, points = 0, 0
	local staged = {}
	for chunk in body:gmatch("#([^#]+)") do
		local fields = {}
		for f in chunk:gmatch("[^;]+") do fields[#fields + 1] = f end
		local qid = tonumber(fields[1])
		if not qid or qid <= 0 or qid > 10000000 then return nil, "bad quest id" end
		local rec = { qid = qid, b = {} }
		for i = 2, #fields do
			local key, val = fields[i]:match("^([sfo]%d*)=([%d,/]+)$")
			if not key then return nil, "bad field in quest " .. qid end
			local list = {}
			for m, x, y, c in val:gmatch("(%d+),(%d+),(%d+),(%d+)") do
				m, x, y, c = tonumber(m), tonumber(x), tonumber(y), tonumber(c)
				if m > 100000 or x > 10000 or y > 10000 then return nil, "coordinates out of range" end
				list[#list + 1] = { m, x / 10000, y / 10000, math.min(c, IMPORT_WEIGHT) }
			end
			rec.b[#rec.b + 1] = { key = key, list = list }
		end
		staged[#staged + 1] = rec
	end
	-- everything parsed: now merge
	for _, rec in ipairs(staged) do
		local e = entry(rec.qid, true)
		quests = quests + 1
		for _, b in ipairs(rec.b) do
			local kind, idx = b.key:sub(1, 1), tonumber(b.key:sub(2))
			local target
			if kind == "o" then
				if idx and idx >= 1 and idx <= 20 then
					e.o = e.o or {}
					e.o[idx] = e.o[idx] or {}
					target = e.o[idx]
				end
			else
				e[kind] = e[kind] or {}
				target = e[kind]
			end
			if target then
				for _, p in ipairs(b.list) do
					addPoint(target, CAP[kind], p[1], p[2], p[3], p[4]); points = points + 1
				end
			end
		end
	end
	return quests, points
end

Learn._checksum = checksum
