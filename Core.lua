-- QuestRoute: Core.lua
-- Defaults, events, throttled recompute, slash commands, key-binding labels.
local ADDON, ns = ...
local Data, Route, UI, Arrow, Steps = ns.Data, ns.Route, ns.UI, ns.Arrow, ns.Steps

local DEFAULTS = {
	shown = true, collapsed = false, locked = false, scale = 1, maxRows = 10, historyLines = 2,
	track = false, acceptSteps = true, itemButton = true,
	mapPins = true, mapLines = true, minimapLines = true, minimapPins = true, numPins = 7,
	autoAccept = false, autoTurnIn = false, bypassKey = "SHIFT",
	debug = false,
	-- 1.3 / 1.4
	useQuestDB = true, learn = true, discover = true, maxOffers = 8,
	colorFloor = "green", showRed = false, travel = true, xpInfo = true, hideLowValue = false,
	tooltips = true, nameplates = true, compact = false, fontSize = 10, theme = "native", skin = "auto",
	-- 1.13.3: readable text, window opacity, outline, minimized header
	windowOpacity = 0.80, textOutline = false, minimized = false,
	-- 1.5 / 1.5.1 / 1.6
	showDungeon = false,
	zoneFilter = true,
	minimapButton = true,
	corpseArrow = true,
	routeBand = 2,
	-- 1.7.6
	terrainPaths = true,
	-- 1.7.7
	questColors = true, plateCounts = true, hubFirst = true,
	-- 1.7.8
	plateSize = "large",
	-- 1.7.13 (off from 1.20.0: class quests join the loop in path order)
	classFirst = false,
	-- 1.17.1 (off from 1.20.0: tracking a quest does not change the order)
	watchedFirst = false,
	-- 1.8.0
	availablePins = true,
	-- 1.10.0
	selectFirst = true,
	questiePins = "auto",
	questiePlates = "offset",
	-- 1.12.0
	difficulty = "relaxed",
	-- 1.14.0: guide-style committed legs
	legs = true,
	-- 1.18.0: do all objectives, then turn in, then pick up, then repeat (classic planner only)
	batch = true,
	-- 1.20.0: "loop" (one trip per hub from your log, pick-ups suggested) or "classic"
	planner = "loop",
	-- 1.20.0: pick-up suggestions from your level minus this up to a top set by Difficulty
	-- (Relaxed: your level, Normal: +1, Challenging: +2); pickupMaxAbove overrides the top
	pickupBelow = 3,
	-- 1.13.0 / 1.13.1: one setting chooses the objective tracker
	objTracker = "questroute", objAll = true,
	-- Legacy mirrors, kept in sync by Objectives.Migrate / SetMode
	objList = true, hideBlizzTracker = true,
}
local ARROW_DEFAULTS = { enabled = true, locked = false, eta = true, colors = true, text = true, scale = 1 }
local MIN_INTERVAL = 0.75
-- Even a forced update waits this long after the last run so a QUEST_LOG_UPDATE
-- burst (and similar) collapses to one Recompute instead of one per event.
local MIN_FORCE_INTERVAL = 0.05
local MOVE_REROUTE = 150
local pendingMidZoneSnap = false
local TICK = 0.5
-- Declared before ns.Recompute so that function closes over this local
-- (a later `local staleRetries` would leave Recompute writing the global).
local staleRetries = 0
ns.STALE_RETRIES = 3

BINDING_HEADER_QUESTROUTE = "QuestRoute"
BINDING_NAME_QUESTROUTE_NEXT = "Next step"
BINDING_NAME_QUESTROUTE_PREV = "Previous step"
BINDING_NAME_QUESTROUTE_SKIP = "Skip current step"
BINDING_NAME_QUESTROUTE_TOGGLE = "Show / hide guide window"
_G["BINDING_NAME_CLICK QuestRouteItemButton:LeftButton"] = "QuestRoute: use step item"

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100QuestRoute:|r " .. tostring(msg)) end
ns.Print = print_
local lastErr
local function debug(msg)
	if QuestRouteDB and QuestRouteDB.debug then print_("|cffff6666" .. tostring(msg) .. "|r") end
	lastErr = msg
end
local function now() return (GetTime and GetTime()) or 0 end

---------------------------------------------------------------------------
-- Recompute
---------------------------------------------------------------------------
local lastRun, pending, pendingDue, lastTracked = 0, false, nil, nil
local routeOrigin
local lastTickMap, lastTickX, lastTickY

local inOurSuperTrack = false
function ns.SuperTrack(questID, force)
	if not questID or questID <= 0 then return false end
	local has = (ns.Compat and ns.Compat.HasSuperTrack and ns.Compat.HasSuperTrack())
		or (C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID)
	if not has then return false end
	if not force and InCombatLockdown and InCombatLockdown() then return false end
	inOurSuperTrack = true
	local ok
	if ns.Compat and ns.Compat.SetSuperTrackedQuestID then
		ok = ns.Compat.SetSuperTrackedQuestID(questID)
	else
		ok = pcall(C_SuperTrack.SetSuperTrackedQuestID, questID)
	end
	inOurSuperTrack = false
	if ok then lastTracked = questID end
	return ok and true or false
end

function ns.InOurSuperTrack() return inOurSuperTrack end
function ns.IsOurSuperTrack(id) return lastTracked ~= nil and id == lastTracked end

