-- QuestRoute: Tutorial.lua
-- First-run (and replayable) paged tour of the addon. The frame is a normal
-- (insecure) UI panel: it is never shown in combat, and it never touches
-- secure action buttons. Skip or Finish marks it done account-wide.
local ADDON, ns = ...
local Tut = {}
ns.Tutorial = Tut

local frame, prompt, glow, callout
local page, pending, pendingKind, deferred, offeredThisLogin
local mode -- "fresh" | "upgrade" | "replay" | nil

local PAGE_W, PAGE_H = 380, 268

local QUICKSTART_PAGES = {
	{
		id = "qs_welcome",
		title = "Welcome to QuestRoute",
		target = "guide",
		text = "QuestRoute builds a live route from your quest log: follow the NOW step and arrow, take the quests listed under PICK UP HERE if you want them, and follow the bright active leg on your map.\n\nLeft-click a step to focus it, right-click for quest options, or Shift-click to skip.",
	},
	{
		id = "qs_options",
		title = "Options & full guide",
		target = "tools",
		text = "Hover the window header for quick controls (Back, Next, Skip, Opt), drag to move, or Ctrl+wheel to scale. Type /qroute options to customize themes, tracker mode, and filters.\n\nWant the full 12-page walkthrough anytime? Type /qroute tutorial.",
	},
}

local PAGES
local function activePages()
	if mode == "fresh" then return QUICKSTART_PAGES end
	return PAGES
end

