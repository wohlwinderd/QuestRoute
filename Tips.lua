-- QuestRoute: Tips.lua
-- "Needed for: <quest> 4/8" on mob and item tooltips, and a small quest icon on the
-- nameplates of mobs you still need. Everything here is read-only and skips any value the
-- client marks secret (Forever uses the 12.x secret-value rules), so in restricted
-- situations (instances, some PvP) it simply shows nothing.
local ADDON, ns = ...
local Tips = {}
ns.Tips = Tips

local safe, num, str = ns.safe, ns.num, ns.str

local function secret(v) return issecretvalue and issecretvalue(v) end
local function plain(v) if v == nil or secret(v) then return nil end return v end

local index = { byName = {}, byNpc = {}, byItem = {} }

-- Text like "4/8 Vile Familiar slain", "Vile Familiar slain: 4/8" or "Fizzle's Claw: 0/1"
local function objectiveName(text)
	local t = text:gsub("%d+%s*/%s*%d+", ""):gsub("%s+slain", ""):gsub("%s+killed", ""):gsub("[:%-]", " ")
	t = t:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
	return t:lower()
end
Tips._objectiveName = objectiveName

-- Rebuilt after each quest-log scan.
function Tips.Rebuild(quests)
	local byName, byNpc, byItem = {}, {}, {}
	for _, q in ipairs(quests or {}) do
		local qdb = ns.QuestDB and q.questID and q.questID > 0 and ns.QuestDB.Quest(q.questID)
		for i, o in ipairs(q.objectives or {}) do
			if not o.finished and o.text and o.text ~= "" then
				local kind = o.kind
				if not kind then
					local lt = o.text:lower()
					kind = (lt:find("slain", 1, true) or lt:find("killed", 1, true)) and "monster" or "item"
				end
				local rec = { title = q.title, text = o.text, have = o.have, need = o.need, kind = kind }
				local n = objectiveName(o.text)
				if #n >= 3 then byName[n] = rec end
				local g = qdb and ns.QuestDB.MatchGroup(qdb.groups, o.text)
				if g then
					for _, id in ipairs(g.npcs) do byNpc[id] = rec end
					for _, id in ipairs(g.items) do byItem[id] = rec end
				end
			end
		end
	end
	index = { byName = byName, byNpc = byNpc, byItem = byItem }
	Tips.RefreshPlates()
end

local function npcIDFromGUID(guid)
	guid = plain(guid)
	if type(guid) ~= "string" then return nil end
	if not strsplit then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid) -- Creature-0-server-instance-zone-npcID-spawn
	if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
	return nil
end

local function lookupUnit(unit)
	local id = npcIDFromGUID(UnitGUID and safe(UnitGUID, unit))
	if id and index.byNpc[id] then return index.byNpc[id] end
	local name = plain(UnitName and safe(UnitName, unit))
	if type(name) == "string" and #name >= 4 then
		local n = name:lower()
		for key, rec in pairs(index.byName) do
			if key:find(n, 1, true) then return rec end
		end
		-- 1.7.7: collect objectives named after the animal ("Plainstrider Beak" from an
		-- "Adult Plainstrider"): match the mob's last word (5+ letters) at the start of
		-- an item objective. Kill objectives still need the full name.
		local last = n:match("(%a+)$")
		if last and #last >= 5 then
			for key, rec in pairs(index.byName) do
				if rec.kind == "item" and (key:find("^" .. last .. "s? ") or key:find(" " .. last .. "s? ")) then return rec end
			end
		end
	end
	return nil
end
Tips.LookupUnit = lookupUnit

local function lineFor(rec)
	local count = (rec.have and rec.need) and string.format(" %d/%d", rec.have, rec.need) or ""
	return "Needed for: " .. (rec.title or "?") .. count
end

-- The client's own unit tooltip may already list quest objectives; then we stay quiet.
local function hasNativeQuestLines(data)
	if type(data) ~= "table" or type(data.lines) ~= "table" then return false end
	local QO = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestObjective or 8
	for _, l in ipairs(data.lines) do
		local t = plain(l.type)
		if t == QO then return true end
	end
	return false
end

