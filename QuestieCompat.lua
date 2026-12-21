-- QuestRoute: QuestieCompat.lua
-- Play nicely when Questie is loaded: detect it, avoid overlapping pins and
-- nameplate icons, and read tracker focus. All Questie access is pcall'd and
-- read-only. Official Questie.API is preferred; internals are only peeked
-- (profile flags, tracker focus) and never written. Classic coordinates from
-- Questie are never stored as Forever locations.
local ADDON, ns = ...
local Compat = {}
ns.QuestieCompat = Compat

local hooked
local addonCache, addonCacheAt

local function plain(v)
	if ns.str then return ns.str(v) end
	if type(v) == "string" and v ~= "" then return v end
	return nil
end

local function num(v)
	if ns.num then return ns.num(v) end
	return tonumber(v)
end

local function addonLoaded(name)
	name = name or "Questie"
	if C_AddOns and C_AddOns.IsAddOnLoaded then
		local ok, v = pcall(C_AddOns.IsAddOnLoaded, name)
		if ok and v then return true end
	end
	if IsAddOnLoaded then
		local ok, v = pcall(IsAddOnLoaded, name)
		if ok and v then return true end
	end
	return false
end

function Compat.AddonLoaded()
	-- Cache briefly so pin refreshes don't spam the API, but still notice a
	-- /reload-less enable (rare) within a second.
	local now = (GetTime and GetTime()) or 0
	if addonCache ~= nil and addonCacheAt and (now - addonCacheAt) < 1 then
		return addonCache
	end
	local v = addonLoaded("Questie")
	if not v and type(_G.Questie) == "table" then v = true end
	addonCache, addonCacheAt = v, now
	return v
end

function Compat.API()
	if not Compat.AddonLoaded() then return nil end
	local Q = rawget(_G, "Questie")
	if type(Q) ~= "table" or type(Q.API) ~= "table" then return nil end
	return Q.API
end

function Compat.Ready()
	local api = Compat.API()
	if api and api.isReady == true then return true end
	-- Some older builds expose Questie.started instead of API.isReady.
	local Q = rawget(_G, "Questie")
	if type(Q) == "table" and Q.started == true then return true end
	return false
end

local function profile()
	local Q = rawget(_G, "Questie")
	if type(Q) ~= "table" or type(Q.db) ~= "table" then return nil end
	if type(Q.db.profile) == "table" then return Q.db.profile end
	if type(Q.db.global) == "table" then return Q.db.global end
	return nil
end

local function profileFlag(keys, default)
	local p = profile()
	if type(p) ~= "table" then return default end
	for _, k in ipairs(keys) do
		local v = p[k]
		if v ~= nil then return not not v end
	end
	return default
end

-- When the profile cannot be read, assume Questie is drawing icons (safer: hide
-- ours rather than overlap). When we can read it and the player turned Questie's
-- icons off, show ours.
function Compat.MapIconsEnabled()
	if not Compat.AddonLoaded() then return false end
	return profileFlag({ "enableMapIcons", "mapIcons" }, true)
end

function Compat.MinimapIconsEnabled()
	if not Compat.AddonLoaded() then return false end
	return profileFlag({ "enableMiniMapIcons", "enableMinimapIcons", "miniMapIcons" }, true)
end

function Compat.NameplatesEnabled()
	if not Compat.AddonLoaded() then return false end
	return profileFlag({ "nameplateEnabled", "nameplate", "nameplatesEnabled" }, true)
end

-- auto (default): skip our pins when Questie is already drawing that kind of icon.
-- hide: skip all our pins whenever Questie is loaded.
-- show: always draw our pins.
function Compat.HideOurPin(stop, where)
	local mode = (QuestRouteDB and QuestRouteDB.questiePins) or "auto"
	if mode == "show" then return false end
	if not Compat.AddonLoaded() then return false end
	if mode == "hide" then return true end
	if where == "minimap" then return Compat.MinimapIconsEnabled() end
	return Compat.MapIconsEnabled()
end