PAGES = {
	{
		id = "welcome",
		title = "Welcome to QuestRoute",
		target = "guide",
		text = "QuestRoute builds a live route from your own quest log: the next step to take, an arrow to follow, and pins on the map. It is not a pre-written speedrun guide, so it works with any quest, including Forever-only ones.\n\nThe guide can list your quests in an OBJECTIVES section (the default) or you can keep Blizzard's own tracker — pick Objective tracker: QuestRoute or Blizzard on the Quests options tab, or type /qroute tracker.\n\nThis short tour shows what the addon can do. Use Next and Back, or Skip tutorial if you would rather look around on your own.",
	},
	{
		id = "window",
		title = "The guide window",
		target = "guide",
		text = "The window has a NOW section (the current step, plus any others at the same spot, with live objective counts), a NEXT section that lists the rest of your route by zone (your current zone first, then easiest to hardest for your level; click a zone header to collapse it), and an OBJECTIVES section of your quest log, grouped the same way. Left-click a quest to focus it on the minimap; right-click opens a menu (quest log, track, abandon, skip). Shift+Left routes to it. Click “+ n steps...” to see more.\n\nThe header shows the zone, Step 3 / 12, your level and the route time. A thin XP bar can show your level progress and what the route would add.",
	},
	{
		id = "clicks",
		title = "Using steps",
		target = "tools",
		text = "Click a step to make it the current one. Right-click opens it in the quest log. Shift-click skips it. If you skip one by accident, the Back button (<) takes you back and un-skips it; right-click Back, or Undo, restores the last skip. /qroute unskip does the same; /qroute unskip all restores every skipped step; /qroute skipped opens the list.\n\nWhen the mouse is over the window, gold text buttons appear: previous, next, Skip, Opt, collapse and hide.",
	},
	{
		id = "move",
		title = "Move, size and scale",
		target = "grip",
		text = "Drag the header to move the window, and drag the corner grip to resize it. Lock it from the minimap menu or /qroute lock so it cannot be dragged.\n\nHold Ctrl and use the mouse wheel over the window to scale it (unless it is locked). /qroute reset and /qroute resetsize put it back.",
	},
	{
		id = "selectfirst",
		title = "Selected quest first",
		target = "guide",
		text = "If you select a quest in the quest log or on the objective tracker (or super-track it, including from Questie’s tracker), that quest’s next step becomes NOW — even if it is in another zone. The distance and zone are shown there.\n\nClicking away, or finishing the quest, returns to the normal route. Class and level rules and quest chains are still respected. /qroute selectfirst on||off (on by default).",
	},
	{
		id = "item",
		title = "Item and hearth button",
		target = "item",
		text = "When the current step needs a quest item, or suggests your hearthstone (or a hearth toy you own), a button appears next to the NOW step with the icon, count and cooldown. Click it to use the item without opening your bags.\n\nA key bind is in Key Bindings > AddOns > QuestRoute: “QuestRoute: use step item”. The button is only set up out of combat. /qroute itembutton on||off.",
	},
	{
		id = "arrow",
		title = "The arrow",
		target = "arrow",
		text = "The navigation arrow points at the current step (or at a flight master or dock when a travel hint is first). It hides when you close the guide window.\n\nIf you die, the arrow can point back to your body instead. /qroute arrow and /qroute corpse turn these on or off. /qroute way <x> <y> points at coordinates.",
	},
	{
		id = "map",
		title = "Map and minimap",
		target = "guide",
		text = "A line is drawn through the next steps on the world map and on the minimap (it stays inside the minimap and stops short of pins). Numbered pins mark those steps, and optional ! pins mark unaccepted quests in the current zone.\n\n/qroute lines, /qroute minilines, /qroute pins and /qroute zonepins toggle them. Closing the guide window hides them.",
	},
	{
		id = "nearby",
		title = "Nearby and nameplates",
		target = "nearby",
		text = "The Nearby button (or /qroute nearby) lists quests you could pick up around you, from game offers and places you have learned.\n\nMobs you still need can show a quest icon on their nameplate, with a count (3/7). /qroute plates on||off, /qroute plates counts, /qroute plates size.",
	},
	{
		id = "class",
		title = "Class quests and travel",
		target = "guide",
		text = "The route is only the quests in your log for the zone you are in, ordered so the whole walk is as short as possible. PICK UP HERE lists quests offered around you; they join the route when you accept them.\n\nThe guide also suggests a zone about three levels below you (Relaxed, the default) so kills and turn-ins stay manageable. /qroute difficulty relaxed||normal||challenging changes how hard you want your questing: Normal is about 1–2 levels below you or at your level, Challenging is at or a little above. The suggestion is in the guide footer. A quest you select yourself always comes first.\n\nFor long legs, QuestRoute can suggest flights you have learned, boats, zeppelins, the tram, lifts, portals and your hearth. Walking times use Shortest Path Forever’s public API, or Polestar, when one of those is installed. /qroute travel, /qroute paths.",
	},
	{
		id = "look",
		title = "Look, fonts and Questie",
		target = "guide",
		text = "The default “native” look is the calm clean panel, or ElvUI / Tukui media when those addons are loaded; /qroute skin blizzard brings back Blizzard’s own frame. /qroute theme native||class||blue||dark||horde||parchment, /qroute skin auto||clean||blizzard||elvui||tukui, /qroute font.\n\nIf Questie is loaded, our map pins hide where Questie already shows a quest (the route line stays), and our nameplate icons are offset so they don’t sit on Questie’s. /qroute questiepins auto||show||hide, /qroute questieplates offset||hide||show. Questie is not required.",
	},
	{
		id = "menu",
		title = "Menu, options and commands",
		target = "minimap",
		text = "Right-click the minimap button for a menu of common toggles (the menu opens beside the button). /qroute config opens the options panel (settings are split into tabs: General, Map & Arrow, Quests, Nameplates, Automation and Advanced); /qroute help and /qroute commands list every slash command. /qroute difficulty relaxed||normal||challenging sets how hard you want your quests, and the guide footer shows a suggested zone.\n\nIf a quest you already finished, or one you cannot take, shows up in the guide, open the Options window (/qroute config), go to the Quests tab and click Refresh route.\n\nType /qroute tutorial any time to see this tour again. That’s everything — click Finish, or Skip tutorial, when you are ready to play.",
	},
}

local function db() return QuestRouteDB end
local function inCombat() return InCombatLockdown and InCombatLockdown() end

