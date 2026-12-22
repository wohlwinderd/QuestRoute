-- QuestRoute: WhileHere.lua (1.17.0)
-- Compact, non-reordering "While you're here" drawer docked beneath NOW.
-- Shows 1-3 nearby opportunities within <=20s / <=250 yd detour of the active
-- leg with "+Xs" tags, auto-hides completely when empty, and never mutates
-- frame layout during InCombatLockdown().
local ADDON, ns = ...
local WH = {}
ns.WhileHere = WH

WH.MAX_ITEMS = 3
WH.MAX_DETOUR_SECS = 20
WH.MAX_DETOUR_YD = 250
WH.RUN_SPEED = 7
WH.ROW_H = 15
WH.HEADER_H = 14
local CLASSIC_HEADER_H, CLASSIC_ROW_H = WH.HEADER_H, WH.ROW_H

local container
local headerText
local rows = {}
local lastItems = {}

local function db() return QuestRouteDB or {} end

local function dist(a, b)
	if ns.Route and ns.Route.Dist then return ns.Route.Dist(a, b) end
	if not (a and b and a.x and a.y and b.x and b.y) then return math.huge end
	local dx, dy = (a.x - b.x) * 1000, (a.y - b.y) * 1000
	return math.sqrt(dx * dx + dy * dy)
end

