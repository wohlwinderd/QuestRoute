-- QuestRoute: Select.lua
-- When the player picks a quest in the quest log, the objective tracker, or
-- Questie's tracker, that quest's next step becomes the NOW step.
-- Hooks are taint-safe: hooksecurefunc and events only, never replacing Blizzard functions.
local ADDON, ns = ...
local Select = {}
ns.Select = Select

local userPick, pickSource, hooksStarted
local lastFocusSeen -- nil until the first Questie-focus poll (that first read is not a click)

local function num(v)
	if ns.num then return ns.num(v) end
	v = tonumber(v)
	return v
end

local function db() return QuestRouteDB end

local function enabled()
	return not (db() and db().selectFirst == false)
end

local function safeHook(obj, name, fn)
	if not hooksecurefunc then return false end
	if type(obj) ~= "table" or type(name) ~= "string" or type(obj[name]) ~= "function" or type(fn) ~= "function" then
		return false
	end
	return pcall(hooksecurefunc, obj, name, fn)
end

local function inLogOrOffer(qid)
	if not qid then return false end
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local ok, idx = pcall(C_QuestLog.GetLogIndexForQuestID, qid)
		if ok and idx then return true end
	end
	local st = ns.state
	if st then
		for _, s in ipairs(st.route or {}) do if s.questID == qid then return true end end
		for _, s in ipairs(st.unknown or {}) do if s.questID == qid then return true end end
		for _, q in ipairs(st.quests or {}) do if q.questID == qid then return true end end
	end
	return false
end

function Select.Enabled()
	return enabled()
end

-- The quest the player asked to do first, or nil. Does not apply the option off,
-- and does not treat a default log highlight as a pick (only user-driven hooks).
function Select.GetQuestID()
	if not enabled() then return nil end
	if userPick and userPick > 0 then
		-- A finished / abandoned quest drops back to normal routing.
		if pickSource ~= "pending" and ns.state and not inLogOrOffer(userPick) then
			-- keep it if Recompute has not run yet (empty state), otherwise clear
			if ns.state.quests or ns.state.route then
				userPick, pickSource = nil, nil
				return nil
			end
		end
		return userPick
	end
	return nil
end

function Select.Source()
	return pickSource
end

function Select.Set(qid, source)
	qid = num(qid)
	if not qid or qid <= 0 then
		return Select.Clear(source)
	end
	if userPick == qid then
		pickSource = source or pickSource
		return false
	end
	userPick, pickSource = qid, source or "log"
	if ns.Steps and ns.Steps.FollowRoute then pcall(ns.Steps.FollowRoute) end
	if ns.RequestUpdate then ns.RequestUpdate(0, true) end
	return true
end

function Select.Clear(source)
	if not userPick then return false end
	userPick, pickSource = nil, source or "clear"
	if ns.Steps and ns.Steps.FollowRoute then pcall(ns.Steps.FollowRoute) end
	if ns.RequestUpdate then ns.RequestUpdate(0, true) end
	return true
end

function Select.OnQuestGone(qid)
	qid = num(qid)
	if qid and userPick == qid then Select.Clear("gone") end
end

-- The quest log and map select a quest on their own when they open; such a selection is
-- not a pick. Selections within LOG_OPEN_GRACE seconds of the log or map opening are ignored.
Select.LOG_OPEN_GRACE = 1.0
local logShownAt = -1e9
local function now() return (GetTime and GetTime()) or 0 end
function Select.OnLogShown() logShownAt = now() end
function Select.OnLogSelected(qid)
	if now() - logShownAt < Select.LOG_OPEN_GRACE then return end
	qid = num(qid)
	if not qid or qid <= 0 then
		Select.Clear("log")
		return
	end
	Select.Set(qid, "log")
end

