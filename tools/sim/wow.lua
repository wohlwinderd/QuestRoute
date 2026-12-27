-- tools/sim/wow.lua: a headless stand-in for the WoW: Forever client API, enough for
-- QuestRoute's routing pipeline (Data, QuestDB, Discover, Route, Legs, Core.Recompute).
-- Everything the addon reads about the player comes from the table `W` (the simulated
-- character), so the simulator drives the real addon code instead of a copy of it.
-- Frames, textures and other UI objects are inert "dummies" that accept any call.
local W = {}

---------------------------------------------------------------------------
-- Inert UI objects
---------------------------------------------------------------------------
local dummyMT = {}
local function dummy(name)
	return setmetatable({ __name = name }, dummyMT)
end
dummyMT.__index = function(t, k)
	-- A method on a dummy returns another dummy, except getters that the addon
	-- compares or does arithmetic with: those return plain values.
	if type(k) ~= "string" then return nil end
	if k:match("^Get") or k:match("^Is") or k:match("^Has") or k:match("^Can") then
		if k == "GetWidth" or k == "GetHeight" or k == "GetScale" or k == "GetEffectiveScale"
			or k == "GetAlpha" or k == "GetLeft" or k == "GetRight" or k == "GetTop" or k == "GetBottom"
			or k == "GetStringWidth" or k == "GetStringHeight" or k == "GetValue" or k == "GetFrameLevel" then
			return function() return 1 end
		end
		if k == "GetName" then return function(self) return rawget(self, "__name") end end
		if k == "GetText" then return function(self) return rawget(self, "__text") end end
		if k == "GetChecked" then return function() return false end end
		if k == "GetNumPoints" then return function() return 0 end end
		if k == "GetPoint" then return function() return nil end end
		if k == "GetScript" then return function() return nil end end
		if k == "GetParent" then return function() return dummy() end end
		return function() return nil end
	end
	if k == "SetText" then return function(self, v) rawset(self, "__text", v) end end
	if k == "CreateFontString" or k == "CreateTexture" or k == "CreateAnimationGroup" or k == "CreateAnimation"
		or k == "CreateMaskTexture" or k == "CreateLine" then
		return function() return dummy() end
	end
	return function() return nil end
end
dummyMT.__call = function() return nil end
W.dummy = dummy

local function ns_(t)
	-- A C_* namespace: known functions from t, every other one returns nil.
	return setmetatable(t or {}, { __index = function() return function() return nil end end })
end

---------------------------------------------------------------------------
-- Maps
---------------------------------------------------------------------------
local MAPS = assert(dofile(W_SIM_DIR .. "/data/maps.lua"))
W.MAPS = MAPS

local function rect(id)
	local m = MAPS[id]
	if m and m[5] then return m[4], m[5], m[6], m[7], m[8] end
end

local Vec = {}
Vec.__index = Vec
function Vec:GetXY() return self.x, self.y end
function CreateVector2D(x, y) return setmetatable({ x = x, y = y }, Vec) end

-- uiMap (0..1) -> world. In WoW, map x grows as world Y shrinks; map y as world X shrinks.
function W.ToWorld(mapID, x, y)
	local inst, minX, minY, maxX, maxY = rect(mapID)
	if not inst then return nil end
	return inst, maxX - y * (maxX - minX), maxY - x * (maxY - minY)
end

function W.ToMap(mapID, wx, wy)
	local inst, minX, minY, maxX, maxY = rect(mapID)
	if not inst then return nil end
	return (maxY - wy) / (maxY - minY), (maxX - wx) / (maxX - minX)
end

-- Smallest zone-level (type 3) map holding a world point; continents as fallback.
function W.MapAt(inst, wx, wy, prefer)
	local best, bestArea
	for id, m in pairs(MAPS) do
		if m[4] == inst and m[2] >= 3 and m[2] ~= 6 and (not prefer or id == prefer or true) then
			local x, y = W.ToMap(id, wx, wy)
			if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
				local area = (m[7] - m[5]) * (m[8] - m[6])
				if id == prefer then area = -1 end
				if not best or area < bestArea then best, bestArea = id, area end
			end
		end
	end
	return best
end