function Compat.HasNameplateIcon(unit)
	unit = plain(unit)
	if not unit then return false end
	local api = Compat.API()
	if api and api.GetQuestObjectiveIconForUnit and UnitGUID then
		local okG, guid = pcall(UnitGUID, unit)
		guid = (okG and type(guid) == "string" and guid ~= "") and guid or nil
		if guid then
			local ok, icon = pcall(api.GetQuestObjectiveIconForUnit, guid)
			if ok then
				return type(icon) == "string" and icon ~= ""
			end
		end
	end
	-- Fall back to "Questie nameplates are on" when the public API is missing.
	return Compat.NameplatesEnabled()
end

-- Returns hide, offX, offY. Offset is added to our usual top-right placement.
function Compat.PlatePolicy(unit)
	local mode = (QuestRouteDB and QuestRouteDB.questiePlates) or "offset"
	if mode == "show" or not Compat.AddonLoaded() then
		return false, 0, 0
	end
	local has
	if unit then
		local ok, v = pcall(Compat.HasNameplateIcon, unit)
		has = ok and v
	else
		has = Compat.NameplatesEnabled()
	end
	if not has then return false, 0, 0 end
	if mode == "hide" then return true, 0, 0 end
	-- Offset up and left so we sit beside Questie's usual centred / top icon.
	return false, -20, 14
end

-- Tracker focus from Questie's saved character data (read-only). A number is a
-- quest ID; a "id index" string is a focused objective of that quest.
function Compat.TrackerQuestID()
	if not Compat.AddonLoaded() then return nil end
	local Q = rawget(_G, "Questie")
	local focus
	if type(Q) == "table" and type(Q.db) == "table" and type(Q.db.char) == "table" then
		focus = Q.db.char.TrackerFocus
	end
	if type(focus) == "number" then
		return focus > 0 and focus or nil
	end
	if type(focus) == "string" then
		local id = num(focus:match("^(%d+)"))
		return id and id > 0 and id or nil
	end
	return nil
end

-- Optional, read-only coordinates. Only accepted when the payload itself says
-- they are Forever (or is already labelled). Never treated as Forever fact.
function Compat.TryQuestPoint(questID)
	questID = num(questID)
	if not questID or not Compat.Ready() then return nil end
	local api = Compat.API()
	if not (api and (api.GetQuestPoint or api.GetQuestCoordinates or api.GetQuest)) then
		return nil
	end
	local fn = api.GetQuestPoint or api.GetQuestCoordinates
	local ok, pt
	if fn then
		ok, pt = pcall(fn, questID)
	elseif api.GetQuest then
		ok, pt = pcall(api.GetQuest, questID)
	end
	if not ok or type(pt) ~= "table" then return nil end
	local src = plain(pt.source or pt.origin or pt.kind)
	local forever = pt.forever == true or pt.isForever == true or (src and src:lower() == "forever")
	if not forever then return nil end
	local x, y = num(pt.x), num(pt.y)
	local mapID = num(pt.mapID or pt.uiMapID)
	if not (x and y and mapID) then return nil end
	-- Labelled as coming through Questie, even when Questie marked them Forever.
	return { mapID = mapID, x = x, y = y, source = "questie", labeled = "forever" }
end

function Compat.Hook()
	if hooked then return end
	local api = Compat.API()
	if not api then return end
	-- Register even if not ready yet: RegisterOnReady queues or fires immediately.
	if type(api.RegisterOnReady) == "function" then
		pcall(api.RegisterOnReady, function()
			if ns.Pins and ns.Pins.Refresh then pcall(ns.Pins.Refresh) end
			if ns.Tips and ns.Tips.RefreshPlates then pcall(ns.Tips.RefreshPlates) end
			if ns.Select and ns.Select.PollQuestieFocus then pcall(ns.Select.PollQuestieFocus) end
		end)
	end
	if type(api.RegisterForQuestUpdates) == "function" then
		pcall(api.RegisterForQuestUpdates, function()
			if ns.Select and ns.Select.PollQuestieFocus then pcall(ns.Select.PollQuestieFocus) end
			if ns.RequestUpdate then ns.RequestUpdate(0.15, true) end
		end)
	end
	hooked = true
end

function Compat.ResetHooksForTests()
	hooked = false
	addonCache, addonCacheAt = nil, nil
end