local function num(v)
	if ns.num then return ns.num(v) end
	return tonumber(v)
end

local function skinSpec()
	if ns.UI and ns.UI.ResolveSkin then
		local ok, s = pcall(ns.UI.ResolveSkin)
		if ok and type(s) == "table" then return s end
	end
	return nil
end

local function applyBackdrop(f)
	if not f or not f.SetBackdrop then return end
	local s = skinSpec()
	local bd = s and s.backdrop or {
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	}
	pcall(f.SetBackdrop, f, bd)
	local bg = s and s.bg or { 0, 0, 0, 0.92 }
	local br = s and s.border or { 0.4, 0.4, 0.4, 1 }
	if f.SetBackdropColor then pcall(f.SetBackdropColor, f, bg[1], bg[2], bg[3], bg[4] or 0.92) end
	if f.SetBackdropBorderColor then pcall(f.SetBackdropBorderColor, f, br[1], br[2], br[3], br[4] or 1) end
end

local function inkHead()
	local s = skinSpec()
	if s and s.head then return s.head[1], s.head[2], s.head[3] end
	return 1, 0.82, 0
end

local function useFont(fs, name, fallback)
	if not fs then return end
	if ns.UI and ns.UI.ApplyFontTo then
		pcall(ns.UI.ApplyFontTo, fs, name)
		return
	end
	if fs.SetFontObject then pcall(fs.SetFontObject, fs, fallback) end
end

local function makeBtn(parent, text, w, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, 20)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	useFont(b.label, "Link", GameFontNormalSmall)
	b.label:SetPoint("CENTER")
	b.label:SetText(text)
	local r, g, bl = inkHead()
	ns.Compat.SetTextColor(b.label, r, g, bl, 1)
	b.label:SetAlpha(0.85)
	if b.EnableMouse then b:EnableMouse(true) end
	if b.RegisterForClicks then pcall(b.RegisterForClicks, b, "LeftButtonUp") end
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self) if self.label then self.label:SetAlpha(1) end end)
	b:SetScript("OnLeave", function(self) if self.label then self.label:SetAlpha(0.85) end end)
	b._labelText = text
	return b
end

local function setBtnText(b, text)
	if not b then return end
	b._labelText = text
	if b.label and b.label.SetText then b.label:SetText(text) end
end

local function isShown(f)
	if not f then return false end
	if f.IsShown then
		local ok, v = pcall(f.IsShown, f)
		if ok then return v and true or false end
	end
	return false
end

-- Resolve a highlight target. Missing or hidden frames are a soft miss.
local function resolveTarget(key)
	if not key or key == "none" then return nil end
	local f
	if key == "guide" then
		f = _G.QuestRouteFrame
	elseif key == "now" then
		f = _G.QuestRouteFrame and _G.QuestRouteFrame.nowLabel
	elseif key == "tools" then
		local win = _G.QuestRouteFrame
		f = win and (win.prevB or win.tools and win.tools[1] or win)
	elseif key == "grip" then
		f = _G.QuestRouteFrame and _G.QuestRouteFrame.grip or _G.QuestRouteResizeGrip or _G.QuestRouteFrame
	elseif key == "item" then
		f = _G.QuestRouteItemButton
	elseif key == "arrow" then
		f = _G.QuestRouteArrowFrame
	elseif key == "nearby" then
		f = _G.QuestRouteFrame and _G.QuestRouteFrame.nearby
	elseif key == "minimap" then
		if ns.MinimapButton and ns.MinimapButton.GetButton then
			f = ns.MinimapButton.GetButton()
		end
		f = f or _G.QuestRouteMinimapButton
	end
	if f and isShown(f) then return f end
	return nil
end

local function hideHighlight()
	if glow then glow:Hide() end
	if callout then callout:Hide() end
	-- tools are shown only while the cursor is over the guide; leave them alone
	-- if we temporarily revealed them (we do not, to avoid fighting UI.lua).
end