local function onUnitTooltip(tooltip, data)
	if not (QuestRouteDB and QuestRouteDB.tooltips ~= false) then return end
	if tooltip ~= GameTooltip or hasNativeQuestLines(data) then return end
	local unit = tooltip.GetUnit and select(2, safe(tooltip.GetUnit, tooltip))
	unit = plain(unit)
	if not unit then return end
	local rec = lookupUnit(unit)
	if rec then tooltip:AddLine(lineFor(rec), 1, 0.82, 0) end
end

local function onItemTooltip(tooltip, data)
	if not (QuestRouteDB and QuestRouteDB.tooltips ~= false) then return end
	if type(data) ~= "table" then return end
	local id = num(plain(data.id))
	if not id then return end
	local rec = index.byItem[id]
	if not rec and C_Item and C_Item.GetItemNameByID then
		local name = plain(safe(C_Item.GetItemNameByID, id))
		if type(name) == "string" then rec = index.byName[name:lower()] end
	end
	if rec then tooltip:AddLine(lineFor(rec), 1, 0.82, 0) end
end

function Tips.Init()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return false end
	pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, onUnitTooltip)
	pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, onItemTooltip)
	return true
end
Tips._onUnitTooltip, Tips._onItemTooltip = onUnitTooltip, onItemTooltip

---------------------------------------------------------------------------
-- Nameplates
---------------------------------------------------------------------------
local plates = {} -- unit token -> nameplate frame

local function restricted()
	if IsInInstance then
		local inside = safe(IsInInstance)
		if inside then return true end
	end
	return false
end

-- Is this mob needed by a quest in the log? Returns a record ({ text, have, need }) or
-- true, or nil. Order: the client's quest lines in the unit tooltip data (these need the
-- showQuestTrackingTooltips CVar on), the client's own answer
-- (C_QuestLog.UnitIsRelatedToActiveQuest), then our own index (NPC id from the bundled
-- data, then names from the quest log objectives).
local function needsUnit(unit)
	local own = lookupUnit(unit)
	if C_TooltipInfo and C_TooltipInfo.GetUnit then
		local data = safe(C_TooltipInfo.GetUnit, unit)
		if type(data) == "table" and type(data.lines) == "table" then
			local QO = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestObjective or 8
			local sawLine
			for _, l in ipairs(data.lines) do
				if plain(l.type) == QO then
					sawLine = true
					local done = plain(l.completed)
					if done == false then
						local t = plain(l.leftText)
						local have, need
						if type(t) == "string" then have, need = t:match("(%d+)%s*/%s*(%d+)") end
						if have then return { text = t, have = tonumber(have), need = tonumber(need) } end
						return own or true
					end
				end
			end
			if sawLine then return nil end -- the client says every objective on it is done
		end
	end
	if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
		local r = plain(safe(C_QuestLog.UnitIsRelatedToActiveQuest, unit))
		if r == true then return own or true end
	end
	return own
end
Tips._needsUnit = needsUnit

-- Icon plus "3/7" on a small frame above the plate's own children so it is never hidden.
-- 1.15.1: the Kill / Talk / Collect label under the icon is gone (it sat over the mob's
-- level box); the mark shows only the quest icon and the progress count.
-- 1.7.8: the count is big and outlined on a dark backing, and the mark sits to the right
-- of the health bar / level box, centred on the bar, instead of the plate's top corner.
-- Sizes: /qroute plates size small|medium|large (default large).
Tips.SIZES = {
	small  = { icon = 16, font = 10 },
	medium = { icon = 20, font = 12 },
	large  = { icon = 24, font = 14 },
}
local function sizeSpec()
	local k = QuestRouteDB and QuestRouteDB.plateSize
	return Tips.SIZES[k or "large"] or Tips.SIZES.large, (Tips.SIZES[k or ""] and k) or "large"
end
Tips.SizeSpec = sizeSpec

-- 1.7.9: find what to sit next to. The named level box first; otherwise the right-most
-- visible piece of the plate's UnitFrame (Forever's level box isn't always a named field),
-- so the mark always starts past everything the plate draws. Also returns the highest
-- frame level used inside the plate, so our mark can draw above it.
local LEVEL_KEYS = { "LevelFrame", "levelFrame", "LevelText", "levelText", "LevelBox", "levelBox", "Level", "level" }
local function numOf(v) if type(v) == "number" and not secret(v) then return v end return nil end
local function call(o, k, ...)
	local f = type(o) == "table" and o[k]
	if type(f) ~= "function" then return nil end
	local ok, a = pcall(f, o, ...)
	if ok then return a end
	return nil
