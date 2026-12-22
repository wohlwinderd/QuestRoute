-- QuestRoute: Objectives.lua
-- The quest-objectives list shown inside the guide window (UI.lua draws it), and
-- the taint-safe hiding of Blizzard's own objective tracker.
--   * Model: every quest-log quest (or watched only), grouped by ZONE, the current zone
--     first, then zones by level range from Zones.lua / Data/ZoneLevels.lua (ties by name);
--     inside a zone ready-to-turn-in quests first, then easiest to hardest for your level.
--   * Blizzard tracker: alpha 0 + mouse off, out of combat only (deferred to
--     PLAYER_REGEN_ENABLED), re-applied from hooksecurefunc post-hooks. Never replaces or
--     overrides a Blizzard function, never Hide()s or re-parents the frame.
local ADDON, ns = ...
local Obj = {}
ns.Objectives = Obj

local safe, num = ns.safe, ns.num

local function db() return QuestRouteDB or {} end

---------------------------------------------------------------------------
-- Settings: one mode, QuestRoute or Blizzard (1.13.1)
-- QuestRoute shows the OBJECTIVES section and hides Blizzard's tracker.
-- Blizzard hides our section and fully restores theirs.
-- hideBlizzTracker / objList are kept in sync for older saved variables.
---------------------------------------------------------------------------
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function syncLegacy(d)
	local qr = d.objTracker ~= "blizzard"
	d.objList = qr
	d.hideBlizzTracker = qr
end

-- Infer objTracker from a 1.13.0 (or older) saved variable set.
function Obj.Migrate(d)
	d = d or db()
	if not d then return "questroute" end
	if d.objTracker == "questroute" or d.objTracker == "blizzard" then
		syncLegacy(d)
		return d.objTracker
	end
	if d.hideBlizzTracker == false or d.objList == false then
		d.objTracker = "blizzard"
	else
		d.objTracker = "questroute"
	end
	syncLegacy(d)
	return d.objTracker
end

function Obj.Mode()
	local d = db()
	if d.objTracker ~= "questroute" and d.objTracker ~= "blizzard" then
		return Obj.Migrate(d)
	end
	return d.objTracker
end

function Obj.SetMode(mode)
	if mode ~= "blizzard" then mode = "questroute" end
	local d = db()
	d.objTracker = mode
	syncLegacy(d)
	if mode ~= "questroute" then Obj.Unfocus(); Obj.CloseMenu() end
	if Obj.Apply then Obj.Apply() end
	if ns.UI and ns.UI.Refresh then pcall(ns.UI.Refresh, true) end
	if ns.Options and ns.Options.RefreshObjTracker then pcall(ns.Options.RefreshObjTracker) end
	return mode
end

function Obj.ListEnabled() return Obj.Mode() == "questroute" end
function Obj.ShowAll() return db().objAll ~= false end
function Obj.HideBlizzard() return Obj.Mode() == "questroute" end

-- Blizzard's tracker is hidden only while our list can stand in for it
-- (guide window open). Closing the guide restores theirs so one tracker is always visible.
function Obj.WantBlizzardHidden()
	if Obj.Mode() ~= "questroute" then return false end
	if ns.UI and ns.UI.GuideOpen then return ns.UI.GuideOpen() and true or false end
	return true
end

---------------------------------------------------------------------------
-- Zones and sorting
---------------------------------------------------------------------------
local NONE_KEY = "\0none"

local function zoneRec(mapID, name)
	local Z = ns.Zones
	if not Z then return nil end
	if mapID and Z.ForMap then
		local z = Z.ForMap(mapID)
		if z then return z end
	end
	if name and Z.ForName then return Z.ForName(name) end
	return nil
end

local function playerZone(player)
	local name = player and player.zoneName
	if (not name or name == "") and type(GetZoneText) == "function" then
		name = ns.str and ns.str(safe(GetZoneText)) or nil
	end
	local rec = zoneRec(player and (player.zoneID or player.mapID), name)
	if rec then return "z:" .. rec.mapID end
	if name and name ~= "" then return "n:" .. name:lower() end
	return nil
end

