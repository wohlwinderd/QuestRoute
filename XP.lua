-- QuestRoute: XP.lua
-- XP and time estimates per step, XP per hour, low-value hints, dungeon-quest notes.
local ADDON, ns = ...
local XP = {}
ns.XP = XP

local safe, num, str = ns.safe, ns.num, ns.str
local floor = math.floor

-- Seconds per remaining objective unit, by objective type (rough averages, no drop rates).
local PER_UNIT = { monster = 20, item = 30, object = 12, event = 30, reputation = 60, log = 20 }
local HANDLE = 8 -- talking to an NPC

-- The game can answer 0 or nothing for a moment (loading screens): keep the last real level.
local lastLevel
local function playerLevel()
	local n = UnitLevel and num(safe(UnitLevel, "player"))
	if n and n > 0 then lastLevel = n end
	return lastLevel or 1
end
XP.PlayerLevel = playerLevel

-- Classic scaling of quest XP when you out-level the quest.
function XP.Scale(base, questLevel, level)
	if not base then return nil end
	if not questLevel or questLevel <= 0 then return base end
	local diff = level - questLevel
	local f = 1
	if diff >= 10 then f = 0.1 elseif diff >= 6 then f = 1 - (diff - 5) * 0.2 end
	return floor(base * f / 5 + 0.5) * 5
end

-- Best available XP figure for a stop.
function XP.ForStop(s)
	if not s or not s.questID or s.questID <= 0 then return nil end
	local level = playerLevel()
	if s.stepType ~= "ACCEPT" and GetQuestLogRewardXP then
		local total = num(safe(GetQuestLogRewardXP, s.questID))
		if total and total > 0 then return total, "game" end
	end
	local learned = ns.Learn and ns.Learn.Get(s.questID)
	if learned and learned.xp and learned.xl == level then return learned.xp, "learned" end
	if learned and learned.xp then return learned.xp, "learned" end
	local base = ns.Forever and ns.Forever.XP(s.questID)
	if base then
		return XP.Scale(base, s.level, level) or base, "forever"
	end
	return nil
end

-- Estimated seconds of work at the stop (not counting travel).
function XP.WorkSecs(s)
	if not s then return 0 end
	if s.stepType ~= "DO" then return HANDLE end
	local secs = 0
	for _, o in ipairs(s.objectives or {}) do
		if not o.finished then
			local need = (o.need or 0) - (o.have or 0)
			if need <= 0 then need = 1 end
			secs = secs + need * (PER_UNIT[o.kind or "log"] or 20)
		end
	end
	return secs > 0 and secs or 60
end

-- Quest difficulty colour name, matching the game's quest log (1.7.7):
--   1. C_PlayerInfo.GetContentDifficultyQuestForPlayer(questID): the client's own verdict
--   2. GetQuestDifficultyColor(level): the colour the quest log / tracker use
--   3. the trivial-range rule (red +5, orange +3/+4, yellow within 2, green to the grey line)
-- Client APIs are only asked about the real player level (a test or "what if" level skips them).
local DIFF_NAME = { [0] = "grey", [1] = "green", [2] = "yellow", [3] = "orange", [4] = "red" }
local QDC_NAME = { trivial = "grey", standard = "green", difficult = "yellow", verydifficult = "orange", impossible = "red" }
local NAME_QDC = { grey = "trivial", green = "standard", yellow = "difficult", orange = "verydifficult", red = "impossible" }

local function plainNum(v) return num(v) end

local function fromClientColour(c)
	if type(c) ~= "table" then return nil end
	if type(QuestDifficultyColors) == "table" then
		for k, v in pairs(QuestDifficultyColors) do
			if v == c and QDC_NAME[k] then return QDC_NAME[k] end
		end
	end
	local r, g, b = plainNum(c.r), plainNum(c.g), plainNum(c.b)
	if not (r and g and b) then return nil end
	if r > 0.9 and g < 0.3 then return "red" end
	if r > 0.9 and g >= 0.3 and g < 0.65 then return "orange" end
	if r > 0.9 and g >= 0.65 then return "yellow" end
	if g > r + 0.2 then return "green" end
	if math.abs(r - g) < 0.1 and math.abs(g - b) < 0.1 then return "grey" end
	return nil
end
XP._fromClientColour = fromClientColour