function Select.OnSuperTrackingChanged()
	if not (C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID) then return end
	if ns.InOurSuperTrack and ns.InOurSuperTrack() then return end
	local ok, id = pcall(C_SuperTrack.GetSuperTrackedQuestID)
	id = ok and num(id) or nil
	if ns.IsOurSuperTrack and ns.IsOurSuperTrack(id) then return end
	if not id or id <= 0 then
		-- A clear that we issued ourselves is ignored; a player clear drops the pick
		-- only when the pick came from super-tracking.
		if pickSource == "super" or pickSource == "tracker" then Select.Clear("super") end
		return
	end
	Select.Set(id, "super")
end

-- Questie tracker focus: honor a *change* only, never the first snapshot (Questie
-- may remember a focus from a previous session without a new click).
function Select.PollQuestieFocus()
	local QC = ns.QuestieCompat
	if not (QC and QC.TrackerQuestID) then return end
	local ok, q = pcall(QC.TrackerQuestID)
	if not ok then return end
	q = num(q)
	if lastFocusSeen == nil then
		lastFocusSeen = q or false
		return
	end
	local prev = lastFocusSeen
	lastFocusSeen = q or false
	if q and q ~= prev then
		Select.Set(q, "questie")
	elseif (not q) and prev and prev ~= false and pickSource == "questie" then
		Select.Clear("questie")
	end
end

-- A step of the selected quest may lead the route when the player can actually do it.
function Select.IsEligible(s, playerLevel)
	if not (s and s.questID and s.questID > 0) then return false end
	if ns.Steps and ns.Steps.IsSkipped and ns.Steps.IsSkipped(s) then return false end
	local DB = ns.QuestDB
	if DB and DB.IsOtherClassQuest and DB.IsOtherClassQuest(s.questID) then return false end
	if s.stepType == "ACCEPT" and DB then
		local minL = DB.MinLevel and DB.MinLevel(s.questID)
		if minL and minL > (playerLevel or 0) then return false end
		if DB.Completed and DB.Completed(s.questID) then return false end
		if DB.PrereqsMet and not DB.PrereqsMet(s.questID) then return false end
	end
	return true
end

local hookedLog, hookedSelectQuest
function Select.Hook()
	if not hookedLog and C_QuestLog and C_QuestLog.SetSelectedQuest then
		if safeHook(C_QuestLog, "SetSelectedQuest", function(id) Select.OnLogSelected(id) end) then
			hookedLog = true
		end
	end
	-- Classic-style SelectQuest(logIndex): resolve to a quest ID, then treat as a pick.
	if not hookedSelectQuest and type(_G.SelectQuest) == "function" then
		if safeHook(_G, "SelectQuest", function(index)
			index = num(index)
			if not index then return end
			local qid
			if C_QuestLog and C_QuestLog.GetInfo then
				local ok, info = pcall(C_QuestLog.GetInfo, index)
				if ok and type(info) == "table" then qid = num(info.questID) end
			end
			if not qid and _G.GetQuestLogTitle then
				local ok, _, _, _, _, _, _, id = pcall(_G.GetQuestLogTitle, index)
				if ok then qid = num(id) end
			end
			if qid then Select.OnLogSelected(qid) end
		end) then
			hookedSelectQuest = true
		end
	end
	for _, name in ipairs({ "WorldMapFrame", "QuestLogFrame", "QuestMapFrame" }) do
		local f = _G[name]
		if type(f) == "table" and f.HookScript and not (Select._shownHooked and Select._shownHooked[name]) then
			if pcall(f.HookScript, f, "OnShow", function() Select.OnLogShown() end) then
				Select._shownHooked = Select._shownHooked or {}
				Select._shownHooked[name] = true
			end
		end
	end
	local QC = ns.QuestieCompat
	if QC and QC.Hook then pcall(QC.Hook) end
	hooksStarted = true
end

function Select.ResetHooksForTests()
	-- Test helper: allow a late-defined C_QuestLog.SetSelectedQuest to be hooked.
	hooksStarted, hookedLog, hookedSelectQuest = false, false, false
	Select.Hook()
end