end
local function shown(o) local v = call(o, "IsShown"); return v == true end

local function eachPiece(uf, fn)
	local function packList(o, k)
		local f = type(o) == "table" and o[k]
		if type(f) ~= "function" then return {} end
		local r = { pcall(f, o) }
		if not r[1] then return {} end
		table.remove(r, 1)
		return r
	end
	for _, c in ipairs(packList(uf, "GetChildren")) do
		if type(c) == "table" and c ~= uf and not rawget(c, "QuestRouteMarkFrame") then
			fn(c)
			for _, g in ipairs(packList(c, "GetRegions")) do if type(g) == "table" and g ~= c then fn(g) end end
		end
	end
	for _, g in ipairs(packList(uf, "GetRegions")) do if type(g) == "table" and g ~= uf then fn(g) end end
end

local function anchorFor(plate)
	local uf = rawget(plate, "UnitFrame")
	if type(uf) ~= "table" then return plate, nil, numOf(call(plate, "GetFrameLevel")) or 1, plate end
	local hb = rawget(uf, "healthBar")
	local hbc = rawget(uf, "HealthBarsContainer")
	if not hb and type(hbc) == "table" then hb = rawget(hbc, "healthBar") end
	local top = numOf(call(uf, "GetFrameLevel")) or 1
	local best, bestRight
	eachPiece(uf, function(o)
		if rawget(o, "QuestRouteMarkFrame") then return end
		local lv = numOf(call(o, "GetFrameLevel"))
		if lv and lv > top then top = lv end
		if shown(o) then
			local r = numOf(call(o, "GetRight"))
			if r and (not bestRight or r > bestRight) then best, bestRight = o, r end
		end
	end)
	for _, k in ipairs(LEVEL_KEYS) do
		local lv = rawget(uf, k)
		if type(lv) == "table" and shown(lv) then
			local l = numOf(call(lv, "GetFrameLevel")); if l and l > top then top = l end
			-- a named level box wins unless something else visibly reaches further right
			local r = numOf(call(lv, "GetRight"))
			if not (bestRight and r and bestRight > r + 1) then return lv, hb, top, uf end
		end
	end
	return best or hb or uf, hb, top, uf
end
Tips._anchorFor = anchorFor

local FONT = "Fonts\\FRIZQT__.TTF"
local OFF_X, OFF_Y = 2, 2
Tips.MARK_OFFSET = { OFF_X, OFF_Y }
local function applyStyle(m, plate)
	local spec = sizeSpec()
	local anchor, _, top, host = anchorFor(plate)
	if m._size == spec and m._anchor == anchor then return end
	m._size, m._anchor = spec, anchor
	-- draw above everything in the plate (level box included)
	if host and m.SetParent and m._host ~= host then m:SetParent(host); m._host = host end
	local strata = call(host, "GetFrameStrata")
	if type(strata) == "string" and m.SetFrameStrata then m:SetFrameStrata(strata) end
	if m.SetFrameLevel then m:SetFrameLevel((top or 1) + 10) end
	m:SetSize(spec.icon, spec.icon)
	m:ClearAllPoints()
	-- 1.7.10: just off and above the plate's top-right corner (the level box, or the
	-- right-most part of the plate), so it never sits inline with the bar.
	-- 1.10.0: extra offset when Questie already has a nameplate icon there.
	local ox, oy = OFF_X + (m._offX or 0), OFF_Y + (m._offY or 0)
	m:SetPoint("BOTTOMLEFT", anchor, "TOPRIGHT", ox, oy)
	local fs = m.count
	local font = (STANDARD_TEXT_FONT or FONT)
	if not (fs.SetFont and pcall(fs.SetFont, fs, font, spec.font, "THICKOUTLINE")) then
		pcall(fs.SetFont, fs, FONT, spec.font, "OUTLINE")
	end
	ns.Compat.SetTextColor(fs, 1, 0.95, 0.2, 1)
	if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 1) end
	if fs.SetShadowOffset then fs:SetShadowOffset(1, -1) end
end
Tips._applyStyle = applyStyle

