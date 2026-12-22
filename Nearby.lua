-- QuestRoute: Nearby.lua
-- A small window listing quests you could pick up near you (game offers, quests this
-- account has learned), coloured by difficulty. Click a line
-- to put the arrow on its quest giver. Also hosts the copy/paste box for /qroute learn
-- export and import.
local ADDON, ns = ...
local Nearby = {}
ns.Nearby = Nearby

local win, dialog
local LINES = 14
local SRC = { game = "game", learned = "learned" }

local function playerLevel() return ns.XP and ns.XP.PlayerLevel() or 1 end

local function fmtYd(d)
	if not d then return "" end
	if d >= 1000 then return string.format("%.1fk yd", d / 1000) end
	return string.format("%d yd", math.floor(d + 0.5))
end

function Nearby.Lines()
	local st = ns.state or {}
	local inLog = {}
	for _, q in ipairs(st.quests or {}) do if q.questID then inLog[q.questID] = true end end
	local list = ns.Discover and ns.Discover.Nearby(st.player, inLog, LINES) or {}
	local out = {}
	for _, o in ipairs(list) do
		if QuestRouteDB.zoneFilter ~= false and ns.Data and ns.Data.InCurrentZone
			and not ns.Data.InCurrentZone(o.point or o, st.player) then
			-- skip givers that are not in the player's current zone
		else
			local hex = ns.XP.Hex(o.colour)
			out[#out + 1] = {
				offer = o,
				text = string.format("|c%s[%s]|r %s  |cff88bbff%s|r |cff808080%s|r", hex, o.level and o.level > 0 and o.level or "?",
					o.title or ("Quest " .. (o.questID or "?")), fmtYd(o.dist), SRC[o.source] or ""),
			}
		end
	end
	return out
end

local function create()
	if win then return win end
	win = CreateFrame("Frame", "QuestRouteNearby", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	win:SetSize(320, 40 + LINES * 14)
	win:SetPoint("CENTER", UIParent, "CENTER", 360, 0)
	win:SetFrameStrata("MEDIUM")
	win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	local function classic()
		if not win.SetBackdrop then return end
		win:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		local t = ns.UI.ThemeColors and ns.UI.ThemeColors() or ns.UI.THEMES.blue
		win:SetBackdropColor(unpack(t.bg)); win:SetBackdropBorderColor(unpack(t.border))
	end
	classic()
	win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	win.title:SetPoint("TOPLEFT", 10, -8)
	win.title:SetText("Nearby quests")
	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	win.lines = {}
	for i = 1, LINES do
		local b = CreateFrame("Button", nil, win)
		b:SetSize(300, 14)
		b:SetPoint("TOPLEFT", 10, -26 - (i - 1) * 14)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetAllPoints(); b.text:SetJustifyH("LEFT")
		b:SetScript("OnClick", function(self)
			local o = self.offer
			local pt = o and o.point
			if not (pt and pt.mapID) then return end
			-- If the offer is already an "Accept" step in the route, select it; otherwise
			-- point the arrow straight at the quest giver.
			for _, s in ipairs(ns.state and ns.state.route or {}) do
				if s.stepType == "ACCEPT" and s.questID == o.questID then ns.Steps.Select(s); return end
			end
			if ns.Arrow and ns.Arrow.SetManual then ns.Arrow.SetManual(pt.mapID, pt.x, pt.y, "Pick up: " .. (o.title or "?")) end
		end)
		win.lines[i] = b
	end
	win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	win.empty:SetPoint("TOPLEFT", 10, -28)
	win:Hide()
	ns.Skin.Window(win, classic)
	ns.Skin.Close(close)
	return win
end

function Nearby.Refresh()
	if not (win and win:IsShown()) then return end
	local lines = Nearby.Lines()
	for i, b in ipairs(win.lines) do
		local l = lines[i]
		b.offer = l and l.offer or nil
		b.text:SetText(l and l.text or "")
		b:SetShown(l ~= nil)
	end
	local msg = ""
	if #lines == 0 then
		msg = "Nothing nearby at your level."
	end
	win.empty:SetText(msg)
	win.title:SetText(string.format("Nearby quests (level %d, %s+)", playerLevel(), QuestRouteDB.colorFloor or "green"))
	win:SetHeight(40 + math.max(1, #lines) * 14)
end

function Nearby.Toggle()
	create()
	win:SetShown(not win:IsShown())
	Nearby.Refresh()
end

-- Copy / paste box. onAccept(text) is called for imports; nil for a read-only export.
function Nearby.TextDialog(title, text, onAccept)
	if not dialog then
		dialog = CreateFrame("Frame", "QuestRouteTextDialog", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
		dialog:SetSize(420, 220)
		dialog:SetPoint("CENTER")
		dialog:SetFrameStrata("DIALOG")
		dialog:EnableMouse(true)
		local function classic()
			if not dialog.SetBackdrop then return end
			dialog:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		end
		classic()
		dialog.title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		dialog.title:SetPoint("TOP", 0, -10)
		local sf = CreateFrame("ScrollFrame", nil, dialog, "UIPanelScrollFrameTemplate")
		sf:SetPoint("TOPLEFT", 12, -30); sf:SetPoint("BOTTOMRIGHT", -32, 40)
		local eb = CreateFrame("EditBox", nil, sf)
		eb:SetMultiLine(true); eb:SetAutoFocus(true); eb:SetFontObject("ChatFontSmall"); eb:SetWidth(370)
		eb:SetScript("OnEscapePressed", function() dialog:Hide() end)
		sf:SetScrollChild(eb)
		dialog.edit = eb
		dialog.ok = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
		dialog.ok:SetSize(90, 22); dialog.ok:SetPoint("BOTTOMRIGHT", -110, 10)
		dialog.cancel = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
		dialog.cancel:SetSize(90, 22); dialog.cancel:SetPoint("BOTTOMRIGHT", -12, 10)
		dialog.cancel:SetText("Close")
		dialog.cancel:SetScript("OnClick", function() dialog:Hide() end)
		ns.Skin.Window(dialog, classic)
		ns.Skin.Button(dialog.ok); ns.Skin.Button(dialog.cancel)
	end
	dialog.title:SetText(title)
	dialog.edit:SetText(text or "")
	if onAccept then
		dialog.ok:SetText("Import"); dialog.ok:Show()
		dialog.ok:SetScript("OnClick", function() onAccept(dialog.edit:GetText()); dialog:Hide() end)
	else
		dialog.ok:Hide()
		dialog.edit:HighlightText()
	end
	dialog:Show()
	return dialog
end
