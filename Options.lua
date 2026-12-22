-- QuestRoute: Options.lua
-- Settings panel (Esc > Options > AddOns > QuestRoute), also opened with /qroute config.
-- 1.12.0: the old two-column wall of checkboxes clipped the last row (including
-- "Show tutorial"). Settings are now split into tabbed sections with short labels,
-- tooltips for the long explanations, and a scroll area so nothing is clipped.
-- Changelog and Commands are Settings subcategories with section headers and spacing.
-- No UIDropDownMenu (taint). Every setting keeps its original saved-variable key.
local ADDON, ns = ...
local Options = {}
ns.Options = Options

local panel, category, changelogPanel, changelogCategory, commandsPanel, commandsCategory
local activeSection = "general"

-- { key, short label, tooltip, onChange }
-- Labels are short; the tooltip holds the long explanation (and the slash command).
local SECTIONS = {
	{
		id = "general",
		title = "General",
		blurb = "The guide window and overall look.",
		checks = {
			{ "shown", "Show guide window", "Remembered per character. Closing the window also hides the arrow and QuestRoute's pins." , function(v) ns.UI.SetShown(v) end },
			{ "compact", "Compact guide window", nil, function() ns.UI.Refresh(true) end },
			{ "minimapButton", "Minimap button", "Drag around the minimap. Left-click shows or hides the window; right-click opens a menu. /qroute minimapbtn", function(v) if ns.MinimapButton then ns.MinimapButton.SetShown(v) end end },
			{ "xpInfo", "Show XP and time per step", nil, function() ns.UI.Refresh(true) end },
			{ "questColors", "Colour quest names by difficulty", "Grey, green, yellow, orange and red, the same as the game's quest log. /qroute colors", function() ns.UI.Refresh(true) end },
			{ "textOutline", "Text outline", "A thin dark outline on guide-window text, in addition to the drop shadow, so it stays readable over bright terrain.", function() if ns.UI.ApplyTheme then ns.UI.ApplyTheme() else ns.UI.ApplyFonts(); ns.UI.Refresh(true) end end },
		},
	},
	{
		id = "map",
		title = "Map & Arrow",
		blurb = "Pins, route lines and the navigation arrow.",
		-- mapLines then minimapLines stay adjacent (tests and habit).
		checks = {
			{ "mapPins", "Step pins on the world map", nil, function() ns.Pins.Refresh() end },
			{ "mapLines", "Line through upcoming steps on the world map", nil, function() ns.Pins.Refresh() end },
			{ "minimapLines", "Route line on the minimap", "Stays inside the minimap, follows its size and shape, and stops short of pins. /qroute minilines", function() ns.Pins.Refresh() end },
			{ "minimapPins", "Step pins on the minimap", nil },
			{ "availablePins", "Unaccepted-quest pins", "Pins for pick-ups you can take on the current zone map. They never join the route until you are nearby or accept them. /qroute zonepins", function() ns.Pins.Refresh() end },
			{ "arrow.enabled", "Navigation arrow", "Hidden automatically while the guide window is closed.", function(v) ns.Arrow.SetEnabled(v) end },
			{ "corpseArrow", "Corpse arrow", "When you die, the arrow points back to your body instead of a quest. /qroute corpse", function() if ns.Data and ns.Data.ResetCorpseCache then ns.Data.ResetCorpseCache() end if ns.Arrow then ns.Arrow.Refresh() end end },
			{ "arrow.colors", "Colour the arrow by direction", "Green / yellow / red. Off = a single gold arrow." },
			{ "arrow.text", "Step name under the arrow" },
			{ "arrow.locked", "Lock the arrow (click-through)", nil, function(v) ns.Arrow.SetLocked(v) end },
		},
	},
	{
		id = "quests",
		title = "Quests & Routing",
		blurb = "What the guide suggests, and in what order. Includes the difficulty setting and suggested zone.",
		checks = {
			{ "acceptSteps", "Send me to quests to pick up", "Off: the route is only the quests in your log for this zone, in the shortest loop. On: the older route with pick-up steps, class quests first and batch order. /qroute accept", function() ns.ResetPlans() ns.RequestUpdate(0, true) end },
			{ "discover", "Find quests to pick up nearby", "Game offers and learned givers. /qroute nearby" },
			{ "track", "Track the current step", "Also super-tracks the quest with the built-in on-screen marker." },
			{ "zoneFilter", "Only show quests in this zone", "Uses the zone-level map, so caves and subzones count as the parent zone. /qroute zone" },
			{ "showDungeon", "Include dungeon and raid quests", "Off by default. Open-world turn-ins of a dungeon-flagged quest (for example a talk in town) still appear." },
			{ "showRed", "Include red (too hard) quests" },
			{ "hideLowValue", "Hide low-value steps", "Poor XP for the time. Turn-ins are never hidden." },
			{ "parkNoXP", "No-XP pick-ups last", "Holiday, reputation and repeatable quests that give no XP go to the bottom of the route instead of leading. Class quests are not affected. /qroute noxp", function() if ns.Legs then ns.Legs.Reset() end ns.RequestUpdate(0, true) end },
			{ "trips", "Next zone when this one is done", "With nothing left to do here, the guide leads with the zone that pays the most XP for the travel and work. /qroute trips", function() if ns.Trips then ns.Trips.Reset() end ns.RequestUpdate(0, true) end },
			{ "parkFar", "Long trips for little XP last", "Pick-ups whose objective and turn-in are a long way off for little XP go to the bottom of the route. Class quests are not affected. /qroute far", function() if ns.Legs then ns.Legs.Reset() end ns.RequestUpdate(0, true) end },
			{ "batch", "Objectives first, then turn-ins, then pick-ups", "Do every objective in your log, then turn everything in, then pick up the next quests, then repeat. Off turns each quest in as soon as it is done. /qroute batch", function() if ns.Legs then ns.Legs.Reset() end ns.RequestUpdate(0, true) end },
			{ "legs", "Guide-style legs", "Plan hub by hub: pick up everything at a quest hub, do the area's objectives in one loop, then turn in. The current step only changes when you make progress or leave the area. /qroute legs", function() if ns.Legs then ns.Legs.Reset() end ns.RequestUpdate(0, true) end },
			{ "hubFirst", "Finish town turn-ins first", "In a town or quest hub, every nearby turn-in and pick-up comes before field quests. /qroute hub", function() ns.RequestUpdate(0, true) end },
			{ "classFirst", "Class quests first", "Quests for your class lead the route when their next step is in your zone and you are the level for them. In a town they go first among the town's steps; never another class's quests. /qroute classfirst", function() ns.RequestUpdate(0, true) end },
			{ "objAll", "List every quest, not just tracked ones", "Applies when the objective tracker is set to QuestRoute. Off lists only quests on the game's watch list. /qroute objectives all|watched", function() ns.UI.Refresh(true) end },
			{ "selectFirst", "Selected quest first", "Selecting a quest in the quest log, the objective tracker, or Questie's tracker makes that quest the NOW step, even if it is in another zone. /qroute selectfirst", function() ns.RequestUpdate(0, true) end },
		},
	},
	{
		id = "plates",
		title = "Nameplates & Tooltips",
		blurb = "Icons on mobs you still need, and tooltip lines.",
		checks = {
			{ "tooltips", "Needed-for tooltip lines", "\"Needed for\" lines on mob and item tooltips." },
			{ "nameplates", "Quest icons on nameplates", "Off inside instances.", function() ns.Tips.RefreshPlates() end },
			{ "plateCounts", "Nameplate counts (3/7)", nil, function() ns.Tips.RefreshPlates() end },
		},
	},
	{
		id = "auto",
		title = "Automation",
		blurb = "Auto-accept, auto-turn-in, and the item / hearth button.",
		checks = {
			{ "autoAccept", "Auto-accept quests", "Hold the bypass key while talking to an NPC to skip it." },
			{ "autoTurnIn", "Auto-turn-in quests", "Never picks a reward when there is a choice, and never pays gold." },
			{ "itemButton", "Item / hearth button on NOW", "Shown next to the current step when it needs a quest item or your hearthstone. Click to use it. Key bind: Key Bindings > AddOns > QuestRoute (QuestRoute: use step item). /qroute itembutton", function() ns.Item.Update() end },
		},
	},
	{
		id = "advanced",
		title = "Advanced",
		blurb = "Built-in data, learning locations, and travel suggestions.",
		checks = {
			{ "useQuestDB", "Use built-in quest data (levels, class/race, dungeon flags)", "Levels, class/race filters and dungeon flags. Does not supply locations. Locations come only from the game's map markers and from what you've learned in game. /qroute data" },
			{ "learn", "Learn quest locations as I play", "Account-wide. /qroute learn export to share." },
			{ "travel", "Suggest flight paths and hearthstone", "Uses flight masters you have visited and your hearthstone cooldown." },
		},
	},
}