-- Which zone group does this quest belong to? The quest-log zone header, else the
-- zone of a route step for the same quest.
function Obj.ZoneOf(q, steps, playerKey)
	local rec = zoneRec(nil, q.header)
	local name = q.header
	if not rec and steps then
		for _, s in ipairs(steps) do
			if s.questID == q.questID then
				rec = zoneRec(s.zoneID or s.mapID, s.zoneName)
				if rec then break end
				if not name or name == "" then name = s.zoneName end
			end
		end
	end
	if rec then
		local key = "z:" .. rec.mapID
		return { key = key, name = rec.name, min = rec.min, max = rec.max, current = (playerKey == key) }
	end
	if name and name ~= "" then
		local key = "n:" .. name:lower()
		return { key = key, name = name, min = 998, max = 998, current = (playerKey == key) }
	end
	return { key = NONE_KEY, name = "Other", min = 999, max = 999, current = false, none = true }
end

local function lvlOf(q, player)
	return (q.level and q.level > 0) and q.level or player
end

local function cmpQuest(a, b, pl)
	local da, db_ = lvlOf(a, pl) - pl, lvlOf(b, pl) - pl
	if da ~= db_ then return da < db_ end
	local ta, tb = (a.title or ""):lower(), (b.title or ""):lower()
	if ta ~= tb then return ta < tb end
	return (a.questID or 0) < (b.questID or 0)
end

local TAG_TEXT = { dungeon = "[Dungeon]", raid = "[Raid]", group = "[Group]", elite = "[Elite]" }
Obj.TAG_TEXT = TAG_TEXT