local function markFor(plate)
	local m = rawget(plate, "QuestRouteMark")
	if not m then
		local host = rawget(plate, "UnitFrame")
		if type(host) ~= "table" then host = plate end
		m = CreateFrame("Frame", nil, host)
		m._host = host
		m.QuestRouteMarkFrame = true
		local t = m:CreateTexture(nil, "OVERLAY", nil, 6)
		t:SetAllPoints(m)
		if not (t.SetAtlas and pcall(t.SetAtlas, t, "Quest-In-Progress-Icon-yellow", false)) then
			t:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
		end
		-- one anchor only, no width and no wrapping: the string grows to fit "10/10"
		local fs = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		if fs.SetDrawLayer then fs:SetDrawLayer("OVERLAY", 7) end
		fs:SetPoint("LEFT", m, "RIGHT", 3, 0)
		if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
		if fs.SetMaxLines then fs:SetMaxLines(1) end
		-- dark backing behind the numbers (below the text, inside our own frame)
		local bg = m:CreateTexture(nil, "BACKGROUND", nil, 0)
		ns.Compat.SetColorTexture(bg, 0, 0, 0, 0.6)
		bg:SetPoint("TOPLEFT", fs, "TOPLEFT", -3, 2)
		bg:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 3, -2)
		m.icon, m.count, m.countBg = t, fs, bg
		plate.QuestRouteMark = m
	end
	applyStyle(m, plate)
	return m
end
Tips._markFor = markFor

local function countText(rec)
	if type(rec) == "table" and rec.have and rec.need then return string.format("%d/%d", rec.have, rec.need) end
	return ""
end
Tips._countText = countText

local function update(unit)
	local plate = plates[unit]
	if not plate then return end
	local rec = QuestRouteDB and QuestRouteDB.nameplates ~= false and not restricted() and needsUnit(unit)
	if rec then
		local hidePlate, offX, offY = false, 0, 0
		if ns.QuestieCompat and ns.QuestieCompat.PlatePolicy then
			local ok, h, x, y = pcall(ns.QuestieCompat.PlatePolicy, unit)
			if ok then hidePlate, offX, offY = h and true or false, x or 0, y or 0 end
		end
		if hidePlate then
			local m = rawget(plate, "QuestRouteMark")
			if m then m:Hide() end
			return
		end
		local m = markFor(plate)
		if m._offX ~= offX or m._offY ~= offY then
			m._offX, m._offY = offX, offY
			m._size, m._anchor = nil, nil
			Tips._applyStyle(m, plate)
		end
		local txt = (QuestRouteDB.plateCounts ~= false) and countText(rec) or ""
		m.count:SetText(txt)
		if m.countBg then m.countBg:SetShown(txt ~= "") end
		m:Show()
	else
		local m = rawget(plate, "QuestRouteMark")
		if m then m:Hide() end
	end
end

function Tips.OnPlateAdded(unit)
	unit = plain(unit)
	if not (unit and C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
	local plate = safe(C_NamePlate.GetNamePlateForUnit, unit)
	if type(plate) ~= "table" then return end
	plates[unit] = plate
	pcall(update, unit)
	-- the plate's pieces are laid out a moment after it appears: place the mark again then
	if C_Timer and C_Timer.After then
		C_Timer.After(0.05, function() if plates[unit] == plate then pcall(update, unit) end end)
	end
end

function Tips.OnPlateRemoved(unit)
	unit = plain(unit)
	local plate = unit and plates[unit]
	if plate then
		local m = rawget(plate, "QuestRouteMark")
		if m then m:Hide() end
	end
	if unit then plates[unit] = nil end
end

function Tips.RefreshPlates()
	for _, plate in pairs(plates) do
		local m = rawget(plate, "QuestRouteMark")
		if m then m._size = nil end -- re-apply size / position
	end
	for unit in pairs(plates) do pcall(update, unit) end
end

-- Is the client's own quest-tooltip CVar on? (Off = no quest lines in unit tooltips, so
-- the client can't tell us about a mob that way; QuestRoute falls back to its own data.)
function Tips.QuestTooltipsCVar()
	if not GetCVar then return nil end
	local v = plain(safe(GetCVar, "showQuestTrackingTooltips"))
	if v == nil then return nil end
	return v == "1"
end
