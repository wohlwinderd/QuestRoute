-- QuestRoute: Steps.lua
-- Guide-style step model on top of the live route: current step, next/prev, skip, history.
local ADDON, ns = ...
local Steps = {}
ns.Steps = Steps

local MAX_HISTORY = 20
local selKey -- key of a step the player picked with Next/Prev/click (nil = follow route step 1)
local pendingSelect -- key to select after a recompute (restored skip)

local function charDB()
	QuestRouteCharDB = QuestRouteCharDB or {}
	QuestRouteCharDB.skipped = QuestRouteCharDB.skipped or {}
	QuestRouteCharDB.skipOrder = QuestRouteCharDB.skipOrder or {}
	QuestRouteCharDB.history = QuestRouteCharDB.history or {}
	-- Older saves only stored the skip set. Build an order so the list and
	-- "undo last skip" still work after an upgrade.
	if #QuestRouteCharDB.skipOrder == 0 then
		for k in pairs(QuestRouteCharDB.skipped) do
			if type(k) == "string" then
				local typ, rest = k:match("^([^:]+):(.*)$")
				QuestRouteCharDB.skipOrder[#QuestRouteCharDB.skipOrder + 1] = {
					k = k,
					stepType = typ or "DO",
					title = rest,
					questID = rest and tonumber(rest) or nil,
					t = 0,
				}
			end
		end
	end
	return QuestRouteCharDB
end

function Steps.Key(s)
	if not s then return nil end
	return (s.stepType or "DO") .. ":" .. tostring(s.questID or s.title or "?")
end
local key = Steps.Key

function Steps.IsSkipped(s)
	local k = key(s)
	return k and charDB().skipped[k] == true or false
end

local function route() return ns.state and ns.state.route or {} end

local function indexOfKey(k)
	if not k then return nil end
	for i, s in ipairs(route()) do if key(s) == k then return i end end
	return nil
end

-- Current step (a route stop), and its index in the route.
function Steps.GetCurrent()
	local r = route()
	-- A just-restored skip may have set this before the route was rebuilt.
	if pendingSelect then
		selKey = pendingSelect
		pendingSelect = nil
	end
	local i = indexOfKey(selKey)
	if i then return r[i], i end
	selKey = nil -- the picked step is gone (done / turned in): auto-advance to route step 1
	if r[1] then return r[1], 1 end
	return nil, nil
end

function Steps.Select(s) selKey = key(s); Steps.Changed() end
function Steps.FollowRoute() selKey = nil; Steps.Changed() end

function Steps.Next()
	local r = route()
	local _, i = Steps.GetCurrent()
	if i and r[i + 1] then selKey = key(r[i + 1]) end
	Steps.Changed()
end

-- When a skip is undone we want that step to be current after the recompute.
-- RequestUpdate is delayed in-game; pendingSelect (file-local) is applied in GetCurrent.
function Steps.Prev()
	local r = route()
	local _, i = Steps.GetCurrent()
	-- Inside the remaining route: just move the view back (existing behaviour).
	if i and i > 1 then
		selKey = (i - 1 == 1) and nil or key(r[i - 1])
		Steps.Changed()
		return true, "prev"
	end
	-- At the first remaining step there is nowhere to go in the current route.
	-- After a skip, that step was removed and selKey was cleared, so we land
	-- here — and Back used to do nothing. Restore the last skipped step.
	local rec = Steps.UnskipLast(true)
	if rec then return true, "unskip", rec end
	Steps.Changed()
	return false
end

local function recFromStep(s)
	if not s then return nil end
	return {
		k = key(s),
		stepType = s.stepType or "DO",
		title = s.title,
		questID = s.questID,
		t = (time and time()) or 0,
	}
end

local function dropOrder(k)
	local order = charDB().skipOrder
	for i = #order, 1, -1 do
		if order[i].k == k then table.remove(order, i) end
	end
end

