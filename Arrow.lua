-- QuestRoute: Arrow.lua
-- TomTom-style on-screen arrow pointing at the current route target.
--
-- Coordinate conventions (WoW world space, as used by C_Map.GetWorldPosFromMapPos):
--   worldPos.x = north (grows going north), worldPos.y = west (grows going west).
--   GetPlayerFacing(): radians, 0 = north, increasing counter-clockwise (pi/2 = west).
--   Texture:SetRotation(r) rotates counter-clockwise; the arrow atlas points up at r = 0.
local ADDON, ns = ...
local Arrow = {}
ns.Arrow = Arrow

local atan2, pi, abs, floor = (math.atan2 or atan2), math.pi, math.abs, math.floor
local TWO_PI = 2 * pi
local UPDATE_INTERVAL = 0.08
local ARRIVE_YARDS = 10
local GREEN_DEG, YELLOW_DEG = 25, 110

local frame
local target          -- { kind = "route"|"quest"|"manual", questID, stop/point }
local lastLabel, lastDistText, lastEtaText
local lastLabelT, lastDistInt, lastDistZone, lastEtaSec
local idleT, idleP, idleF, idleCheck
local mode = "route"  -- route: follow step 1; quest: follow a clicked quest; manual: /qroute way
local manualPoint, focusPoint
local lastPos, lastPosTime, smoothSpeed = nil, nil, 0
local arrivedAt

local function db() QuestRouteDB.arrow = QuestRouteDB.arrow or {}; return QuestRouteDB.arrow end