local function getOpt(path)
	if path == "shown" and ns.UI and ns.UI.GuideOpen then return ns.UI.GuideOpen() end
	local a, b = path:match("^(%w+)%.(%w+)$")
	if a then return QuestRouteDB[a] and QuestRouteDB[a][b] end
	return QuestRouteDB[path]
end
local function setOpt(path, v)
	if path == "shown" then
		if ns.UI and ns.UI.SetShown then ns.UI.SetShown(v) end
		return
	end
	local a, b = path:match("^(%w+)%.(%w+)$")
	if a then QuestRouteDB[a] = QuestRouteDB[a] or {}; QuestRouteDB[a][b] = v else QuestRouteDB[path] = v end
end
Options.Get, Options.Set = getOpt, setOpt

function Options.Sections()
	return SECTIONS
end

function Options.SectionById(id)
	for _, s in ipairs(SECTIONS) do
		if s.id == id then return s end
	end
	return SECTIONS[1]
end

local function registerAddonCategory(frame, name, parentCategory)
	frame.name = name
	if parentCategory then
		frame.parent = "QuestRoute"
	end
	if Settings and Settings.RegisterCanvasLayoutCategory then
		if parentCategory and Settings.RegisterCanvasLayoutSubcategory then
			local ok, cat = pcall(Settings.RegisterCanvasLayoutSubcategory, parentCategory, frame, name)
			if ok and cat then return cat end
		else
			local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, frame, name)
			if ok and cat then
				if Settings.RegisterAddOnCategory then pcall(Settings.RegisterAddOnCategory, cat) end
				return cat
			end
		end
	end
	if InterfaceOptions_AddCategory then
		pcall(InterfaceOptions_AddCategory, frame)
	end
	return nil
end

-- Background of a page opened outside Blizzard's settings window.
local function paintBg(p)
	if not (p and p.bg) then return end
	local m = ns.UI.MODERN.bg
	if ns.Skin.On() then ns.Compat.SetColorTexture(p.bg, m[1], m[2], m[3], 0.97) else ns.Compat.SetColorTexture(p.bg, 0, 0, 0, 0.92) end
end