C_Map = ns_({
	GetMapInfo = function(id)
		local m = MAPS[id]
		if not m then return nil end
		return { mapID = id, name = m[1], mapType = m[2], parentMapID = m[3] }
	end,
	GetBestMapForUnit = function() return W.pos and W.pos.mapID end,
	GetPlayerMapPosition = function(mapID)
		local p = W.pos
		if not p then return nil end
		if mapID == p.mapID then return CreateVector2D(p.x, p.y) end
		local inst, wx, wy = W.ToWorld(p.mapID, p.x, p.y)
		if not inst then return nil end
		local x, y = W.ToMap(mapID, wx, wy)
		if x then return CreateVector2D(x, y) end
	end,
	GetWorldPosFromMapPos = function(mapID, v)
		local inst, wx, wy = W.ToWorld(mapID, v.x, v.y)
		if not inst then return nil end
		return inst, CreateVector2D(wx, wy)
	end,
	GetMapPosFromWorldPos = function(inst, v, override)
		local id = override
		if id then
			local x, y = W.ToMap(id, v.x, v.y)
			if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return id, CreateVector2D(x, y) end
		end
		id = W.MapAt(inst, v.x, v.y)
		if not id then return nil end
		local x, y = W.ToMap(id, v.x, v.y)
		return id, CreateVector2D(x, y)
	end,
	GetMapWorldSize = function(id)
		local _, minX, minY, maxX, maxY = rect(id)
		if not minX then return 0, 0 end
		return maxY - minY, maxX - minX
	end,
	GetMapChildrenInfo = function(id)
		local out = {}
		for cid, m in pairs(MAPS) do
			if m[3] == id then out[#out + 1] = { mapID = cid, name = m[1], mapType = m[2], parentMapID = id } end
		end
		return out
	end,
})

---------------------------------------------------------------------------
-- Player
---------------------------------------------------------------------------
local RACES = {
	Human = { 1, "Alliance" }, Orc = { 2, "Horde" }, Dwarf = { 3, "Alliance" }, NightElf = { 4, "Alliance" },
	Scourge = { 5, "Horde" }, Tauren = { 6, "Horde" }, Gnome = { 7, "Alliance" }, Troll = { 8, "Horde" },
	-- Forever's Skyborne (ChrRaces 95 / 96, start on Zephras Isle)
	HighOrder = { 95, "Alliance" }, Windshaper = { 96, "Horde" },
}
local CLASSES = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
W.RACES, W.CLASSES = RACES, CLASSES

function UnitLevel() return W.level end
function UnitRace() return W.race, W.race, RACES[W.race] and RACES[W.race][1] or W.raceID end
function UnitClass() return W.class, W.class, CLASSES[W.class] end
function UnitFactionGroup() return W.faction, W.faction end
function UnitXP() return W.xp or 0 end
function UnitXPMax() return W.xpMax or 400 end
function UnitName() return "Sim" end
function UnitGUID() return W.npcGUID end
-- no professions, so quests that need one are never picked up
function GetProfessions() return nil, nil, nil, nil, nil end
function GetProfessionInfo() return nil end
function UnitExists(u) return u == "player" end
function UnitIsDeadOrGhost() return false end
function UnitIsDead() return false end
function UnitIsGhost() return false end
function UnitAffectingCombat() return false end
function UnitPosition()
	local p = W.pos
	if not p then return nil end
	local inst, wx, wy = W.ToWorld(p.mapID, p.x, p.y)
	return wx, wy, 0, inst
end
function GetUnitSpeed() return 0, 7, 7, 4.72 end
function IsMounted() return false end
function IsResting() return false end
function InCombatLockdown() return false end
function GetTime() return W.time or 0 end
function time() return math.floor(W.time or 0) + 1700000000 end
function GetServerTime() return time() end
function GetBindLocation() return W.bind end
-- Hearthstone (item 6948): 1 hour cooldown from W.hearthStart.
local HEARTH_ITEM, HEARTH_CD = 6948, 3600
local function itemCooldown(id)
	if id == HEARTH_ITEM and W.hearthStart then return W.hearthStart, HEARTH_CD, 1 end
	return 0, 0, 1
end
W.HEARTH_CD = HEARTH_CD
function GetItemCooldown(id) return itemCooldown(id) end
function GetSpellCooldown() return 0, 0, 1 end
function GetZoneText() local p = W.pos; local m = p and MAPS[p.mapID]; return m and m[1] or "" end
GetRealZoneText = GetZoneText
function GetSubZoneText() return "" end
function GetMinimapZoneText() return GetZoneText() end
function GetBuildInfo() return "1.60.1", "70862", "Nov 7 2026", 16001 end
function GetLocale() return "enUS" end
function GetCVar() return nil end
function GetCVarBool() return false end
function GetFramerate() return 60 end
function GetScreenWidth() return 1920 end
function GetScreenHeight() return 1080 end
function GetCursorPosition() return 0, 0 end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return false end
function IsAltKeyDown() return false end
function GetTaxiMapID() return nil end
function NumTaxiNodes() return 0 end
function GetNumGroupMembers() return 0 end
function IsInGroup() return false end
function IsInRaid() return false end
function GetAddOnMetadata() return nil end
function IsAddOnLoaded() return false end
function PlaySound() end
function StopSound() end
function debugprofilestop() return os.clock() * 1000 end
function issecretvalue() return false end
function GetQuestsCompleted(t)
	t = t or {}
	for id in pairs(W.done) do t[id] = true end
	return t
end
function IsQuestComplete(id) return W.log[id] and W.log[id].complete or false end

---------------------------------------------------------------------------
-- Quest log. W.log[qid] = { title, level, complete, objectives = {{text,have,need,type}} };
-- W.order = list of qids in log order. Headers are the quest's zone name.
---------------------------------------------------------------------------
local rows = {}
function W.RebuildRows()
	rows = {}
	local byZone, zones = {}, {}
	for _, qid in ipairs(W.order) do
		local q = W.log[qid]
		local h = q.header or "Unknown"
		if not byZone[h] then byZone[h] = {}; zones[#zones + 1] = h end
		local t = byZone[h]
		t[#t + 1] = qid
	end
	for _, h in ipairs(zones) do
		rows[#rows + 1] = { header = h }
		for _, qid in ipairs(byZone[h]) do rows[#rows + 1] = { qid = qid } end
	end
end
local function logIndexOf(qid)
	for i, r in ipairs(rows) do if r.qid == qid then return i end end
	return nil
end

C_QuestLog = ns_({
	GetNumQuestLogEntries = function() return #rows, #W.order end,
	GetInfo = function(i)
		local r = rows[i]
		if not r then return nil end
		if r.header then return { title = r.header, isHeader = true, isCollapsed = false, isHidden = false } end
		local q = W.log[r.qid]
		return { title = q.title, level = q.level, questID = r.qid, isHeader = false, isCollapsed = false,
			isHidden = false, isComplete = q.complete and 1 or q.failed and -1 or nil }
	end,
	GetQuestIDForLogIndex = function(i) return rows[i] and rows[i].qid end,
	GetTitleForLogIndex = function(i) local r = rows[i]; return r and (r.header or W.log[r.qid].title) end,
	GetLogIndexForQuestID = function(qid) return logIndexOf(qid) end,
	GetTitleForQuestID = function(qid) local q = W.log[qid]; return q and q.title or (W.TitleOf and W.TitleOf(qid)) end,
	IsOnQuest = function(qid) return W.log[qid] ~= nil end,
	IsComplete = function(qid) local q = W.log[qid]; return q and q.complete or false end,
	IsFailed = function(qid) local q = W.log[qid]; return q and q.failed or false end,
	ReadyForTurnIn = function(qid) local q = W.log[qid]; return q and q.complete or false end,
	IsQuestFlaggedCompleted = function(qid) return W.done[qid] == true end,
	GetAllCompletedQuestIDs = function() local t = {}; for id in pairs(W.done) do t[#t + 1] = id end; return t end,
	GetQuestObjectives = function(qid)
		local q = W.log[qid]
		if not q then return {} end
		local out = {}
		for i, o in ipairs(q.objectives) do
			out[i] = { text = o.text, type = o.type, numFulfilled = o.have, numRequired = o.need, finished = o.have >= o.need }
		end
		return out
	end,
	GetNumQuestWatches = function() return 0 end,
	GetQuestsOnMap = function() return {} end,
	GetTrivialRange = function() return nil end,
	GetQuestDifficultyLevel = function(qid) local q = W.log[qid]; return q and q.level end,
	IsQuestTrivial = function() return false end,
	IsPushableQuest = function() return false end,
})
function GetNumQuestLogEntries() return #rows, #W.order end
function GetQuestLogTitle(i)
	local r = rows[i]
	if not r then return nil end
	if r.header then return r.header, nil, nil, true, false, nil, nil, nil end
	local q = W.log[r.qid]
	return q.title, q.level, nil, false, false, q.complete and 1 or q.failed and -1 or nil, nil, r.qid
end
function GetNumQuestLeaderBoards(i)
	local r = rows[i]
	return r and r.qid and #W.log[r.qid].objectives or 0
end
function GetQuestLogLeaderBoard(j, i)
	local r = rows[i]
	local o = r and r.qid and W.log[r.qid].objectives[j]
	if not o then return nil end
	return o.text, o.type, o.have >= o.need
end

C_QuestLine = ns_({ GetAvailableQuestLines = function() return {} end })
C_TaskQuest = ns_()
C_GossipInfo = ns_({ GetAvailableQuests = function() return {} end, GetActiveQuests = function() return {} end })
C_TaxiMap = ns_({ GetAllTaxiNodes = function() return {} end })
C_Container = ns_({ GetItemCooldown = function(id) return itemCooldown(id) end, GetContainerNumSlots = function() return 0 end })
C_Item = ns_()
C_AddOns = ns_({ IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return nil end })
C_SuperTrack = ns_()
C_Navigation = ns_()
C_CVar = ns_()
C_ChatInfo = ns_()
C_NamePlate = ns_({ GetNamePlates = function() return {} end })
C_Spell = ns_()
C_UnitAuras = ns_()

---------------------------------------------------------------------------
-- Timers, frames, misc globals
---------------------------------------------------------------------------
W.timers = {}
C_Timer = {
	After = function(secs, fn) W.timers[#W.timers + 1] = { at = (W.time or 0) + (secs or 0), fn = fn } end,
	NewTicker = function(secs, fn) return dummy("ticker") end,
	NewTimer = function(secs, fn) W.timers[#W.timers + 1] = { at = (W.time or 0) + (secs or 0), fn = fn }; return dummy("timer") end,
}
W.frames = {}
function CreateFrame(kind, name, parent, template)
	local f = dummy(name)
	rawset(f, "__scripts", {})
	rawset(f, "__events", {})
	rawset(f, "SetScript", function(self, what, fn) rawget(self, "__scripts")[what] = fn end)
	rawset(f, "GetScript", function(self, what) return rawget(self, "__scripts")[what] end)
	rawset(f, "HookScript", function() end)
	rawset(f, "RegisterEvent", function(self, ev) rawget(self, "__events")[ev] = true end)
	rawset(f, "UnregisterEvent", function(self, ev) rawget(self, "__events")[ev] = nil end)
	rawset(f, "IsShown", function(self) return rawget(self, "__shown") == true end)
	rawset(f, "IsVisible", function(self) return rawget(self, "__shown") == true end)
	rawset(f, "Show", function(self) rawset(self, "__shown", true) end)
	rawset(f, "Hide", function(self) rawset(self, "__shown", false) end)
	rawset(f, "SetShown", function(self, v) rawset(self, "__shown", v and true or false) end)
	W.frames[#W.frames + 1] = f
	if name then _G[name] = f end
	return f
end
function W.Fire(event, ...)
	for _, f in ipairs(W.frames) do
		local h = rawget(f, "__scripts").OnEvent
		if h and rawget(f, "__events")[event] then h(f, event, ...) end
	end
end

function hooksecurefunc() end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
table.wipe = wipe
function tinsert(t, ...) return table.insert(t, ...) end
function tremove(t, ...) return table.remove(t, ...) end
tContains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end; return false end
strsplit = function(sep, s, n)
	local out, pattern = {}, "([^" .. sep:gsub("%p", "%%%0") .. "]*)"
	for piece in (s .. sep):gmatch(pattern .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
	return unpack(out)
end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strlower, strupper, strlen, strsub, strfind, strmatch, gsub, format = string.lower, string.upper, string.len,
	string.sub, string.find, string.match, string.gsub, string.format
floor, ceil, abs, min, max, sqrt = math.floor, math.ceil, math.abs, math.min, math.max, math.sqrt
date = os.date
SecondsToTime = function(s) return tostring(s) end
SlashCmdList = {}
StaticPopupDialogs = {}
UISpecialFrames = {}
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end })
QuestDifficultyColors = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 0 } end })
DEFAULT_CHAT_FRAME = dummy("DEFAULT_CHAT_FRAME")
rawset(DEFAULT_CHAT_FRAME, "AddMessage", function(_, msg) if W.verbose then print("[chat] " .. tostring(msg)) end end)
UIParent = dummy("UIParent")
WorldMapFrame = dummy("WorldMapFrame")
Minimap = dummy("Minimap")
GameTooltip = dummy("GameTooltip")
QuestLogFrame = dummy("QuestLogFrame")
QuestWatchFrame = dummy("QuestWatchFrame")
ObjectiveTrackerFrame = dummy("ObjectiveTrackerFrame")
Settings = nil
InterfaceOptions_AddCategory = function() end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
GameFontNormal, GameFontHighlight, GameFontNormalSmall, GameFontHighlightSmall = dummy(), dummy(), dummy(), dummy()
BackdropTemplateMixin = {}
Mixin = function(o, ...) for _, m in ipairs({ ... }) do for k, v in pairs(m) do o[k] = v end end; return o end
CreateFromMixins = function(...) return Mixin({}, ...) end
CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a, GetRGB = function() return r, g, b end } end
LibStub = nil

-- Unknown globals: an inert dummy for UI-ish names (capitalised, often Blizzard
-- frames), nil otherwise. Accesses are counted for the load report.
W.missing = {}
setmetatable(_G, { __index = function(_, k)
	if type(k) == "string" then W.missing[k] = (W.missing[k] or 0) + 1 end
	return nil
end })

return W
