-- QuestRoute: MinimapButton.lua
-- Standalone button on the minimap rim (no LibDBIcon or other libraries).
-- Position is saved per character. Left-click toggles the guide window;
-- right-click opens a small menu; shift- or ctrl-click skips the current step.
local ADDON, ns = ...
local MB = {}
ns.MinimapButton = MB

local ANGLE_DEFAULT = 225 -- degrees; lower-left of the minimap
local SIZE = 32

local button, menu, menuItems

local function db()
	return QuestRouteDB or {}
end
local function char()
	QuestRouteCharDB = QuestRouteCharDB or {}
	return QuestRouteCharDB
end
local function enabled()
	return db().minimapButton ~= false
end

local function angle()
	local a = char().minimapAngle
	if type(a) ~= "number" then a = ANGLE_DEFAULT end
	return a
end

-- Place the button on the minimap rim at the saved angle.
function MB.UpdatePosition()
	if not button then return end
	if not Minimap then return end
	local a = math.rad(angle())
	local mw = (Minimap.GetWidth and Minimap:GetWidth()) or 140
	if type(mw) ~= "number" or mw <= 0 then mw = 140 end
	-- Sit just outside the circle so the border ring is visible.
	local r = (mw / 2) + 2
	local x, y = math.cos(a) * r, math.sin(a) * r
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function cursorAngle()
	if not (Minimap and Minimap.GetCenter and GetCursorPosition) then return nil end
	local mx, my = Minimap:GetCenter()
	if type(mx) ~= "number" or type(my) ~= "number" then return nil end
	local cx, cy = GetCursorPosition()
	if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
	local scale = 1
	if Minimap.GetEffectiveScale then
		local ok, s = pcall(Minimap.GetEffectiveScale, Minimap)
		if ok and type(s) == "number" and s > 0 then scale = s end
	end
	cx, cy = cx / scale, cy / scale
	return math.deg(math.atan2(cy - my, cx - mx))
end

local function dragUpdate()
	local a = cursorAngle()
	if not a then return end
	char().minimapAngle = a
	MB.UpdatePosition()
end

local function hideMenu()
	if menu then menu:Hide() end
end