local function placeHighlight(target)
	hideHighlight()
	if not target or inCombat() then return end
	local left, right, top, bottom
	if target.GetLeft then
		local ok, v = pcall(target.GetLeft, target)
		if ok then left = num(v) end
	end
	if target.GetRight then
		local ok, v = pcall(target.GetRight, target)
		if ok then right = num(v) end
	end
	if target.GetTop then
		local ok, v = pcall(target.GetTop, target)
		if ok then top = num(v) end
	end
	if target.GetBottom then
		local ok, v = pcall(target.GetBottom, target)
		if ok then bottom = num(v) end
	end
	if not (left and right and top and bottom) then return end
	local pad = 6
	if not glow then
		glow = CreateFrame("Frame", "QuestRouteTutorialGlow", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
		glow:SetFrameStrata("DIALOG")
		if glow.SetFrameLevel then glow:SetFrameLevel(90) end
		if glow.SetBackdrop then
			pcall(glow.SetBackdrop, glow, {
				bgFile = "Interface\\Buttons\\WHITE8x8",
				edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				tile = true, tileSize = 8, edgeSize = 14,
				insets = { left = 3, right = 3, top = 3, bottom = 3 },
			})
		end
		if glow.SetBackdropColor then pcall(glow.SetBackdropColor, glow, 1, 0.82, 0, 0.08) end
		if glow.SetBackdropBorderColor then pcall(glow.SetBackdropBorderColor, glow, 1, 0.82, 0, 0.95) end
		glow:EnableMouse(false)
	end
	local w, h = math.max(12, right - left + pad * 2), math.max(12, top - bottom + pad * 2)
	glow:ClearAllPoints()
	glow:SetSize(w, h)
	-- Prefer attaching to the target; fall back to screen coordinates.
	local placed
	if target.GetCenter then
		glow:SetPoint("CENTER", target, "CENTER", 0, 0)
		placed = true
	end
	if not placed then
		glow:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left - pad, bottom - pad)
	end
	glow:Show()
	if not callout then
		callout = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		ns.Compat.SetTextColor(callout, 1, 0.82, 0, 1)
	end
	callout:ClearAllPoints()
	callout:SetText("▼")
	callout:SetPoint("BOTTOM", glow, "TOP", 0, 2)
	callout:Show()
end

-- Real GetLeft/GetRight/etc. nil when the frame has no layout yet, or in the test
-- harness (those methods are stubs). Never treat a non-number as a coordinate.
local function edge(f, method)
	if not (f and f[method]) then return nil end
	local ok, v = pcall(f[method], f)
	return ok and num(v) or nil
end

-- Show the tour on screen, above the guide and the Settings panel.
-- The 1.11.0 code always did SetPoint("RIGHT", guide, "LEFT"). When the guide
-- sat on the left (or even only part-way across), the 380-wide tour was entirely
-- off the left edge. SetClampedToScreen does not re-anchor a frame that is
-- pointed at another frame, so "Show tutorial" looked like it did nothing
-- (IsShown was true; nothing was visible). Pick a side that fits, otherwise
-- centre on UIParent.
local function placePanel(f)
	if not f then return end
	f:ClearAllPoints()
	if f.SetFrameStrata then f:SetFrameStrata("FULLSCREEN_DIALOG") end
	if f.SetToplevel then pcall(f.SetToplevel, f, true) end
	if f.SetFrameLevel then pcall(f.SetFrameLevel, f, 200) end
	local pw = (f.GetWidth and num(f:GetWidth())) or PAGE_W
	local ph = (f.GetHeight and num(f:GetHeight())) or PAGE_H
	if not pw or pw <= 0 then pw = PAGE_W end
	if not ph or ph <= 0 then ph = PAGE_H end
	local sl, sr = edge(UIParent, "GetLeft"), edge(UIParent, "GetRight")
	local st, sb = edge(UIParent, "GetTop"), edge(UIParent, "GetBottom")
	local hasScreen = sl and sr and st and sb and (sr - sl) > pw + 8 and (st - sb) > ph + 8
	local guide = _G.QuestRouteFrame
	if hasScreen and guide and isShown(guide) then
		local gl, gr = edge(guide, "GetLeft"), edge(guide, "GetRight")
		local gt, gb = edge(guide, "GetTop"), edge(guide, "GetBottom")
		if gl and gr and gt and gb then
			local mid = (gt + gb) / 2
			-- Prefer the left of the guide when that side has a full panel's width.
			if (gl - 16 - pw) >= (sl + 4) then
				f:SetPoint("RIGHT", guide, "LEFT", -16, 0)
				return
			end
			if (gr + 16 + pw) <= (sr - 4) then
				f:SetPoint("LEFT", guide, "RIGHT", 16, 0)
				return
			end
			-- Not enough room on either side: centre in the remaining screen,
			-- still on UIParent so clamping can hold it.
		end
	end
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
end