function XP.Colour(questLevel, level, questID)
	local me = playerLevel()
	local real = (level == nil or level == me)
	level = level or me
	if real and questID and questID > 0 and C_PlayerInfo and C_PlayerInfo.GetContentDifficultyQuestForPlayer then
		local d = num(safe(C_PlayerInfo.GetContentDifficultyQuestForPlayer, questID))
		if d and DIFF_NAME[d] then return DIFF_NAME[d] end
	end
	if not questLevel or questLevel <= 0 then return "yellow" end
	if real and GetQuestDifficultyColor then
		local name = fromClientColour((safe(GetQuestDifficultyColor, questLevel)))
		if name then return name end
	end
	local d = questLevel - level
	local range = C_QuestLog and C_QuestLog.GetTrivialRange and num(safe(C_QuestLog.GetTrivialRange))
	if not range then range = (level <= 5 and 5) or (level <= 39 and (5 + floor(level / 10))) or (1 + floor(level / 5)) end
	if d >= 5 then return "red" elseif d >= 3 then return "orange" elseif d >= -2 then return "yellow"
	elseif -d <= range then return "green" end
	return "grey"
end

-- The game's own QuestDifficultyColors values (FrameXML), used when the client table is missing.
XP.HEX = { red = "ffff1a1a", orange = "ffff8040", yellow = "ffffd100", green = "ff40bf40", grey = "ff808080" }

