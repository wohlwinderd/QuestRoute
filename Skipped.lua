-- QuestRoute: Skipped.lua
-- A small window listing steps this character has skipped, with Restore on each
-- row and Restore all. Skips stay saved until restored or the quest is turned in.
-- Taint-safe: a normal (insecure) frame, no protected calls.
local ADDON, ns = ...
local Skipped = {}
ns.Skipped = Skipped

local win
local LINES = 12

local function verb(s)
	if ns.UI and ns.UI.VERB and s and s.stepType and ns.UI.VERB[s.stepType] then
		return ns.UI.VERB[s.stepType]
	end
	local t = s and s.stepType or "DO"
	if t == "ACCEPT" then return "Accept" end
	if t == "TURNIN" then return "Turn in" end
	return "Do"
end

local function applySkin(f)
	if not (f and f.SetBackdrop) then return end
	if ns.UI and ns.UI.ApplyTheme then
		-- Use the same tooltip-style backdrop as Nearby.
	end
	if f.SetBackdrop then
		pcall(f.SetBackdrop, f, {
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
	end
	local t = (ns.UI and ns.UI.ThemeColors and ns.UI.ThemeColors()) or { bg = { 0, 0, 0, 0.92 }, border = { 0.4, 0.4, 0.4, 1 } }
	if f.SetBackdropColor then pcall(f.SetBackdropColor, f, t.bg[1], t.bg[2], t.bg[3], t.bg[4] or 0.92) end
	if f.SetBackdropBorderColor then pcall(f.SetBackdropBorderColor, f, t.border[1], t.border[2], t.border[3], t.border[4] or 1) end
end

local function create()
	if win then return win end
	win = CreateFrame("Frame", "QuestRouteSkipped", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	win:SetSize(360, 64 + LINES * 20)
	win:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	win:SetFrameStrata("DIALOG")
	if win.SetClampedToScreen then win:SetClampedToScreen(true) end
	win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", function(self)
		if InCombatLockdown and InCombatLockdown() then return end
		if self.StartMoving then self:StartMoving() end
	end)
	win:SetScript("OnDragStop", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
	end)
	applySkin(win)
	win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	win.title:SetPoint("TOPLEFT", 12, -10)
	win.title:SetText("Skipped quests")
	if ns.Compat and ns.Compat.SetTextColor then ns.Compat.SetTextColor(win.title, 1, 0.82, 0, 1) end

	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)

	win.all = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
	if win.all.EnableMouse then win.all:EnableMouse(true) end
	if win.all.RegisterForClicks then pcall(win.all.RegisterForClicks, win.all, "LeftButtonUp") end
	win.all:SetSize(90, 20)
	win.all:SetPoint("TOPRIGHT", -28, -8)
	local allLabel = rawget(win.all, "Text") or rawget(win.all, "text") or win.all:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	if allLabel.SetText then allLabel:SetText("Restore all") end
	if allLabel.SetPoint and not rawget(win.all, "Text") then allLabel:SetPoint("CENTER") end
	win.all:SetScript("OnClick", function()
		if ns.Steps and ns.Steps.UnskipAll then
			local n = ns.Steps.UnskipAll()
			if ns.Print then ns.Print((n or 0) .. " skipped step(s) restored.") end
		end
		Skipped.Refresh()
	end)

	win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	win.empty:SetPoint("TOPLEFT", 12, -36)
	win.empty:SetPoint("RIGHT", -12, 0)
	win.empty:SetJustifyH("LEFT")
	if win.empty.SetWordWrap then win.empty:SetWordWrap(true) end

	win.rows = {}
	for i = 1, LINES do
		local row = CreateFrame("Button", nil, win)
		row:SetSize(336, 18)
		row:SetPoint("TOPLEFT", 12, -36 - (i - 1) * 20)
		if row.EnableMouse then row:EnableMouse(true) end
		if row.RegisterForClicks then pcall(row.RegisterForClicks, row, "LeftButtonUp") end
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		if ns.Compat and ns.Compat.SetColorTexture then ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.08) else hl:SetColorTexture(1, 1, 1, 0.08) end
		row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.text:SetPoint("LEFT", 0, 0)
		row.text:SetPoint("RIGHT", -70, 0)
		row.text:SetJustifyH("LEFT")
		if row.text.SetWordWrap then row.text:SetWordWrap(false) end
		row.restore = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.restore:SetSize(64, 18)
		row.restore:SetPoint("RIGHT", 0, 0)
		local rl = rawget(row.restore, "Text") or rawget(row.restore, "text") or row.restore:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		if rl.SetText then rl:SetText("Restore") end
		if rl.SetPoint and not rawget(row.restore, "Text") then rl:SetPoint("CENTER") end
		if row.restore.EnableMouse then row.restore:EnableMouse(true) end
		if row.restore.RegisterForClicks then pcall(row.restore.RegisterForClicks, row.restore, "LeftButtonUp") end
		local function restore()
			if not row.rec or not ns.Steps or not ns.Steps.UnskipKey then return end
			ns.Steps.UnskipKey(row.rec.k, { select = true })
			Skipped.Refresh()
		end
		row:SetScript("OnClick", restore)
		row.restore:SetScript("OnClick", restore)
		win.rows[i] = row
	end

	win:Hide()
	if ns.Skin then
		ns.Skin.Window(win, applySkin)
		ns.Skin.Close(close); ns.Skin.Button(win.all)
		for _, row in ipairs(win.rows) do ns.Skin.Button(row.restore) end
	end
	return win
end

function Skipped.Refresh()
	if not (win and win.IsShown and win:IsShown()) then return end
	if not (ns.Skin and ns.Skin.On()) then applySkin(win) end
	local list = (ns.Steps and ns.Steps.ListSkipped and ns.Steps.ListSkipped()) or {}
	win.title:SetText(string.format("Skipped quests (%d)", #list))
	if win.empty then
		win.empty:SetText(#list == 0 and "No skipped quests. Skip is remembered per character until you restore it or turn the quest in." or "")
	end
	if win.all then
		if #list == 0 then win.all:Hide() else win.all:Show() end
	end
	for i, row in ipairs(win.rows or {}) do
		local rec = list[i]
		row.rec = rec
		if rec then
			local name = rec.title or rec.k or "?"
			row.text:SetText(string.format("%s: %s", verb(rec), name))
			row:Show()
			if row.restore then row.restore:Show() end
		else
			row.text:SetText("")
			row:Hide()
		end
	end
	local n = math.max(1, math.min(LINES, #list == 0 and 1 or #list))
	win:SetHeight(48 + n * 20)
end

function Skipped.IsShown()
	return win and win.IsShown and win:IsShown() or false
end

function Skipped.Open()
	create()
	win:Show()
	Skipped.Refresh()
	return win
end

function Skipped.Toggle()
	create()
	if win:IsShown() then win:Hide() else Skipped.Open() end
end

function Skipped.GetFrame()
	return win
end

return Skipped