local function showStandalone(p, w, h)
	p:SetParent(UIParent)
	p:ClearAllPoints()
	p:SetPoint("CENTER")
	p:SetSize(w or 700, h or 520)
	p:SetFrameStrata("DIALOG")
	if not p.bg then
		p.bg = p:CreateTexture(nil, "BACKGROUND")
		p.bg:SetAllPoints()
		ns.Compat.SetColorTexture(p.bg, 0, 0, 0, 0.92)
		local close = CreateFrame("Button", nil, p, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT")
		ns.Skin.Close(close)
	end
	paintBg(p)
	for _, other in ipairs({ panel, changelogPanel, commandsPanel }) do
		if other and other ~= p then other:Hide() end
	end
	p:Show()
end

-- "relaxed|normal" would show as a line break: | starts a code in WoW text. || is a plain |.
local function plainPipes(text) return (tostring(text or ""):gsub("|", "||")) end

local PAD, GUTTER, COL_GAP, ROW_GAP = 16, 24, 16, 8
local CHECK_SIZE, LABEL_GAP, MIN_COL, FALLBACK_W = 26, 4, 120, 660
local SECTION_GAP = 14

local function frameWidth(f, fallback)
	local w = f and f.GetWidth and f:GetWidth()
	if type(w) ~= "number" or w < 200 then return fallback or FALLBACK_W end
	return w
end

local function checkWidth(cb)
	local w = cb and cb.GetWidth and cb:GetWidth()
	if type(w) == "number" and w >= 16 and w <= 40 then return w end
	return CHECK_SIZE
end

local function fontSize(fs)
	if fs and fs.GetFont then
		local ok, _, size = pcall(fs.GetFont, fs)
		if ok and type(size) == "number" and size > 0 then return size end
	end
	return 12
end

local function stringHeight(fs, width)
	if not fs then return 14 end
	if width and width > 0 and fs.SetWidth then fs:SetWidth(width) end
	if fs.GetStringHeight then
		local ok, h = pcall(fs.GetStringHeight, fs)
		if ok and type(h) == "number" and h > 0 then return h end
	end
	local text = ""
	if fs.GetText then
		local ok, s = pcall(fs.GetText, fs)
		if ok and type(s) == "string" then text = s end
	end
	local fh = fontSize(fs) + 2
	local w = width
	if not w or w <= 0 then
		w = (fs.GetWidth and fs:GetWidth()) or 0
	end
	if not w or w <= 0 then
		local lines = 1
		for _ in text:gmatch("\n") do lines = lines + 1 end
		return math.max(fh, lines * fh)
	end
	local charW = math.max(5, fh * 0.5)
	local cols = math.max(1, math.floor(w / charW))
	local lines = 0
	for line in (text .. "\n"):gmatch("(.-)\n") do
		lines = lines + math.max(1, math.ceil(#line / cols))
	end
	if text == "" then lines = 1 end
	return math.max(fh, lines * fh)
end

local function wheelScroll(self, delta)
	local cur, range = 0, 0
	if self.GetVerticalScroll then
		local ok, v = pcall(self.GetVerticalScroll, self)
		if ok and type(v) == "number" then cur = v end
	end
	if self.GetVerticalScrollRange then
		local ok, v = pcall(self.GetVerticalScrollRange, self)
		if ok and type(v) == "number" then range = v end
	end
	local dest = cur - delta * 28
	if dest < 0 then dest = 0 end
	if dest > range then dest = range end
	if self.SetVerticalScroll then self:SetVerticalScroll(dest) end
end

local function hookButton(b)
	if not b then return b end
	if b.EnableMouse then b:EnableMouse(true) end
	if b.RegisterForClicks then pcall(b.RegisterForClicks, b, "LeftButtonUp") end
	return b
end

---------------------------------------------------------------------------
-- Changelog / Commands: section headers, spacing, a scroll that does not clip.
---------------------------------------------------------------------------
local function layoutTextPanel(p)
	if not p or not p.scroll then return end
	local w = frameWidth(p, FALLBACK_W)
	local inner = math.max(120, w - PAD - GUTTER)
	local function fit(fs)
		if not fs then return end
		if fs.SetWidth then fs:SetWidth(inner) end
		if fs.SetWordWrap then fs:SetWordWrap(true) end
		if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
	end
	fit(p.title); fit(p.author); fit(p.sub); fit(p.body)
	if p.content and p.content.SetWidth then p.content:SetWidth(inner) end
	local header = PAD + stringHeight(p.title, inner) + 2 + stringHeight(p.author, inner) + 2 + stringHeight(p.sub, inner) + 8
	if p.scroll.SetPoint then
		if p.scroll.ClearAllPoints then p.scroll:ClearAllPoints() end
		p.scroll:SetPoint("TOPLEFT", PAD, -header)
		p.scroll:SetPoint("BOTTOMRIGHT", -GUTTER, PAD)
	end
	local y = 0
	if p.blocks then
		for _, blk in ipairs(p.blocks) do
			fit(blk)
			if blk.ClearAllPoints then blk:ClearAllPoints() end
			blk:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
			local gap = blk._gapAfter or 6
			y = y + stringHeight(blk, inner) + gap
		end
	end
	-- Hidden / compatibility body: full plain text, wrapped to the same width.
	if p.body then
		fit(p.body)
		if p.body.ClearAllPoints then p.body:ClearAllPoints() end
		if p.blocks and #p.blocks > 0 then
			-- Keep the full text for tests and / search, but off the visible flow.
			p.body:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y - 8)
			if p.body.SetAlpha then p.body:SetAlpha(0) end
			if p.body.SetText then p.body:SetText((p.getText and p.getText()) or "") end
			y = y + 4
		else
			p.body:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, 0)
			if p.body.SetAlpha then p.body:SetAlpha(1) end
			local h = stringHeight(p.body, inner)
			if h < 40 and p.getText then
				local text = p.getText() or ""
				local lines = 1
				for _ in text:gmatch("\n") do lines = lines + 1 end
				h = math.max(h, lines * 16)
			end
			y = h
		end
	end
	if p.content and p.content.SetHeight then p.content:SetHeight(math.max(80, y + 16)) end
	p._layout = { width = w, inner = inner, contentH = y + 16 }
end

local function styleHeader(fs)
	if fs.SetFontObject then pcall(fs.SetFontObject, fs, GameFontNormal) end
	ns.Compat.SetTextColor(fs, 1, 0.82, 0, 1)
	if fs.SetJustifyV then fs:SetJustifyV("TOP") end
	if fs.SetWordWrap then fs:SetWordWrap(true) end
end

local function styleBody(fs)
	if fs.SetFontObject then pcall(fs.SetFontObject, fs, GameFontHighlightSmall) end
	if fs.SetJustifyV then fs:SetJustifyV("TOP") end
	if fs.SetWordWrap then fs:SetWordWrap(true) end
	if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
end

local function clearBlocks(p)
	if not p or not p.blocks then return end
	for _, blk in ipairs(p.blocks) do
		if blk.SetText then blk:SetText("") end
		if blk.Hide then blk:Hide() end
	end
	p.blocks = {}
end

local function addBlock(p, style, text, gapAfter)
	local fs = p.content:CreateFontString(nil, "ARTWORK", style == "header" and "GameFontNormal" or "GameFontHighlightSmall")
	if style == "header" then styleHeader(fs) else styleBody(fs) end
	fs:SetText(plainPipes(text))
	fs._gapAfter = gapAfter or (style == "header" and 6 or 8)
	p.blocks = p.blocks or {}
	p.blocks[#p.blocks + 1] = fs
	return fs
end

local function fillChangelogBlocks(p)
	clearBlocks(p)
	local releases = ns.Changelog and ns.Changelog.releases
	if type(releases) ~= "table" then return end
	for i, rel in ipairs(releases) do
		local head = "QuestRoute " .. (rel.version or "?")
		if rel.date and rel.date ~= "" then head = head .. "  —  " .. rel.date end
		addBlock(p, "header", head, 6)
		for ni, note in ipairs(rel.notes or {}) do
			local last = (ni == #(rel.notes or {}))
			addBlock(p, "body", "•  " .. note, last and 16 or 8)
		end
	end
end

local function fillCommandsBlocks(p)
	clearBlocks(p)
	local C = ns.Commands
	if not (C and C.GROUPS and C.list) then return end
	addBlock(p, "body", "Slash commands: /qroute or /qr. Type /qroute help to print this list in chat.", 14)
	local by = {}
	for _, name in ipairs(C.GROUPS) do by[name] = {} end
	for _, e in ipairs(C.list) do
		local g = e.group or "Misc"
		by[g] = by[g] or {}
		by[g][#by[g] + 1] = e
	end
	for _, name in ipairs(C.GROUPS) do
		addBlock(p, "header", name, 6)
		local list = by[name] or {}
		for i, e in ipairs(list) do
			local line = (e.usage or ("/qroute " .. e.id)) .. "  —  " .. (e.desc or "")
			local last = (i == #list)
			addBlock(p, "body", line, last and 16 or 6)
		end
	end
end

local function buildTextPanel(spec, parent)
	local p = CreateFrame("Frame", spec.frameName, UIParent)
	p:Hide()
	p.getText = spec.getText
	p.fillBlocks = spec.fillBlocks
	local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetPoint("RIGHT", p, "RIGHT", -16, 0)
	title:SetJustifyH("LEFT")
	if title.SetWordWrap then title:SetWordWrap(true) end
	title:SetText(spec.title)
	p.title = title

	local author = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	author:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
	author:SetPoint("RIGHT", p, "RIGHT", -16, 0)
	author:SetJustifyH("LEFT")
	if author.SetWordWrap then author:SetWordWrap(true) end
	if ns.Changelog and ns.Changelog.ApplyCredit then
		ns.Changelog.ApplyCredit(author)
	else
		author:SetText("by Raxxiety  twitch.tv/raxxiety")
	end
	p.author = author

	local sub = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", author, "BOTTOMLEFT", 0, -2)
	sub:SetPoint("RIGHT", p, "RIGHT", -16, 0)
	sub:SetJustifyH("LEFT")
	if sub.SetWordWrap then sub:SetWordWrap(true) end
	sub:SetText(spec.subtitle or "")
	p.sub = sub

	local scroll = CreateFrame("ScrollFrame", spec.scrollName, p)
	scroll:SetPoint("TOPLEFT", 16, -72)
	scroll:SetPoint("BOTTOMRIGHT", -24, 16)
	scroll:EnableMouseWheel(true)
	p.scroll = scroll

	local content = CreateFrame("Frame", spec.contentName, scroll)
	content:SetSize(620, 100)
	if scroll.SetScrollChild then scroll:SetScrollChild(content) end
	p.content = content

	local body = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	body:SetPoint("TOPLEFT", 0, 0)
	body:SetJustifyH("LEFT")
	if body.SetJustifyV then body:SetJustifyV("TOP") end
	if body.SetWordWrap then body:SetWordWrap(true) end
	body:SetText((spec.getText and spec.getText()) or "")
	p.body = body
	p.blocks = {}

	scroll:SetScript("OnMouseWheel", wheelScroll)
	p:SetScript("OnShow", function()
		if p.author and ns.Changelog and ns.Changelog.ApplyCredit then
			ns.Changelog.ApplyCredit(p.author)
		end
		if p.body and p.getText then p.body:SetText(p.getText() or "") end
		if p.fillBlocks then p.fillBlocks(p) end
		ns.Skin.Texts(p)
		layoutTextPanel(p)
	end)
	p:SetScript("OnSizeChanged", function() layoutTextPanel(p) end)
	if p.fillBlocks then p.fillBlocks(p) end
	ns.Skin.Window(p)
	layoutTextPanel(p)
	p.category = registerAddonCategory(p, spec.name, parent)
	return p
end

local function buildChangelog(parent)
	if changelogPanel then return changelogPanel end
	changelogPanel = buildTextPanel({
		name = "Changelog",
		frameName = "QuestRouteChangelogPanel",
		scrollName = "QuestRouteChangelogScroll",
		contentName = "QuestRouteChangelogContent",
		title = "QuestRoute changelog",
		subtitle = "Newest first. /qroute changelog  ·  /qroute commands  ·  /qroute config",
		getText = function() return (ns.Changelog and ns.Changelog.Text and ns.Changelog.Text()) or "" end,
		fillBlocks = fillChangelogBlocks,
	}, parent)
	changelogCategory = changelogPanel.category
	return changelogPanel
end

local function buildCommands(parent)
	if commandsPanel then return commandsPanel end
	commandsPanel = buildTextPanel({
		name = "Commands",
		frameName = "QuestRouteCommandsPanel",
		scrollName = "QuestRouteCommandsScroll",
		contentName = "QuestRouteCommandsContent",
		title = "QuestRoute commands",
		subtitle = "/qroute or /qr. /qroute help prints this list in chat.  ·  /qroute config",
		getText = function() return (ns.Commands and ns.Commands.Text and ns.Commands.Text()) or "" end,
		fillBlocks = fillCommandsBlocks,
	}, parent)
	commandsCategory = commandsPanel.category
	return commandsPanel
end

---------------------------------------------------------------------------
-- Main options: tabbed sections, header actions, scrolling content.
---------------------------------------------------------------------------
local function prepareLabel(lab, width)
	if not lab then return end
	if lab.SetWidth then lab:SetWidth(width) end
	if lab.SetWordWrap then lab:SetWordWrap(true) end
	if lab.SetJustifyH then lab:SetJustifyH("LEFT") end
	if lab.SetJustifyV then lab:SetJustifyV("TOP") end
	if lab.SetNonSpaceWrap then lab:SetNonSpaceWrap(true) end
end

local function difficultyText()
	local info = ns.Zones and ns.Zones.Info and ns.Zones.Info()
	return "Difficulty: " .. ((info and info.label) or "Relaxed")
end

local function refreshHeaderButtons()
	if not panel then return end
	if panel.difficultyBtn and panel.difficultyBtn._label then
		panel.difficultyBtn._label:SetText(difficultyText())
	end
end

local function showSection(id)
	if not panel then return end
	if not Options.SectionById(id) then id = "general" end
	activeSection = id
	if panel.tabButtons then
		for _, b in ipairs(panel.tabButtons) do
			local on = b._section == id
			ns.Skin.Choice(b, on)
			b._active = on
		end
	end
	if panel.scroll and panel.scroll.SetVerticalScroll then
		pcall(panel.scroll.SetVerticalScroll, panel.scroll, 0)
	end
	Options.Layout()
end
Options.ShowSection = showSection
function Options.ActiveSection() return activeSection end

local function layoutOptions(p)
	if not p or not p.scroll or not p.content then return end
	local w = frameWidth(p, FALLBACK_W)
	local headerW = math.max(120, w - PAD - GUTTER)
	if p.title and p.title.SetWidth then p.title:SetWidth(headerW) end
	if p.author and p.author.SetWidth then p.author:SetWidth(headerW) end
	if p.sub and p.sub.SetWidth then p.sub:SetWidth(headerW) end
	local header = PAD + stringHeight(p.title, headerW) + 2 + stringHeight(p.author, headerW) + 2 + stringHeight(p.sub, headerW) + 6
	-- Header actions (Show tutorial + Difficulty) sit under the subtitle, always visible.
	local actionH = 0
	if p.tutorialBtn or p.difficultyBtn then
		actionH = 22
		if p.tutorialBtn then
			if p.tutorialBtn.ClearAllPoints then p.tutorialBtn:ClearAllPoints() end
			p.tutorialBtn:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -header)
		end
		if p.difficultyBtn then
			if p.difficultyBtn.ClearAllPoints then p.difficultyBtn:ClearAllPoints() end
			if p.tutorialBtn then
				p.difficultyBtn:SetPoint("LEFT", p.tutorialBtn, "RIGHT", 16, 0)
			else
				p.difficultyBtn:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -header)
			end
		end
		header = header + actionH + 4
	end
	-- Tab row.
	local tabH = 0
	if p.tabButtons and #p.tabButtons > 0 then
		tabH = 20
		local x = PAD
		for _, b in ipairs(p.tabButtons) do
			if b.ClearAllPoints then b:ClearAllPoints() end
			b:SetPoint("TOPLEFT", p, "TOPLEFT", x, -header)
			local tw = 70
			if b._label and b._label.GetStringWidth then
				local ok, sw = pcall(b._label.GetStringWidth, b._label)
				if ok and type(sw) == "number" then tw = math.max(50, math.min(140, sw + 12)) end
			end
			if b.SetWidth then b:SetWidth(tw) end
			if b.SetHeight then b:SetHeight(tabH) end
			x = x + tw + 4
		end
		header = header + tabH + 6
	end
	if p.scroll.ClearAllPoints then p.scroll:ClearAllPoints() end
	p.scroll:SetPoint("TOPLEFT", PAD, -header)
	p.scroll:SetPoint("BOTTOMRIGHT", -GUTTER, PAD)

	local contentW = math.max(120, w - PAD - GUTTER)
	if p.content.SetWidth then p.content:SetWidth(contentW) end
	local twoCol = contentW >= 420
	local colW = twoCol and math.floor((contentW - COL_GAP) / 2) or contentW
	local leftX, rightX = 0, twoCol and (colW + COL_GAP) or 0
	local labW = math.max(40, colW - CHECK_SIZE - LABEL_GAP)

	-- Hide every checkbox, then place the active section (and its header / blurb).
	for _, cb in ipairs(p.checks or {}) do
		if cb.Hide then cb:Hide() end
		cb._layout = nil
	end
	local sec = Options.SectionById(activeSection)
	local y = 0
	if p.sectionTitle then
		p.sectionTitle:SetText((sec and sec.title) or "")
		if p.sectionTitle.ClearAllPoints then p.sectionTitle:ClearAllPoints() end
		p.sectionTitle:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
		if p.sectionTitle.SetWidth then p.sectionTitle:SetWidth(contentW) end
		if p.sectionTitle.SetWordWrap then p.sectionTitle:SetWordWrap(true) end
		y = y + stringHeight(p.sectionTitle, contentW) + 2
	end
	if p.sectionBlurb then
		p.sectionBlurb:SetText((sec and sec.blurb) or "")
		if p.sectionBlurb.ClearAllPoints then p.sectionBlurb:ClearAllPoints() end
		p.sectionBlurb:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
		if p.sectionBlurb.SetWidth then p.sectionBlurb:SetWidth(contentW) end
		if p.sectionBlurb.SetWordWrap then p.sectionBlurb:SetWordWrap(true) end
		y = y + stringHeight(p.sectionBlurb, contentW) + 8
	end
	-- Suggested-zone line on the Quests tab.
	if p.suggestNote then
		local show = (activeSection == "quests")
		if show and ns.Zones and ns.Zones.Line then
			local line = ns.Zones.Line()
			p.suggestNote:SetText(line ~= "" and (line .. "  (/qroute difficulty relaxed||normal||challenging)") or "Suggested zone depends on your level, faction and difficulty.")
		else
			p.suggestNote:SetText("")
		end
		if p.suggestNote.ClearAllPoints then p.suggestNote:ClearAllPoints() end
		if show then
			p.suggestNote:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
			if p.suggestNote.SetWidth then p.suggestNote:SetWidth(contentW) end
			if p.suggestNote.SetWordWrap then p.suggestNote:SetWordWrap(true) end
			if p.suggestNote.Show then p.suggestNote:Show() end
			y = y + stringHeight(p.suggestNote, contentW) + 8
		elseif p.suggestNote.Hide then
			p.suggestNote:Hide()
		end
	end
	if p.skippedBtn then
		local show = (activeSection == "quests")
		local n = (ns.Steps and ns.Steps.NumSkipped and ns.Steps.NumSkipped()) or 0
		if p.skippedBtn._label and p.skippedBtn._label.SetText then
			p.skippedBtn._label:SetText(n > 0 and string.format("Skipped quests (%d)...", n) or "Skipped quests...")
		end
		if p.skippedBtn.ClearAllPoints then p.skippedBtn:ClearAllPoints() end
		if show then
			p.skippedBtn:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
			if p.skippedBtn.Show then p.skippedBtn:Show() end
			y = y + 22
		elseif p.skippedBtn.Hide then
			p.skippedBtn:Hide()
		end
	end
	if p.objTrackerLabel then
		local show = (activeSection == "quests")
		local widgets = { p.objTrackerLabel, p.objTrackerQuestRoute, p.objTrackerBlizzard }
		if show then
			if p.objTrackerLabel.ClearAllPoints then p.objTrackerLabel:ClearAllPoints() end
			p.objTrackerLabel:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
			if p.objTrackerLabel.Show then p.objTrackerLabel:Show() end
			local x = 130
			if p.objTrackerLabel.GetStringWidth then
				local ok, sw = pcall(p.objTrackerLabel.GetStringWidth, p.objTrackerLabel)
				if ok and type(sw) == "number" then x = math.max(120, sw + 10) end
			end
			if p.objTrackerQuestRoute then
				if p.objTrackerQuestRoute.ClearAllPoints then p.objTrackerQuestRoute:ClearAllPoints() end
				p.objTrackerQuestRoute:SetPoint("TOPLEFT", p.content, "TOPLEFT", x, -y + 2)
				if p.objTrackerQuestRoute.Show then p.objTrackerQuestRoute:Show() end
			end
			if p.objTrackerBlizzard then
				if p.objTrackerBlizzard.ClearAllPoints then p.objTrackerBlizzard:ClearAllPoints() end
				p.objTrackerBlizzard:SetPoint("TOPLEFT", p.content, "TOPLEFT", x + 110, -y + 2)
				if p.objTrackerBlizzard.Show then p.objTrackerBlizzard:Show() end
			end
			if Options.RefreshObjTracker then Options.RefreshObjTracker() end
			y = y + 24
		else
			for _, w in ipairs(widgets) do
				if w and w.Hide then w:Hide() end
			end
		end
	end

	if p.styleChips then
		local show = (activeSection == "general")
		p.styleLabel:SetShown(show)
		if show then
			p.styleLabel:ClearAllPoints()
			p.styleLabel:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -(y + 4))
			local x0 = 200
			local x = x0
			for _, b in ipairs(p.styleChips) do
				local bw = 60
				local ok, sw = pcall(b._label.GetStringWidth, b._label)
				if ok and type(sw) == "number" and sw > 0 then bw = math.floor(sw + 18) end
				if x > x0 and x + bw > contentW then x = x0; y = y + 26 end
				b:SetSize(bw, 22)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", p.content, "TOPLEFT", x, -y)
				x = x + bw + 4
			end
			y = y + 32
		end
		for _, b in ipairs(p.styleChips) do b:SetShown(show) end
	end

	if p.opacitySlider or p.fontSlider then
		local show = (activeSection == "general")
		local function placeSlider(sl, label, ty)
			if not sl then return ty end
			if sl.ClearAllPoints then sl:ClearAllPoints() end
			if sl._label and sl._label.ClearAllPoints then sl._label:ClearAllPoints() end
			if sl._readout and sl._readout.ClearAllPoints then sl._readout:ClearAllPoints() end
			if show then
				if sl._label then
					sl._label:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -ty)
					if sl._label.Show then sl._label:Show() end
				end
				sl:SetPoint("TOPLEFT", p.content, "TOPLEFT", 200, -ty)
				if sl.SetWidth then sl:SetWidth(math.min(220, math.max(120, (p.content.GetWidth and p.content:GetWidth() or contentW) - 280))) end
				if sl.Show then sl:Show() end
				if sl._readout then
					sl._readout:SetPoint("LEFT", sl, "RIGHT", 8, 0)
					if sl._readout.Show then sl._readout:Show() end
				end
				if sl._sync then sl._sync() end
				return ty + 22
			else
				if sl.Hide then sl:Hide() end
				if sl._label and sl._label.Hide then sl._label:Hide() end
				if sl._readout and sl._readout.Hide then sl._readout:Hide() end
				return ty
			end
		end
		y = placeSlider(p.opacitySlider, "opacity", y)
		y = placeSlider(p.fontSlider, "font", y)
		if show then y = y + 6 end
	end

	local list = (sec and sec._checks) or {}
	local left, right = {}, {}
	if twoCol then
		local mid = math.ceil(#list / 2)
		for i, cb in ipairs(list) do
			if i <= mid then left[#left + 1] = cb else right[#right + 1] = cb end
		end
	else
		for _, cb in ipairs(list) do left[#left + 1] = cb end
	end
	p.leftChecks, p.rightChecks = left, right
	p.visibleChecks = list

	local function placeOne(cb, x, py)
		if not cb then return 0 end
		if cb.Show then cb:Show() end
		if cb.ClearAllPoints then cb:ClearAllPoints() end
		cb:SetPoint("TOPLEFT", p.content, "TOPLEFT", x, -py)
		if cb.SetSize then cb:SetSize(CHECK_SIZE, CHECK_SIZE) end
		local cw = checkWidth(cb)
		local lab = cb._label or rawget(cb, "Text") or rawget(cb, "text")
		prepareLabel(lab, labW)
		if lab then
			if lab.ClearAllPoints then lab:ClearAllPoints() end
			lab:SetPoint("TOPLEFT", cb, "TOPRIGHT", LABEL_GAP, -2)
		end
		local rowH = math.max(cw, stringHeight(lab, labW) + 4)
		cb._layout = { x = x, y = -py, colW = colW, labelW = labW, rowH = rowH, checkW = cw }
		return rowH
	end

	local rows = math.max(#left, #right)
	local startY = y
	for i = 1, rows do
		local hL = left[i] and placeOne(left[i], leftX, y) or 0
		local hR = right[i] and placeOne(right[i], rightX, y) or 0
		local rowH = math.max(hL, hR, CHECK_SIZE)
		if left[i] and left[i]._layout then left[i]._layout.rowH = rowH end
		if right[i] and right[i]._layout then right[i]._layout.rowH = rowH end
		y = y + rowH + ROW_GAP
	end

	-- Footer help + credits, inside the scroll so they are never clipped.
	local function placeText(fs, x, ty, width)
		if not fs then return 0 end
		if fs.ClearAllPoints then fs:ClearAllPoints() end
		fs:SetPoint("TOPLEFT", p.content, "TOPLEFT", x, -ty)
		if fs.SetWidth then fs:SetWidth(width) end
		if fs.SetWordWrap then fs:SetWordWrap(true) end
		if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
		if fs.SetJustifyV then fs:SetJustifyV("TOP") end
		if fs.Show then fs:Show() end
		local h = stringHeight(fs, width)
		fs._layout = { x = x, y = -ty, width = width, height = h }
		return h
	end
	y = y + 6
	local noteH = placeText(p.note, leftX, y, twoCol and colW or contentW)
	local extraH = twoCol and placeText(p.extra, rightX, y, colW) or 0
	if not twoCol and p.extra then
		y = y + noteH + 6
		extraH = placeText(p.extra, 0, y, contentW)
		noteH = 0
	end
	y = y + math.max(noteH, extraH, 14) + 10
	local credH = placeText(p.credits, 0, y, contentW)
	local contentH = math.max(80, y + credH + 8)
	if p.content.SetHeight then p.content:SetHeight(contentH) end
	p._layout = {
		width = w, inner = headerW, contentW = contentW, colW = colW,
		leftX = leftX, rightX = rightX, labelW = labW, header = header, contentH = contentH,
		twoCol = twoCol, section = activeSection,
	}
end

local function makeHeaderButton(parent, width, text, tooltip, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	hookButton(b)
	if b.SetSize then b:SetSize(width, 20) end
	local label = rawget(b, "Text") or rawget(b, "text") or b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	b.Text, b._label = label, label
	if label.SetText then label:SetText(text) end
	if label.SetPoint and not rawget(b, "Text") then label:SetPoint("CENTER") end
	b:SetScript("OnClick", onClick)
	if tooltip then
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(plainPipes(tooltip), 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	return b
end

local function openTutorial()
	local Tut = ns.Tutorial
	if not (Tut and Tut.Start) then
		if ns.Print then ns.Print("tutorial is not loaded; try a full game restart (not /reload) if you just installed a new version.") end
		return
	end
	local ok, err = pcall(Tut.Start, "replay")
	if not ok and ns.Print then
		ns.Print("couldn't open the tutorial: " .. tostring(err))
	end
end
Options.OpenTutorial = openTutorial

local function build()
	-- A previous attempt that failed mid-way leaves a frame without checkboxes.
	if panel and rawget(panel, "checks") then return panel end
	panel = CreateFrame("Frame", "QuestRouteOptionsPanel", UIParent)
	panel:Hide()
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	title:SetJustifyH("LEFT")
	if title.SetWordWrap then title:SetWordWrap(true) end
	title:SetText("QuestRoute")
	panel.title = title
	local author = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	author:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
	author:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	author:SetJustifyH("LEFT")
	if author.SetWordWrap then author:SetWordWrap(true) end
	if ns.Changelog and ns.Changelog.ApplyCredit then
		ns.Changelog.ApplyCredit(author)
	else
		author:SetText("by Raxxiety  twitch.tv/raxxiety")
	end
	panel.author = author
	local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", author, "BOTTOMLEFT", 0, -2)
	sub:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	sub:SetJustifyH("LEFT")
	if sub.SetWordWrap then sub:SetWordWrap(true) end
	sub:SetText("Live route from your quest log. Slash: /qroute help")
	panel.sub = sub

	-- Always-visible header actions: never in the scrolled list, so they cannot clip.
	local tut = makeHeaderButton(panel, 130, "Show tutorial", "Replay the first-run tour of the guide window and its tools. /qroute tutorial", openTutorial)
	panel.tutorialBtn = tut

	local diff = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	hookButton(diff)
	diff:SetSize(180, 20)
	local diffLabel = rawget(diff, "Text") or rawget(diff, "text") or diff:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	diff.Text, diff._label = diffLabel, diffLabel
	if diffLabel.SetText then diffLabel:SetText(difficultyText()) end
	if diffLabel.SetPoint and not rawget(diff, "Text") then diffLabel:SetPoint("CENTER") end
	diff:SetScript("OnShow", function() refreshHeaderButtons() end)
	diff:SetScript("OnClick", function()
		if ns.Zones and ns.Zones.Cycle then ns.Zones.Cycle() end
		refreshHeaderButtons()
		ns.RequestUpdate(0, true)
		if ns.UI and ns.UI.Refresh then ns.UI.Refresh(true) end
		Options.Layout()
	end)
	diff:SetScript("OnEnter", function(self)
		local info = ns.Zones and ns.Zones.Info and ns.Zones.Info()
		local tip = (info and info.desc) or ""
		tip = tip .. " Click to cycle Relaxed, Normal and Challenging. /qroute difficulty relaxed|normal|challenging"
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(plainPipes(tip), 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	diff:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.difficultyBtn = diff

	-- Tabs (plain buttons, no UIDropDownMenu).
	panel.tabButtons = {}
	for _, sec in ipairs(SECTIONS) do
		local b = CreateFrame("Button", nil, panel)
		hookButton(b)
		b:SetSize(90, 20)
		local lab = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		lab:SetPoint("CENTER")
		lab:SetText(sec.title)
		b._label = lab
		b._section = sec.id
		b:SetScript("OnClick", function(self) showSection(self._section) end)
		panel.tabButtons[#panel.tabButtons + 1] = b
	end

	local scroll = CreateFrame("ScrollFrame", "QuestRouteOptionsScroll", panel)
	scroll:SetPoint("TOPLEFT", 16, -110)
	scroll:SetPoint("BOTTOMRIGHT", -24, 16)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", wheelScroll)
	panel.scroll = scroll
	local content = CreateFrame("Frame", "QuestRouteOptionsContent", scroll)
	content:SetSize(620, 400)
	if scroll.SetScrollChild then scroll:SetScrollChild(content) end
	panel.content = content

	panel.sectionTitle = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.sectionTitle:SetJustifyH("LEFT")
	ns.Compat.SetTextColor(panel.sectionTitle, 1, 0.82, 0, 1)
	panel.sectionBlurb = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	panel.sectionBlurb:SetJustifyH("LEFT")
	if panel.sectionBlurb.SetWordWrap then panel.sectionBlurb:SetWordWrap(true) end
	panel.suggestNote = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.suggestNote:SetJustifyH("LEFT")
	if panel.suggestNote.SetWordWrap then panel.suggestNote:SetWordWrap(true) end
	local skipped = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	if skipped.EnableMouse then skipped:EnableMouse(true) end
	if skipped.RegisterForClicks then pcall(skipped.RegisterForClicks, skipped, "LeftButtonUp") end
	skipped:SetSize(170, 20)
	local sl = rawget(skipped, "Text") or rawget(skipped, "text") or skipped:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	skipped.Text, skipped._label = sl, sl
	if sl.SetText then sl:SetText("Skipped quests...") end
	if sl.SetPoint and not rawget(skipped, "Text") then sl:SetPoint("CENTER") end
	skipped:SetScript("OnClick", function()
		if ns.Skipped and ns.Skipped.Open then ns.Skipped.Open() end
	end)
	skipped:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Open the list of quests you have skipped on this character. Restore one, or restore all. /qroute skipped  ·  /qroute unskip (last skip)  ·  /qroute unskip all", 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	skipped:SetScript("OnLeave", function() GameTooltip:Hide() end)

	panel.skippedBtn = skipped

	-- Objective tracker: QuestRoute / Blizzard (radio pair, not a dropdown).
	local trackLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	trackLabel:SetText("Objective tracker:")
	trackLabel:SetJustifyH("LEFT")
	panel.objTrackerLabel = trackLabel
	local function makeRadio(key, text, tip)
		local b = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
		if b.SetSize then b:SetSize(20, 20) end
		local lab = rawget(b, "Text") or rawget(b, "text") or b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		b.Text, b._label = lab, lab
		b._mode = key
		lab:SetText(text)
		b:SetScript("OnClick", function(self)
			if ns.Objectives and ns.Objectives.SetMode then ns.Objectives.SetMode(self._mode) end
			Options.RefreshObjTracker()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(plainPipes(tip), 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return b
	end
	panel.objTrackerQuestRoute = makeRadio("questroute", "QuestRoute",
		"Show the OBJECTIVES list in the guide window and hide Blizzard's objective tracker (out of combat). Left-click focuses a quest on the minimap; right-click opens a menu. /qroute tracker questroute")
	panel.objTrackerBlizzard = makeRadio("blizzard", "Blizzard",
		"Use Blizzard's own objective tracker. Hides QuestRoute's OBJECTIVES section and fully restores the default tracker. /qroute tracker blizzard")

	function Options.RefreshObjTracker()
		if not panel then return end
		local mode = (ns.Objectives and ns.Objectives.Mode and ns.Objectives.Mode()) or (QuestRouteDB and QuestRouteDB.objTracker) or "questroute"
		if panel.objTrackerQuestRoute and panel.objTrackerQuestRoute.SetChecked then
			panel.objTrackerQuestRoute:SetChecked(mode ~= "blizzard")
		end
		if panel.objTrackerBlizzard and panel.objTrackerBlizzard.SetChecked then
			panel.objTrackerBlizzard:SetChecked(mode == "blizzard")
		end
	end

	local function makeSlider(key, caption, tip, minV, maxV, step, fmt, onChange)
		local lab = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		lab:SetText(caption)
		lab:SetJustifyH("LEFT")
		local sl = CreateFrame("Slider", nil, content)  -- no OptionsSliderTemplate (taint / not used in this addon)
		if sl.SetOrientation then sl:SetOrientation("HORIZONTAL") end
		if sl.SetMinMaxValues then sl:SetMinMaxValues(minV, maxV) end
		if sl.SetValueStep then sl:SetValueStep(step) end
		if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
		if sl.SetHeight then sl:SetHeight(16) end
		-- Hide the template's Low/High labels if present.
		-- rawget: the test harness (and some clients) return a dummy function
		-- for any missing field, and indexing that function errors.
		local function hideChild(frame, key)
			local child = frame and rawget(frame, key)
			if type(child) == "table" and child.Hide then child:Hide() end
		end
		hideChild(sl, "Low"); hideChild(sl, "High"); hideChild(sl, "Text")
		local val = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		val:SetJustifyH("LEFT")
		sl._label, sl._readout, sl._key = lab, val, key
		local function current()
			local v = (QuestRouteDB and QuestRouteDB[key])
			v = tonumber(v)
			if v == nil then v = (key == "windowOpacity") and 0.80 or 10 end
			if v < minV then v = minV elseif v > maxV then v = maxV end
			return v
		end
		local function render(v)
			if val.SetText then val:SetText(fmt(v)) end
		end
		local function apply(v)
			v = tonumber(v) or current()
			-- snap to step
			if step and step > 0 then v = minV + math.floor((v - minV) / step + 0.5) * step end
			if v < minV then v = minV elseif v > maxV then v = maxV end
			if QuestRouteDB then QuestRouteDB[key] = v end
			render(v)
			if onChange then pcall(onChange, v) end
		end
		sl._sync = function()
			local v = current()
			if sl.SetValue then sl:SetValue(v) end
			render(v)
		end
		sl:SetScript("OnValueChanged", function(self, v)
			apply(v)
		end)
		sl:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(plainPipes(tip), 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		sl:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ns.Skin.Slider(sl)
		sl._sync()
		return sl
	end
	panel.opacitySlider = makeSlider("windowOpacity", "Window background opacity",
		"How solid the guide window background is. Raise it if terrain shows through the text. Default 80%.",
		0.40, 1.00, 0.05,
		function(v) return string.format("%d%%", math.floor((v or 0.8) * 100 + 0.5)) end,
		function() if ns.UI and ns.UI.ApplyTheme then ns.UI.ApplyTheme(true) end end)
	panel.fontSlider = makeSlider("fontSize", "Font size",
		"Guide window font size (8–16). Same as /qroute font.",
		8, 16, 1,
		function(v) return tostring(math.floor((v or 10) + 0.5)) end,
		function() if ns.UI and ns.UI.ApplyFonts then ns.UI.ApplyFonts() end; if ns.UI and ns.UI.Refresh then ns.UI.Refresh(true) end end)
	-- Window style: one chip per theme.
	panel.styleLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	panel.styleLabel:SetText("Window style")
	panel.styleLabel:SetJustifyH("LEFT")
	panel.styleChips = {}
	for _, name in ipairs(ns.UI.THEME_ORDER) do
		local b = CreateFrame("Button", nil, content)
		hookButton(b)
		b._label = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		b._label:SetPoint("CENTER")
		b._label:SetText(ns.UI.THEME_NAMES[name] or name)
		b._theme = name
		b:SetScript("OnClick", function(self)
			QuestRouteDB.theme = self._theme
			ns.UI.ApplyTheme()
			Options.RefreshLook()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(({ native = "Blizzard's own frame, or the look of ElvUI / Tukui when loaded.",
				modern = "A flat dark window with more spacing, one accent colour and the current step on a card. Also restyles this page, the menus and the small windows." })[self._theme]
				or "Blizzard's frame in other colours.", 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		panel.styleChips[#panel.styleChips + 1] = b
	end
	function Options.RefreshLook()
		if not panel then return end
		local cur = (QuestRouteDB and QuestRouteDB.theme) or "native"
		for _, b in ipairs(panel.styleChips) do ns.Skin.Choice(b, b._theme == cur, true) end
		for _, b in ipairs(panel.tabButtons) do ns.Skin.Choice(b, b._active) end
		paintBg(panel)
		for _, p in ipairs({ Options.GetChangelogPanel(), Options.GetCommandsPanel() }) do
			paintBg(p)
			layoutTextPanel(p) -- line heights follow the font
		end
		layoutOptions(panel)
	end
	function Options.RefreshLookSliders()
		if panel.opacitySlider and panel.opacitySlider._sync then panel.opacitySlider._sync() end
		if panel.fontSlider and panel.fontSlider._sync then panel.fontSlider._sync() end
	end

	panel.checks, panel.leftChecks, panel.rightChecks = {}, {}, {}
	local function addCheck(c, bucket)
		local cb = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
		if cb.SetSize then cb:SetSize(CHECK_SIZE, CHECK_SIZE) end
		local label = rawget(cb, "Text") or rawget(cb, "text") or cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		cb.Text, cb._label = label, label
		cb._key = c[1]
		label:SetText(c[2])
		cb:SetScript("OnShow", function(self) self:SetChecked(getOpt(c[1]) and true or false) end)
		cb:SetScript("OnClick", function(self)
			local v = self:GetChecked() and true or false
			setOpt(c[1], v)
			if c[4] then pcall(c[4], v) end
			ns.RequestUpdate(0, true)
		end)
		if c[3] then
			cb:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(plainPipes(c[3]), 1, 1, 1, 1, true); GameTooltip:Show() end)
			cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
		end
		bucket[#bucket + 1] = cb
		panel.checks[#panel.checks + 1] = cb
	end
	for _, sec in ipairs(SECTIONS) do
		sec._checks = {}
		for _, c in ipairs(sec.checks) do
			addCheck(c, sec._checks)
		end
	end

	local extra = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	if extra.SetWordWrap then extra:SetWordWrap(true) end
	extra:SetJustifyH("LEFT")
	extra:SetText(plainPipes("Commands and changelog: /qroute commands, /qroute changelog, or the pages under QuestRoute.  Level filter: /qroute filter green|yellow.  Difficulty: /qroute difficulty relaxed|normal|challenging.  Look: /qroute font 8-16, /qroute theme native|modern|class|blue|dark|horde|parchment, /qroute skin auto|blizzard|elvui|tukui."))
	panel.extra = extra
	local note = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	if note.SetWordWrap then note:SetWordWrap(true) end
	note:SetJustifyH("LEFT")
	note:SetText(plainPipes("Bypass key for auto accept / turn-in: /qroute bypass shift|ctrl|alt.  Keybinds: Esc > Options > Key Bindings > AddOns > QuestRoute."))
	panel.note = note
	local credits = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	if credits.SetWordWrap then credits:SetWordWrap(true) end
	credits:SetJustifyH("LEFT")
	credits:SetText("Quest data (levels, requirements, givers, turn-ins and objective areas) comes from QuestieDB 1.1.11 Forever by the QuestieDB/Questie contributors (GPLv3), bundled; no other addon is needed. Travel times and the flight/boat network come from Shortest Path Forever (GPL-3.0-or-later; wago.tools DB2 and CMaNGOS classic-db) with InFlight flight durations (MIT). Terrain walking times use an installed Polestar (GPL-3.0-or-later; walking router started from Shortest Path Forever by Cillian Berragan). QuestRoute is a standalone addon and is not affiliated with those projects.")
	panel.credits = credits

	local function relayout()
		if panel.author and ns.Changelog and ns.Changelog.ApplyCredit then
			ns.Changelog.ApplyCredit(panel.author)
		end
		refreshHeaderButtons()
		layoutOptions(panel)
	end
	panel:SetScript("OnShow", function()
		showSection(activeSection or "general")
		relayout()
	end)
	panel:SetScript("OnSizeChanged", function() layoutOptions(panel) end)
	showSection("general")
	layoutOptions(panel)

	-- Modern look for the panel's widgets (turned on and off by Skin.Apply).
	ns.Skin.Button(panel.tutorialBtn); ns.Skin.Button(panel.difficultyBtn); ns.Skin.Button(panel.skippedBtn)
	for _, cb in ipairs(panel.checks) do ns.Skin.Check(cb, 14, 5) end
	ns.Skin.Check(panel.objTrackerQuestRoute, 12); ns.Skin.Check(panel.objTrackerBlizzard, 12)
	ns.Skin.Window(panel, nil)
	Options.RefreshLook()

	category = registerAddonCategory(panel, "QuestRoute")
	buildChangelog(category)
	buildCommands(category)
	return panel
end

function Options.Init()
	if not pcall(build) then panel = nil end
end
function Options.Layout()
	if panel then layoutOptions(panel) end
	if changelogPanel then layoutTextPanel(changelogPanel) end
	if commandsPanel then layoutTextPanel(commandsPanel) end
end

function Options.Open(which)
	build()
	local cat, pnl = category, panel
	if which == "changelog" then cat, pnl = changelogCategory, changelogPanel
	elseif which == "commands" then cat, pnl = commandsCategory, commandsPanel end
	if cat and Settings and Settings.OpenToCategory then
		local id = cat.GetID and cat:GetID() or cat.ID or cat
		if pcall(Settings.OpenToCategory, id) then return end
	end
	if InterfaceOptionsFrame_OpenToCategory then
		if pcall(InterfaceOptionsFrame_OpenToCategory, pnl) then
			pcall(InterfaceOptionsFrame_OpenToCategory, pnl)
			return
		end
	end
	local textPage = (which == "changelog" or which == "commands")
	showStandalone(pnl, textPage and 640 or 700, textPage and 480 or 540)
	if textPage then layoutTextPanel(pnl) else layoutOptions(pnl) end
end

function Options.OpenChangelog() Options.Open("changelog") end
function Options.OpenCommands() Options.Open("commands") end
function Options.GetPanel() return panel end
function Options.GetChangelogPanel() return changelogPanel end
function Options.GetCommandsPanel() return commandsPanel end