local function markDone()
	local D = db()
	if D then D.tutorialDone = true end
end

local function hideAll()
	if frame then frame:Hide() end
	if prompt then prompt:Hide() end
	hideHighlight()
end

local function updatePage()
	if not frame then return end
	local list = activePages()
	local n = #list
	if not page or page < 1 then page = 1 end
	if page > n then page = n end
	local p = list[page]
	frame.title:SetText(p.title or "")
	frame.body:SetText(p.text or "")
	frame.counter:SetText(string.format("%d / %d", page, n))
	if frame.back then
		if page <= 1 then frame.back:Hide() else frame.back:Show() end
	end
	if frame.next then
		setBtnText(frame.next, page >= n and "Finish" or "Next")
		frame.next:Show()
	end
	if frame.skip then
		-- Skip is the "don't show again" way out on every page, including the last.
		frame.skip:Show()
	end
	local target = resolveTarget(p.target)
	placeHighlight(target)
end

local function buildFrame()
	if frame then return frame end
	frame = CreateFrame("Frame", "QuestRouteTutorialFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	frame:SetSize(PAGE_W, PAGE_H)
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	if frame.SetToplevel then pcall(frame.SetToplevel, frame, true) end
	if frame.SetFrameLevel then pcall(frame.SetFrameLevel, frame, 200) end
	if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
	if frame.SetMovable then frame:SetMovable(true) end
	if frame.EnableMouse then frame:EnableMouse(true) end
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not inCombat() and self.StartMoving then self:StartMoving() end
	end)
	frame:SetScript("OnDragStop", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
	end)
	applyBackdrop(frame)
	local r, g, b = inkHead()
	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	useFont(frame.title, "Head", GameFontNormal)
	frame.title:SetPoint("TOPLEFT", 16, -14)
	frame.title:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
	frame.title:SetJustifyH("LEFT")
	ns.Compat.SetTextColor(frame.title, r, g, b, 1)
	if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end

	frame.counter = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.counter, "Muted", GameFontDisableSmall)
	frame.counter:SetPoint("TOPRIGHT", -16, -16)
	frame.counter:SetJustifyH("RIGHT")

	-- Keep the title from running into the counter.
	frame.title:SetPoint("RIGHT", frame.counter, "LEFT", -8, 0)

	frame.body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	useFont(frame.body, "Small", GameFontHighlight)
	frame.body:SetPoint("TOPLEFT", 16, -40)
	frame.body:SetPoint("BOTTOMRIGHT", -16, 40)
	frame.body:SetJustifyH("LEFT")
	if frame.body.SetJustifyV then frame.body:SetJustifyV("TOP") end
	if frame.body.SetWordWrap then frame.body:SetWordWrap(true) end

	frame.skip = makeBtn(frame, "Skip tutorial", 100, function() Tut.Skip() end)
	frame.skip:SetPoint("BOTTOMLEFT", 12, 12)
	frame.back = makeBtn(frame, "Back", 50, function() Tut.Back() end)
	frame.next = makeBtn(frame, "Next", 60, function() Tut.Next() end)
	frame.next:SetPoint("BOTTOMRIGHT", -12, 12)
	frame.back:SetPoint("RIGHT", frame.next, "LEFT", -8, 0)

	frame:Hide()
	return frame