-- Pure, non-reordering calculation of up to 3 nearby opportunities.
function WH.Compute(player, route, cur, offers)
	if db().whileHere == false then return {} end
	if not (player and cur and cur.x and cur.y and cur.mapID and player.mapID == cur.mapID) then
		return {}
	end
	local direct = dist(player, cur)
	if direct >= 1e6 then return {} end

	local seen = {}
	if cur.questID then seen[cur.questID] = true end
	local cands = {}

	local function consider(s, kind)
		if not (s and s.x and s.y and s.mapID == player.mapID) then return end
		if s.parked then return end
		if s.questID and seen[s.questID] then return end
		local d1 = dist(player, s)
		local d2 = dist(s, cur)
		local detourYd = math.max(0, (d1 + d2) - direct)
		if detourYd > WH.MAX_DETOUR_YD then return end
		-- Skip items that are practically on top of cur (already grouped in NOW)
		if d2 <= 25 and kind == "route" then return end
		local secs = math.max(1, math.ceil(detourYd / WH.RUN_SPEED))
		if secs > WH.MAX_DETOUR_SECS then return end
		if s.questID then seen[s.questID] = true end
		cands[#cands + 1] = {
			questID = s.questID,
			title = s.title or ("Quest " .. tostring(s.questID or "?")),
			stepType = s.stepType or (kind == "offer" and "ACCEPT" or "DO"),
			detourYd = detourYd,
			detourSecs = secs,
			kind = kind,
			step = s,
		}
	end

	for _, s in ipairs(offers or {}) do consider(s, "offer") end
	for i, s in ipairs(route or {}) do
		if s ~= cur then consider(s, "route") end
	end

	table.sort(cands, function(a, b)
		if a.detourSecs ~= b.detourSecs then return a.detourSecs < b.detourSecs end
		if a.detourYd ~= b.detourYd then return a.detourYd < b.detourYd end
		return (a.title or "") < (b.title or "")
	end)

	local out = {}
	for i = 1, math.min(WH.MAX_ITEMS, #cands) do
		out[i] = cands[i]
	end
	lastItems = out
	return out
end

function WH.LastItems() return lastItems end

local function ensureWidgets(parent)
	if container then return container end
	if not (parent and CreateFrame) then return nil end
	container = CreateFrame("Frame", nil, parent)
	container.bg = container:CreateTexture(nil, "BACKGROUND")
	container.bg:SetAllPoints()
	if ns.Compat and ns.Compat.SetColorTexture then
		ns.Compat.SetColorTexture(container.bg, 0.08, 0.10, 0.13, 0.65)
	end
	container.bar = container:CreateTexture(nil, "BORDER")
	container.bar:SetPoint("TOPLEFT", 0, 0)
	container.bar:SetPoint("BOTTOMLEFT", 0, 0)
	container.bar:SetWidth(2)
	if ns.Compat and ns.Compat.SetColorTexture then
		ns.Compat.SetColorTexture(container.bar, 0.45, 0.72, 0.95, 0.65)
	end
	headerText = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	headerText:SetPoint("TOPLEFT", 8, -2)
	headerText:SetText("|cff8ca8c8WHILE YOU'RE HERE|r")
	for i = 1, WH.MAX_ITEMS do
		local r = CreateFrame("Frame", nil, container)
		r:SetHeight(WH.ROW_H)
		r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.label:SetPoint("LEFT", 8, 0)
		r.label:SetJustifyH("LEFT")
		r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.tag:SetPoint("RIGHT", -6, 0)
		r.tag:SetJustifyH("RIGHT")
		r.label:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
		r:Hide()
		rows[i] = r
	end
	WH.ApplySkin()
	container:Hide()
	return container
end

-- Colours and fonts for the current theme (called by UI.ApplyTheme).
function WH.ApplySkin()
	if not container then return end
	local modern = ns.UI and ns.UI.IsModern and ns.UI.IsModern()
	local m = ns.UI and ns.UI.MODERN
	if modern then
		ns.Compat.SetColorTexture(container.bg, 1, 1, 1, 0.035)
		ns.Compat.SetColorTexture(container.bar, 1, 1, 1, 0.18)
		headerText:SetText("While you're here")
	else
		ns.Compat.SetColorTexture(container.bg, 0.08, 0.10, 0.13, 0.65)
		ns.Compat.SetColorTexture(container.bar, 0.45, 0.72, 0.95, 0.65)
		headerText:SetText("|cff8ca8c8WHILE YOU'RE HERE|r")
	end
	WH.HEADER_H, WH.ROW_H = modern and 22 or CLASSIC_HEADER_H, modern and 18 or CLASSIC_ROW_H
	local x = modern and 12 or 8
	headerText:ClearAllPoints(); headerText:SetPoint("TOPLEFT", x, modern and -6 or -2)
	local function font(fs, name)
		if modern then ns.UI.ApplyFontTo(fs, name)
		elseif fs._qrModern then ns.UI.ForgetFont(fs); fs:SetFontObject(GameFontHighlightSmall) end
		fs._qrModern = modern or nil
	end
	font(headerText, "Muted")
	for i = 1, WH.MAX_ITEMS do
		local r = rows[i]
		r:SetHeight(WH.ROW_H)
		font(r.label, "Small"); font(r.tag, "Muted")
		r.label:ClearAllPoints()
		r.label:SetPoint("LEFT", x, 0); r.label:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
		r.tag:ClearAllPoints(); r.tag:SetPoint("RIGHT", modern and -10 or -6, 0)
	end
end

function WH.Hide()
	if InCombatLockdown and InCombatLockdown() then return end
	if container then container:Hide() end
end

-- Renders beneath NOW at offset y and returns the new y.
-- Strictly combat-lockdown safe: never resizes or re-anchors in combat.
function WH.Render(parent, y, st, cur)
	if InCombatLockdown and InCombatLockdown() then
		if container and container.IsShown and container:IsShown() and container.GetHeight then
			return y + (container:GetHeight() or 0) + 4
		end
		return y
	end
	local offers
	if st and st._zoneOffers then
		offers = st._zoneOffers
	elseif ns.ZoneOfferStops and st and st.player then
		local inLog = st.inLog
		if not inLog then
			inLog = {}
			for _, q in ipairs(st.quests or {}) do if q.questID then inLog[q.questID] = true end end
		end
		local okO, res = pcall(ns.ZoneOfferStops, st.player, inLog)
		if okO and type(res) == "table" then
			offers = res
			st._zoneOffers = offers
		end
	end
	local items = WH.Compute(st and st.player, st and st.route, cur, offers)
	if #items == 0 then
		if container then container:Hide() end
		return y
	end
	local box = ensureWidgets(parent)
	if not box then return y end

	local modern = ns.UI and ns.UI.IsModern and ns.UI.IsModern()
	local totalH = (modern and 4 or 0) + WH.HEADER_H + (#items * WH.ROW_H) + 5
	box:ClearAllPoints()
	box:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -(y + 3))
	box:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -(y + 3))
	box:SetHeight(totalH)

	for i = 1, WH.MAX_ITEMS do
		local r = rows[i]
		local it = items[i]
		if it then
			local verb = (it.stepType == "ACCEPT" and "|cffffd100!|r ")
				or (it.stepType == "TURNIN" and "|cff55ee77?|r ")
				or "|cff88ccff•|r "
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(WH.HEADER_H + (i - 1) * WH.ROW_H + 2))
			r:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, -(WH.HEADER_H + (i - 1) * WH.ROW_H + 2))
			r.label:SetText(verb .. "|cff" .. (modern and "edf2f7" or "c8d4e0") .. (it.title or "") .. "|r")
			r.tag:SetText(string.format(modern and "+%ds" or "|cff8ca8c8+%ds|r", it.detourSecs))
			r:Show()
		else
			r:Hide()
		end
	end
	box:Show()
	return y + totalH + 4
end