-- Quests to list: all of them, or only watched ones (opts.watched = { [questID]=true }).
function Obj.Select(quests, opts)
	opts = opts or {}
	local out = {}
	local all = opts.all
	if all == nil then all = Obj.ShowAll() end
	for _, q in ipairs(quests or {}) do
		if q.questID and q.questID > 0 and (all or (opts.watched and opts.watched[q.questID])) then
			out[#out + 1] = q
		end
	end
	return out
end

-- Group and sort. opts: playerLevel, player, steps, colour(fn), tag(fn).
-- Returns { { key, name, min, max, current, count, ready = {..}, rest = {..}, quests = {..} } }
function Obj.Group(quests, opts)
	opts = opts or {}
	local pl = opts.playerLevel or (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 1
	local pkey = playerZone(opts.player)
	local colourFn = opts.colour or function(q)
		return ns.XP and ns.XP.Colour and ns.XP.Colour(q.level, nil, q.questID) or nil
	end
	local tagFn = opts.tag or function(q)
		return ns.XP and ns.XP.Classify and ns.XP.Classify(q.questID) or nil
	end
	local groups, index = {}, {}
	for _, q in ipairs(quests or {}) do
		local z = Obj.ZoneOf(q, opts.steps, pkey)
		local g = index[z.key]
		if not g then
			g = { key = z.key, name = z.name, min = z.min, max = z.max, current = z.current, none = z.none,
				ready = {}, rest = {}, quests = {} }
			index[z.key] = g
			groups[#groups + 1] = g
		end
		local v = { q = q, colour = colourFn(q), tag = tagFn(q) }
		if q.complete then g.ready[#g.ready + 1] = v else g.rest[#g.rest + 1] = v end
	end
	for _, g in ipairs(groups) do
		local function cmp(a, b) return cmpQuest(a.q, b.q, pl) end
		table.sort(g.ready, cmp)
		table.sort(g.rest, cmp)
		for _, v in ipairs(g.ready) do g.quests[#g.quests + 1] = v end
		for _, v in ipairs(g.rest) do g.quests[#g.quests + 1] = v end
		g.count = #g.quests
	end
	table.sort(groups, function(a, b)
		if a.current ~= b.current then return a.current end
		if (a.none and true or false) ~= (b.none and true or false) then return not a.none end
		if a.min ~= b.min then return a.min < b.min end
		if a.max ~= b.max then return a.max < b.max end
		return (a.name or "") < (b.name or "")
	end)
	return groups
end

-- "Stolen Ore: 0/40" -> "0/40 Stolen Ore" (the modern tracker layout).
function Obj.ObjectiveText(o)
	local t = o and o.text or ""
	local name, a, b = t:match("^(.-):%s*(%d+)/(%d+)%s*$")
	if name and name ~= "" then return string.format("%s/%s %s", a, b, name) end
	return t
end

-- Objective lines for a quest: "- 0/12 X" (open), green + check (done), or one green
-- "Ready for turn-in" line.
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
Obj.GREEN = "ff33ff66"
function Obj.Lines(q, compact)
	local lines = {}
	if q.complete then
		lines[1] = "|c" .. Obj.GREEN .. "Ready for turn-in|r"
		return lines
	end
	for _, o in ipairs(q.objectives or {}) do
		local t = Obj.ObjectiveText(o)
		if t ~= "" then
			if o.finished then
				if not compact then lines[#lines + 1] = "|c" .. Obj.GREEN .. CHECK .. " " .. t .. "|r" end
			else
				local hex = (ns.UI and ns.UI.PAL and ns.UI.PAL.HEX and ns.UI.PAL.HEX.objective) or "fff2f2f2"
				lines[#lines + 1] = "|c" .. hex .. "- " .. t .. "|r"
				if compact then break end
			end
		end
	end
	return lines
end

-- Quest log title with the standard difficulty colour on the [level] tag.
function Obj.TitleText(v)
	local q = v.q
	local hexFn = (ns.XP and (ns.XP.DisplayHex or ns.XP.Hex))
	local hex = (v.colour and hexFn) and hexFn(v.colour) or "ffffd100"
	local name = q.title or "?"
	if db().questColors ~= false and v.colour then name = "|c" .. hex .. name .. "|r" end
	local lvl = ""
	if q.level and q.level > 0 then
		lvl = "|c" .. hex .. "[" .. q.level .. (v.tag == "elite" and "+" or "") .. "]|r "
	end
	local tag = (v.tag and TAG_TEXT[v.tag]) and (" |cffff9933" .. TAG_TEXT[v.tag] .. "|r") or ""
	return lvl .. name .. tag
end

-- Quest IDs the game has on its watch list.
function Obj.WatchedSet()
	local set = {}
	if C_QuestLog and C_QuestLog.GetNumQuestWatches and C_QuestLog.GetQuestIDForQuestWatchIndex then
		local n = num(safe(C_QuestLog.GetNumQuestWatches)) or 0
		for i = 1, math.min(n, 100) do
			local id = num(safe(C_QuestLog.GetQuestIDForQuestWatchIndex, i))
			if id and id > 0 then set[id] = true end
		end
	end
	return set
end

-- Left click: route to the quest. Falls back to its route step when
-- "Selected quest first" is off.
function Obj.RouteTo(questID)
	if not (questID and questID > 0) then return false end
	if ns.Select and ns.Select.Enabled and ns.Select.Enabled() and ns.Select.Set then
		ns.Select.Set(questID, "tracker")
		return true
	end
	local st = ns.state
	for _, s in ipairs(st and st.route or {}) do
		if s.questID == questID and s.stepType ~= "ACCEPT" then
			ns.Steps.Select(s)
			return true
		end
	end
	return false
end

-- Right click: the quest log, on this quest.
function Obj.OpenInLog(questID)
	if not (questID and questID > 0) then return false end
	if QuestMapFrame_OpenToQuestDetails then
		local ok = pcall(QuestMapFrame_OpenToQuestDetails, questID)
		return ok and true or false
	end
	return false
end

---------------------------------------------------------------------------
-- Blizzard's objective tracker
---------------------------------------------------------------------------
local FRAMES = { "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame" }
local saved = {}      -- frame -> { alpha, mouse }
local hooked = {}     -- frame -> true
local hiddenNow = false
local pending = false
local applying = false

local function frames()
	local out = {}
	for _, name in ipairs(FRAMES) do
		local f = _G[name]
		if type(f) == "table" and f.SetAlpha then out[#out + 1] = f end
	end
	return out
end

local function hideOne(f)
	if not saved[f] then
		local a = f.GetAlpha and num(safe(f.GetAlpha, f))
		local m = f.IsMouseEnabled and safe(f.IsMouseEnabled, f)
		saved[f] = { alpha = a or 1, mouse = (m == true or m == false) and m or nil }
	end
	pcall(f.SetAlpha, f, 0)
	if f.EnableMouse then pcall(f.EnableMouse, f, false) end
end

local function showOne(f)
	local s = saved[f]
	pcall(f.SetAlpha, f, (s and s.alpha) or 1)
	if f.EnableMouse and s and s.mouse ~= nil then pcall(f.EnableMouse, f, s.mouse) end
	saved[f] = nil
end

-- Post-hook: if the game raises the tracker again (alpha / show), take it back down
-- once combat is over. A post-hook only: Blizzard's own function has already run.
local function hookFrame(f)
	if hooked[f] or not hooksecurefunc then return end
	hooked[f] = true
	local function again()
		if applying or not Obj.WantBlizzardHidden() then return end
		if inCombat() then pending = true; return end
		Obj.Apply()
	end
	pcall(hooksecurefunc, f, "SetAlpha", function(self, a)
		if applying then return end
		if tonumber(a) and tonumber(a) > 0 then again() end
	end)
	pcall(hooksecurefunc, f, "Show", again)
end

-- Make the tracker match the settings. Returns true when applied, false when deferred.
function Obj.Apply()
	local want = Obj.WantBlizzardHidden()
	if inCombat() then pending = true; return false end
	pending = false
	applying = true
	for _, f in ipairs(frames()) do
		if want then hookFrame(f); hideOne(f) elseif saved[f] then showOne(f) end
	end
	applying = false
	hiddenNow = want
	return true
end

function Obj.IsBlizzardHidden() return hiddenNow end
function Obj.Pending() return pending end

---------------------------------------------------------------------------
-- Focus (left-click): super-track like Blizzard, without changing the route.
---------------------------------------------------------------------------
local focusID
local menu, catcher, menuQuest, confirm, pendingAbandon

-- Test hook: forget what was saved (frames are rebuilt in tests).
function Obj._reset()
	wipe(saved); wipe(hooked); hiddenNow, pending, applying = false, false, false
	focusID = nil
	Obj.CloseMenu()
	Obj.HideAbandonConfirm()
end

local function locateQuest(questID)
	local st = ns.state
	for _, s in ipairs(st and st.route or {}) do
		if s.questID == questID and (s.x or s.wx) then
			local t = {}
			for k, v in pairs(s) do t[k] = v end
			t.focus = true
			return t
		end
	end
	for _, s in ipairs(st and st.unknown or {}) do
		if s.questID == questID and (s.x or s.wx) then
			local t = {}
			for k, v in pairs(s) do t[k] = v end
			t.focus = true
			return t
		end
	end
	local mapID = st and st.player and (st.player.mapID or st.player.zoneID)
	if type(QuestPOIGetIconInfo) == "function" then
		local ok, a, b, c = pcall(QuestPOIGetIconInfo, questID)
		local x, y = b, c
		if ok and type(a) == "number" and type(b) == "number" and c == nil then x, y = a, b end
		if ok and type(x) == "number" and type(y) == "number" then
			local p = { questID = questID, mapID = mapID, x = x, y = y, focus = true, title = "Quest" }
			if ns.Data and ns.Data.Decorate then ns.Data.Decorate(p) end
			return p
		end
	end
	if C_QuestLog and C_QuestLog.GetNextWaypoint then
		local ok, wm, wx, wy = pcall(C_QuestLog.GetNextWaypoint, questID)
		if ok and type(wx) == "number" and type(wy) == "number" then
			local p = { questID = questID, mapID = wm or mapID, x = wx, y = wy, focus = true, title = "Quest" }
			if ns.Data and ns.Data.Decorate then ns.Data.Decorate(p) end
			return p
		end
	end
	return nil
end
function Obj.LocateQuest(questID) return locateQuest(questID) end

function Obj.GetFocus() return focusID end
function Obj.IsFocused(qid) return focusID ~= nil and qid == focusID end

local function applyFocusPins(qid, usedBlizz)
	if (not usedBlizz) and ns.Arrow and ns.Arrow.SetFocusQuest then
		pcall(ns.Arrow.SetFocusQuest, qid)
	elseif usedBlizz and ns.Arrow and ns.Arrow.ClearFocus then
		pcall(ns.Arrow.ClearFocus)
	end
	if ns.Pins and ns.Pins.Refresh then pcall(ns.Pins.Refresh) end
end

function Obj.Unfocus()
	local prev = focusID
	focusID = nil
	if prev and ns.ClearOurSuperTrack then pcall(ns.ClearOurSuperTrack) end
	if ns.Arrow and ns.Arrow.ClearFocus then pcall(ns.Arrow.ClearFocus) end
	if ns.Pins and ns.Pins.Refresh then pcall(ns.Pins.Refresh) end
	if ns.UI and ns.UI.Refresh then pcall(ns.UI.Refresh, false, true) end
	return prev
end

function Obj.Focus(qid)
	qid = num(qid)
	if not qid or qid <= 0 then return Obj.Unfocus() end
	focusID = qid
	local usedBlizz = false
	if ns.SuperTrack then usedBlizz = ns.SuperTrack(qid, true) and true or false end
	if ns.Compat and ns.Compat.UpdateQuestPOI then pcall(ns.Compat.UpdateQuestPOI, qid) end
	applyFocusPins(qid, usedBlizz)
	if ns.UI and ns.UI.Refresh then pcall(ns.UI.Refresh, false, true) end
	return qid, usedBlizz
end

function Obj.ToggleFocus(qid)
	qid = num(qid)
	if focusID and qid == focusID then Obj.Unfocus(); return nil end
	return Obj.Focus(qid)
end

---------------------------------------------------------------------------
-- Watch, share, abandon, skip (protected calls only from a hardware click)
---------------------------------------------------------------------------
function Obj.IsWatched(qid)
	if not qid then return false end
	if ns.Compat and ns.Compat.IsQuestWatched then return ns.Compat.IsQuestWatched(qid) and true or false end
	return Obj.WatchedSet()[qid] == true
end

function Obj.ToggleWatch(qid)
	qid = num(qid)
	if not qid then return false end
	local C = ns.Compat
	if Obj.IsWatched(qid) then
		return C and C.RemoveQuestWatch and C.RemoveQuestWatch(qid) or false
	end
	return C and C.AddQuestWatch and C.AddQuestWatch(qid) or false
end

function Obj.InGroup()
	if type(IsInGroup) == "function" then
		local ok, v = pcall(IsInGroup)
		if ok and v then return true end
	end
	local n
	if type(GetNumGroupMembers) == "function" then n = num(safe(GetNumGroupMembers)) end
	if not n and type(GetNumPartyMembers) == "function" then n = num(safe(GetNumPartyMembers)) end
	if not n and type(GetNumRaidMembers) == "function" then n = num(safe(GetNumRaidMembers)) end
	return (n or 0) > 0
end

function Obj.CanShare(qid)
	qid = num(qid)
	if not (qid and qid > 0 and Obj.InGroup()) then return false end
	if ns.Compat and ns.Compat.IsQuestSharable then
		local v = ns.Compat.IsQuestSharable(qid)
		if v ~= nil then return v and true or false end
	end
	local st = ns.state
	for _, q in ipairs(st and st.quests or {}) do
		if q.questID == qid and q.complete then return false end
	end
	return true
end

function Obj.Share(qid)
	if inCombat() then return false end
	qid = num(qid)
	if not Obj.CanShare(qid) then return false end
	return ns.Compat and ns.Compat.ShareQuest and ns.Compat.ShareQuest(qid) or false
end

function Obj.SkipQuest(qid)
	qid = num(qid)
	if not qid then return nil end
	if ns.Steps and ns.Steps.SkipQuest then return ns.Steps.SkipQuest(qid) end
	return nil
end

---------------------------------------------------------------------------
-- Custom context menu (no UIDropDownMenu). Closes on Escape, click-away, combat.
---------------------------------------------------------------------------
local function hideFrame(f)
	if f and f.Hide then f:Hide() end
end

function Obj.CloseMenu()
	hideFrame(menu)
	hideFrame(catcher)
	menuQuest = nil
end

function Obj.IsMenuShown()
	return menu and menu.IsShown and menu:IsShown() and true or false
end

function Obj.MenuQuest() return menuQuest end

function Obj.MenuItems(q)
	q = q or menuQuest
	if not q then return {} end
	local items = {
		{ id = "focus", label = Obj.IsFocused(q.questID) and "Unfocus on minimap" or "Focus on minimap" },
		{ id = "log", label = "View in Quest Log" },
		{ id = "watch", label = Obj.IsWatched(q.questID) and "Untrack" or "Track" },
	}
	if Obj.CanShare(q.questID) then
		items[#items + 1] = { id = "share", label = "Share Quest" }
	end
	items[#items + 1] = { id = "abandon", label = "Abandon Quest" }
	items[#items + 1] = { id = "skip", label = "Skip in QuestRoute" }
	items[#items + 1] = { id = "cancel", label = "Cancel" }
	return items
end

function Obj.HideAbandonConfirm()
	hideFrame(confirm)
	pendingAbandon = nil
end

local function makeConfirm()
	if confirm then return confirm end
	confirm = CreateFrame("Frame", "QuestRouteAbandonConfirm", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	confirm:SetFrameStrata("FULLSCREEN_DIALOG")
	confirm:SetSize(280, 90)
	confirm:SetClampedToScreen(true)
	local function classic()
		if not confirm.SetBackdrop then return end
		confirm:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		confirm:SetBackdropColor(0, 0, 0, 0.94)
		confirm:SetBackdropBorderColor(0.6, 0.3, 0.2, 1)
	end
	classic()
	confirm.text = confirm:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	confirm.text:SetPoint("TOPLEFT", 12, -12)
	confirm.text:SetPoint("RIGHT", -12, 0)
	confirm.text:SetJustifyH("LEFT")
	if confirm.text.SetWordWrap then confirm.text:SetWordWrap(true) end
	local function mk(label, x)
		local b = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
		b:SetSize(90, 22)
		b:SetPoint("BOTTOM", x, 10)
		local lab = rawget(b, "Text") or rawget(b, "text") or b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		if lab.SetText then lab:SetText(label) end
		return b
	end
	confirm.yes = mk("Abandon", -50)
	confirm.no = mk("Cancel", 50)
	-- Hardware-click only: the actual abandon happens here, never from a timer.
	confirm.yes:SetScript("OnClick", function()
		if inCombat() then Obj.HideAbandonConfirm(); return end
		local id = pendingAbandon
		if ns.Compat then
			if id then ns.Compat.SetAbandonQuest(id) end
			ns.Compat.AbandonQuest()
		end
		Obj.HideAbandonConfirm()
		if ns.RequestUpdate then ns.RequestUpdate(0, true) end
	end)
	confirm.no:SetScript("OnClick", function() Obj.HideAbandonConfirm() end)
	confirm:Hide()
	if ns.Skin then
		ns.Skin.Window(confirm, classic)
		ns.Skin.Button(confirm.yes); ns.Skin.Button(confirm.no)
	end
	return confirm
end

function Obj.ShowAbandonConfirm(qid, title)
	pendingAbandon = qid
	local f = makeConfirm()
	if f.text and f.text.SetText then
		f.text:SetText("Abandon " .. (title or "this quest") .. "? This cannot be undone.")
	end
	f:ClearAllPoints()
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	f:Show()
	return f
end

function Obj.PendingAbandon() return pendingAbandon end

-- Called from the menu button's OnClick (a hardware click). Never from an event or timer.
function Obj.BeginAbandon(qid, title)
	if inCombat() then return false, "combat" end
	qid = num(qid)
	if not qid then return false end
	pendingAbandon = qid
	if ns.Compat and ns.Compat.SetAbandonQuest then ns.Compat.SetAbandonQuest(qid) end
	if ns.Compat and ns.Compat.ShowAbandonPopup then
		local ok = ns.Compat.ShowAbandonPopup()
		if ok then return true, "blizzard" end
	end
	Obj.ShowAbandonConfirm(qid, title)
	return true, "confirm"
end

function Obj.RunMenuAction(id, q)
	q = q or menuQuest
	if not q then return false end
	local qid, title = q.questID, q.title
	if id == "focus" then
		Obj.ToggleFocus(qid)
		Obj.CloseMenu()
		return true
	elseif id == "log" then
		Obj.OpenInLog(qid)
		Obj.CloseMenu()
		return true
	elseif id == "watch" then
		local r = Obj.ToggleWatch(qid)
		if ns.UI and ns.UI.Refresh then pcall(ns.UI.Refresh, false, true) end
		Obj.CloseMenu()
		return r
	elseif id == "share" then
		if inCombat() then Obj.CloseMenu(); return false end
		local r = Obj.Share(qid)
		Obj.CloseMenu()
		return r
	elseif id == "abandon" then
		if inCombat() then Obj.CloseMenu(); return false end
		local ok = Obj.BeginAbandon(qid, title)
		Obj.CloseMenu()
		return ok
	elseif id == "skip" then
		Obj.SkipQuest(qid)
		Obj.CloseMenu()
		return true
	else
		Obj.CloseMenu()
		return true
	end
end

local menuButtons = {}

local function ensureMenu()
	if menu then return menu end
	catcher = CreateFrame("Button", "QuestRouteObjMenuCatcher", UIParent)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("DIALOG")
	catcher:SetFrameLevel(1)
	catcher:EnableMouse(true)
	catcher:SetScript("OnClick", function() Obj.CloseMenu() end)
	catcher:SetScript("OnMouseDown", function() Obj.CloseMenu() end)
	catcher:Hide()

	menu = CreateFrame("Frame", "QuestRouteObjMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	menu:SetFrameStrata("DIALOG")
	menu:SetFrameLevel(10)
	menu:SetSize(200, 10)
	menu:SetClampedToScreen(true)
	if menu.EnableKeyboard then menu:EnableKeyboard(true) end
	local function classic()
		if not menu.SetBackdrop then return end
		menu:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		menu:SetBackdropColor(0, 0, 0, 0.94)
		menu:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	end
	classic()
	if ns.Skin then ns.Skin.Window(menu, classic) end
	menu:EnableMouse(true)
	menu:SetScript("OnKeyDown", function(self, key)
		if key == "ESCAPE" or key == "ESCAPE_KEY" then Obj.CloseMenu() end
	end)
	menu:SetScript("OnHide", function() hideFrame(catcher) end)
	-- Escape via the usual special-frames list (taint-safe; we do not replace it).
	UISpecialFrames = UISpecialFrames or {}
	local seen
	for _, n in ipairs(UISpecialFrames) do if n == "QuestRouteObjMenu" then seen = true end end
	if not seen then UISpecialFrames[#UISpecialFrames + 1] = "QuestRouteObjMenu" end
	menu:Hide()
	return menu
end

function Obj.HandleEscape()
	if Obj.IsMenuShown() then Obj.CloseMenu(); return true end
	if confirm and confirm.IsShown and confirm:IsShown() then Obj.HideAbandonConfirm(); return true end
	return false
end


-- Cursor placement for the context menu.
-- GetCursorPosition is in physical pixels (origin bottom-left). Frame offsets are
-- in UIParent units, so we divide by UIParent:GetEffectiveScale(). The menu is
-- parented to UIParent at scale 1, so a scaled guide window does not move it.
-- Returns x, y, flipped for SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
-- (x, y) is the top-left of the menu. flipped means it opened to the left of the cursor.
function Obj.MenuPlacement(cursorX, cursorY, menuW, menuH, opts)
	opts = opts or {}
	local scale = tonumber(opts.scale) or 1
	if scale <= 0 then scale = 1 end
	local screenW = tonumber(opts.screenW) or 0
	local screenH = tonumber(opts.screenH) or 0
	local pad = tonumber(opts.pad)
	if pad == nil then pad = 2 end
	menuW = tonumber(menuW) or 200
	menuH = tonumber(menuH) or 20
	local cx = (tonumber(cursorX) or 0) / scale
	local cy = (tonumber(cursorY) or 0) / scale
	local x, y = cx + pad, cy
	local flipped = false
	if screenW > 0 and x + menuW > screenW then
		x = cx - menuW
		flipped = true
	end
	if screenW > 0 then
		x = math.max(0, math.min(x, math.max(0, screenW - menuW)))
	end
	if screenH > 0 then
		if y > screenH then y = screenH end
		if y - menuH < 0 then y = math.min(screenH, menuH) end
	end
	return x, y, flipped
end

local lastPlace

function Obj.LastMenuPlacement() return lastPlace end

local function uiScale()
	if UIParent and UIParent.GetEffectiveScale then
		local ok, s = pcall(UIParent.GetEffectiveScale, UIParent)
		s = ok and tonumber(s) or nil
		if s and s > 0 then return s end
	end
	return 1
end

local function uiSize()
	if type(GetScreenWidth) == "function" and type(GetScreenHeight) == "function" then
		local okw, w = pcall(GetScreenWidth)
		local okh, h = pcall(GetScreenHeight)
		w, h = okw and tonumber(w), okh and tonumber(h)
		if w and h and w >= 200 and h >= 200 then return w, h end
	end
	if UIParent then
		local w = UIParent.GetWidth and tonumber(select(1, UIParent:GetWidth()))
		local h = UIParent.GetHeight and tonumber(select(1, UIParent:GetHeight()))
		if w and h and w >= 200 and h >= 200 then return w, h end
	end
	return 1024, 768
end

function Obj.OpenMenu(q, anchor)
	if inCombat() then return false end
	if not q then return false end
	menuQuest = q
	local items = Obj.MenuItems(q)
	local m = ensureMenu()
	local rowH, y, width = 18, -6, 200
	for i, it in ipairs(items) do
		local b = menuButtons[i]
		if not b then
			b = CreateFrame("Button", nil, m)
			b:SetHeight(rowH)
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			if ns.Compat and ns.Compat.SetColorTexture then ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.12) end
			b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b.label:SetPoint("LEFT", 8, 0)
			b.label:SetPoint("RIGHT", -8, 0)
			b.label:SetJustifyH("LEFT")
			if b.label.SetWordWrap then b.label:SetWordWrap(false) end
			b:SetScript("OnClick", function(self)
				if self._action then Obj.RunMenuAction(self._action, menuQuest) end
			end)
			menuButtons[i] = b
		end
		b._action = it.id
		b.label:SetText(it.label)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 4, y)
		b:SetPoint("RIGHT", m, "RIGHT", -4, 0)
		b:Show()
		y = y - rowH
	end
	if ns.Skin then ns.Skin.Texts(m) end
	for i = #items + 1, #menuButtons do menuButtons[i]:Hide(); menuButtons[i]._action = nil end
	m:SetHeight(12 + #items * rowH)
	m:SetWidth(width)
	-- Always on UIParent at scale 1, above the (possibly scaled) guide window.
	if m.SetParent then pcall(m.SetParent, m, UIParent) end
	if m.SetScale then pcall(m.SetScale, m, 1) end
	if m.SetFrameStrata then pcall(m.SetFrameStrata, m, "DIALOG") end
	if m.SetFrameLevel then pcall(m.SetFrameLevel, m, 100) end
	if m.SetClampedToScreen then pcall(m.SetClampedToScreen, m, true) end
	local cx, cy = 0, 0
	if type(GetCursorPosition) == "function" then
		local ok, x, y = pcall(GetCursorPosition)
		if ok then cx, cy = tonumber(x) or 0, tonumber(y) or 0 end
	end
	local scale = uiScale()
	local screenW, screenH = uiSize()
	local px, py, flipped = Obj.MenuPlacement(cx, cy, width, 12 + #items * rowH, {
		scale = scale, screenW = screenW, screenH = screenH,
	})
	lastPlace = { x = px, y = py, flipped = flipped, scale = scale, screenW = screenW, screenH = screenH, cursorX = cx, cursorY = cy }
	m:ClearAllPoints()
	m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", px, py)
	if catcher then catcher:Show() end
	m:Show()
	if m.Raise then m:Raise() end
	return m
end

function Obj.MenuButtons() return menuButtons end
function Obj.MenuCatcher() return catcher end

-- Click dispatch for an OBJECTIVES row. shift comes from IsShiftKeyDown when omitted.
function Obj.OnRowClick(q, button, shift)
	if not q then return nil end
	if shift == nil then shift = (IsShiftKeyDown and IsShiftKeyDown()) and true or false end
	button = button or "LeftButton"
	if button == "LeftButton" and shift then
		return Obj.RouteTo(q.questID), "route"
	end
	if button == "RightButton" and shift then
		return Obj.OpenInLog(q.questID), "log"
	end
	if button == "RightButton" then
		if inCombat() then return false, "combat" end
		Obj.OpenMenu(q)
		return true, "menu"
	end
	Obj.Focus(q.questID)
	return true, "focus"
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		Obj.CloseMenu()
		Obj.HideAbandonConfirm()
		return
	end
	if event == "PLAYER_REGEN_ENABLED" and not pending then return end
	pcall(Obj.Apply)
end)
Obj.eventFrame = ev