end

local function buildPrompt()
	if prompt then return prompt end
	prompt = CreateFrame("Frame", "QuestRouteTutorialPrompt", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	prompt:SetSize(360, 150)
	prompt:SetFrameStrata("FULLSCREEN_DIALOG")
	if prompt.SetToplevel then pcall(prompt.SetToplevel, prompt, true) end
	if prompt.SetFrameLevel then pcall(prompt.SetFrameLevel, prompt, 200) end
	if prompt.SetClampedToScreen then prompt:SetClampedToScreen(true) end
	if prompt.EnableMouse then prompt:EnableMouse(true) end
	applyBackdrop(prompt)
	local r, g, b = inkHead()
	prompt.title = prompt:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	useFont(prompt.title, "Head", GameFontNormal)
	prompt.title:SetPoint("TOPLEFT", 16, -14)
	prompt.title:SetPoint("RIGHT", -16, 0)
	prompt.title:SetJustifyH("LEFT")
	ns.Compat.SetTextColor(prompt.title, r, g, b, 1)
	prompt.title:SetText("A tour of QuestRoute")

	prompt.body = prompt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	useFont(prompt.body, "Small", GameFontHighlight)
	prompt.body:SetPoint("TOPLEFT", 16, -40)
	prompt.body:SetPoint("BOTTOMRIGHT", -16, 40)
	prompt.body:SetJustifyH("LEFT")
	if prompt.body.SetJustifyV then prompt.body:SetJustifyV("TOP") end
	if prompt.body.SetWordWrap then prompt.body:SetWordWrap(true) end
	prompt.body:SetText("QuestRoute now has a short tour of the guide window and its tools (the arrow, map lines, item button, and more). You can skip it and open it later with /qroute tutorial.")

	prompt.skip = makeBtn(prompt, "Skip", 60, function() Tut.Skip() end)
	prompt.skip:SetPoint("BOTTOMLEFT", 12, 12)
	prompt.start = makeBtn(prompt, "Start tour", 80, function() Tut.Start("upgrade") end)
	prompt.start:SetPoint("BOTTOMRIGHT", -12, 12)
	prompt:Hide()
	return prompt
end

function Tut.Pages() return PAGES end
function Tut.PageCount() return #PAGES end
function Tut.ActivePageCount() return #activePages() end
function Tut.Page() return page end
function Tut.Mode() return mode end
function Tut.IsShown() return frame and isShown(frame) or false end
function Tut.IsPromptShown() return prompt and isShown(prompt) or false end
function Tut.Pending() return pending and true or false end
function Tut.Deferred() return deferred and true or false end
function Tut.Done() return db() and db().tutorialDone == true or false end

function Tut.ApplySkin()
	if frame then
		applyBackdrop(frame)
		local r, g, b = inkHead()
		ns.Compat.SetTextColor(frame.title, r, g, b, 1)
		for _, b in ipairs({ frame.skip, frame.back, frame.next }) do
			ns.Compat.SetTextColor(b and b.label, r, g, b, 1)
			useFont(b and b.label, "Link", GameFontNormalSmall)
		end
		useFont(frame.title, "Head", GameFontNormal)
		useFont(frame.body, "Small", GameFontHighlight)
		useFont(frame.counter, "Muted", GameFontDisableSmall)
	end
	if prompt then
		applyBackdrop(prompt)
		local r, g, b = inkHead()
		ns.Compat.SetTextColor(prompt.title, r, g, b, 1)
		useFont(prompt.title, "Head", GameFontNormal)
		useFont(prompt.body, "Small", GameFontHighlight)
		for _, b in ipairs({ prompt.skip, prompt.start }) do
			ns.Compat.SetTextColor(b and b.label, r, g, b, 1)
		end
	end
end

-- kind is "fresh", "upgrade", or "replay". Replay does not clear tutorialDone.
-- pendingKind remembers whether a combat-deferred open was a first-run offer
-- or a user-requested replay; OnRegenEnabled must not send a replay through
-- MaybeOffer (that function no-ops once tutorialDone is set, so "Show tutorial"
-- during a fight would silently do nothing after combat).
function Tut.Start(kind, keepPage)
	if inCombat() then
		pending, pendingKind = true, kind or "replay"
		mode = kind or mode or "replay"
		if ns.Print then ns.Print("tutorial will open when you leave combat.") end
		return false
	end
	pending, deferred = false, false
	if prompt then prompt:Hide() end
	buildFrame()
	Tut.ApplySkin()
	if not keepPage then page = 1 end
	if not page or page < 1 then page = 1 end
	mode = kind or mode or "replay"
	placePanel(frame)
	frame:Show()
	updatePage()
	offeredThisLogin = true
	return true
end

function Tut.ShowPrompt()
	if inCombat() then
		pending, pendingKind, mode = true, "upgrade", "upgrade"
		return false
	end
	pending = false
	if frame then frame:Hide() end
	hideHighlight()
	buildPrompt()
	Tut.ApplySkin()
	placePanel(prompt)
	prompt:Show()
	offeredThisLogin = true
	mode = "upgrade"
	return true
end

function Tut.Skip()
	markDone()
	pending, deferred = false, false
	hideAll()
	return true
end

function Tut.Finish()
	return Tut.Skip()
end

function Tut.Next()
	if not Tut.IsShown() then return end
	if page >= #activePages() then return Tut.Finish() end
	page = page + 1
	updatePage()
end

function Tut.Back()
	if not Tut.IsShown() then return end
	if page <= 1 then return end
	page = page - 1
	updatePage()
end

function Tut.Hide()
	-- Temporary hide (combat); does not mark done.
	if frame then frame:Hide() end
	if prompt then prompt:Hide() end
	hideHighlight()
end

-- Called after login has settled, and on leaving combat, if a first-run or
-- upgrade offer is still outstanding.
function Tut.MaybeOffer()
	local D = db()
	if not D then return false end
	if D.tutorialDone == true then return false end
	if Tut.IsShown() or Tut.IsPromptShown() then return false end
	if inCombat() then
		pending = true
		pendingKind = pendingKind or (D.tutorialKind or "fresh")
		return false
	end
	local kind = D.tutorialKind or "fresh"
	if kind == "upgrade" then
		return Tut.ShowPrompt()
	end
	return Tut.Start("fresh")
end

function Tut.OnSettled()
	if offeredThisLogin and not pending then return end
	Tut.MaybeOffer()
end

function Tut.OnRegenDisabled()
	if Tut.IsShown() or Tut.IsPromptShown() then
		deferred = true
		Tut.Hide()
	end
end

function Tut.OnRegenEnabled()
	if inCombat() then return end
	if deferred then
		deferred = false
		if mode == "upgrade" and not (frame and page) then
			Tut.ShowPrompt()
		else
			Tut.Start(mode or "replay", true)
		end
		return
	end
	if pending then
		pending = false
		local kind = pendingKind or mode or "replay"
		pendingKind = nil
		if kind == "fresh" or kind == "upgrade" then
			Tut.MaybeOffer()
		else
			Tut.Start(kind, true)
		end
	end
end

-- /qroute tutorial reset — testers can watch first-run again without wiping other settings.
function Tut.ResetForOffer(kind)
	local D = db()
	if D then
		D.tutorialDone = nil
		D.tutorialKind = kind or "fresh"
	end
	offeredThisLogin, pending, pendingKind, deferred, page, mode = false, false, nil, false, nil, nil
	hideAll()
end

function Tut.ResetForTests()
	Tut.ResetForOffer("fresh")
	offeredThisLogin = false
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		pcall(Tut.OnRegenDisabled)
	elseif event == "PLAYER_REGEN_ENABLED" then
		pcall(Tut.OnRegenEnabled)
	end
end)
