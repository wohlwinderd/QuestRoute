-- QuestRoute: MapPins.lua
-- Numbered step pins on the world map (with a line through the next steps) and on the minimap
-- (a thinner line, clipped to the minimap's live size and shape).
-- No pin library, no data provider: plain child frames on the map canvas and on Minimap,
-- refreshed through hooksecurefunc post-hooks, so Blizzard's map code is never replaced.
local ADDON, ns = ...
local Pins = {}
ns.Pins = Pins

local sqrt, cos, sin = math.sqrt, math.cos, math.sin
local wm = { pins = {}, lines = {} }
local mm = { pins = {}, lines = {} }
local hooked = false

local function db() return QuestRouteDB end
local function enabled(opt) return db() and db()[opt] end

-- Steps to show: current step first, then the following ones.
local function upcoming(n)
	local out = {}
	local st = ns.state
	if not st or not st.route then return out end
	local _, ci = ns.Steps.GetCurrent()
	ci = ci or 1
	local fid = ns.Objectives and ns.Objectives.GetFocus and ns.Objectives.GetFocus()
	local have
	for i = ci, math.min(#st.route, ci + n - 1) do
		local focused = fid and st.route[i].questID == fid or false
		if focused then have = true end
		out[#out + 1] = { stop = st.route[i], n = i, current = (i == ci), focused = focused }
	end
	if fid and not have then
		local stop
		for _, s in ipairs(st.route) do
			if s.questID == fid and (s.x or s.wx) then stop = s; break end
		end
		if (not stop) and ns.Objectives and ns.Objectives.LocateQuest then
			stop = ns.Objectives.LocateQuest(fid)
		end
		if stop then
			out[#out + 1] = { stop = stop, n = 0, current = false, focused = true }
		end
	end
	return out
end

-- Built-in waypoint / quest-POI pins (Forever's own map templates use these atlases).
-- Never fall back to a coloured square: that's what looked like a blank box in 1.4.
local PIN_ATLAS_CUR = { "Waypoint-MapPin-Tracked", "UI-QuestPoi-QuestNumber-SuperTracked", "UI-QuestPoi-QuestNumber" }
local PIN_ATLAS = { "Waypoint-MapPin-Untracked", "UI-QuestPoi-QuestNumber" }
local PIN_TEX_CUR = { "Interface\\AddOns\\QuestRoute\\Textures\\pin", "Interface\\GossipFrame\\ActiveQuestIcon", "Interface\\QuestFrame\\UI-Quest-BulletPoint" }
local PIN_TEX = { "Interface\\AddOns\\QuestRoute\\Textures\\pin", "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\QuestFrame\\UI-Quest-BulletPoint" }
local GLOW_ATLAS = { "Waypoint-MapPin-Highlight", "UI-QuestPoi-OuterGlow" }

local function tryAtlas(tex, list)
	if not (tex and tex.SetAtlas) then return false end
	for _, a in ipairs(list) do
		if pcall(tex.SetAtlas, tex, a, false) then tex._atlas = a; return true end
	end
	return false
end

local function tryTexture(tex, list)
	if not (tex and tex.SetTexture) then return false end
	for _, t in ipairs(list) do
		if pcall(tex.SetTexture, tex, t) then tex._file = t; return true end
	end
	return false
end

function Pins.SetIcon(tex, current)
	if tryAtlas(tex, current and PIN_ATLAS_CUR or PIN_ATLAS) then return true end
	return tryTexture(tex, current and PIN_TEX_CUR or PIN_TEX)
end

local function makePin(parent, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	f.glow = f:CreateTexture(nil, "BACKGROUND")
	f.glow:SetPoint("CENTER")
	f.glow:SetSize(size + 10, size + 10)
	f.glow:Hide()
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints()
	f.num = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.num:SetPoint("CENTER", f, "CENTER", 0, -1)
	if f.num.SetFont and GameFontNormalSmall and GameFontNormalSmall.GetFont then
		local path, _, flags = GameFontNormalSmall:GetFont()
		if path then pcall(f.num.SetFont, f.num, path, 11, (flags and flags ~= "" and flags) or "OUTLINE") end
	end
	f:EnableMouse(true)
	f:SetScript("OnEnter", Pins._OnEnterStep)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return f
end

function Pins._OnEnterAvail(self)
	local c = self.cluster
	if not c then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if c.n == 1 then
		local m = c.members[1]
		GameTooltip:AddLine((m.title or "Quest"), 1, 0.82, 0)
	else
		GameTooltip:AddLine(c.n .. " quests here", 1, 0.82, 0)
		for _, m in ipairs(c.members) do
			GameTooltip:AddLine(m.title or ("Quest " .. (m.questID or "?")), 1, 1, 1)
		end
	end
	GameTooltip:Show()
end

function Pins._OnEnterStep(self)
	local s = self.stop
	if not s then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(self.n .. ". " .. ((ns.UI.VERB[s.stepType] or "") .. " " .. (s.title or "?")), 1, 0.82, 0)
	for _, o in ipairs(s.objectives or {}) do
		if not o.finished then GameTooltip:AddLine(o.text, 1, 1, 1) end
	end
	GameTooltip:Show()
end

local function styla(pin, item)
	pin.stop, pin.n, pin.cluster = item.stop, item.n, nil
	Pins.SetIcon(pin.icon, item.current or item.focused)
	pin.num:SetText(item.n and tostring(item.n) or "")
	if pin.SetScript then pin:SetScript("OnEnter", Pins._OnEnterStep) end
	if item.current or item.focused then
		if not tryAtlas(pin.glow, GLOW_ATLAS) then pin.glow:Hide() else pin.glow:Show() end
	else
		pin.glow:Hide()
	end
end

-- Position of a stop on a given uiMap (0..1), converting through world coordinates if needed.
local function posOnMap(stop, mapID)
	if stop.mapID == mapID and stop.x then return stop.x, stop.y end
	if stop.inst and stop.wx and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
		local _, pos = ns.safe(C_Map.GetMapPosFromWorldPos, stop.inst, CreateVector2D(stop.wx, stop.wy), mapID)
		if type(pos) == "table" and pos.GetXY then
			local x, y = ns.safe(pos.GetXY, pos)
			x, y = ns.num(x), ns.num(y)
			if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x, y end
		end
	end
	return nil
end

-- Group map items whose 0-1 positions sit within radius of each other.
-- Deterministic: sort by y, then x, then attach each point to the first
-- cluster whose centre is close enough. Returns { {x,y, members, n}, ... }.
Pins.CLUSTER_RADIUS = 0.018 -- about 70 yd on a 4000-yd zone map
function Pins.Cluster(items, radius)
	radius = radius or Pins.CLUSTER_RADIUS
	local pts = {}
	for _, it in ipairs(items or {}) do
		local x, y = tonumber(it.x), tonumber(it.y)
		if x and y then
			pts[#pts + 1] = it
		end
	end
	table.sort(pts, function(a, b)
		if a.y ~= b.y then return a.y < b.y end
		if a.x ~= b.x then return a.x < b.x end
		return tostring(a.title or a.n or "") < tostring(b.title or b.n or "")
	end)
	local clusters, used = {}, {}
	for i, it in ipairs(pts) do
		if not used[i] then
			local mem = { it }
			used[i] = true
			local sx, sy = it.x, it.y
			for j = i + 1, #pts do
				if not used[j] then
					local o = pts[j]
					local cx, cy = sx / #mem, sy / #mem
					local dx, dy = o.x - cx, o.y - cy
					if dx * dx + dy * dy <= radius * radius then
						used[j] = true
						mem[#mem + 1] = o
						sx, sy = sx + o.x, sy + o.y
					end
				end
			end
			clusters[#clusters + 1] = { x = sx / #mem, y = sy / #mem, members = mem, n = #mem }
		end
	end
	return clusters
end

-- Eligible current-zone pick-ups for map pins only (never the route).
function Pins.AvailableItems(mapID, player, inLog)
	if not (mapID and ns.Discover and ns.Discover.AvailableInZone) then return {} end
	if QuestRouteDB and QuestRouteDB.availablePins == false then return {} end
	local st = ns.state
	local canCache = (player == nil and inLog == nil and st ~= nil)
	if canCache and st._availPinsMap == mapID and st._availPins then
		return st._availPins
	end
	player = player or (st and st.player)
	local logSet = inLog or (st and st.inLog) or {}
	local items = {}
	for _, c in ipairs(ns.Discover.AvailableInZone(player, logSet, mapID)) do
		local x, y = posOnMap(c.point, mapID)
		if x then
			items[#items + 1] = { x = x, y = y, title = c.title, questID = c.questID, level = c.level, source = c.source, cand = c }
		end
	end
	local clustered = Pins.Cluster(items)
	if canCache then
		st._availPinsMap = mapID
		st._availPins = clustered
	end
	return clustered
end

-- The frame we parent pins and the route line to: WorldMapFrame's canvas
-- (ScrollContainer.Child). OpenMap lives inside that same frame and paints its
-- stitched art on top; other windowed-map addons (Mapster, Leatrix Maps) keep
-- this canvas too. When OpenMap is stitched we place points with OpenMapAPI
-- (CanvasFromWorldPos, including ones past the current uiMap) and put our
-- overlay above OM.ArtTopLevel(), otherwise our line sits under its art.
local function openMapAPI()
	local OM = rawget(_G, "OpenMapAPI")
	if type(OM) ~= "table" then return nil end
	if OM.major ~= nil and OM.major ~= 1 then return nil end
	return OM
end

local function openMapStitched()
	local OM = openMapAPI()
	if not OM or type(OM.IsStitched) ~= "function" then return false, OM end
	local ok, stitched = pcall(OM.IsStitched)
	return ok and stitched and true or false, OM
end

local function mapCanvas()
	local W = WorldMapFrame
	if not W then return nil end
	if W.GetCanvas then
		local ok, c = pcall(W.GetCanvas, W)
		if ok and c then return c end
	end
	-- Usual Blizzard layout if GetCanvas is missing or failed.
	local sc = W.ScrollContainer
	if type(sc) == "table" and sc.Child then return sc.Child end
	if W.GetCanvasContainer then
		local ok, sc2 = pcall(W.GetCanvasContainer, W)
		if ok and type(sc2) == "table" and sc2.Child then return sc2.Child end
	end
	return nil
end

local function artTopLevel()
	local OM = openMapAPI()
	if not (OM and OM.ArtTopLevel) then return nil end
	if OM.version and OM.version < 2 then return nil end
	local ok, n = pcall(OM.ArtTopLevel)
	if ok and type(n) == "number" and n > 0 then return n end
	return nil
end

local function ensureOverlay(canvas)
	if not canvas then return nil end
	if not wm.overlay then
		wm.overlay = CreateFrame("Frame", "QuestRouteWorldMapOverlay", canvas)
		wm.overlayCanvas = canvas
	elseif wm.overlayCanvas ~= canvas then
		if wm.overlay.SetParent then pcall(wm.overlay.SetParent, wm.overlay, canvas) end
		wm.overlayCanvas = canvas
	end
	if wm.overlay.SetAllPoints then wm.overlay:SetAllPoints(canvas) end
	if wm.overlay.Show then wm.overlay:Show() end
	local base = 1
	if canvas.GetFrameLevel then
		local ok, n = pcall(canvas.GetFrameLevel, canvas)
		if ok and type(n) == "number" then base = n end
	end
	local level = base + 2000
	local art = artTopLevel()
	if art then level = math.max(level, art + 10) end
	if wm.overlay.SetFrameLevel then pcall(wm.overlay.SetFrameLevel, wm.overlay, level) end
	return wm.overlay
end

-- A stop's position on the canvas, 0..1 on the current uiMap. When OpenMap's
-- stitched map is showing, the value can sit outside 0..1 (a neighbouring zone
-- still on screen).
local CONTINENT_INST = { [1415] = 0, [1414] = 1 }
local WORLD_OR_CONTINENT = { [946] = true, [947] = true, [1414] = true, [1415] = true }

local function isContinentOrWorld(mapID)
	if not mapID then return false end
	if WORLD_OR_CONTINENT[mapID] then return true end
	if C_Map and C_Map.GetMapInfo then
		local info = ns.safe(C_Map.GetMapInfo, mapID)
		if type(info) == "table" and type(info.mapType) == "number" and info.mapType <= 2 then
			return true
		end
	end
	return false
end

local function inCanvasBounds(x, y, mapID, stitched)
	if not (x and y) then return false end
	if not stitched or isContinentOrWorld(mapID) then
		return x >= 0 and x <= 1 and y >= 0 and y <= 1
	end
	-- On OpenMap's stitched zone view, allow neighbouring zones just past 0..1,
	-- but never shoot lines far off-canvas (e.g. another continent).
	return x >= -0.5 and x <= 1.5 and y >= -0.5 and y <= 1.5
end

local function posOnCanvas(stop, mapID)
	if not stop then return nil end
	local mapInst = CONTINENT_INST[mapID]
	if mapInst ~= nil and stop.inst ~= nil and stop.inst ~= mapInst then return nil end
	local stitched, OM = openMapStitched()
	if stitched and OM then
		local mx, my
		if OM.CanvasFromWorldPos and (not OM.version or OM.version >= 2) then
			local inst, wx, wy = stop.inst, stop.wx, stop.wy
			if inst and wx and wy then
				local ok, x, y = pcall(OM.CanvasFromWorldPos, inst, wx, wy)
				if ok then mx, my = ns.num(x), ns.num(y) end
			end
		end
		if not (mx and my) and OM.WorldFromMap and OM.MapFromWorld and stop.mapID and stop.x and stop.y then
			local ok, u, v = pcall(OM.WorldFromMap, stop.mapID, stop.x, stop.y)
			u, v = ok and ns.num(u), ok and ns.num(v)
			if u and v then
				local ok2, x, y = pcall(OM.MapFromWorld, mapID, u, v)
				if ok2 then mx, my = ns.num(x), ns.num(y) end
			end
		end
		if mx and my then
			if inCanvasBounds(mx, my, mapID, true) then return mx, my end
			return nil
		end
	end
	local x, y = posOnMap(stop, mapID)
	if x and y and inCanvasBounds(x, y, mapID, false) then return x, y end
	return nil
end

local function playerOnCanvas(mapID)
	local stitched, OM = openMapStitched()
	local p = ns.state and ns.state.player
	local mapInst = CONTINENT_INST[mapID]
	if mapInst ~= nil and p and p.inst ~= nil and p.inst ~= mapInst then return nil end
	if stitched and OM and OM.CanvasFromWorldPos and (not OM.version or OM.version >= 2)
		and p and p.inst and p.wx and p.wy then
		local ok, x, y = pcall(OM.CanvasFromWorldPos, p.inst, p.wx, p.wy)
		if ok then
			x, y = ns.num(x), ns.num(y)
			if x and y and inCanvasBounds(x, y, mapID, true) then return x, y end
		end
	end
	if C_Map and C_Map.GetPlayerMapPosition then
		local pp = ns.safe(C_Map.GetPlayerMapPosition, mapID, "player")
		if type(pp) == "table" and pp.GetXY then
			local px, py = ns.safe(pp.GetXY, pp)
			px, py = ns.num(px), ns.num(py)
			if px and py and inCanvasBounds(px, py, mapID, false) then return px, py end
		end
	end
	if p and p.mapID == mapID and p.x and p.y and inCanvasBounds(p.x, p.y, mapID, false) then return p.x, p.y end
	return nil
end

---------------------------------------------------------------------------
-- World map
---------------------------------------------------------------------------
function Pins.RefreshWorldMap()
	local W = WorldMapFrame
	if not W or not W.IsShown or not W:IsShown() then return end
	local canvas = mapCanvas()
	if not canvas then return end
	local overlay = ensureOverlay(canvas)
	if not overlay then return end
	for _, p in ipairs(wm.pins) do p:Hide() end
	for _, l in ipairs(wm.lines) do l:Hide() end
	if ns.UI and ns.UI.GuideOpen and not ns.UI.GuideOpen() then return end
	local showPins = enabled("mapPins")
	local showLines = enabled("mapLines")
	if not showPins and not showLines then return end

	local mapID = W.GetMapID and W:GetMapID()
	if not mapID then return end
	local w, h = canvas:GetWidth(), canvas:GetHeight()
	local cs = (W.GetCanvasScale and W:GetCanvasScale()) or 1
	if not w or w <= 0 or cs <= 0 then return end

	local pts = {}
	-- line starts at the player when we can place them on this canvas
	-- (on OpenMap's stitched view that can be a little off the current uiMap).
	local pState = ns.state and ns.state.player
	local px, py = playerOnCanvas(mapID)
	if px and py then pts[1] = { px, py, inst = pState and pState.inst } end
	local shown = 0
	for _, item in ipairs(upcoming(db().numPins or 7)) do
		local x, y = posOnCanvas(item.stop, mapID)
		if x then
			pts[#pts + 1] = { x, y, inst = item.stop and item.stop.inst }
			local hidePin = ns.QuestieCompat and ns.QuestieCompat.HideOurPin and ns.QuestieCompat.HideOurPin(item.stop, "map")
			if showPins and not hidePin then
				shown = shown + 1
				local pin = wm.pins[shown] or makePin(wm.overlay, 20)
				wm.pins[shown] = pin
				styla(pin, item)
				pin:SetScale(1 / cs)  -- constant on-screen size at any zoom
				pin:ClearAllPoints()
				pin:SetPoint("CENTER", wm.overlay, "TOPLEFT", x * w * cs, -y * h * cs)
				pin:Show()
			end
		end
	end

	-- 1.8.0: optional ! pins for unaccepted quests in this zone. Clustered.
	-- They never become route steps. A pin that sits on a route step is skipped
	-- so the numbered step stays readable.
	local hideAvail = ns.QuestieCompat and ns.QuestieCompat.HideOurPin and ns.QuestieCompat.HideOurPin(nil, "map")
	if showPins and enabled("availablePins") ~= false and not hideAvail then
		local occupied = {}
		local function taken(x, y)
			for _, p in ipairs(occupied) do
				local dx, dy = p[1] - x, p[2] - y
				if dx * dx + dy * dy <= (Pins.CLUSTER_RADIUS * Pins.CLUSTER_RADIUS) then return true end
			end
			return false
		end
		for _, p in ipairs(pts) do occupied[#occupied + 1] = p end
		local avail = Pins.AvailableItems(mapID)
		for _, cl in ipairs(avail) do
			if not taken(cl.x, cl.y) then
				shown = shown + 1
				local pin = wm.pins[shown] or makePin(wm.overlay, 18)
				wm.pins[shown] = pin
				pin.stop, pin.n, pin.cluster = nil, cl.n > 1 and cl.n or "", cl
				-- available-quest look: the untracked / available icon, no step number
				-- unless the cluster holds more than one quest
				Pins.SetIcon(pin.icon, false)
				-- prefer the available-quest texture when the atlas path failed over
				if pin.icon.SetTexture and not pin.icon._atlas then
					pcall(pin.icon.SetTexture, pin.icon, "Interface\\GossipFrame\\AvailableQuestIcon")
				end
				pin.num:SetText(cl.n > 1 and tostring(cl.n) or "")
				if pin.glow then pin.glow:Hide() end
				pin:SetScale(1 / cs)
				pin:ClearAllPoints()
				pin:SetPoint("CENTER", wm.overlay, "TOPLEFT", cl.x * w * cs, -cl.y * h * cs)
				-- tooltip: shared OnEnter handler (no per-redraw closure allocation)
				pin:SetScript("OnEnter", Pins._OnEnterAvail)
				pin:Show()
				occupied[#occupied + 1] = { cl.x, cl.y }
			end
		end
	end

	if showLines and #pts >= 2 and wm.overlay and wm.overlay.CreateLine then
		local drawn = 0
		for i = 1, #pts - 1 do
			local a, b = pts[i], pts[i + 1]
			if not (a.inst ~= nil and b.inst ~= nil and a.inst ~= b.inst) then
				drawn = drawn + 1
				local l = wm.lines[drawn]
				if not l then
					local ok, line = pcall(wm.overlay.CreateLine, wm.overlay, nil, "ARTWORK")
					if ok and line then
						l = line
						wm.lines[drawn] = l
					end
				end
				if l then
					if i == 1 then
						ns.Compat.SetColorTexture(l, 1, 0.88, 0.15, 0.95)
						if l.SetThickness then l:SetThickness(3.6 / cs) end
					else
						ns.Compat.SetColorTexture(l, 1, 0.82, 0.2, 0.34)
						if l.SetThickness then l:SetThickness(2.0 / cs) end
					end
					l:SetStartPoint("TOPLEFT", wm.overlay, a[1] * w, -a[2] * h)
					l:SetEndPoint("TOPLEFT", wm.overlay, b[1] * w, -b[2] * h)
					l:Show()
				end
			end
		end
	end
end

local function refreshWorldMapSafe()
	local ok, err = pcall(Pins.RefreshWorldMap)
	if not ok and db() and db().debug then ns.Print(err) end
end

local omHooked = false
local function hookOpenMap()
	if omHooked then return end
	local OM = openMapAPI()
	if not (OM and type(OM.RegisterCallback) == "function") then return end
	local listener = {}
	function listener:OpenMap_ViewChanged() refreshWorldMapSafe() end
	function listener:OpenMap_StitchedChanged() refreshWorldMapSafe() end
	local ok = pcall(OM.RegisterCallback, listener, "OpenMap_ViewChanged", "OpenMap_ViewChanged")
	if not ok then ok = pcall(OM.RegisterCallback, OM, listener, "OpenMap_ViewChanged") end
	if not ok then return end
	pcall(OM.RegisterCallback, listener, "OpenMap_StitchedChanged", "OpenMap_StitchedChanged")
	pcall(OM.RegisterCallback, OM, listener, "OpenMap_StitchedChanged")
	omHooked = true
end

local function hookWorldMap()
	hookOpenMap()
	if hooked or not WorldMapFrame then return end
	if not hooksecurefunc then hooked = true; return end
	hooked = true
	local r = refreshWorldMapSafe
	if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", r) end
	if WorldMapFrame.OnCanvasScaleChanged then hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", r) end
	if WorldMapFrame.HookScript then
		pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow", r)
		pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnSizeChanged", r)
	end
	-- Quest-log / windowed map: the canvas size changes without a map-id change.
	local sc = WorldMapFrame.ScrollContainer
	if not sc and WorldMapFrame.GetCanvasContainer then
		local ok, c = pcall(WorldMapFrame.GetCanvasContainer, WorldMapFrame)
		if ok then sc = c end
	end
	if type(sc) == "table" then
		if sc.OnCanvasSizeChanged and hooksecurefunc then hooksecurefunc(sc, "OnCanvasSizeChanged", r) end
		if sc.HookScript then pcall(sc.HookScript, sc, "OnSizeChanged", r) end
	end
end

---------------------------------------------------------------------------
-- Minimap shape, zoom, and line clipping
---------------------------------------------------------------------------
-- GetMinimapShape() convention used by SexyMap, ElvUI, Leatrix Plus, Basic Minimap,
-- and LibDBIcon. Quadrant flags are in SetTexCoord / LibDBIcon order:
--   1=bottom-right, 2=bottom-left, 3=top-right, 4=top-left
-- true = that corner is rounded (inscribed ellipse), false = square.
Pins.MINIMAP_SHAPES = {
	["ROUND"] = { true, true, true, true },
	["SQUARE"] = { false, false, false, false },
	["CORNER-TOPLEFT"] = { false, false, false, true },
	["CORNER-TOPRIGHT"] = { false, false, true, false },
	["CORNER-BOTTOMLEFT"] = { false, true, false, false },
	["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
	["SIDE-LEFT"] = { false, true, false, true },
	["SIDE-RIGHT"] = { true, false, true, false },
	["SIDE-TOP"] = { false, false, true, true },
	["SIDE-BOTTOM"] = { true, true, false, false },
	["TRICORNER-TOPLEFT"] = { false, true, true, true },
	["TRICORNER-TOPRIGHT"] = { true, false, true, true },
	["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
	["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

-- TomTom / Questie-style minimap diameters in yards (radius = diameter / 2).
-- Used only when C_Minimap.GetViewRadius is missing or fails.
Pins.MINIMAP_DIAMETER_OUTDOOR = { [0] = 466 + 2 / 3, [1] = 400, [2] = 333 + 1 / 3, [3] = 266 + 2 / 3, [4] = 200, [5] = 133 + 1 / 3 }
Pins.MINIMAP_DIAMETER_INDOOR = { [0] = 300, [1] = 240, [2] = 180, [3] = 120, [4] = 80, [5] = 50 }

-- GatherRoute-style line: thin, semi-transparent, and stopping short of pins
-- so it never covers the minimap's yellow quest dots or the step pins.
Pins.LINE_THICKNESS = 1.5
Pins.LINE_ALPHA = 0.45
Pins.NODE_GAP = 10
Pins.EDGE_MARGIN = 3

function Pins.MinimapShape()
	if GetMinimapShape then
		local ok, s = pcall(GetMinimapShape)
		if ok and type(s) == "string" then
			if Pins.MINIMAP_SHAPES[s] then return s end
		end
	end
	return "ROUND"
end

local function quadrantIndex(x, y)
	-- Same as LibDBIcon: 1=BR, 2=BL, 3=TR, 4=TL
	local q = 1
	if x < 0 then q = q + 1 end
	if y > 0 then q = q + 2 end
	return q
end

function Pins.PointInMinimap(x, y, hw, hh, shape)
	if not (hw and hh and hw > 0 and hh > 0) then return false end
	if math.abs(x) > hw + 1e-9 or math.abs(y) > hh + 1e-9 then return false end
	local flags = Pins.MINIMAP_SHAPES[shape or "ROUND"] or Pins.MINIMAP_SHAPES.ROUND
	if not flags[quadrantIndex(x, y)] then return true end
	return (x * x) / (hw * hw) + (y * y) / (hh * hh) <= 1 + 1e-9
end

local function addT(ts, t)
	if t and t >= -1e-9 and t <= 1 + 1e-9 then
		if t < 0 then t = 0 elseif t > 1 then t = 1 end
		ts[#ts + 1] = t
	end
end

local function uniqueT(ts)
	table.sort(ts)
	local out = {}
	for i = 1, #ts do
		if #out == 0 or math.abs(ts[i] - out[#out]) > 1e-9 then out[#out + 1] = ts[i] end
	end
	return out
end

-- Clip a segment to the minimap interior. hw/hh are the usable half-sizes
-- (already reduced by EDGE_MARGIN by the caller). gap trims unclipped ends
-- so the line stops short of pins. Returns a list of {x1,y1,x2,y2}.
function Pins.ClipRouteSegment(x1, y1, x2, y2, hw, hh, shape, gap)
	local out = {}
	if not (x1 and y1 and x2 and y2 and hw and hh and hw > 0 and hh > 0) then return out end
	local dx, dy = x2 - x1, y2 - y1
	local len = sqrt(dx * dx + dy * dy)
	if len < 1e-6 then return out end
	shape = shape or "ROUND"
	if not Pins.MINIMAP_SHAPES[shape] then shape = "ROUND" end
	gap = gap or Pins.NODE_GAP or 0

	local ts = { 0, 1 }
	if math.abs(dx) > 1e-12 then
		addT(ts, (hw - x1) / dx)
		addT(ts, (-hw - x1) / dx)
		addT(ts, (0 - x1) / dx)
	end
	if math.abs(dy) > 1e-12 then
		addT(ts, (hh - y1) / dy)
		addT(ts, (-hh - y1) / dy)
		addT(ts, (0 - y1) / dy)
	end
	-- Intersections with the inscribed ellipse (needed for rounded corners).
	local A = (dx * dx) / (hw * hw) + (dy * dy) / (hh * hh)
	if A > 1e-16 then
		local B = 2 * ((x1 * dx) / (hw * hw) + (y1 * dy) / (hh * hh))
		local C = (x1 * x1) / (hw * hw) + (y1 * y1) / (hh * hh) - 1
		local disc = B * B - 4 * A * C
		if disc >= -1e-12 then
			if disc < 0 then disc = 0 end
			local s = sqrt(disc)
			addT(ts, (-B - s) / (2 * A))
			addT(ts, (-B + s) / (2 * A))
		end
	end
	ts = uniqueT(ts)

	local intervals = {}
	for i = 1, #ts - 1 do
		local a, b = ts[i], ts[i + 1]
		if b - a > 1e-12 then
			local tm = (a + b) * 0.5
			if Pins.PointInMinimap(x1 + dx * tm, y1 + dy * tm, hw, hh, shape) then
				local last = intervals[#intervals]
				if last and math.abs(last[2] - a) < 1e-9 then
					last[2] = b
				else
					intervals[#intervals + 1] = { a, b }
				end
			end
		end
	end

	local ux, uy = dx / len, dy / len
	for _, iv in ipairs(intervals) do
		local a, b = iv[1] * len, iv[2] * len
		if iv[1] <= 1e-9 then a = a + gap end
		if iv[2] >= 1 - 1e-9 then b = b - gap end
		if b - a > 1e-6 then
			out[#out + 1] = { x1 + ux * a, y1 + uy * a, x1 + ux * b, y1 + uy * b }
		end
	end
	return out
end

function Pins.MinimapYardRadius()
	if C_Minimap and C_Minimap.GetViewRadius then
		local ok, r = pcall(C_Minimap.GetViewRadius)
		if ok then
			r = ns.num and ns.num(r) or (type(r) == "number" and r or nil)
			if r and r > 0 then return r end
		end
	end
	local zoom = 0
	if Minimap and Minimap.GetZoom then
		local ok, z = pcall(Minimap.GetZoom, Minimap)
		if ok and type(z) == "number" then zoom = z end
	end
	if zoom < 0 then zoom = 0 elseif zoom > 5 then zoom = 5 end
	zoom = math.floor(zoom + 0.5)
	local indoor = false
	if IsIndoors then
		local ok, v = pcall(IsIndoors)
		indoor = ok and not not v
	end
	local tab = indoor and Pins.MINIMAP_DIAMETER_INDOOR or Pins.MINIMAP_DIAMETER_OUTDOOR
	return (tab[zoom] or tab[0]) / 2
end

-- Live half-width, half-height (pixels) and effective scale of the Minimap frame.
function Pins.MinimapExtents()
	local w, h, scale = 140, 140, 1
	if Minimap then
		if Minimap.GetWidth then
			local ok, v = pcall(Minimap.GetWidth, Minimap)
			if ok and type(v) == "number" and v > 0 then w = v end
		end
		if Minimap.GetHeight then
			local ok, v = pcall(Minimap.GetHeight, Minimap)
			if ok and type(v) == "number" and v > 0 then h = v end
		end
		if Minimap.GetEffectiveScale then
			local ok, v = pcall(Minimap.GetEffectiveScale, Minimap)
			if ok and type(v) == "number" and v > 0 then scale = v end
		end
	end
	return w / 2, h / 2, scale
end

-- Pixel offset of a world vector on the minimap (may fall outside the disc;
-- the line drawer clips). Same rotation as MinimapOffset, with independent axes.
function Pins.MinimapXY(dNorth, dWest, radius, hw, hh, rotate, facing)
	if not (dNorth and radius and radius > 0 and hw and hw > 0 and hh and hh > 0) then return end
	local east, north = -dWest, dNorth
	if rotate then
		if facing == nil then return end
		local c, s = cos(facing), sin(facing)
		east, north = east * c + north * s, -east * s + north * c
	end
	return east / radius * hw, north / radius * hh
end

---------------------------------------------------------------------------
-- Minimap
---------------------------------------------------------------------------
-- Minimap offset (pixels from centre) of a world vector, honouring a rotating minimap.
-- dNorth/dWest in yards; facing in radians (0 = north, ccw); radius in yards; half = pixel radius.
function Pins.MinimapOffset(dNorth, dWest, radius, half, rotate, facing)
	local east, north = -dWest, dNorth
	if rotate then
		if not facing then return nil end
		local c, s = cos(facing), sin(facing)
		east, north = east * c + north * s, -east * s + north * c
	end
	local px, py = east / radius * half, north / radius * half
	local d = sqrt(px * px + py * py)
	return px, py, d > half
end

local function hideMmLines()
	for _, L in ipairs(mm.lines) do if L.Hide then L:Hide() end end
end

local function minimapRotateState()
	local rotate = false
	if GetCVar then
		local ok, v = pcall(GetCVar, "rotateMinimap")
		if ok and v == "1" then rotate = true end
	end
	local facing
	if GetPlayerFacing then
		local ok, v = pcall(GetPlayerFacing)
		if ok then
			facing = ns.num and ns.num(v) or (type(v) == "number" and v or nil)
		end
	end
	return rotate, facing
end

local function updateMinimapPins(list)
	if not enabled("minimapPins") or not Minimap or not Minimap:IsVisible() then return end
	local hideAllMini = ns.QuestieCompat and ns.QuestieCompat.HideOurPin and ns.QuestieCompat.HideOurPin(nil, "minimap")
	if hideAllMini then return end
	local radius = Pins.MinimapYardRadius()
	if not radius or radius <= 0 then return end
	local p = ns.state and ns.state.player
	if not p or not p.x then return end
	local rotate, facing = minimapRotateState()
	local half = (Minimap:GetWidth() or 140) / 2
	local shown = 0
	for _, item in ipairs(list or upcoming(db().numPins or 7)) do
		local dN, dW = ns.Arrow.Vector(p, item.stop)
		if dN then
			local px, py, outside = Pins.MinimapOffset(dN, dW, radius, half, rotate, facing)
			if px and (not outside or item.current or item.focused) then
				if outside then -- clamp the current step to the minimap edge
					local d = sqrt(px * px + py * py)
					px, py = px / d * (half - 6), py / d * (half - 6)
				end
				shown = shown + 1
				local pin = mm.pins[shown] or makePin(Minimap, 14)
				mm.pins[shown] = pin
				styla(pin, item)
				pin:SetAlpha(outside and 0.6 or 1)
				pin:ClearAllPoints()
				pin:SetPoint("CENTER", Minimap, "CENTER", px, py)
				pin:Show()
			end
		end
	end
end

local function acquireMmLine(i)
	local L = mm.lines[i]
	if not L then
		if not (Minimap and Minimap.CreateLine) then return end
		local ok, line = pcall(Minimap.CreateLine, Minimap, nil, "ARTWORK")
		if not ok or not line then return end
		L = line
		mm.lines[i] = L
	end
	ns.Compat.SetColorTexture(L, 1, 0.82, 0, Pins.LINE_ALPHA)
	if L.SetThickness then pcall(L.SetThickness, L, Pins.LINE_THICKNESS) end
	return L
end

local function updateMinimapLines(list)
	if not Minimap or (Minimap.IsVisible and not Minimap:IsVisible()) then return end
	if not (QuestRouteDB and QuestRouteDB.minimapLines ~= false) then return end
	if not Minimap.CreateLine then return end
	local rotate, facing = minimapRotateState()
	if rotate and facing == nil then return end
	local radius = Pins.MinimapYardRadius()
	if not radius or radius <= 0 then return end
	local p = ns.state and ns.state.player
	if not p then return end
	local hw, hh = Pins.MinimapExtents()
	local margin = Pins.EDGE_MARGIN or 3
	local chw, chh = hw - margin, hh - margin
	if chw <= 1 or chh <= 1 then return end
	local shape = Pins.MinimapShape()
	-- Player is always at the minimap centre, then upcoming steps in route order.
	local pts = { { 0, 0 } }
	for _, item in ipairs(list or upcoming((db() and db().numPins) or 7)) do
		local dN, dW = ns.Arrow.Vector(p, item.stop)
		if dN then
			local px, py = Pins.MinimapXY(dN, dW, radius, hw, hh, rotate, facing)
			if px then pts[#pts + 1] = { px, py } end
		end
	end
	local used = 0
	for i = 1, #pts - 1 do
		local segs = Pins.ClipRouteSegment(pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], chw, chh, shape, Pins.NODE_GAP)
		for _, s in ipairs(segs) do
			used = used + 1
			local L = acquireMmLine(used)
			if L then
				if L.SetStartPoint then pcall(L.SetStartPoint, L, "CENTER", Minimap, s[1], s[2]) end
				if L.SetEndPoint then pcall(L.SetEndPoint, L, "CENTER", Minimap, s[3], s[4]) end
				if L.Show then pcall(L.Show, L) end
			end
		end
	end
end

-- For headless tests: how many minimap route-line textures are currently shown,
-- and their pixel endpoints relative to the minimap centre.
function Pins.WorldMapLineCount()
	local n = 0
	for _, L in ipairs(wm.lines) do
		if L.IsShown and L:IsShown() then n = n + 1 end
	end
	return n
end

function Pins.WorldMapLineSegments()
	local out = {}
	for _, L in ipairs(wm.lines) do
		if L.IsShown and L:IsShown() then
			local s, e = L._s, L._e
			if s and e then
				out[#out + 1] = { s[3] or 0, s[4] or 0, e[3] or 0, e[4] or 0 }
			end
		end
	end
	return out
end

function Pins.WorldMapOverlay()
	return wm.overlay
end

function Pins.MinimapLineCount()
	local n = 0
	for _, L in ipairs(mm.lines) do
		if L.IsShown and L:IsShown() then n = n + 1 end
	end
	return n
end

function Pins.MinimapLineSegments()
	local out = {}
	for _, L in ipairs(mm.lines) do
		if L.IsShown and L:IsShown() then
			local s, e = L._s, L._e
			if s and e then
				out[#out + 1] = { s[3] or 0, s[4] or 0, e[3] or 0, e[4] or 0 }
			end
		end
	end
	return out
end

local mmSizeHooked = false
local function hookMinimapLayout()
	if mmSizeHooked or not Minimap then return end
	if Minimap.HookScript then
		local ok = pcall(Minimap.HookScript, Minimap, "OnSizeChanged", function()
			pcall(Pins.UpdateMinimap)
		end)
		if ok then mmSizeHooked = true end
	end
end

local lastMmMap, lastMmX, lastMmY, lastMmF, lastMmZ, lastMmT, lastMmLines, lastMmValid
function Pins.UpdateMinimap()
	lastMmValid = false
	for _, p in ipairs(mm.pins) do p:Hide() end
	hideMmLines()
	hookMinimapLayout()
	if ns.UI and ns.UI.GuideOpen and not ns.UI.GuideOpen() then return end
	local list = upcoming((db() and db().numPins) or 7)
	updateMinimapPins(list)
	updateMinimapLines(list)
end

local ticker = CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", function(_, e)
	acc = acc + e
	if acc < 0.2 then return end
	acc = 0
	local st = ns.state
	local p = st and st.player
	local m = (p and p.mapID) or 0
	local qx = math.floor((p and p.x or 0) * 1000)
	local qy = math.floor((p and p.y or 0) * 1000)
	local rot = GetCVar and (select(2, pcall(GetCVar, "rotateMinimap")) == "1")
	local qf = 0
	if rot and GetPlayerFacing then
		qf = math.floor((tonumber(ns.num((GetPlayerFacing()))) or 0) * 50)
	end
	local z = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
	local t = (st and st.time) or 0
	local ml = QuestRouteDB and QuestRouteDB.minimapLines
	if lastMmValid and m == lastMmMap and qx == lastMmX and qy == lastMmY
		and qf == lastMmF and z == lastMmZ and t == lastMmT and ml == lastMmLines then
		return
	end
	local ok, err = pcall(Pins.UpdateMinimap)
	if ok then
		lastMmMap, lastMmX, lastMmY, lastMmF, lastMmZ, lastMmT, lastMmLines, lastMmValid = m, qx, qy, qf, z, t, ml, true
	end
	if not ok and db() and db().debug then ns.Print(err) end
end)

function Pins.Clear()
	for _, p in ipairs(wm.pins) do p:Hide() end
	for _, l in ipairs(wm.lines) do l:Hide() end
	for _, p in ipairs(mm.pins) do p:Hide() end
	hideMmLines()
end

function Pins.Refresh()
	if not db() then return end
	hookWorldMap()
	pcall(Pins.RefreshWorldMap)
	pcall(Pins.UpdateMinimap)
end

-- Blizzard_WorldMap may load after us.
ticker:RegisterEvent("ADDON_LOADED")
ticker:RegisterEvent("MINIMAP_UPDATE_ZOOM")
ticker:SetScript("OnEvent", function(_, ev, name)
	if ev == "ADDON_LOADED" and (name == "Blizzard_WorldMap" or name == "OpenMap") then
		hookOpenMap()
		Pins.Refresh()
	elseif ev == "MINIMAP_UPDATE_ZOOM" then
		pcall(Pins.UpdateMinimap)
	end
end)