-- "ffRRGGBB" for a colour name, taken from the client's QuestDifficultyColors when present.
function XP.Hex(colour)
	local key = NAME_QDC[colour or ""]
	local c = key and type(QuestDifficultyColors) == "table" and QuestDifficultyColors[key]
	if type(c) == "table" then
		local r, g, b = plainNum(c.r), plainNum(c.g), plainNum(c.b)
		if r and g and b then
			return string.format("ff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
		end
	end
	return XP.HEX[colour or ""] or XP.HEX.yellow
end

-- Guide-window tags: trivial grey is lightened to ~0.75 so it stays readable.
function XP.DisplayHex(colour)
	if colour == "grey" then
		local p = ns.UI and ns.UI.PAL
		if p and p.HEX and p.HEX.trivial then return p.HEX.trivial end
		return "ffbfbfbf"
	end
	return XP.Hex(colour)
end
local RANK = { grey = 1, green = 2, yellow = 3, orange = 4, red = 5 }
XP.RANK = RANK

-- Is a quest of this colour shown by the current filter?
function XP.Allowed(colour)
	local D = QuestRouteDB or {}
	local floorC = RANK[D.colorFloor or "green"] or 2
	local r = RANK[colour] or 3
	if r < floorC then return false end
	if colour == "red" and not D.showRed then return false end
	return true
end

-- Dungeon / group / raid / elite classification for one quest ID only (never a related
-- quest in the same chain). Sources, in order:
--   1. C_QuestLog.GetQuestTagInfo (the client's quest tag)
--   2. C_QuestLog.GetQuestType
--   3. the embedded DB's type field, when present
-- Numeric fallbacks match Classic/Retail Enum.QuestTag (81 dungeon, 62/88/89 raid, 1 group).
-- Dungeon XP on Forever: kill XP in dungeons +50% by hotfix ~11:05 AM PST Nov 8, 2026 (Kaivax,
-- "Dungeon Enemy XP Increased - November 8", us.forums.blizzard.com/.../2406595). Dungeon quests
-- still give 50% less extra XP above normal quest values (Beta Development Notes, Oct 1, 2026).
-- Quest XP below comes from the game or from what you earned last time, so no extra factor is applied.

local function tagMap()
	local m = { [81] = "dungeon", [62] = "raid", [88] = "raid", [89] = "raid", [1] = "group", [41] = "pvp" }
	local T = Enum and Enum.QuestTag
	if type(T) == "table" then
		if T.Dungeon then m[T.Dungeon] = "dungeon" end
		if T.Raid then m[T.Raid] = "raid" end
		if T.Raid10 then m[T.Raid10] = "raid" end
		if T.Raid25 then m[T.Raid25] = "raid" end
		if T.Group then m[T.Group] = "group" end
		if T.PvP then m[T.PvP] = "pvp" end
		if T.Heroic then m[T.Heroic] = "elite" end
	end
	return m
end

local TAGS
local function decodeTag(id)
	if not id then return nil end
	TAGS = TAGS or tagMap()
	return TAGS[id]
end

function XP.Classify(questID)
	if not (questID and questID > 0) then return nil end
	if C_QuestLog and C_QuestLog.GetQuestTagInfo then
		local info = safe(C_QuestLog.GetQuestTagInfo, questID)
		if type(info) == "table" then
			local kind = decodeTag(num(info.tagID))
			if kind then return kind end
			if info.isElite then return "elite" end
		end
	end
	if C_QuestLog and C_QuestLog.GetQuestType then
		local kind = decodeTag(num(safe(C_QuestLog.GetQuestType, questID)))
		if kind then return kind end
	end
	if ns.QuestDB and ns.QuestDB.Enabled() and ns.QuestDB.Type then
		local kind = decodeTag(ns.QuestDB.Type(questID))
		if kind then return kind end
	end
	return nil
end
XP.Tag = XP.Classify

function XP.IsInstanceQuest(questID)
	local kind = XP.Classify(questID)
	return kind == "dungeon" or kind == "raid"
end

local function mapTypeOf(stop)
	local id = stop and (stop.zoneID or stop.mapID)
	if not (id and C_Map and C_Map.GetMapInfo) then return nil end
	local info = safe(C_Map.GetMapInfo, id)
	return info and num(info.mapType) or nil
end

local function onDungeonMap(stop)
	local mt = mapTypeOf(stop)
	local Dungeon = (Enum and Enum.UIMapType and Enum.UIMapType.Dungeon) or 4
	return mt == Dungeon
end

local TALK = { event = true, log = true }
local TALK_WORDS = { "speak with", "talk to", "speak to", "deliver", "bring the", "give the", "return to" }

local function talkOnly(stop)
	local any
	for _, o in ipairs(stop.objectives or {}) do
		if not o.finished then
			any = true
			local kind = o.kind or o.type
			if kind == "monster" or kind == "item" or kind == "object" then return false end
			if not TALK[kind] then
				local t = (o.text or ""):lower()
				local okw
				for _, w in ipairs(TALK_WORDS) do
					if t:find(w, 1, true) then okw = true; break end
				end
				if not okw then return false end
			end
		end
	end
	return any == true
end

XP.IsTalkOnly = talkOnly

-- Should this *step* be treated as a dungeon/raid step (hidden by default, and tagged)?
-- A later dungeon quest in the same chain never taints this one: we only look at this
-- quest's own tag. An open-world turn-in (or a talk-only step) stays a world step even
-- if the quest itself is flagged Dungeon (e.g. The Glowing Shard, a talk in Ratchet).
function XP.IsInstanceStep(stop)
	if not (stop and XP.IsInstanceQuest(stop.questID)) then return false end
	if onDungeonMap(stop) then return true end
	if stop.stepType == "TURNIN" then return false end
	if stop.stepType == "ACCEPT" then return true end -- picking up a dungeon quest
	if stop.stepType == "DO" and talkOnly(stop) then return false end
	return true
end

-- Fill xp, secs and xph on each route step and flag the low-value ones.
function XP.Annotate(route)
	local rates = {}
	for _, s in ipairs(route or {}) do
		s.xp, s.xpSource = XP.ForStop(s)
		s.work = XP.WorkSecs(s)
		local secs = (s.legSecs or 0) + s.work
		s.secs = secs
		if s.xp and secs > 0 then
			s.xph = s.xp / secs * 3600
			if s.stepType ~= "ACCEPT" then rates[#rates + 1] = s.xph end
		end
		-- Tag the step from this quest only. Open-world talks/turn-ins of a dungeon-flagged
		-- quest are not labelled [Dungeon] (see IsInstanceStep).
		if not s.tag then
			local kind = XP.Classify(s.questID)
			if kind == "dungeon" or kind == "raid" then
				if XP.IsInstanceStep(s) then s.tag = kind end
			else
				s.tag = kind
			end
		end
	end
	table.sort(rates)
	local median = rates[floor((#rates + 1) / 2)]
	for _, s in ipairs(route or {}) do
		s.lowValue = nil
		if s.stepType ~= "ACCEPT" and median and s.xph and #rates >= 3 and s.xph < median * 0.35 then s.lowValue = true end
		if s.colour == "grey" then s.lowValue = true end
	end
	return median
end

function XP.Format(n)
	if not n then return "?" end
	n = floor(n + 0.5)
	local s = tostring(n)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

function XP.FormatTime(secs)
	if not secs then return "?" end
	if secs >= 3600 then return string.format("%dh%02dm", floor(secs / 3600), floor(secs % 3600 / 60)) end
	if secs >= 60 then return string.format("%dm", floor(secs / 60 + 0.5)) end
	return string.format("%ds", floor(secs + 0.5))
end