-- 1.20.0: inside a kill / collect / gather area the arrow fades out: within AREA_IN_YD of the
-- nearest known spawn of the objective (the quest's objective area). It comes back past
-- AREA_OUT_YD, or as soon as the step is no longer that objective. /qroute arrowfade on|off.
local AREA_IN_YD, AREA_OUT_YD, FADE_PER_SEC, AREA_ALPHA = 60, 90, 3, 0.15
Arrow.AREA_IN_YD, Arrow.AREA_OUT_YD = AREA_IN_YD, AREA_OUT_YD
local inArea, wantFade, fadeA = false, false, 1
function Arrow.InArea() return inArea end

---------------------------------------------------------------------------
-- Pure math (tested outside the game)
---------------------------------------------------------------------------
-- Vector from player to target as (north, west) yards, or nil if not comparable.
function Arrow.Vector(p, t)
	if not p or not t then return nil end
	if p.wx and t.wx and p.inst ~= nil and p.inst == t.inst then
		return t.wx - p.wx, t.wy - p.wy
	end
	if p.mapID and p.mapID == t.mapID and p.x and t.x then
		local w, h = ns.Data.MapSize(p.mapID)
		if w then
			-- map x grows east, map y grows south
			return -(t.y - p.y) * h, -(t.x - p.x) * w
		end
	end
	return nil
end

-- Angle of the target relative to where the player faces, in (-pi, pi].
-- Positive = target is to the left (counter-clockwise), negative = to the right.
function Arrow.RelativeAngle(dNorth, dWest, facing)
	local bearing = atan2(dWest, dNorth) -- 0 = north, ccw positive (same convention as facing)
	local rel = (bearing - facing) % TWO_PI
	if rel > pi then rel = rel - TWO_PI end
	return rel
end

-- "green" | "yellow" | "red"
function Arrow.ColorFor(rel)
	local deg = abs(rel) * 180 / pi
	if deg <= GREEN_DEG then return "green" elseif deg <= YELLOW_DEG then return "yellow" end
	return "red"
end
local COLORS = { green = { 0.2, 1, 0.2 }, yellow = { 1, 0.85, 0.1 }, red = { 1, 0.25, 0.2 } }

---------------------------------------------------------------------------
-- Target selection
---------------------------------------------------------------------------
local function corpseEnabled()
	return not QuestRouteDB or QuestRouteDB.corpseArrow ~= false
end

-- While dead or in ghost form, point at the body instead of a quest step.
-- Returns a target (with or without a position) or nil when the player is alive
-- or the setting is off.
function Arrow.CorpseTarget()
	if not corpseEnabled() then return nil end
	if not (ns.Data and ns.Data.IsDeadOrGhost and ns.Data.IsDeadOrGhost()) then return nil end
	local p, reason = nil, "other-zone"
	if ns.Data.GetCorpsePos then
		p, reason = ns.Data.GetCorpsePos()
	end
	if p then return p end
	return {
		corpse = true,
		title = "Your corpse",
		stepType = "CORPSE",
		missing = reason or "other-zone",
	}
end

-- Of a list of decorated points, the one nearest the player.
local function nearestPoint(points, player)
	if not (points and player and ns.Route and ns.Route.Dist) then return nil end
	local best, bd
	for _, p in ipairs(points) do
		local d = ns.Route.Dist(player, p)
		if d and (not bd or d < bd) then best, bd = p, d end
	end
	return best
end

-- For kill / collect / gather steps, retarget the arrow at the nearest known
-- spawn as the player moves, without waiting for a route recompute.
local nearSrc, nearPt, nearCopy
local function withNearestSpawn(s, player)
	if not s or s.corpse or s.manual or s._travelHop then return s end
	if s.stepType ~= "DO" then return s end
	local pts = s.objPoints
	if not (pts and #pts > 0 and player) then return s end
	local n = nearestPoint(pts, player)
	if not n then return s end
	if n.mapID == s.mapID and n.x == s.x and n.y == s.y then return s end
	if s == nearSrc and n == nearPt and nearCopy then return nearCopy end
	local t = nearCopy or {}
	for k in pairs(t) do t[k] = nil end
	for k, v in pairs(s) do t[k] = v end
	t.mapID, t.x, t.y = n.mapID, n.x, n.y
	t.wx, t.wy, t.inst = n.wx, n.wy, n.inst
	t.zoneID = n.zoneID or t.zoneID
	t.zoneName = n.zoneName or t.zoneName
	nearSrc, nearPt, nearCopy = s, n, t
	return t
end

local function resolveTarget(player)
	local corpse = Arrow.CorpseTarget()
	if corpse then return corpse end
	if mode == "manual" and manualPoint then return manualPoint end
	if mode == "focus" and focusPoint then return focusPoint end
	local s = ns.Steps and (ns.Steps.GetCurrent()) or nil
	player = player or (ns.Data and ns.Data.GetPlayerPos and ns.Data.GetPlayerPos())
	local near = withNearestSpawn(s, player)
	if s and ns.Travel and ns.Travel.ViaTarget then
		local via = ns.Travel.ViaTarget(near or s, player)
		if via then
			-- Point at the flight master / dock first; keep a travel label.
			if not via.title then
				via.title = (s.travel and s.travel.text) or via.name or s.title
				via.stepType = via.stepType or "TRAVEL"
				via.objText = via.objText or (s.travel and s.travel.text)
				via._travelHop = true
			end
			return via
		end
	end
	return near
end

function Arrow.GetTarget()
	return target
end

-- Kept for compatibility: clicking a step now selects it through ns.Steps.
function Arrow.SetQuestTarget(questID)
	local st = ns.state
	for _, s in ipairs(st and st.route or {}) do
		if s.questID == questID then ns.Steps.Select(s); break end
	end
	mode, manualPoint, arrivedAt = "route", nil, nil
	Arrow.Refresh()
end

function Arrow.FollowRoute()
	mode, manualPoint, arrivedAt = "route", nil, nil
	Arrow.Refresh()
end

-- Point the arrow at a quest's objective without selecting it as the NOW step.
function Arrow.SetFocusQuest(questID)
	local p = ns.Objectives and ns.Objectives.LocateQuest and ns.Objectives.LocateQuest(questID)
	if not p then return nil end
	p.focus = true
	mode, focusPoint, arrivedAt = "focus", p, nil
	if not db().enabled then db().enabled = true end
	Arrow.Refresh()
	return p
end

function Arrow.ClearFocus()
	focusPoint = nil
	if mode == "focus" then
		mode, arrivedAt = "route", nil
		Arrow.Refresh()
	end
end

function Arrow.GetFocusPoint() return focusPoint end

-- x, y in 0..1 on uiMapID
function Arrow.SetManual(mapID, x, y, label)
	local p = { mapID = mapID, x = x, y = y, title = label, manual = true }
	ns.Data.Decorate(p)
	p.objText = string.format("%s (%.1f, %.1f)", p.zoneName or "?", x * 100, y * 100)
	mode, manualPoint, arrivedAt = "manual", p, nil
	if not db().enabled then db().enabled = true end
	Arrow.Refresh()
	return p
end

function Arrow.GetMode() return mode, nil, manualPoint end

-- Called by Core after each route recompute.
function Arrow.OnRouteUpdated()
	if mode == "focus" and focusPoint and focusPoint.questID and ns.Objectives and ns.Objectives.LocateQuest then
		local p = ns.Objectives.LocateQuest(focusPoint.questID)
		if p then p.focus = true; focusPoint = p end
	end
	target = resolveTarget(); arrivedAt = nil
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local function savePos()
	local point, _, relPoint, x, y = frame:GetPoint(1)
	db().pos = { point = point, relPoint = relPoint, x = x, y = y }
end

function Arrow.ApplyPosition()
	if not frame then return end
	frame:ClearAllPoints()
	local p = db().pos
	if p and p.point then frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
	else frame:SetPoint("TOP", UIParent, "TOP", 0, -140) end
	frame:SetScale(db().scale or 1)
end

function Arrow.ApplyLock()
	if not frame then return end
	local locked = db().locked
	frame:EnableMouse(not locked)
	if frame.bg then frame.bg:Hide() end
end

function Arrow.Create()
	if frame then return frame end
	frame = CreateFrame("Frame", "QuestRouteArrowFrame", UIParent)
	frame:SetSize(56, 56)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) if not db().locked then self:StartMoving() end end)
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos() end)

	-- No backdrop: only the arrow and its text should show. The frame is still a drag
	-- handle while unlocked; it just has nothing drawn behind the arrow.
	frame.bg = frame:CreateTexture(nil, "BACKGROUND")
	frame.bg:SetAllPoints()
	ns.Compat.SetColorTexture(frame.bg, 0, 0, 0, 0)
	frame.bg:Hide()

	frame.arrow = frame:CreateTexture(nil, "ARTWORK")
	frame.arrow:SetSize(44, 44)
	frame.arrow:SetPoint("CENTER")
	-- Built-in atlas used by Forever's own SuperTrackedFrame (points up at rotation 0).
	local ok = pcall(frame.arrow.SetTexture, frame.arrow, "Interface\\AddOns\\QuestRoute\\Textures\\arrow")
	if not ok then
		ok = frame.arrow.SetAtlas and pcall(frame.arrow.SetAtlas, frame.arrow, "Navigation-Tracked-Arrow", false)
		if not ok then frame.arrow:SetTexture("Interface\\Minimap\\MinimapArrow") end
	end

	-- 1.16.0: green check mark shown in place of the arrow when you reach the NPC of an
	-- Accept / Turn in step (built-in ready-check texture; no new file).
	frame.check = frame:CreateTexture(nil, "ARTWORK")
	frame.check:SetSize(40, 40)
	frame.check:SetPoint("CENTER")
	local okC = pcall(frame.check.SetTexture, frame.check, "Interface\\AddOns\\QuestRoute\\Textures\\arrive")
	if not okC then frame.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready") end
	ns.Compat.SetVertexColor(frame.check, 0.25, 1, 0.25)
	frame.check:Hide()

	frame.dist = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.dist:SetPoint("TOP", frame, "BOTTOM", 0, -2)
	frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.label:SetPoint("TOP", frame.dist, "BOTTOM", 0, -2)
	frame.label:SetWidth(260)
	frame.label:SetWordWrap(true)
	frame.eta = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.eta:SetPoint("TOP", frame.label, "BOTTOM", 0, -1)

	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("QuestRoute arrow")
		GameTooltip:AddLine("Drag to move. /qroute arrow lock to lock it in place.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local acc = 0
	frame:SetScript("OnUpdate", function(_, elapsed)
		acc = acc + elapsed
		if acc < UPDATE_INTERVAL then return end
		local dt = acc
		acc = 0
		local ok2, err = pcall(Arrow.Update, dt)
		if not ok2 and QuestRouteDB.debug then ns.Print(err) end
	end)

	Arrow.ApplyPosition()
	Arrow.ApplyLock()
	return frame
end

function Arrow.Refresh()
	if not QuestRouteDB then return end
	local enabled = db().enabled ~= false
	local open = not (ns.UI and ns.UI.GuideOpen) or ns.UI.GuideOpen()
	local mini = ns.UI and ns.UI.IsMinimized and ns.UI.IsMinimized()
	if enabled then Arrow.Create() end
	-- Hidden while the guide is minimized; combat / enabled / closed-window rules are unchanged.
	if frame then frame:SetShown(enabled and open and not mini) end
	lastLabel, lastDistText, lastEtaText = nil, nil, nil
	lastLabelT, lastDistInt, lastDistZone, lastEtaSec = nil, nil, nil, nil
	idleT, idleP, idleF, idleCheck = nil, nil, nil, nil
	nearSrc, nearPt = nil, nil
	target = resolveTarget()
end

function Arrow.SetEnabled(on) db().enabled = on and true or false; Arrow.Refresh() end
function Arrow.SetLocked(on) db().locked = on and true or false; Arrow.Create(); Arrow.ApplyLock() end
function Arrow.ResetPosition() db().pos = nil; Arrow.Create(); Arrow.ApplyPosition() end

local function fmtTime(sec)
	if sec >= 3600 then return string.format("%dh %dm", floor(sec / 3600), floor(sec % 3600 / 60)) end
	if sec >= 60 then return string.format("%dm %02ds", floor(sec / 60), floor(sec % 60)) end
	return string.format("%ds", floor(sec))
end

local function currentSpeed(p, dist, dt)
	local speed
	if GetUnitSpeed then
		local okS, cur = pcall(GetUnitSpeed, "player")
		if okS then speed = ns.num(cur) end
	end
	-- Fallback (stats can be secret): speed from how fast the distance is closing.
	if dist and lastPos and dt > 0 then
		local closing = (lastPos - dist) / dt
		smoothSpeed = smoothSpeed * 0.85 + math.max(closing, 0) * 0.15
	end
	lastPos = dist
	if speed and speed > 0 then return speed end
	return smoothSpeed > 0.5 and smoothSpeed or nil
end

local VERB = { ACCEPT = "Accept", DO = "Complete", TURNIN = "Turn in", TRAVEL = "Go to" }
local function labelFor(t)
	if t.corpse then return "Your corpse" end
	if t.manual then return "|cff88bbffWaypoint|r " .. (t.objText or "") end
	if db().text == false then return "" end
	if t._travelHop then
		return "|cffffd100Travel|r " .. (t.objText or t.title or "?")
	end
	return "|cffffd100" .. (VERB[t.stepType] or "") .. "|r " .. (t.title or "?")
end

---------------------------------------------------------------------------
-- 1.16.0: arrival check mark (Accept / Turn in steps only)
---------------------------------------------------------------------------
local CHECK_IN_YD, CHECK_OUT_YD = 12, 18
local checkKey, checkOn = nil, false
local interacting = false -- a quest / gossip frame is open
Arrow.CHECK_IN_YD, Arrow.CHECK_OUT_YD = CHECK_IN_YD, CHECK_OUT_YD

function Arrow.SetInteracting(on) interacting = on and true or false end
function Arrow.CheckShown() return checkOn end

local function checkEligible(t)
	if not t or mode ~= "route" then return false end
	if t.stepType ~= "ACCEPT" and t.stepType ~= "TURNIN" then return false end
	if t.corpse or t.manual or t.focus or t._travelHop or t.nextHub or t.waypoint then return false end
	return true
end

local function targeted(t)
	-- The NPC of this step is your target (by name, when the step knows it).
	if not (UnitExists and UnitName and t.npcName) then return false end
	local okE, ex = pcall(UnitExists, "target")
	if not (okE and ex) then return false end
	local okN, n = pcall(UnitName, "target")
	return okN and type(n) == "string" and n == t.npcName
end

-- Returns true when the check mark should be shown for target t at dist yards.
function Arrow.CheckWanted(t, dist)
	if not checkEligible(t) then checkKey, checkOn = nil, false; return false end
	local k = (t.stepType or "") .. ":" .. tostring(t.questID)
	if k ~= checkKey then checkKey, checkOn = k, false end
	if dist <= CHECK_IN_YD or targeted(t) or (interacting and dist <= 40) then
		checkOn = true
	elseif checkOn and dist > CHECK_OUT_YD then
		checkOn = false
	end
	return checkOn
end

local function showCheck(dist)
	frame.arrow:Hide()
	frame.check:Show()
	frame.eta:SetText("")
	frame.dist:SetText(string.format("|cff33ff33Here|r  %d yd", floor(dist + 0.5)))
end

local function hideCheck()
	if frame.check then frame.check:Hide() end
end

local function setLabel(txt) if txt ~= lastLabel then lastLabel = txt; frame.label:SetText(txt) end end
local function setDist(txt) if txt ~= lastDistText then lastDistText = txt; frame.dist:SetText(txt) end end
local function setEta(txt) if txt ~= lastEtaText then lastEtaText = txt; frame.eta:SetText(txt) end end

local update
function Arrow.Update(dt)
	if not frame or not frame:IsShown() then return end
	wantFade = false
	update(dt)
	local goal = wantFade and AREA_ALPHA or 1
	if fadeA ~= goal then
		local step = (tonumber(dt) or UPDATE_INTERVAL) * FADE_PER_SEC
		if step <= 0 then step = UPDATE_INTERVAL * FADE_PER_SEC end
		if goal < fadeA then fadeA = math.max(goal, fadeA - step) else fadeA = math.min(goal, fadeA + step) end
		frame:SetAlpha(fadeA)
	end
end

update = function(dt)
	local p = ns.Data and ns.Data.GetPlayerPos and ns.Data.GetPlayerPos()
	target = resolveTarget(p)
	local t = target
	if not t then
		idleT = nil
		frame.arrow:Hide(); hideCheck(); checkOn = false; setDist(""); setEta("")
		setLabel("|cff999999No route step with a location|r")
		return
	end
	if t.corpse and not t.x then
		idleT = nil
		setLabel(labelFor(t))
		frame.arrow:Hide(); hideCheck(); checkOn = false; setEta("")
		setDist("|cffff9933Corpse: other zone|r")
		return
	end
	local facing = GetPlayerFacing and ns.num((GetPlayerFacing()))
	local fq = facing and floor(facing * 200) or false
	if p and t == idleT and p == idleP and fq == idleF and checkOn == idleCheck
		and not arrivedAt and not interacting and (not lastEtaText or lastEtaText == "") then
		wantFade = inArea
		return
	end
	if t ~= lastLabelT then
		lastLabelT = t
		setLabel(labelFor(t))
	end
	if not p or not p.x then
		frame.arrow:Hide(); hideCheck(); checkOn = false; frame.eta:SetText("")
		frame.dist:SetText("|cff999999No position here|r")
		return
	end
	-- 1.7.3: shaded-area (blob) objectives keep the arrow. It points at the
	-- nearest spawn, or the game's POI centre when no spawn is known.
	if p.inst and t.inst and p.inst ~= t.inst then
		frame.arrow:Hide(); hideCheck(); checkOn = false; frame.eta:SetText("")
		frame.dist:SetText(t.corpse and "|cffff9933Corpse: other zone|r" or "|cffff9933Other continent|r")
		return
	end
	local dN, dW = Arrow.Vector(p, t)
	if not dN then
		frame.arrow:Hide(); hideCheck(); checkOn = false; frame.eta:SetText("")
		if t.corpse then
			frame.dist:SetText("|cffff9933Corpse: other zone|r")
		else
			frame.dist:SetText("|cffff9933Other zone: " .. (t.zoneName or "?") .. "|r")
		end
		return
	end
	local dist = math.sqrt(dN * dN + dW * dW)

	-- Kill / collect / gather: stay on the nearest spawn even when you are
	-- standing in the objective area (do not hide the arrow or the distance).
	local stayOnObjective = (t.stepType == "DO" and not t.manual and not t.corpse and not t._travelHop and not t.waypoint)
	if stayOnObjective and db().fadeInArea ~= false and type(t.objPoints) == "table" and #t.objPoints > 0 then
		if dist <= AREA_IN_YD then inArea = true elseif dist > AREA_OUT_YD then inArea = false end
	else
		inArea = false
	end
	wantFade = inArea
	if Arrow.CheckWanted(t, dist) then
		showCheck(dist)
		return
	end
	hideCheck()

	if dist <= ARRIVE_YARDS and not stayOnObjective then
		-- The arrow disappears on arrival; the next step takes over when the
		-- route recomputes (objective done, quest accepted or turned in).
		frame.arrow:Hide()
		frame.dist:SetText(mode == "manual" and "|cff33ff33Arrived|r" or "")
		frame.eta:SetText("")
		arrivedAt = arrivedAt or GetTime()
		-- A manual waypoint clears itself a few seconds after arrival; quest steps
		-- advance on their own when the route recomputes (objective done / turned in).
		if mode == "manual" and not t.corpse and GetTime() - arrivedAt > 4 then Arrow.FollowRoute() end
		return
	end
	arrivedAt = nil

	local distInt = floor(dist + 0.5)
	local diffZone = (p.zoneID and t.zoneID and p.zoneID ~= t.zoneID) and (t.zoneName or "?") or ""
	if distInt ~= lastDistInt or diffZone ~= lastDistZone then
		lastDistInt, lastDistZone = distInt, diffZone
		if diffZone ~= "" then
			setDist(string.format("%d yd  |cff88bbff(%s)|r", distInt, diffZone))
		else
			setDist(string.format("%d yd", distInt))
		end
	end

	-- Standing on the point: keep the distance and step name, but there is no direction to draw.
	if dist < 1 then
		frame.arrow:Hide()
		frame.eta:SetText("")
		return
	end

	if not facing then
		frame.arrow:Hide() -- facing is nil inside instances
	else
		local rel = Arrow.RelativeAngle(dN, dW, facing)
		frame.arrow:SetRotation(rel)
		if db().colors ~= false then
			local c = COLORS[Arrow.ColorFor(rel)]
			ns.Compat.SetVertexColor(frame.arrow, c[1], c[2], c[3])
		else
			ns.Compat.SetVertexColor(frame.arrow, 1, 0.82, 0) -- single gold arrow
		end
		frame.arrow:Show()
	end

	if db().eta ~= false then
		local speed = currentSpeed(p, dist, dt)
		if speed then
			local sec = floor(dist / speed)
			if sec ~= lastEtaSec then
				lastEtaSec = sec
				setEta("ETA " .. fmtTime(sec))
			end
		else
			lastEtaSec = nil
			setEta("")
		end
	else
		lastEtaSec = nil
		setEta("")
	end
	idleT, idleP, idleF, idleCheck = t, p, fq, checkOn
end