local function currentStepText()
	local st = ns.state or {}
	local cur, idx = ns.Steps and ns.Steps.GetCurrent()
	local n = st.route and #st.route or 0
	if not cur then
		if (st.zoneHidden or 0) > 0 or (QuestRouteDB and QuestRouteDB.zoneFilter ~= false and st.quests and #st.quests > 0 and n == 0) then
			return "No quests in this zone"
		end
		return "No current step"
	end
	local verb = (ns.UI and ns.UI.VERB and ns.UI.VERB[cur.stepType]) or cur.stepType or ""
	local title = cur.title or "?"
	local progress = string.format("Step %d/%d", idx or 0, n)
	return verb .. " " .. title, progress
end

local function setTooltip()
	if not GameTooltip then return end
	GameTooltip:SetOwner(button, "ANCHOR_LEFT")
	GameTooltip:AddLine("QuestRoute")
	local step, progress = currentStepText()
	if step then GameTooltip:AddLine(step, 1, 0.82, 0, true) end
	if progress then GameTooltip:AddLine(progress, 0.6, 0.8, 1) end
	GameTooltip:AddLine("Left-click: show or hide the window", 0.7, 0.7, 0.7, true)
	GameTooltip:AddLine("Right-click: menu", 0.7, 0.7, 0.7)
	GameTooltip:AddLine("Shift- or Ctrl-click: skip current step", 0.7, 0.7, 0.7)
	GameTooltip:AddLine("Drag to move around the minimap", 0.7, 0.7, 0.7)
	GameTooltip:Show()
end

-- Human-readable label for a menu kind. Never return the raw kind (that is what
-- showed as a bare "corpse" in 1.9.1: the click handler knew the item, the label did not).
local function itemLabel(kind)
	local D = db()
	local function onoff(v) return v and "on" or "off" end
	if kind == "arrow" then
		return "Arrow: " .. onoff(D.arrow and D.arrow.enabled ~= false)
	elseif kind == "corpse" then
		return "Corpse arrow: " .. onoff(D.corpseArrow ~= false)
	elseif kind == "zone" then
		return "Zone-only filter: " .. onoff(D.zoneFilter ~= false)
	elseif kind == "minilines" then
		return "Minimap route line: " .. onoff(D.minimapLines ~= false)
	elseif kind == "dungeon" then
		return "Dungeon quests: " .. onoff(D.showDungeon)
	elseif kind == "lock" then
		return D.locked and "Unlock window" or "Lock window"
	elseif kind == "resetsize" then
		return "Reset window size"
	elseif kind == "resetpos" then
		return "Reset window position"
	elseif kind == "selectfirst" then
		return "Selected quest first: " .. onoff(D.selectFirst ~= false)
	elseif kind == "itembutton" then
		return "Item button: " .. onoff(D.itemButton ~= false)
	elseif kind == "theme" then
		return "Theme: " .. (D.theme or "native")
	elseif kind == "options" then
		return "Options"
	elseif kind == "tutorial" then
		return "Show tutorial"
	elseif kind == "skipped" then
		local n = ns.Steps and ns.Steps.NumSkipped and ns.Steps.NumSkipped() or 0
		return n > 0 and ("Skipped quests (" .. n .. ")") or "Skipped quests"
	elseif kind == "commands" then
		return "Commands"
	elseif kind == "hide" then
		return "Hide minimap button"
	end
	return nil
end
MB.ItemLabel = itemLabel

local THEMES = ns.UI.THEME_ORDER

local function refreshMenuLabels()
	if not menuItems then return end
	for _, it in ipairs(menuItems) do
		local text = itemLabel(it.kind)
		if it.label and type(text) == "string" and text ~= "" then it.label:SetText(text) end
	end
end

local function onMenuClick(kind)
	local D = db()
	if kind == "arrow" then
		if ns.Arrow then ns.Arrow.SetEnabled(not (D.arrow and D.arrow.enabled ~= false)) end
	elseif kind == "corpse" then
		D.corpseArrow = not (D.corpseArrow ~= false)
		if ns.Data and ns.Data.ResetCorpseCache then ns.Data.ResetCorpseCache() end
		if ns.Arrow then ns.Arrow.Refresh() end
		if ns.Print then ns.Print("corpse arrow: " .. (D.corpseArrow and "on" or "off")) end
	elseif kind == "zone" then
		D.zoneFilter = not (D.zoneFilter ~= false)
		ns.RequestUpdate(0, true)
	elseif kind == "minilines" then
		D.minimapLines = not (D.minimapLines ~= false)
		if ns.Pins and ns.Pins.Refresh then ns.Pins.Refresh() end
		if ns.Print then ns.Print("minimap route line: " .. (D.minimapLines and "on" or "off")) end
	elseif kind == "dungeon" then
		D.showDungeon = not D.showDungeon
		ns.RequestUpdate(0, true)
	elseif kind == "lock" then
		D.locked = not D.locked
		if ns.Print then ns.Print(D.locked and "guide window locked." or "guide window unlocked.") end
	elseif kind == "resetsize" then
		if ns.UI and ns.UI.ResetSize then ns.UI.ResetSize() end
		if ns.Print then ns.Print("window size reset.") end
		hideMenu()
		return
	elseif kind == "resetpos" then
		if ns.UI and ns.UI.ResetPosition then ns.UI.ResetPosition() end
		if ns.Print then ns.Print("window position reset.") end
		hideMenu()
		return
	elseif kind == "selectfirst" then
		D.selectFirst = not (D.selectFirst ~= false)
		ns.RequestUpdate(0, true)
		if ns.Print then ns.Print("selected quest first: " .. (D.selectFirst and "on" or "off")) end
	elseif kind == "itembutton" then
		D.itemButton = not (D.itemButton ~= false)
		if ns.Item and ns.Item.Update then ns.Item.Update() end
		if ns.Print then ns.Print("quest item button: " .. (D.itemButton and "on" or "off")) end
	elseif kind == "theme" then
		local cur = D.theme or "native"
		local next = THEMES[1]
		for i, name in ipairs(THEMES) do
			if name == cur then next = THEMES[(i % #THEMES) + 1]; break end
		end
		D.theme = next
		if ns.UI and ns.UI.ApplyTheme then ns.UI.ApplyTheme() end
		if ns.Print then ns.Print("theme: " .. next) end
	elseif kind == "options" then
		if ns.Options and ns.Options.Open then ns.Options.Open() end
		hideMenu()
		return
	elseif kind == "tutorial" then
		if ns.Options and ns.Options.OpenTutorial then ns.Options.OpenTutorial()
		elseif ns.Tutorial and ns.Tutorial.Start then pcall(ns.Tutorial.Start, "replay") end
		hideMenu()
		return
	elseif kind == "skipped" then
		if ns.Skipped and ns.Skipped.Open then ns.Skipped.Open() end
		hideMenu()
		return
	elseif kind == "commands" then
		if ns.Options and ns.Options.OpenCommands then ns.Options.OpenCommands()
		elseif ns.Options and ns.Options.Open then ns.Options.Open("commands") end
		hideMenu()
		return
	elseif kind == "hide" then
		D.minimapButton = false
		MB.Refresh()
		if ns.Print then ns.Print("minimap button hidden. Type /qroute minimapbtn on to show it again.") end
		hideMenu()
		return
	end
	refreshMenuLabels()
end

local function makeMenu()
	if menu then return menu end
	menu = CreateFrame("Frame", "QuestRouteMinimapMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	menu:SetFrameStrata("DIALOG")
	menu:SetSize(210, 10)
	menu:SetClampedToScreen(true)
	local function classic()
		if not menu.SetBackdrop then return end
		menu:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		menu:SetBackdropColor(0, 0, 0, 0.92)
		menu:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	end
	classic()
	menuItems = {}
	local kinds = { "options", "commands", "tutorial", "skipped", "arrow", "corpse", "minilines", "zone", "dungeon", "selectfirst", "itembutton", "lock", "resetsize", "resetpos", "theme", "hide" }
	local y, rowH = -6, 18
	for i, kind in ipairs(kinds) do
		local b = CreateFrame("Button", nil, menu)
		b:SetPoint("TOPLEFT", 6, y)
		b:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
		b:SetHeight(rowH)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.12)
		b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.label:SetPoint("LEFT", 4, 0)
		b.label:SetPoint("RIGHT", -4, 0)
		b.label:SetJustifyH("LEFT")
		b.label:SetWordWrap(false)
		b.kind = kind
		b:SetScript("OnClick", function(self) onMenuClick(self.kind) end)
		-- Skip a kind that has no label rather than show the raw key.
		if itemLabel(kind) then
			menuItems[#menuItems + 1] = b
			y = y - rowH
		else
			b:Hide()
		end
	end
	menu:SetHeight(12 + #menuItems * rowH)
	menu:EnableMouse(true)
	menu:SetScript("OnLeave", function(self)
		-- Don't close if the cursor is still over a child button.
		if self.IsMouseOver and self:IsMouseOver() then return end
		self:Hide()
	end)
	menu:Hide()
	ns.Skin.Window(menu, classic)
	return menu
end


-- Menu placement: open beside the minimap button (prefer the right, then left, then
-- below, then above), stay on screen, and avoid covering the guide window when we
-- can read its bounds. SetClampedToScreen is already on as a last resort.
local GAP = 4
local function numMethod(f, name)
	if not (f and f[name]) then return nil end
	local ok, v = pcall(f[name], f)
	if ok and type(v) == "number" then return v end
	return nil
end
local function rectOf(f)
	if not f then return nil end
	local l, r, t, b = numMethod(f, "GetLeft"), numMethod(f, "GetRight"), numMethod(f, "GetTop"), numMethod(f, "GetBottom")
	if not (l and r and t and b) or r <= l or t <= b then return nil end
	return { l = l, r = r, t = t, b = b, w = r - l, h = t - b }
end
local function overlapArea(a, c)
	if not (a and c) then return 0 end
	local x = math.min(a.r, c.r) - math.max(a.l, c.l)
	local y = math.min(a.t, c.t) - math.max(a.b, c.b)
	if x <= 0 or y <= 0 then return 0 end
	return x * y
end
local function offscreenArea(a, screen)
	if not (a and screen) then return 0 end
	local ix = math.max(0, math.min(a.r, screen.r) - math.max(a.l, screen.l))
	local iy = math.max(0, math.min(a.t, screen.t) - math.max(a.b, screen.b))
	return math.max(0, a.w * a.h - ix * iy)
end
local function placeMenu()
	if not (menu and button) then return end
	menu:ClearAllPoints()
	-- Default: beside the button, to its right. ClampedToScreen pulls it back if
	-- that would go off the edge. The old TOPRIGHT/BOTTOMLEFT anchor hung the menu
	-- left and down, over the default guide-window position.
	local default = { "TOPLEFT", button, "TOPRIGHT", GAP, 0 }
	local br, mw, mh = rectOf(button), numMethod(menu, "GetWidth"), numMethod(menu, "GetHeight")
	if not (br and mw and mh and mw > 0 and mh > 0) then
		menu:SetPoint(unpack(default))
		return
	end
	local screen
	local sl, sr, st, sb = numMethod(UIParent, "GetLeft"), numMethod(UIParent, "GetRight"), numMethod(UIParent, "GetTop"), numMethod(UIParent, "GetBottom")
	if sl and sr and st and sb and sr - sl >= 200 and st - sb >= 200 then
		screen = { l = sl, r = sr, t = st, b = sb, w = sr - sl, h = st - sb }
	end
	local guide
	local win = rawget(_G, "QuestRouteFrame")
	if win and win.IsShown then
		local ok, shown = pcall(win.IsShown, win)
		if ok and shown then guide = rectOf(win) end
	end
	-- Each candidate: menu-point, button-point, dx, dy, and the resulting menu rect.
	local cands = {
		{ "TOPLEFT",  "TOPRIGHT",   GAP,  0,   { l = br.r + GAP,     r = br.r + GAP + mw, t = br.t,      b = br.t - mh } },
		{ "TOPRIGHT", "TOPLEFT",   -GAP,  0,   { l = br.l - GAP - mw, r = br.l - GAP,     t = br.t,      b = br.t - mh } },
		{ "TOPLEFT",  "BOTTOMLEFT",  0, -GAP,  { l = br.l,           r = br.l + mw,       t = br.b - GAP, b = br.b - GAP - mh } },
		{ "BOTTOMLEFT","TOPLEFT",    0,  GAP,  { l = br.l,           r = br.l + mw,       t = br.t + GAP + mh, b = br.t + GAP } },
	}
	local best, bestScore
	for i, c in ipairs(cands) do
		local rect = c[5]
		rect.w, rect.h = mw, mh
		-- Prefer staying on screen, then not covering the guide, then right/left/below/above.
		local score = overlapArea(rect, guide) * 1000 + offscreenArea(rect, screen) + (i - 1)
		if not bestScore or score < bestScore then
			best, bestScore = c, score
		end
	end
	if best then
		menu:SetPoint(best[1], button, best[2], best[3], best[4])
	else
		menu:SetPoint(unpack(default))
	end
end

local function showMenu()
	makeMenu()
	refreshMenuLabels()
	placeMenu()
	menu:Show()
end

local function onClick(self, mouse)
	if self._dragging then return end
	if mouse == "RightButton" then
		if menu and menu:IsShown() then hideMenu() else showMenu() end
		return
	end
	hideMenu()
	local shift = IsShiftKeyDown and IsShiftKeyDown()
	local ctrl = IsControlKeyDown and IsControlKeyDown()
	if (shift or ctrl) and ns.Steps and ns.Steps.Skip then
		ns.Steps.Skip()
		return
	end
	if ns.UI and ns.UI.Toggle then ns.UI.Toggle() end
end

function MB.Create()
	if button then return button end
	if not Minimap then return nil end
	button = CreateFrame("Button", "QuestRouteMinimapButton", Minimap)
	button:SetSize(SIZE, SIZE)
	button:SetFrameStrata("MEDIUM")
	if button.SetFrameLevel and Minimap.GetFrameLevel then
		pcall(button.SetFrameLevel, button, (Minimap:GetFrameLevel() or 1) + 8)
	end
	button:SetMovable(true)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(20, 20)
	button.icon:SetPoint("CENTER", 0, 1)
	-- Built-in quest atlas, then a texture every client has.
	local ok = button.icon.SetAtlas and pcall(button.icon.SetAtlas, button.icon, "QuestNormal", false)
	if not ok then button.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon") end

	button.border = button:CreateTexture(nil, "OVERLAY")
	button.border:SetSize(52, 52)
	button.border:SetPoint("TOPLEFT", 0, 0)
	button.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	button:SetScript("OnEnter", function() setTooltip() end)
	button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	button:SetScript("OnClick", onClick)
	button:SetScript("OnDragStart", function(self)
		hideMenu()
		self._dragging = true
		self:SetScript("OnUpdate", dragUpdate)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		dragUpdate()
		self._dragging = false
	end)

	MB.UpdatePosition()
	return button
end

function MB.SetShown(show)
	db().minimapButton = show and true or false
	MB.Refresh()
end

function MB.Refresh()
	if not Minimap then return end
	if enabled() then
		MB.Create()
		if button then button:Show(); MB.UpdatePosition() end
	elseif button then
		button:Hide()
		hideMenu()
	end
end

function MB.GetButton() return button end
function MB.GetMenu() return menu end
function MB.GetMenuItems() return menuItems end