-- Clear a super-track only if QuestRoute set it (don't touch one the player chose).
function ns.ClearOurSuperTrack()
	if not lastTracked then return end
	local cur
	if ns.Compat and ns.Compat.GetSuperTrackedQuestID then
		cur = ns.Compat.GetSuperTrackedQuestID()
	elseif C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID then
		local ok, id = pcall(C_SuperTrack.GetSuperTrackedQuestID)
		if ok then cur = id end
	end
	if cur and cur ~= lastTracked then
		lastTracked = nil
		return
	end
	inOurSuperTrack = true
	if ns.Compat and ns.Compat.SetSuperTrackedQuestID then
		ns.Compat.SetSuperTrackedQuestID(0)
	elseif C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
		pcall(C_SuperTrack.SetSuperTrackedQuestID, 0)
	end
	inOurSuperTrack = false
	lastTracked = nil
end

local function maybeAutoTrack()
	if not QuestRouteDB.track then return end
	if ns.UI and ns.UI.GuideOpen and not ns.UI.GuideOpen() then return end
	-- A click-to-focus in the OBJECTIVES list owns the super-track until it is cleared.
	if ns.Objectives and ns.Objectives.GetFocus and ns.Objectives.GetFocus() then return end
	local cur = Steps.GetCurrent()
	if cur and cur.stepType ~= "ACCEPT" and cur.questID and cur.questID > 0 and cur.questID ~= lastTracked then
		ns.SuperTrack(cur.questID)
	end
end

-- Counts at each recompute stage, for /qroute debug (pasteable bug reports).
ns.pipeline = nil

local function countSources(stops)
	local src = { game = 0, forever = 0, learned = 0, other = 0 }
	for _, s in ipairs(stops or {}) do
		local k = s.source or "other"
		if src[k] == nil then k = "other" end
		src[k] = src[k] + 1
	end
	return src
end

local function dataCounts(quests)
	local inData, inForever, foreverLoc = 0, 0, 0
	for _, q in ipairs(quests or {}) do
		local qid = q.questID
		if qid and qid > 0 then
			if ns.QuestDB and ns.QuestDB.Raw and ns.QuestDB.Raw(qid) then inData = inData + 1 end
			if ns.Forever and ns.Forever.Quest and ns.Forever.Quest(qid) then
				inForever = inForever + 1
				if ns.Forever.HasLocation and ns.Forever.HasLocation(qid) then foreverLoc = foreverLoc + 1 end
			end
		end
	end
	return inData, inForever, foreverLoc
end

function ns.PrintPipeline()
	local p = ns.pipeline or {}
	local st = ns.state or {}
	print_("debug report (paste this):")
	print_(string.format("  log: %d entries, %d quests (%d headers, %d hidden, %d missing id)%s",
		p.entries or 0, p.logQuests or (st.quests and #st.quests) or 0,
		p.headers or 0, p.hidden or 0, p.noID or 0,
		(p.collapsed and p.collapsed > 0) and (", " .. p.collapsed .. " collapsed headers") or ""))
	if (p.recovered or 0) > 0 then
		print_(string.format("  recovered %d quest(s) hidden under collapsed quest-log headers", p.recovered))
	end
	if (p.numQuests or 0) > (p.logQuests or 0) then
		print_(string.format("  client reports %d quests but we only read %d — expand collapsed headers in the quest log if some are missing", p.numQuests, p.logQuests or 0))
	end
	print_(string.format("  in built-in data: %d   Forever records: %d   Forever locations: %d",
		p.inData or 0, p.inForever or 0, p.foreverLoc or 0))
	local src = p.src or {}
	print_(string.format("  located: %d (game %d, Forever %d, learned %d)   unknown: %d   skipped: %d",
		p.located or 0, src.game or 0, src.forever or 0, src.learned or 0,
		p.unknown or 0, p.skipped or 0))
	print_(string.format("  after dungeon filter: %d located, %d unknown (%d hidden, dungeon quests %s)",
		p.afterDungeonLoc or p.located or 0, p.afterDungeonUnk or p.unknown or 0,
		p.dungeonHidden or st.dungeonHidden or 0,
		(QuestRouteDB and QuestRouteDB.showDungeon) and "shown" or "hidden"))
	print_(string.format("  after zone filter: %d located, %d unknown (%d hidden, filter %s)",
		p.afterZoneLoc or #(st.route or {}), p.afterZoneUnk or #(st.unknown or {}),
		p.zoneHidden or st.zoneHidden or 0,
		(QuestRouteDB and QuestRouteDB.zoneFilter ~= false) and "on" or "off"))
	if (p.lowHidden or 0) > 0 then
		print_(string.format("  after low-value filter: %d hidden", p.lowHidden))
	end
	local mapID = p.playerMap
	local zoneID = p.playerZone
	local zn = p.zoneName or "?"
	print_(string.format("  player map: %s  zone: %s  (%s)",
		tostring(mapID or "?"), tostring(zoneID or "?"), zn))
	local cv = ns.Tips and ns.Tips.QuestTooltipsCVar and ns.Tips.QuestTooltipsCVar()
	print_(string.format("  nameplate icons: %s   game quest tooltips (showQuestTrackingTooltips): %s   hidden objective values last scan: %s",
		(QuestRouteDB and QuestRouteDB.nameplates ~= false) and "on" or "off",
		cv == nil and "?" or (cv and "on" or "off"), p.stale and "yes (re-read after combat)" or "no"))
	print_(string.format("  class quests first: %s (%d step(s) leading)",
		(QuestRouteDB and QuestRouteDB.classFirst == false) and "off" or "on", p.classFirst or 0))
	if (p.locateErrors or 0) > 0 then
		print_(string.format("  quests that hit an error while locating: %d (listed without a location) — %s", p.locateErrors, tostring(p.locateError)))
	end
	if (ns.learnSanitized or 0) > 0 then
		print_(string.format("  repaired %d bad entries in the saved location memory at login", ns.learnSanitized))
	end
	if p.error or lastErr then
		print_("  last error: " .. tostring(p.error or lastErr))
	else
		print_("  last error: none")
	end
end

function ns.Recompute()
	lastRun = now()
	local pipe = {
		dungeonHidden = 0, zoneHidden = 0, lowHidden = 0,
		zoneFilter = not (QuestRouteDB and QuestRouteDB.zoneFilter == false),
	}
	ns.pipeline = pipe
	local ok, err = pcall(function()
		local player = Data.GetPlayerPos()
		pipe.playerMap = player and player.mapID
		pipe.playerZone = player and player.zoneID
		pipe.zoneName = (Data.PlayerZoneText and Data.PlayerZoneText(player)) or (player and player.zoneName)
		local quests, cstats = Data.CollectQuests()
		if type(cstats) == "table" then
			pipe.entries, pipe.headers = cstats.entries, cstats.headers
			pipe.hidden, pipe.noID = cstats.hidden, cstats.noID
			pipe.collapsed, pipe.numQuests = cstats.collapsed, cstats.numQuests
			pipe.recovered = cstats.recovered
		end
		pipe.logQuests = #(quests or {})
		pipe.stale = Data.TakeStale and Data.TakeStale() or false
		pipe.inData, pipe.inForever, pipe.foreverLoc = dataCounts(quests)
		Steps.TrackCompletion(quests)
		if ns.Learn then ns.Learn.ObserveObjectives(quests) end
		local stops, unknown, skipped = Data.Locate(quests, player)
		pipe.located, pipe.unknown, pipe.skipped = #stops, #unknown, #skipped
		pipe.locateErrors, pipe.locateError = Data.locateErrors or 0, Data.lastLocateError
		pipe.src = countSources(stops)
		-- Drop dungeon/raid steps unless the player turned them back on. Classification is
		-- per quest (never a later chain step) and open-world turn-ins/talks stay in the list.
		if ns.Select and ns.Select.PollQuestieFocus then pcall(ns.Select.PollQuestieFocus) end
		local keepID = ns.Select and ns.Select.GetQuestID and ns.Select.GetQuestID() or nil
		local function restoreKept(kept, original)
			if not keepID then return kept end
			for _, s in ipairs(kept) do if s.questID == keepID then return kept end end
			local best, bestRank
			for _, s in ipairs(original or {}) do
				if s.questID == keepID and (not ns.Select.IsEligible or ns.Select.IsEligible(s)) then
					local rank = (s.stepType == "TURNIN" and 1) or (s.stepType == "DO" and 2) or 3
					if not best or rank < bestRank then best, bestRank = s, rank end
				end
			end
			if best then
				local out = {}
				for i, s in ipairs(kept) do out[i] = s end
				out[#out + 1] = best
				return out
			end
			return kept
		end
		local preDungeonStops, preDungeonUnknown = stops, unknown
		local dungeonHidden = 0
		if not QuestRouteDB.showDungeon and ns.XP and ns.XP.IsInstanceStep then
			local kept = {}
			for _, st_ in ipairs(stops) do
				if ns.XP.IsInstanceStep(st_) then dungeonHidden = dungeonHidden + 1
				else kept[#kept + 1] = st_ end
			end
			stops = kept
			local keptU = {}
			for _, st_ in ipairs(unknown) do
				if ns.XP.IsInstanceStep(st_) then dungeonHidden = dungeonHidden + 1
				else keptU[#keptU + 1] = st_ end
			end
			unknown = keptU
		end
		-- PvP quests (battlegrounds, Darkspear Islands, Field of Honor) are never routed
		if ns.QuestDB and ns.QuestDB.IsPvP then
			local function noPvP(list)
				local kept = {}
				for _, st_ in ipairs(list) do
					if ns.QuestDB.IsPvP(st_.questID) then dungeonHidden = dungeonHidden + 1 else kept[#kept + 1] = st_ end
				end
				return kept
			end
			stops, unknown = noPvP(stops), noPvP(unknown)
		end
		pipe.dungeonHidden, pipe.afterDungeonLoc, pipe.afterDungeonUnk = dungeonHidden, #stops, #unknown
		if keepID then
			stops = restoreKept(stops, preDungeonStops)
			unknown = restoreKept(unknown, preDungeonUnknown)
		end
		-- Only keep steps whose location (or quest-log zone header) is the
		-- player's current zone. Subzones and caves count as the parent zone.
		-- A quest the player picked stays even if it is out of the zone.
		local preZoneStops, preZoneUnknown = stops, unknown
		local zoneHidden = 0
		if QuestRouteDB.zoneFilter ~= false and Data.FilterByZone then
			stops, unknown, zoneHidden = Data.FilterByZone(stops, unknown, player)
		end
		-- 1.20.0: any picked quest (log, tracker or map) leads only when it has a step in this zone.
		if keepID and Data.InCurrentZone then
			local here_ = false
			for _, l in ipairs({ preZoneStops, preZoneUnknown }) do
				for _, s in ipairs(l) do
					if s.questID == keepID and Data.InCurrentZone(s, player) then here_ = true; break end
				end
				if here_ then break end
			end
			if not here_ then keepID = nil end
		end
		if keepID then
			-- Prefer a located stop; fall back to the unknown list (no coords).
			local before = #stops
			stops = restoreKept(stops, preZoneStops)
			if #stops == before then
				-- Maybe the only copy was in the unknown list.
				local extra = restoreKept({}, preZoneUnknown)
				if #extra > 0 then
					for _, s in ipairs(extra) do stops[#stops + 1] = s end
					local keptU = {}
					for _, s in ipairs(unknown) do if s.questID ~= keepID then keptU[#keptU + 1] = s end end
					unknown = keptU
				end
			end
		end
		pipe.zoneHidden, pipe.afterZoneLoc, pipe.afterZoneUnk = zoneHidden, #stops, #unknown
		pipe.selectFirst = keepID or 0
		local prev = ns.state and ns.state.route
		-- 1.14.0: committed legs (hub, field loop, turn-ins) unless turned off.
		local inLog = {}
		for _, q in ipairs(quests or {}) do if q.questID then inLog[q.questID] = true end end
		local cachedZoneOffers
		local function getZoneOffers()
			if not cachedZoneOffers then
				cachedZoneOffers = ns.ZoneOfferStops(player, inLog)
			end
			return cachedZoneOffers
		end
		local route, total, lowHidden
		if (QuestRouteDB.planner or "loop") == "loop" and ns.Route and ns.Route.Plan then
			-- 1.20.0: the loop planner. Your log's objectives as one trip per hub and back to
			-- turn them in together; pick-ups are suggestions, not steps (see Route.Plan).
			local function planLoop(list, dry)
				local r = ns.Route.Plan(player, list, { selectID = keepID, zoneOffersFn = getZoneOffers, dry = dry })
				local r2, t = ns.Route.Annotate(player, r)
				ns.XP.Annotate(r2)
				return r2, t
			end
			-- pick-ups reach the route only when your log has nothing here (the next hub to go
			-- to), and then only inside the suggestion level window
			local kept = {}
			for _, s in ipairs(stops) do
				if s.stepType ~= "ACCEPT" or ns.PickupLevelOK(s.level, nil, ns.QuestDB and ns.QuestDB.IsMyClassQuest and ns.QuestDB.IsMyClassQuest(s.questID)) then kept[#kept + 1] = s end
			end
			stops = kept
			-- with low-value steps hidden the first plan is a trial: only the final one is kept,
			-- or the planner would see a different quest set every update and re-plan each time
			route, total = planLoop(stops, QuestRouteDB.hideLowValue and true or nil)
			lowHidden = 0
			if QuestRouteDB.hideLowValue then
				local kept = {}
				for _, s in ipairs(route) do
					local drop = s.lowValue and s.stepType ~= "TURNIN" and not s.selectFirst
					if drop then lowHidden = lowHidden + 1 else kept[#kept + 1] = s end
				end
				if lowHidden > 0 then route, total = planLoop(kept) elseif ns.Route.CommitLoop then ns.Route.CommitLoop() end
			end
			local nc = 0
			for _, s in ipairs(route) do if s.classFirst then nc = nc + 1 end end
			pipe.classFirst = nc
			for _, s in ipairs(route) do
				if s.parked == "gather" then s.secs, s.xph, s.lowValue = nil, nil, nil end
			end
			pipe.lowHidden = lowHidden
			pipe.loopWhy = ns.Route._lastLoopWhy
		else
			local useLegs = ns.Legs and ns.Legs.Enabled()
			local legOpts
			if useLegs then
				legOpts = {
					hearth = ns.Travel and ns.Travel.Hearth and select(2, pcall(ns.Travel.Hearth)) or nil,
					zoneOffersFn = getZoneOffers,
				}
				if type(legOpts.hearth) ~= "table" then legOpts.hearth = nil end
			end
			local function plan(list, prevOrder)
				if useLegs then return ns.Legs.Build(player, list, prevOrder, legOpts) end
				return Route.Build(player, list, prevOrder)
			end
			route, total = plan(stops, prev)
			ns.XP.Annotate(route)
			local nc = 0
			for _, s in ipairs(route) do if s.classFirst then nc = nc + 1 end end
			pipe.classFirst = nc
			-- optionally drop steps that are poor XP for the time (never turn-ins: those are free XP)
			lowHidden = 0
			if QuestRouteDB.hideLowValue then
				local kept = {}
				for _, s in ipairs(route) do
					local drop = s.lowValue and s.stepType ~= "TURNIN" and not s.selectFirst
					if drop then lowHidden = lowHidden + 1 else kept[#kept + 1] = s end
				end
				if lowHidden > 0 then route, total = plan(kept, route); ns.XP.Annotate(route) end
			end
			pipe.lowHidden = lowHidden
			-- 1.15.2: park red / unsourced-item / above-level class steps, ready turn-ins first.
			if ns.Route and ns.Route.Settle then
				local total0 = total
				route = ns.Route.Settle(player, route)
				local _, t2 = ns.Route.Annotate(player, route)
				total = t2 or total0
				for _, s in ipairs(route) do
					if s.parked == "gather" then s.secs, s.xph, s.lowValue = nil, nil, nil end
				end
			end
			-- 1.17.0: detour catch-up parking, mid-zone resync, and anti-thrash hysteresis.
			if ns.Resync then
				local r1, nCatch = ns.Resync.CatchUpPark(player, route)
				if nCatch and nCatch > 0 then route = r1 end
				if ns.Resync.ZoneStay then
					local rz, zChg = ns.Resync.ZoneStay(player, route)
					if zChg then route = rz end
				end
				if pendingMidZoneSnap then
					pendingMidZoneSnap = false
					local r2 = ns.Resync.MidZoneSnap(player, route)
					if r2 then route = r2 end
				elseif prev and #prev > 0 then
					local r3 = ns.Resync.ApplyHysteresis(player, prev, route)
					if r3 then route = r3 end
				end
				-- 1.17.1: quests on the watch list lead, within the current zone and within
				-- the out-of-zone part. Runs last so hysteresis cannot undo it.
				if ns.Resync.WatchedFirst then
					local r4 = ns.Resync.WatchedFirst(player, route)
					if r4 then route = r4 end
				end
			end
			-- 1.18.0: objectives, then turn-ins, then pick-ups, then repeat (last word on order)
			if QuestRouteDB.batch ~= false and ns.Route and ns.Route.Batch then
				local rb, changed = ns.Route.Batch(player, route)
				if changed then
					route = rb
					local _, t3 = ns.Route.Annotate(player, route)
					total = t3 or total
				end
			end
		end
		local secs, xp = 0, 0
		for _, s in ipairs(route) do
			secs = secs + (s.secs or 0)
			if s.stepType == "TURNIN" or (s.stepType == "DO") then xp = xp + (s.xp or 0) end
		end
		local pickups
		if (QuestRouteDB.planner or "loop") == "loop" and QuestRouteDB.pickupSuggest ~= false then
			pickups = ns.HubPickups(player, inLog)
			-- a pick-up that is already a route step (nothing in your log here, so the route
			-- leads with this hub's pick-ups) is not listed a second time
			local routed = {}
			for _, s in ipairs(route or {}) do
				if s.stepType == "ACCEPT" and s.questID then routed[s.questID] = true end
			end
			if next(routed) then
				local kept = {}
				for _, s in ipairs(pickups) do if not routed[s.questID] then kept[#kept + 1] = s end end
				pickups = kept
			end
			local maxN = tonumber(QuestRouteDB.pickupMax) or 6
			for i = #pickups, maxN + 1, -1 do pickups[i] = nil end
			-- reaching a quest hub: check the zone advice again
			local before = ns.state and ns.state.pickups
			if #pickups > 0 and not (before and #before > 0) and ns.Zones and ns.Zones.AdviceLine then
				pcall(ns.Zones.AdviceLine, true)
			end
		end
		ns.state = { player = player, quests = quests, inLog = inLog, _zoneOffers = cachedZoneOffers, pickups = pickups,
			route = route, unknown = unknown, skipped = skipped, total = total,
			secs = secs, xp = xp, lowHidden = lowHidden, dungeonHidden = dungeonHidden, zoneHidden = zoneHidden, time = lastRun,
			pipeline = pipe }
		routeOrigin = player
		if ns.Tips then ns.Tips.Rebuild(quests) end
	end)
	if not ok then
		pipe.error = err
		debug(err)
	end
	-- Hidden (secret) objective values were read: try again shortly, or when combat ends.
	if pipe.stale and not (InCombatLockdown and InCombatLockdown()) and staleRetries < ns.STALE_RETRIES then
		staleRetries = staleRetries + 1
		ns.staleRetry = true
	else
		if not pipe.stale then staleRetries = 0 end
		ns.staleRetry = false
	end
	if ns.Nearby then pcall(ns.Nearby.Refresh) end
	pcall(Arrow.OnRouteUpdated)
	UI.Refresh()
	pcall(ns.Pins.Refresh)
	pcall(ns.Item.Update)
	maybeAutoTrack()
	if ns.staleRetry then ns.staleRetry = false; ns.RequestUpdate(1.0, true) end
end

-- 1.14.0: every pick-up in this zone (the map-pin list) as accept stops, for a
-- leg's "pick up everything at the hub". Same rules as the route's own pick-ups
-- (Discover: class, race, level colour, prerequisites, skips, dungeon toggle).
-- Called lazily by Legs, only when a leg is planned or re-planned.
function ns.ZoneOfferStops(player, inLog)
	local out = {}
	if not (player and ns.Discover and ns.Discover.AvailableInZone) then return out end
	if not (QuestRouteDB and QuestRouteDB.acceptSteps) then return out end
	local ok, list = pcall(ns.Discover.AvailableInZone, player, inLog)
	if not ok or type(list) ~= "table" then return out end
	for _, c in ipairs(list) do
		if c.point then
			local s = Data.Decorate({ mapID = c.point.mapID, x = c.point.x, y = c.point.y })
			s.stepType, s.questID, s.title = "ACCEPT", c.questID, c.title
			s.objText, s.objectives, s.level, s.colour, s.source = "Accept", {}, c.level, c.colour, c.source
			local hide = (ns.Steps and ns.Steps.IsSkipped and ns.Steps.IsSkipped(s))
				or (not QuestRouteDB.showDungeon and ns.XP and ns.XP.IsInstanceStep and ns.XP.IsInstanceStep(s))
			if not hide then out[#out + 1] = s end
		end
	end
	return out
end

-- 1.20.0: quests to pick up at the hub you stand in (quest givers within PICKUP_HUB_YD),
-- from your level minus pickupBelow up to the Difficulty's top (Relaxed: your level, Normal: +1,
-- Challenging: +2; class quests always up to +2, as in Route.IsClassFirst). Class quests first, then
-- the ones closest to your level, then the nearest. Suggestions only: a quest joins the
-- route when you accept it. Reuses Discover.Candidates (completed, in-log, prerequisites,
-- class, race, faction, skipped and dungeon rules).
local PICKUP_HUB_YD = 150
ns.PICKUP_HUB_YD = PICKUP_HUB_YD
ns.PICKUP_ABOVE = { relaxed = 0, normal = 1, challenging = 2 }
function ns.PickupAbove()
	local o = tonumber(QuestRouteDB and QuestRouteDB.pickupMaxAbove)
	if o then return o end
	local d = ns.Zones and ns.Zones.GetDifficulty and ns.Zones.GetDifficulty() or "relaxed"
	return ns.PICKUP_ABOVE[d] or 0
end
function ns.PickupLevelOK(ql, lvl, classQuest)
	if not (ql and ql > 0) then return true end
	lvl = lvl or (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 1
	local below = tonumber(QuestRouteDB and QuestRouteDB.pickupBelow) or 3
	local above = ns.PickupAbove()
	if classQuest and above < 2 then above = 2 end
	return ql >= lvl - below and ql <= lvl + above
end
function ns.HubPickups(player, inLog)
	local out = {}
	if not (player and ns.Discover and ns.Discover.Candidates) then return out end
	local lvl = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 1
	local ok, list = pcall(ns.Discover.Candidates, player, inLog, { limitYards = PICKUP_HUB_YD })
	if not ok or type(list) ~= "table" then return out end
	local DB = ns.QuestDB
	for _, c in ipairs(list) do
		local isClass = DB and DB.IsMyClassQuest and DB.IsMyClassQuest(c.questID) or nil
		if c.point and ns.PickupLevelOK(c.level, lvl, isClass) then
			local s = Data.Decorate({ mapID = c.point.mapID, x = c.point.x, y = c.point.y })
			s.stepType, s.questID, s.title = "ACCEPT", c.questID, c.title
			s.objText, s.objectives, s.level, s.colour, s.source = "Accept", {}, c.level, c.colour, c.source
			s.dist = c.dist
			s.classQuest = isClass
			if ns.XP and ns.XP.Classify then
				local okK, k = pcall(ns.XP.Classify, c.questID)
				if okK and (k == "elite" or k == "group") then s.groupKind = k end
			end
			out[#out + 1] = s
		end
	end
	table.sort(out, function(a, b)
		if (a.classQuest and 1 or 0) ~= (b.classQuest and 1 or 0) then return a.classQuest and true or false end
		local da, db_ = math.abs((a.level or lvl) - lvl), math.abs((b.level or lvl) - lvl)
		if da ~= db_ then return da < db_ end
		return (a.dist or 1e9) < (b.dist or 1e9)
	end)
	return out
end

-- Everything QuestRoute remembers only for the current session.
function ns.ResetSession()
	if ns.Legs and ns.Legs.Reset then ns.Legs.Reset() end
	if ns.Route and ns.Route.ResetLoop then ns.Route.ResetLoop() end
	if ns.Route and ns.Route.ResetTurninCache then ns.Route.ResetTurninCache() end
	if ns.Select and ns.Select.Clear then pcall(ns.Select.Clear, "session") end
	if Data.ResetCaches then Data.ResetCaches() end
	if Data.ResetObjectiveCache then Data.ResetObjectiveCache() end
	if Data.ResetOfferRequests then Data.ResetOfferRequests() end
	if ns.QuestDB and ns.QuestDB.ResetCompleted then ns.QuestDB.ResetCompleted() end
	if ns.Travel and ns.Travel.Reset then ns.Travel.Reset() end
	lastTickMap, lastTickX, lastTickY = nil, nil, nil
	ns.state = nil
end

-- Extra re-reads after login: quest POIs, map data and the completed list can arrive late.
ns.SETTLE = { 3, 6, 12 }
-- 1.20.0: the setup check. Once per character (and on /qroute rescan) read the quests the
-- server says this character already turned in, so a character that quested before
-- QuestRoute was installed is never sent to those quests or to ones whose prerequisites
-- are missing. The list itself is read live by QuestDB; this only reports what was found.
ns.HISTORY_CHECK_SECS = 8
function ns.HistoryCheck(manual)
	local DB = ns.QuestDB
	if not (DB and DB.CompletedCount) then return end
	if DB.ResetCompleted then DB.ResetCompleted() end
	if ns.Zones and ns.Zones.InvalidateSuggest then ns.Zones.InvalidateSuggest() end
	local n = DB.CompletedCount()
	local lvl = tonumber(UnitLevel and UnitLevel("player")) or 1
	QuestRouteCharDB = QuestRouteCharDB or {}
	QuestRouteCharDB.history = { count = n, level = lvl, at = time and time() or 0 }
	if n == 0 and lvl > 5 then
		print_("|cffffd200Setup:|r the server returned no completed quests for this character. " ..
			"Quests you already did may be suggested again; type |cffffffff/qroute rescan|r in a minute to try again.")
	elseif n > 0 or manual then
		print_(("|cffffd200Setup:|r found %d quest%s this character already turned in; " ..
			"they and quests with missing prerequisites won't be suggested."):format(n, n == 1 and "" or "s"))
	end
	ns.RequestUpdate(0.1, true)
end
local function scheduleHistoryCheck()
	QuestRouteCharDB = QuestRouteCharDB or {}
	local h = QuestRouteCharDB.history
	-- first run on this character, or the last read came back empty
	if type(h) == "table" and (tonumber(h.count) or 0) > 0 then return end
	if C_Timer and C_Timer.After then
		C_Timer.After(ns.HISTORY_CHECK_SECS, function() pcall(ns.HistoryCheck, false) end)
	end
end

function ns.SettleAfterLogin()
	if not (C_Timer and C_Timer.After) then return end
	for _, t in ipairs(ns.SETTLE) do
		C_Timer.After(t, function()
			if Data.ResetCaches then Data.ResetCaches() end
			ns.RequestUpdate(0, true)
			if ns.Tutorial and ns.Tutorial.OnSettled then pcall(ns.Tutorial.OnSettled) end
		end)
	end
end

-- Tests may replace the scheduler to observe coalescing without hooking C_Timer.
local function defaultSchedule(wait, fn)
	if C_Timer and C_Timer.After then C_Timer.After(wait, fn) else fn() end
end
local scheduleUpdate = defaultSchedule

function ns.RequestUpdate(delay, force)
	-- If a scheduled callback is overdue (lost timer, or the test harness
	-- froze GetTime until a later NOW), drop the stale pending flag so a
	-- new request can run. A late callback no-ops because pending is false.
	if pending and (not pendingDue or now() >= pendingDue) then
		pending, pendingDue = false, nil
	end
	local wait = delay or 0.3
	if wait < 0 then wait = 0 end
	local since = now() - lastRun
	if force then
		if since < MIN_FORCE_INTERVAL then wait = math.max(wait, MIN_FORCE_INTERVAL - since) end
	else
		if since < MIN_INTERVAL then wait = math.max(wait, MIN_INTERVAL - since) end
	end
	local dueAt = now() + wait
	-- Already scheduled: keep the soonest deadline. A later request cannot
	-- cancel C_Timer, but a sooner one may add an earlier callback; the late
	-- one no-ops once pending is cleared (or if its due is stale).
	if pending and pendingDue and dueAt >= pendingDue then return end
	pending, pendingDue = true, dueAt
	local scheduled = dueAt
	local function run()
		if not pending then return end
		if pendingDue and pendingDue < scheduled then return end
		pending, pendingDue = false, nil
		ns.Recompute()
	end
	scheduleUpdate(wait, run)
end

-- Drop a pending timer without running Recompute. A late C_Timer callback
-- no-ops because pending is false. Used after login settle and by tests
-- that replace C_Timer.After to observe coalescing.
function ns.CancelPendingUpdate()
	pending, pendingDue = false, nil
end

function ns.SetUpdateScheduler(fn)
	scheduleUpdate = fn or defaultSchedule
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local QUEST_EVENTS = {
	"QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED",
	"UNIT_QUEST_LOG_CHANGED", "QUEST_POI_UPDATE", "QUESTLINE_UPDATE", "ZONE_CHANGED_NEW_AREA",
	"ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_ENTERING_WORLD", "PLAYER_LOGIN",
	"SUPER_TRACKING_CHANGED", "CVAR_UPDATE",
	-- 1.3: learning, travel, level filter, nameplates
	"QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "TAXIMAP_OPENED",
	"HEARTHSTONE_BOUND", "CONFIRM_BINDER", "PLAYER_LEVEL_UP", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
	-- 1.6: corpse arrow
	"PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_SKINNED",
	-- 1.7.7: objective progress (Forever can hide values in combat; re-read when it ends)
	"QUEST_WATCH_UPDATE", "QUEST_LOG_CRITERIA_UPDATE", "QUEST_WATCH_LIST_CHANGED",
	"UI_INFO_MESSAGE", "PLAYER_REGEN_ENABLED",
	-- 1.16.0: quest / gossip frames closing (arrival check mark on the arrow)
	"QUEST_FINISHED", "GOSSIP_CLOSED",
}
-- Events that mean an objective just ticked: refresh right away (Journey-style instant steps).
local PROGRESS_EVENTS = { QUEST_WATCH_UPDATE = true, QUEST_LOG_CRITERIA_UPDATE = true }
local DEATH_EVENTS = { PLAYER_DEAD = true, PLAYER_ALIVE = true, PLAYER_UNGHOST = true, PLAYER_SKINNED = true }
local LEARN_EVENTS = { QUEST_DETAIL = true, QUEST_PROGRESS = true, QUEST_COMPLETE = true, GOSSIP_SHOW = true }

local function titleFor(questID)
	-- the last known quest log first: a turned-in quest may no longer resolve
	for _, q in ipairs(ns.state and ns.state.quests or {}) do if q.questID == questID then return q.title end end
	for _, s in ipairs(ns.state and ns.state.route or {}) do if s.questID == questID then return s.title end end
	if C_QuestLog and C_QuestLog.GetTitleForQuestID then
		local t = ns.str(ns.safe(C_QuestLog.GetTitleForQuestID, questID))
		if t then return t end
	end
	return "Quest " .. tostring(questID)
end

local pendingUpdateNotice
function ns.UpdateNoticeText(version)
	version = version or (ns.Changelog and ns.Changelog.version) or "?"
	return "updated to " .. version .. " — see /qroute changelog"
end
local function applyDefaults()
	QuestRouteDB = QuestRouteDB or {}
	-- 1.13.1: fold hideBlizzTracker + objList into objTracker before defaults fill the key.
	if ns.Objectives and ns.Objectives.Migrate then
		ns.Objectives.Migrate(QuestRouteDB)
	elseif QuestRouteDB.objTracker == nil then
		if QuestRouteDB.hideBlizzTracker == false or QuestRouteDB.objList == false then
			QuestRouteDB.objTracker = "blizzard"
		else
			QuestRouteDB.objTracker = "questroute"
		end
		local qr = QuestRouteDB.objTracker ~= "blizzard"
		QuestRouteDB.objList, QuestRouteDB.hideBlizzTracker = qr, qr
	end
	-- 1.20.0 order rules: the walk alone sets the order; tracked and class quests no longer
	-- jump ahead. Applied once to saved settings; /qroute classfirst turns it back on.
	if not QuestRouteDB.orderRules120 then
		QuestRouteDB.classFirst, QuestRouteDB.watchedFirst, QuestRouteDB.orderRules120 = false, false, true
	end
	for k, v in pairs(DEFAULTS) do if QuestRouteDB[k] == nil then QuestRouteDB[k] = v end end
	-- 1.5: the old default theme was "blue". First time we see a 1.4 saved var, switch it
	-- to class colours. A player who later picks "blue" keeps it (uiVersion is already set).
	if QuestRouteDB.uiVersion == nil and QuestRouteDB.theme == "blue" then QuestRouteDB.theme = "class" end
	-- 1.9.1: the window defaults to the "native" theme (Blizzard's own frame, or the look of a
	-- loaded UI suite such as ElvUI). Anyone still on "class" (the 1.5 default) or "navy"
	-- (1.9.0) moves over once; /qroute theme class brings the class colours back.
	if QuestRouteDB.nativeDefault == nil then
		QuestRouteDB.nativeDefault = true
		if QuestRouteDB.uiVersion ~= nil and (QuestRouteDB.theme == "class" or QuestRouteDB.theme == "navy") then QuestRouteDB.theme = "native" end
	end
	if QuestRouteDB.theme == "navy" then QuestRouteDB.theme = "native" end
	local version = (ns.Changelog and ns.Changelog.version) or "1.17.1"
	local prev = QuestRouteDB.seenVersion or QuestRouteDB.uiVersion
	if prev and prev ~= version then pendingUpdateNotice = version end
	-- 1.11.0: first-run tutorial. A fresh install (no previous version) opens the
	-- tour after login. Someone upgrading from an older QuestRoute gets a small
	-- prompt once, so we don't force twelve pages on a veteran. Skip / Finish
	-- sets tutorialDone (account-wide).
	if QuestRouteDB.tutorialDone ~= true and QuestRouteDB.tutorialKind == nil then
		QuestRouteDB.tutorialKind = prev and "upgrade" or "fresh"
	end
	QuestRouteDB.uiVersion = version
	QuestRouteDB.seenVersion = version
	QuestRouteDB.arrow = QuestRouteDB.arrow or {}
	for k, v in pairs(ARROW_DEFAULTS) do if QuestRouteDB.arrow[k] == nil then QuestRouteDB.arrow[k] = v end end
	QuestRouteCharDB = QuestRouteCharDB or {}
	-- Window open/closed is per character. First time on this character, inherit
	-- the old account-wide setting (default on).
	if QuestRouteCharDB.shown == nil then
		QuestRouteCharDB.shown = (QuestRouteDB.shown ~= false)
	end
	if QuestRouteCharDB.minimized == nil then
		QuestRouteCharDB.minimized = (QuestRouteDB.minimized == true)
	end
end

-- Returns true when a full Recompute is needed. Partial objective counts
-- (3/10 -> 4/10) only refresh the displayed text.
function ns.OnQuestProgressEvent()
	local st = ns.state
	if not st or type(st.quests) ~= "table" then return true end
	if not Data.CollectQuests then return true end
	local ok, fresh = pcall(Data.CollectQuests)
	if not ok or type(fresh) ~= "table" then return true end
	local oldBy, oldN = {}, 0
	for _, q in ipairs(st.quests) do
		if q.questID then oldBy[q.questID] = q; oldN = oldN + 1 end
	end
	local newN = 0
	for _, q in ipairs(fresh) do
		if q.questID then
			newN = newN + 1
			local old = oldBy[q.questID]
			if not old then return true end
			if (old.complete and true or false) ~= (q.complete and true or false) then return true end
			local oo, no = old.objectives or {}, q.objectives or {}
			if #oo ~= #no then return true end
			for i = 1, #oo do
				local a, b = oo[i], no[i]
				if (a and a.finished and true or false) ~= (b and b.finished and true or false) then return true end
			end
		end
	end
	if newN ~= oldN then return true end
	for _, q in ipairs(fresh) do
		local old = q.questID and oldBy[q.questID]
		if old and old.objectives and q.objectives then
			for i, b in ipairs(q.objectives) do
				local a = old.objectives[i]
				if a and b then a.text, a.have, a.need = b.text, b.have, b.need end
			end
		end
	end
	for _, s in ipairs(st.route or {}) do
		local q = s.questID and oldBy[s.questID]
		if q and s.stepType ~= "ACCEPT" and s.stepType ~= "TURNIN" and not q.complete then
			local text
			for _, o in ipairs(q.objectives or {}) do
				if not o.finished and o.text ~= "" then text = o.text; break end
			end
			if text then s.objText = text end
		end
	end
	if UI and UI.UpdateDistances then pcall(UI.UpdateDistances) end
	return false
end

local function onEvent(self, event, arg1, arg2)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then
			if arg1 == "Questie" or (ns.QuestieCompat and ns.QuestieCompat.AddonLoaded and ns.QuestieCompat.AddonLoaded()) then
				if ns.QuestieCompat and ns.QuestieCompat.Hook then pcall(ns.QuestieCompat.Hook) end
				if ns.Select and ns.Select.Hook then pcall(ns.Select.Hook) end
				if ns.Pins and ns.Pins.Refresh then pcall(ns.Pins.Refresh) end
				if ns.Tips and ns.Tips.RefreshPlates then pcall(ns.Tips.RefreshPlates) end
			end
			return
		end
		applyDefaults()
		-- 1.7.12: repair the shared location memory before anything reads it
		if ns.Learn and ns.Learn.Sanitize then
			local okS, n = pcall(ns.Learn.Sanitize)
			ns.learnSanitized = okS and n or 0
		end
		UI.Create()
		UI.SetShown(QuestRouteCharDB.shown)
		Arrow.Refresh()
		if ns.MinimapButton then ns.MinimapButton.Refresh() end
		ns.Options.Init()
		if ns.Tips then ns.Tips.Init() end
		if ns.Select and ns.Select.Hook then pcall(ns.Select.Hook) end
		if ns.QuestieCompat and ns.QuestieCompat.Hook then pcall(ns.QuestieCompat.Hook) end
		for _, e in ipairs(QUEST_EVENTS) do pcall(self.RegisterEvent, self, e) end
		-- Stay registered: Questie (and other optional addons) may load after us.
		return
	end
	if event == "QUEST_FINISHED" or event == "GOSSIP_CLOSED" then
		if ns.Arrow and ns.Arrow.SetInteracting then ns.Arrow.SetInteracting(false) end
		return
	end
	if LEARN_EVENTS[event] then
		if ns.Arrow and ns.Arrow.SetInteracting then
			ns.Arrow.SetInteracting(true)
		end
		pcall(ns.Learn.OnEvent, event, arg1, arg2)
		return
	elseif event == "TAXIMAP_OPENED" then
		local ok, n = pcall(ns.Travel.LearnTaxi)
		if ok and n and n > 0 and QuestRouteDB.debug then print_("learned " .. n .. " flight paths here.") end
		ns.RequestUpdate(1.0)
		return
	elseif event == "HEARTHSTONE_BOUND" then
		-- fires when you set your home at an innkeeper; you're standing there
		pcall(ns.Travel.SetHearthHere)
		ns.RequestUpdate(0, true)
		return
	elseif event == "CONFIRM_BINDER" then
		-- Forever may fire this instead of (or before) HEARTHSTONE_BOUND.
		-- The bind name only changes after the player confirms; re-check shortly
		-- and snapshot position only if the live name is new (ignore a cancel).
		local function afterConfirm()
			if ns.Travel and ns.Travel.SyncBind then pcall(ns.Travel.SyncBind, { hereIfChanged = true }) end
			ns.RequestUpdate(0, true)
		end
		if C_Timer and C_Timer.After then C_Timer.After(1, afterConfirm) else afterConfirm() end
		return
	elseif event == "PLAYER_LEVEL_UP" then
		ns.QuestDB.ResetPlayer()
		ns.RequestUpdate(1.0, true)
		return
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		if ns.Tips then pcall(ns.Tips.OnPlateAdded, arg1) end
		return
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		if ns.Tips then pcall(ns.Tips.OnPlateRemoved, arg1) end
		return
	end
	if DEATH_EVENTS[event] then
		if Data.ResetCorpseCache then Data.ResetCorpseCache() end
		-- Point (or restore) the arrow immediately; do not wait for a throttled recompute.
		Arrow.Refresh()
		return
	end
	if event == "QUEST_REMOVED" then
		local qid = tonumber(arg1)
		if qid and Data.ForgetLogQuest then Data.ForgetLogQuest(qid) end
		if qid and ns.Select and ns.Select.OnQuestGone then pcall(ns.Select.OnQuestGone, qid) end
		ns.RequestUpdate(0.3)
		return
	end
	if event == "PLAYER_LOGIN" then
		-- 1.7.11: start clean for this character (nothing from a previous character or a
		-- half-loaded map), then re-read a few times while the client finishes loading.
		ns.ResetSession()
		if ns.QuestDB then ns.QuestDB.ResetPlayer() end
		if UI.ApplyTheme then UI.ApplyTheme() end
		Arrow.Refresh()
		if ns.MinimapButton then ns.MinimapButton.Refresh() end
		if pendingUpdateNotice then
			print_(ns.UpdateNoticeText(pendingUpdateNotice))
			pendingUpdateNotice = nil
		end
		ns.RequestUpdate(1.0, true)
		ns.SettleAfterLogin()
		scheduleHistoryCheck()
		return
	end
	if event == "UNIT_QUEST_LOG_CHANGED" and arg1 ~= "player" then return end
	if event == "PLAYER_REGEN_ENABLED" then
		-- values read during the fight may have been hidden: re-read the log now
		staleRetries = 0
		if ns.UI and ns.UI.FlushPendingLayout then pcall(ns.UI.FlushPendingLayout) end
		ns.RequestUpdate(0.2, true)
		if ns.Tutorial and ns.Tutorial.OnRegenEnabled then pcall(ns.Tutorial.OnRegenEnabled) end
		return
	end
	if PROGRESS_EVENTS[event] then
		if ns.OnQuestProgressEvent and not ns.OnQuestProgressEvent() then return end
		ns.RequestUpdate(0.1, true)
		return
	end
	if event == "UI_INFO_MESSAGE" then
		-- "Plainstrider killed: 3/7", "Plainstrider Beak: 2/7", "... (Complete)"
		-- pcall: a system message (including a guild-invite notice) must never
		-- error out of this handler and interrupt a protected action.
		local ok, msg = pcall(ns.str, arg2)
		if ok and msg and type(msg) == "string" then
			local hit = pcall(function()
				if msg:find("%d+%s*/%s*%d+") or msg:find("Complete", 1, true) then
					if not ns.OnQuestProgressEvent or ns.OnQuestProgressEvent() then ns.RequestUpdate(0.1, true) end
				end
			end)
		end
		return
	end
	if event == "CVAR_UPDATE" and arg1 ~= "questPOI" then return end
	if event == "SUPER_TRACKING_CHANGED" then
		if ns.Select and ns.Select.OnSuperTrackingChanged then pcall(ns.Select.OnSuperTrackingChanged) end
		return
	end
	if event == "QUEST_TURNED_IN" then
		pcall(ns.Learn.OnEvent, event, arg1, arg2)
		local qid = tonumber(arg1)
		if qid then
			if ns.QuestDB.MarkTurnedIn then ns.QuestDB.MarkTurnedIn(qid) end
			if ns.Zones and ns.Zones.InvalidateSuggest then ns.Zones.InvalidateSuggest() end
			if Data.ForgetLogQuest then Data.ForgetLogQuest(qid) end
			Steps.AddHistory({ stepType = "TURNIN", title = titleFor(qid), questID = qid }, "done")
			Steps.PruneSkipped(qid)
			if ns.Select and ns.Select.OnQuestGone then pcall(ns.Select.OnQuestGone, qid) end
		end
	elseif event == "QUEST_ACCEPTED" then
		-- modern clients pass questID; older ones passed (logIndex, questID)
		local qid = tonumber(arg2) or tonumber(arg1)
		if qid then Steps.AddHistory({ stepType = "ACCEPT", title = titleFor(qid), questID = qid }, "done") end
	elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		if event == "PLAYER_ENTERING_WORLD" then
			Data.ResetCaches(); ns.Travel.Reset()
			if ns.Travel.SyncBind then pcall(ns.Travel.SyncBind) end
			if ns.QuestDB.ResetCompleted then ns.QuestDB.ResetCompleted() end
		end
		if Data.ResetCorpseCache then Data.ResetCorpseCache() end
		Data.ResetOfferRequests()
		lastTracked = nil
		pendingMidZoneSnap = true
		ns.RequestUpdate(event == "PLAYER_ENTERING_WORLD" and 1.0 or 0.2, true)
		return
	elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
		-- Subzone borders inside the same zone do not rebuild the route.
		local p = Data.GetPlayerPos()
		local prev = ns.state and ns.state.player
		local changed = not ns.state or not prev or not p
			or p.mapID ~= prev.mapID
			or (p.zoneID and prev.zoneID and p.zoneID ~= prev.zoneID)
		if changed then
			ns.RequestUpdate(0.1, true)
		elseif p and ns.state then
			ns.state.player = p
			if UI.UpdateDistances then UI.UpdateDistances() end
		end
		return
	end
	-- 1.20.0: QUEST_POI_UPDATE is the game's map markers arriving (often a moment after you
	-- accept a quest): rebuild even when no count changed, or a new quest keeps its first,
	-- unknown or Forever-data location until something else happens.
	if event == "QUEST_LOG_UPDATE" or event == "UNIT_QUEST_LOG_CHANGED" then
		if ns.OnQuestProgressEvent and not ns.OnQuestProgressEvent() then return end
	end
	if event == "QUEST_POI_UPDATE" then ns.RequestUpdate(1.0); return end
	ns.RequestUpdate(0.3)
end
ev:SetScript("OnEvent", onEvent)
ev:RegisterEvent("ADDON_LOADED")

local function runCoreTick()
	local p = Data.GetPlayerPos()
	if not p then return end
	if ns.state then ns.state.player = p end
	local moved = (p.mapID ~= lastTickMap)
		or (p.x and lastTickX and (math.abs(p.x - lastTickX) > 1e-4 or math.abs((p.y or 0) - (lastTickY or 0)) > 1e-4))
		or (p.x ~= nil and lastTickX == nil)
	if moved then
		lastTickMap, lastTickX, lastTickY = p.mapID, p.x, p.y
		if ns.UI.GuideOpen and ns.UI.GuideOpen() then UI.UpdateDistances() end
	end
	-- Walking no longer rebuilds the route. Only build once if the first route
	-- has not been planned yet and a position is now available.
	if not routeOrigin and p.x then
		ns.RequestUpdate(0)
	end
end

local acc = 0
ev:SetScript("OnUpdate", function(_, elapsed)
	acc = acc + elapsed
	if acc < TICK then return end
	acc = 0
	if not QuestRouteDB then return end
	local ok = pcall(runCoreTick)
	if not ok then acc = -2 end
end)

---------------------------------------------------------------------------
-- Slash command
-- Handlers are bound onto ns.Commands.list so /qroute help and the Commands
-- options page are generated from the same table the handler uses.
---------------------------------------------------------------------------
local function onoff(rest, cur)
	if rest == "on" then return true elseif rest == "off" then return false end
	return not cur
end
local function say(label, v) print_(label .. ": " .. (v and "on" or "off")) end

local function bindSlash()
	local C = ns.Commands
	if not C or not C.Bind then return end
	local function D() return QuestRouteDB end
	C.Bind("", function() UI.Toggle() end)
	C.Bind("show", function() UI.SetShown(true) end)
	C.Bind("hide", function() UI.SetShown(false) end)
	C.Bind("refresh", function() ns.ResetSession(); ns.RequestUpdate(0, true); print_("route recalculated (caches cleared).") end)
	C.Bind("reset", function() UI.ResetPosition(); print_("window position reset.") end)
	C.Bind("resetsize", function() if UI.ResetSize then UI.ResetSize() end; print_("window size reset.") end)
	C.Bind("collapse", function() UI.ToggleCollapsed() end)
	C.Bind("min", function()
		if UI.ToggleMinimized then UI.ToggleMinimized() end
		print_("guide window " .. ((UI.IsMinimized and UI.IsMinimized()) and "minimized (header only; arrow hidden)" or "restored") .. ".  /qroute min toggles.")
	end)
	C.Bind("lock", function() D().locked = true; print_("guide window locked.") end)
	C.Bind("unlock", function() D().locked = false; print_("guide window unlocked.") end)
	C.Bind("scale", function(rest)
		local n = tonumber(rest)
		if n and n >= 0.5 and n <= 2 then D().scale = n; UI.ApplyPosition() end
		print_("window scale: " .. D().scale)
	end)
	C.Bind("config", function() ns.Options.Open() end)
	C.Bind("changelog", function()
		if ns.Options.OpenChangelog then ns.Options.OpenChangelog() else ns.Options.Open("changelog") end
	end)
	C.Bind("commands", function()
		if ns.Options.OpenCommands then ns.Options.OpenCommands() else ns.Options.Open("commands") end
	end)
	C.Bind("help", function() ns.Commands.PrintHelp(print_) end)
	C.Bind("next", function() Steps.Next() end)
	C.Bind("prev", function() Steps.Prev() end)
	C.Bind("skip", function() Steps.Skip() end)
	C.Bind("unskip", function(rest)
		rest = (rest or ""):lower()
		if rest == "all" then
			print_(Steps.UnskipAll() .. " skipped step(s) restored.")
			return
		end
		local rec = Steps.UnskipLast and Steps.UnskipLast(true)
		if rec then
			print_("restored: " .. tostring(rec.title or rec.k) .. "  (/qroute unskip all restores every skipped step)")
		else
			print_("no skipped steps to restore. /qroute skipped shows the list.")
		end
	end)
	C.Bind("skipped", function()
		if ns.Skipped and ns.Skipped.Toggle then ns.Skipped.Toggle()
		elseif ns.Skipped and ns.Skipped.Open then ns.Skipped.Open() end
	end)
	C.Bind("track", function(rest)
		D().track = onoff(rest, D().track); lastTracked = nil
		say("Blizzard super-track of current step", D().track); ns.RequestUpdate(0, true)
	end)
	C.Bind("rows", function(rest)
		local n = tonumber(rest)
		if n and n >= 1 and n <= 30 then D().maxRows = math.floor(n); UI.Refresh() end
		print_("max rows: " .. D().maxRows)
	end)
	C.Bind("poi", function()
		if SetCVar then pcall(SetCVar, "questPOI", "1") end
		print_("Quest POIs enabled."); ns.RequestUpdate(0.5, true)
	end)
	C.Bind("pins", function(rest) D().mapPins = onoff(rest, D().mapPins); say("world map pins", D().mapPins); ns.Pins.Refresh() end)
	C.Bind("lines", function(rest)
		local sub, val = (rest or ""):match("^(%S*)%s*(.-)$")
		if sub == "minimap" or sub == "mini" or sub == "minilines" then
			D().minimapLines = onoff(val, D().minimapLines ~= false)
			say("minimap route line", D().minimapLines)
		elseif sub == "map" or sub == "world" then
			D().mapLines = onoff(val, D().mapLines)
			say("world map lines", D().mapLines)
		else
			D().mapLines = onoff(rest, D().mapLines)
			say("world map lines", D().mapLines)
		end
		ns.Pins.Refresh()
	end)
	C.Bind("minilines", function(rest)
		D().minimapLines = onoff(rest, D().minimapLines ~= false)
		say("minimap route line", D().minimapLines)
		ns.Pins.Refresh()
	end)
	C.Bind("minimapbtn", function(rest)
		D().minimapButton = onoff(rest, D().minimapButton)
		say("minimap button", D().minimapButton)
		if ns.MinimapButton then ns.MinimapButton.Refresh() end
	end)
	C.Bind("minimap", function(rest)
		local sub, val = (rest or ""):match("^(%S*)%s*(.-)$")
		if sub == "button" or sub == "btn" or sub == "icon" then
			D().minimapButton = onoff(val, D().minimapButton)
			say("minimap button", D().minimapButton)
			if ns.MinimapButton then ns.MinimapButton.Refresh() end
		else
			D().minimapPins = onoff(rest, D().minimapPins); say("minimap pins", D().minimapPins)
		end
	end)
	C.Bind("accept", function(rest) D().acceptSteps = onoff(rest, D().acceptSteps); say("Accept steps", D().acceptSteps); ns.RequestUpdate(0, true) end)
	C.Bind("item", function(rest)
		if rest == "reset" then ns.Item.ResetPosition(); print_("item button position reset.")
		else D().itemButton = onoff(rest, D().itemButton); say("quest item button", D().itemButton); ns.Item.Update() end
	end)
	C.Bind("auto", function(rest)
		local which, v = (rest or ""):match("^(%S+)%s*(%S*)$")
		if which == "accept" then D().autoAccept = onoff(v, D().autoAccept); say("auto-accept", D().autoAccept)
		elseif which == "turnin" or which == "turn-in" then D().autoTurnIn = onoff(v, D().autoTurnIn); say("auto-turn-in", D().autoTurnIn)
		elseif which == "off" then D().autoAccept, D().autoTurnIn = false, false; print_("auto accept and turn-in: off")
		elseif which == "on" then D().autoAccept, D().autoTurnIn = true, true; print_("auto accept and turn-in: on (hold " .. D().bypassKey .. " to skip)")
		else print_("usage: /qroute auto accept||turnin on||off  (or /qroute auto on||off)") end
	end)
	C.Bind("bypass", function(rest)
		local k = (rest or ""):upper()
		if k == "SHIFT" or k == "CTRL" or k == "ALT" then D().bypassKey = k end
		print_("bypass key: " .. D().bypassKey)
	end)
	C.Bind("dungeon", function(rest)
		D().showDungeon = onoff(rest, D().showDungeon)
		say("dungeon and raid quests", D().showDungeon)
		ns.RequestUpdate(0, true)
	end)
	C.Bind("zone", function(rest)
		D().zoneFilter = onoff(rest, D().zoneFilter)
		say("current-zone filter", D().zoneFilter)
		ns.RequestUpdate(0, true)
	end)
	C.Bind("history", function(rest)
		if rest == "clear" then Steps.ClearHistory(); UI.Refresh(true); print_("history cleared.") end
	end)
	C.Bind("arrow", function(rest)
		local sub, val = (rest or ""):match("^(%S*)%s*(.-)$")
		if sub == "on" or sub == "" then Arrow.SetEnabled(true); print_("arrow on.")
		elseif sub == "off" then Arrow.SetEnabled(false); print_("arrow off.")
		elseif sub == "lock" then Arrow.SetLocked(true); print_("arrow locked (click-through).")
		elseif sub == "unlock" then Arrow.SetLocked(false); print_("arrow unlocked: drag to move.")
		elseif sub == "reset" then Arrow.ResetPosition(); Arrow.SetEnabled(true); print_("arrow position reset.")
		elseif sub == "eta" then D().arrow.eta = not D().arrow.eta; say("arrow ETA", D().arrow.eta)
		elseif sub == "colors" or sub == "colours" then D().arrow.colors = not D().arrow.colors; say("arrow direction colours", D().arrow.colors)
		elseif sub == "text" then D().arrow.text = not D().arrow.text; say("step name under arrow", D().arrow.text)
		elseif sub == "scale" then
			local n = tonumber(val)
			if n and n >= 0.5 and n <= 2 then D().arrow.scale = n; Arrow.ApplyPosition() end
			print_("arrow scale: " .. D().arrow.scale)
		else print_("usage: /qroute arrow on||off||lock||unlock||reset||eta||colors||text||scale <n>") end
	end)
	C.Bind("corpse", function(rest)
		D().corpseArrow = onoff(rest, D().corpseArrow)
		say("corpse arrow", D().corpseArrow)
		if Data.ResetCorpseCache then Data.ResetCorpseCache() end
		Arrow.Refresh()
	end)
	C.Bind("way", function(rest)
		if rest == "" or rest == "clear" or rest == "reset" then
			Arrow.FollowRoute(); print_("manual waypoint cleared; arrow follows the guide.")
			return
		end
		local xs, ys, zone = (rest or ""):gsub(",", " "):match("^(%S+)%s+(%S+)%s*(.-)$")
		local x, y = tonumber(xs), tonumber(ys)
		if not x or not y or x < 0 or x > 100 or y < 0 or y > 100 then
			print_("usage: /qroute way <x> <y> [zone]   e.g. /qroute way 45.2 67.8"); return
		end
		local player = Data.GetPlayerPos()
		local mapID
		if zone and zone ~= "" then
			mapID = Data.FindZoneByName(zone, player and player.mapID)
			if not mapID then print_("unknown zone: " .. zone); return end
		else
			mapID = player and player.mapID
			if not mapID then print_("can't tell which map you are on here."); return end
		end
		local pt = Arrow.SetManual(mapID, x / 100, y / 100, "Waypoint")
		print_(string.format("waypoint set: %s %.1f, %.1f", pt.zoneName or Data.MapName(mapID) or "?", x, y))
	end)
	C.Bind("compact", function(rest) D().compact = onoff(rest, D().compact); say("compact window", D().compact); UI.Refresh(true) end)
	C.Bind("font", function(rest)
		local n = tonumber(rest)
		if n and n >= 8 and n <= 16 then D().fontSize = math.floor(n); UI.ApplyFonts(); UI.Refresh(true) end
		print_("font size: " .. D().fontSize)
	end)
	C.Bind("theme", function(rest)
		if rest == "class" or (UI.THEMES and UI.THEMES[rest]) then D().theme = rest; UI.ApplyTheme() end
		print_("theme: " .. (D().theme or "native") .. " (native, class, blue, dark, horde, parchment)")
	end)
	C.Bind("skin", function(rest)
		local valid = { auto = true, clean = true, blizzard = true, elvui = true, tukui = true }
		if valid[rest] then D().skin = rest; UI.ApplyTheme() end
		local found = UI.DetectSkins and UI.DetectSkins() or {}
		print_("skin: " .. (D().skin or "auto") .. ", showing " .. (UI.ActiveSkin and UI.ActiveSkin() or "clean") ..
			(D().theme ~= "native" and " (colour themes always use the Blizzard frame; /qroute theme native)" or "") ..
			"  loaded: " .. (#found > 0 and table.concat(found, ", ") or "none") .. "  (auto, clean, blizzard, elvui, tukui)")
	end)
	C.Bind("data", function(rest)
		if rest == "on" or rest == "off" then
			D().useQuestDB = rest == "on"; ns.QuestDB.Reset(); say("built-in quest database", D().useQuestDB); ns.RequestUpdate(0, true)
		else
			local c = ns.Forever and ns.Forever.Counts and ns.Forever.Counts() or {}
			print_(string.format("bundled Forever quest data (QuestieDB %s, Forever flavor): %d quests, %d with a location, %d NPCs, %d objects. Levels and class/race filters %s; locations always on.",
				ns.QDB_VERSION or "?", c.quests or 0, c.withLoc or 0, c.npcs or 0, c.objects or 0, D().useQuestDB and "on" or "off"))
		end
	end)
	C.Bind("nearby", function() ns.Nearby.Toggle() end)
	C.Bind("discover", function(rest) D().discover = onoff(rest, D().discover); say("nearby quest discovery", D().discover); ns.RequestUpdate(0, true) end)
	C.Bind("filter", function(rest)
		if ns.XP.RANK[rest] then D().colorFloor = rest end
		print_("lowest quest colour shown: " .. D().colorFloor); ns.RequestUpdate(0, true)
	end)
	C.Bind("red", function(rest) D().showRed = onoff(rest, D().showRed); say("show red (too hard) quests", D().showRed); ns.RequestUpdate(0, true) end)
	C.Bind("learn", function(rest)
		local L = ns.Learn
		if rest == "stats" or rest == "" then
			local q, p = L.Stats()
			print_(string.format("location memory: %d quests, %d points (%s).", q, p, D().learn and "learning" or "paused"))
		elseif rest == "on" or rest == "off" then D().learn = rest == "on"; say("location learning", D().learn)
		elseif rest == "clear" then L.Clear(); print_("location memory cleared."); ns.RequestUpdate(0, true)
		elseif rest == "export" then
			ns.Nearby.TextDialog("Copy this (Ctrl+C) and share it", L.Export())
		elseif rest == "import" then
			ns.Nearby.TextDialog("Paste a QuestRoute location string", "", function(text)
				local q, p = L.Import(text)
				if q then print_(string.format("imported %d quests, %d points.", q, p)); ns.RequestUpdate(0, true)
				else print_("import failed: " .. tostring(p)) end
			end)
		else print_("usage: /qroute learn on||off||stats||export||import||clear") end
	end)
	C.Bind("paths", function(rest)
		local P = ns.Pathing
		if not P then return end
		if rest == "on" or rest == "off" then
			D().terrainPaths = rest == "on"
			P.Reset()
			say("terrain walking times", D().terrainPaths)
			ns.RequestUpdate(0, true)
			return
		end
		local state, cached, pending, st = P.Status()
		print_(("terrain walking times: %s. %d walks known, %d searching, %d asked, %d found, %d with no walk (straight-line estimate)."):format(state, cached, pending, st.asked, st.answered, st.failed))
	end)
	C.Bind("travel", function(rest) D().travel = onoff(rest, D().travel); say("flight path / hearth hints", D().travel); ns.RequestUpdate(0, true) end)
	C.Bind("tracker", function(rest)
		local O = ns.Objectives
		rest = (rest or ""):lower()
		local function mode() return (O and O.Mode and O.Mode()) or D().objTracker or "questroute" end
		if rest == "status" then
			print_(string.format("objective tracker: %s  (%s)", mode(),
				(D().objAll ~= false) and "all quest-log quests" or "watched quests only"))
			return
		end
		local next
		if rest == "questroute" or rest == "hide" then next = "questroute"
		elseif rest == "blizzard" or rest == "show" or rest == "restore" then next = "blizzard"
		else next = (mode() == "questroute") and "blizzard" or "questroute" end
		if O and O.SetMode then O.SetMode(next) else D().objTracker = next end
		local applied = O and O.Apply and O.Apply()
		print_("objective tracker: " .. next
			.. (applied == false and " (Blizzard tracker after combat)" or "")
			.. ".  /qroute tracker questroute||blizzard")
	end)
	C.Bind("objectives", function(rest)
		local O = ns.Objectives
		rest = (rest or ""):lower()
		if rest == "all" then D().objAll = true
		elseif rest == "watched" then D().objAll = false
		elseif rest == "on" or rest == "questroute" then
			if O and O.SetMode then O.SetMode("questroute") else D().objTracker = "questroute" end
		elseif rest == "off" or rest == "blizzard" then
			if O and O.SetMode then O.SetMode("blizzard") else D().objTracker = "blizzard" end
		elseif rest ~= "status" then
			local cur = (O and O.Mode and O.Mode()) or D().objTracker or "questroute"
			if O and O.SetMode then O.SetMode((cur == "questroute") and "blizzard" or "questroute") end
		end
		local mode = (O and O.Mode and O.Mode()) or D().objTracker or "questroute"
		print_(string.format("objective tracker: %s (%s)", mode,
			(D().objAll ~= false) and "all quest-log quests" or "watched quests only"))
		if O and O.Apply then O.Apply() end
		UI.Refresh(true)
	end)
	C.Bind("hearth", function(rest)
		if rest == "here" then
			if ns.Travel.SetHearthHere() then print_("hearthstone location set to where you stand.") end
		else
			if ns.Travel.SyncBind then pcall(ns.Travel.SyncBind) end
			local name = ns.Travel.BindName and ns.Travel.BindName()
			local h = ns.Travel.Hearth()
			if h then
				print_("hearthstone: " .. ((h.name or name or "?") .. ", " .. (h.zoneName or "?")))
			elseif name then
				print_("hearthstone: " .. name .. " (location unknown — stand at your inn and type /qroute hearth here)")
			else
				print_("hearthstone: unknown (stand at your inn and type /qroute hearth here)")
			end
		end
		ns.RequestUpdate(0, true)
	end)
	C.Bind("xp", function(rest) D().xpInfo = onoff(rest, D().xpInfo); say("XP / time info", D().xpInfo); UI.Refresh(true) end)
	C.Bind("lowvalue", function(rest)
		if rest == "hide" then D().hideLowValue = true elseif rest == "show" then D().hideLowValue = false else D().hideLowValue = not D().hideLowValue end
		print_("low-value steps: " .. (D().hideLowValue and "hidden" or "shown")); ns.RequestUpdate(0, true)
	end)
	C.Bind("tips", function(rest) D().tooltips = onoff(rest, D().tooltips); say("tooltip lines", D().tooltips) end)
	C.Bind("plates", function(rest)
		if rest == "counts" then
			D().plateCounts = not (D().plateCounts ~= false); say("nameplate counts (3/7)", D().plateCounts)
		elseif rest == "kinds" or rest == "labels" then
			-- 1.15.1: the Kill / Talk / Collect label was removed (it covered the level box).
			print_("nameplate action labels were removed in 1.15.1; the nameplate shows the quest icon and the count only")
		elseif rest:match("^size") then
			local v = rest:match("^size%s+(%a+)$")
			if v and ns.Tips.SIZES[v] then D().plateSize = v end
			local _, cur = ns.Tips.SizeSpec()
			print_("nameplate icon size: " .. cur .. " (small, medium, large)")
		elseif rest == "status" then
			say("nameplate quest icons", D().nameplates ~= false)
		else
			D().nameplates = onoff(rest, D().nameplates); say("nameplate quest icons", D().nameplates)
		end
		if ns.Tips.QuestTooltipsCVar() == false then
			print_("tip: the game's quest lines on mob tooltips are off (showQuestTrackingTooltips). Turn them on with /console showQuestTrackingTooltips 1 for the most accurate icons.")
		end
		ns.Tips.RefreshPlates()
	end)
	C.Bind("batch", function(rest)
		if rest ~= "status" then D().batch = onoff(rest, D().batch ~= false) end
		say("batch order (all objectives, then all turn-ins, then new pick-ups, then repeat)", D().batch ~= false)
		if ns.Legs then ns.Legs.Reset() end
		ns.RequestUpdate(0, true)
	end)
	C.Bind("rescan", function() ns.HistoryCheck(true) end)
	C.Bind("arrowfade", function(rest)
		QuestRouteDB.arrow = QuestRouteDB.arrow or {}
		if rest ~= "status" then QuestRouteDB.arrow.fadeInArea = onoff(rest, QuestRouteDB.arrow.fadeInArea ~= false) end
		say("fade the arrow inside the objective area", QuestRouteDB.arrow.fadeInArea ~= false)
	end)
	C.Bind("planner", function(rest)
		if rest == "loop" or rest == "classic" then
			D().planner = rest
			if ns.Legs then ns.Legs.Reset() end
			if ns.Route and ns.Route.ResetLoop then ns.Route.ResetLoop() end
			ns.RequestUpdate(0, true)
		end
		print_("planner: " .. (D().planner or "loop") .. "  (loop: your log's objectives as one trip per hub, turn-ins together, pick-ups suggested; classic: the 1.18 planner)")
	end)
	C.Bind("hub", function(rest) D().hubFirst = onoff(rest, D().hubFirst); say("finish town turn-ins and pick-ups first", D().hubFirst); ns.RequestUpdate(0, true) end)
	C.Bind("legs", function(rest)
		if rest ~= "status" then D().legs = onoff(rest, D().legs ~= false) end
		say("guide-style legs (hub, field loop, turn-ins; the current step holds until you make progress)", D().legs ~= false)
		if ns.Legs then ns.Legs.Reset() end
		ns.RequestUpdate(0, true)
	end)
	C.Bind("zonepins", function(rest)
		D().availablePins = onoff(rest, D().availablePins)
		say("available-quest pins on the current zone map", D().availablePins)
		if ns.Pins then ns.Pins.Refresh() end
	end)
	C.Bind("classfirst", function(rest)
		if rest ~= "status" then D().classFirst = onoff(rest, D().classFirst ~= false) end
		say("class quests first (your class, this zone, your level)", D().classFirst ~= false)
		if rest ~= "status" then ns.RequestUpdate(0, true) end
	end)
	C.Bind("selectfirst", function(rest)
		if rest ~= "status" then D().selectFirst = onoff(rest, D().selectFirst ~= false) end
		say("selected quest first", D().selectFirst ~= false)
		if rest ~= "status" then ns.RequestUpdate(0, true) end
	end)
	C.Bind("difficulty", function(rest)
		rest = (rest or ""):lower()
		local Z = ns.Zones
		if rest ~= "" and rest ~= "status" then
			if not (Z and Z.SetDifficulty and Z.SetDifficulty(rest)) then
				print_("usage: /qroute difficulty relaxed||normal||challenging")
				return
			end
			ns.RequestUpdate(0, true)
			if UI and UI.Refresh then UI.Refresh(true) end
		end
		local info = Z and Z.Info and Z.Info()
		local line = Z and Z.Line and (Z.Line()) or ""
		local label = info and info.label or "Relaxed"
		local off = info and info.offset or -3
		print_(string.format("difficulty: %s (offset %+d)", label, off))
		if line ~= "" then print_(line) end
	end)
	C.Bind("tutorial", function(rest)
		rest = (rest or ""):lower()
		if rest == "reset" then
			if ns.Tutorial and ns.Tutorial.ResetForOffer then ns.Tutorial.ResetForOffer("fresh") end
			if ns.Tutorial and ns.Tutorial.MaybeOffer then ns.Tutorial.MaybeOffer() end
			print_("tutorial reset: it will show as a first-run tour.")
			return
		end
		if ns.Tutorial and ns.Tutorial.Start then ns.Tutorial.Start("replay") end
	end)
	local function itemToggle(rest)
		if rest == "reset" then ns.Item.ResetPosition(); print_("item button position reset.")
		else D().itemButton = onoff(rest, D().itemButton); say("quest item button", D().itemButton); ns.Item.Update() end
	end
	C.Bind("item", itemToggle)
	C.Bind("itembutton", itemToggle)
	C.Bind("questiepins", function(rest)
		rest = (rest or ""):lower()
		if rest == "auto" or rest == "show" or rest == "hide" then D().questiePins = rest end
		print_("Questie pins: " .. (D().questiePins or "auto") .. " (auto hides our pins when Questie already shows them; show always draws ours; hide hides ours whenever Questie is loaded)")
		if ns.Pins then ns.Pins.Refresh() end
	end)
	C.Bind("questieplates", function(rest)
		rest = (rest or ""):lower()
		if rest == "offset" or rest == "hide" or rest == "show" then D().questiePlates = rest end
		print_("Questie nameplates: " .. (D().questiePlates or "offset") .. " (offset moves ours beside Questie's icon; hide defers to Questie; show always draws ours)")
		if ns.Tips and ns.Tips.RefreshPlates then ns.Tips.RefreshPlates() end
	end)
	C.Bind("colors", function(rest) D().questColors = onoff(rest, D().questColors); say("quest names in difficulty colours", D().questColors); UI.Refresh(true) end)
	C.Bind("debug", function(rest)
		rest = (rest or ""):match("^%s*(.-)%s*$") or ""
		if rest == "on" then D().debug = true; print_("debug messages on")
		elseif rest == "off" then D().debug = false; print_("debug messages off")
		end
		ns.Recompute()
		ns.PrintPipeline()
	end)
end
bindSlash()

-- Slash registration (Forever / modern mainline):
-- ChatFrameUtil.ImportAllListsToHash moves *pending raw keys* on SlashCmdList
-- into hash_SlashCmdList, then wipes the raw table. That import runs inside
-- ChatFrameEditBoxBaseMixin:ParseText, *before* /ginvite, /invite, /use, etc.
-- A pending tainted QUESTROUTE entry can taint that path and block
-- C_GuildInfo.Invite (SecretArguments = AllowedWhenUntainted).
-- So we write our handler to the proxy (__index) and to hash_SlashCmdList,
-- and never leave a raw pending key, never replace SlashCmdList, and never
-- touch Blizzard keys (GUILD_INVITE, INVITE, TARGET, FOCUS, USE, ...).
local SLASH_KEY = "QUESTROUTE"
local SLASH_TAGS = { "/QROUTE", "/QR" }

local function slashHandler(msg)
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local cmd, rest = msg:match("^(%S*)%s*(.-)$")
	local entry = ns.Commands and ns.Commands.Lookup and ns.Commands.Lookup(cmd)
	if entry and entry.run then
		entry.run(rest)
	else
		-- Unknown token: print the same list as /qroute help.
		if ns.Commands and ns.Commands.PrintHelp then ns.Commands.PrintHelp(print_) end
	end
end
ns._slashHandler = slashHandler

function ns.InstallSlash(handler)
	handler = handler or ns._slashHandler
	if type(handler) ~= "function" or type(SlashCmdList) ~= "table" then return false end
	_G.SLASH_QUESTROUTE1 = "/qroute"
	_G.SLASH_QUESTROUTE2 = "/qr"
	local hash = rawget(_G, "hash_SlashCmdList")
	if type(hash) == "table" then
		for _, tag in ipairs(SLASH_TAGS) do hash[tag] = handler end
	end
	local proxy
	if getmetatable then
		local ok, mt = pcall(getmetatable, SlashCmdList)
		if ok and type(mt) == "table" and type(mt.__index) == "table" then
			proxy = mt.__index
		end
	end
	if proxy then
		proxy[SLASH_KEY] = handler
		-- Drop a leftover raw/pending key so ImportAllListsToHash will not
		-- see QuestRoute on the next /ginvite or macro.
		if rawget(SlashCmdList, SLASH_KEY) ~= nil then
			pcall(rawset, SlashCmdList, SLASH_KEY, nil)
		end
	elseif type(hash) == "table" then
		if rawget(SlashCmdList, SLASH_KEY) ~= nil then
			pcall(rawset, SlashCmdList, SLASH_KEY, nil)
		end
	else
		-- Test harness / clients without the Forever proxy+hash: write the
		-- unique QUESTROUTE key only. Never assign the SlashCmdList table itself.
		SlashCmdList[SLASH_KEY] = handler
	end
	return true
end

ns.InstallSlash(slashHandler)