local function skipStep(s)
	if not s then return nil end
	if Steps.IsSkipped(s) then return recFromStep(s) end
	local rec = recFromStep(s)
	local d = charDB()
	d.skipped[rec.k] = true
	dropOrder(rec.k)
	d.skipOrder[#d.skipOrder + 1] = rec
	Steps.AddHistory(s, "skipped")
	return rec
end

function Steps.Skip()
	local cur = Steps.GetCurrent()
	if not cur then return end
	local rec = skipStep(cur)
	selKey, pendingSelect = nil, nil
	ns.RequestUpdate(0, true)
	return rec
end

-- 1.20.0: skip a step that is not the current one (a suggested pick-up). /qroute unskip and
-- /qroute skipped work on it like any other skip.
function Steps.SkipStep(s)
	local rec = skipStep(s)
	ns.RequestUpdate(0, true)
	return rec
end

-- Skip every remaining route step of a quest (OBJECTIVES menu). Does not require
-- that quest to be the current NOW step.
function Steps.SkipQuest(questID)
	questID = tonumber(questID)
	if not questID or questID <= 0 then return nil end
	local recs, hitCurrent = {}, false
	local cur = Steps.GetCurrent()
	local curKey = cur and key(cur)
	local found = false
	for _, s in ipairs(route()) do
		if s.questID == questID then
			found = true
			if curKey and key(s) == curKey then hitCurrent = true end
			recs[#recs + 1] = skipStep(s)
		end
	end
	if not found then
		local title
		for _, q in ipairs(ns.state and ns.state.quests or {}) do
			if q.questID == questID then title = q.title; break end
		end
		for _, typ in ipairs({ "DO", "TURNIN", "ACCEPT" }) do
			recs[#recs + 1] = skipStep({ stepType = typ, questID = questID, title = title })
		end
	end
	if hitCurrent then selKey, pendingSelect = nil, nil end
	if ns.RequestUpdate then ns.RequestUpdate(0, true) end
	return recs
end

-- Restore one skipped step by its key. If opts.select (default true) the
-- guide makes it the current step once the route has been rebuilt.
function Steps.UnskipKey(k, opts)
	if not k then return nil end
	local d = charDB()
	if d.skipped[k] ~= true then return nil end
	local rec
	for _, e in ipairs(d.skipOrder) do
		if e.k == k then rec = e; break end
	end
	rec = rec or { k = k }
	d.skipped[k] = nil
	dropOrder(k)
	local selectIt = not (opts and opts.select == false)
	if selectIt then
		selKey = k
		pendingSelect = k
	end
	ns.RequestUpdate(0, true)
	return rec
end

function Steps.UnskipLast(selectIt)
	local d = charDB()
	local rec
	while #d.skipOrder > 0 do
		rec = table.remove(d.skipOrder)
		if rec and rec.k and d.skipped[rec.k] == true then break end
		rec = nil
	end
	-- Fall back to an arbitrary leftover flag if order was lost.
	if not rec then
		local k = next(d.skipped)
		if k then rec = { k = k } end
	end
	if not rec then return nil end
	-- Put it back so UnskipKey can remove it cleanly.
	d.skipOrder[#d.skipOrder + 1] = rec
	return Steps.UnskipKey(rec.k, { select = selectIt ~= false })
end
Steps.UndoSkip = Steps.UnskipLast

function Steps.UnskipAll()
	local n = 0
	local d = charDB()
	for k in pairs(d.skipped) do d.skipped[k] = nil; n = n + 1 end
	wipe(d.skipOrder)
	pendingSelect = nil
	ns.RequestUpdate(0, true)
	return n
end

function Steps.NumSkipped()
	local n = 0
	for _ in pairs(charDB().skipped) do n = n + 1 end
	return n
end

-- Newest first. Each entry is { k, stepType, title, questID, t }.
function Steps.ListSkipped()
	local d = charDB()
	local seen, out = {}, {}
	for i = #d.skipOrder, 1, -1 do
		local e = d.skipOrder[i]
		if e and e.k and d.skipped[e.k] == true and not seen[e.k] then
			seen[e.k] = true
			out[#out + 1] = e
		end
	end
	for k in pairs(d.skipped) do
		if not seen[k] then
			local typ, rest = tostring(k):match("^([^:]+):(.*)$")
			out[#out + 1] = { k = k, stepType = typ or "DO", title = rest, questID = rest and tonumber(rest) or nil, t = 0 }
		end
	end
	return out
end

-- History: completed / skipped steps shown greyed with a check above the current step.
function Steps.AddHistory(s, how)
	local h = charDB().history
	table.insert(h, { stepType = s.stepType or "DO", title = s.title, questID = s.questID, how = how or "done", t = time and time() or 0 })
	while #h > MAX_HISTORY do table.remove(h, 1) end
end

function Steps.GetHistory(n)
	local h, out = charDB().history, {}
	for i = math.max(1, #h - n + 1), #h do out[#out + 1] = h[i] end
	return out
end

function Steps.ClearHistory() wipe(charDB().history) end

-- Skip entries become stale once the quest is turned in; prune them.
function Steps.PruneSkipped(questID)
	local d = charDB()
	local want = tostring(questID)
	for k in pairs(d.skipped) do
		if k:match(":(%-?%d+)$") == want then
			d.skipped[k] = nil
			dropOrder(k)
		end
	end
end

-- Track Do -> done transitions between recomputes so they show as checked-off steps.
local wasComplete = {}
function Steps.TrackCompletion(quests)
	local now = {}
	for _, q in ipairs(quests or {}) do
		now[q.questID] = q.complete
		if q.complete and wasComplete[q.questID] == false then
			Steps.AddHistory({ stepType = "DO", title = q.title, questID = q.questID }, "done")
		end
	end
	wasComplete = now
end

function Steps.Changed()
	if ns.UI then ns.UI.Refresh(true) end
	if ns.Arrow then ns.Arrow.OnRouteUpdated() end
	if ns.Pins then ns.Pins.Refresh() end
	if ns.Item then ns.Item.Update() end
end

-- Key binding entry points (see Bindings.xml).
function QuestRoute_NextStep() Steps.Next() end
function QuestRoute_PrevStep() Steps.Prev() end
function QuestRoute_SkipStep() Steps.Skip() end
function QuestRoute_Toggle() if ns.UI then ns.UI.Toggle() end end
