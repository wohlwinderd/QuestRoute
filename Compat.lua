-- QuestRoute: Compat.lua
-- Safe colour helpers for Forever (interface 16001, mainline API).
-- Some FontString/Button SetTextColor implementations on this client take a
-- ColorMixin object (Usage: self:SetTextColor(color [, a])), not r,g,b numbers.
-- These helpers try the numeric API first, then a colour object, and unwrap a
-- Button to its font string when needed. Same for SetVertexColor / SetColorTexture.
local ADDON, ns = ...
local Compat = {}
ns.Compat = Compat

local function num(v)
	if ns.num then return ns.num(v) end
	return tonumber(v)
end

-- A ColorMixin-compatible object: CreateColor when the client has it, otherwise
-- a small table with GetRGB / GetRGBA (enough for SetTextColor(color [, a])).
function Compat.Color(r, g, b, a)
	r = num(r) or 1
	g = num(g) or 1
	b = num(b) or 1
	a = num(a)
	if a == nil then a = 1 end
	if CreateColor then
		local ok, c = pcall(CreateColor, r, g, b, a)
		if ok and type(c) == "table" then return c, r, g, b, a end
	end
	local c = { r = r, g = g, b = b, a = a }
	function c:GetRGB() return self.r, self.g, self.b end
	function c:GetRGBA() return self.r, self.g, self.b, self.a end
	return c, r, g, b, a
end

local function fontObject(obj)
	if not obj then return nil end
	if obj.GetFontString then
		local ok, fs = pcall(obj.GetFontString, obj)
		if ok and fs and fs.SetTextColor then return fs end
	end
	return obj
end

-- Set text colour on a FontString, or a Button's font string.
-- obj, r, g, b [, a]
function Compat.SetTextColor(obj, r, g, b, a)
	obj = fontObject(obj)
	if not obj or not obj.SetTextColor then return false end
	local color, rr, gg, bb, aa = Compat.Color(r, g, b, a)
	if pcall(obj.SetTextColor, obj, rr, gg, bb, aa) then return true end
	if pcall(obj.SetTextColor, obj, color, aa) then return true end
	if pcall(obj.SetTextColor, obj, color) then return true end
	return false
end

function Compat.SetVertexColor(obj, r, g, b, a)
	if not obj or not obj.SetVertexColor then return false end
	local color, rr, gg, bb, aa = Compat.Color(r, g, b, a)
	if pcall(obj.SetVertexColor, obj, rr, gg, bb, aa) then return true end
	if pcall(obj.SetVertexColor, obj, rr, gg, bb) then return true end
	if pcall(obj.SetVertexColor, obj, color, aa) then return true end
	if pcall(obj.SetVertexColor, obj, color) then return true end
	return false
end

function Compat.SetColorTexture(obj, r, g, b, a)
	if not obj or not obj.SetColorTexture then return false end
	local color, rr, gg, bb, aa = Compat.Color(r, g, b, a)
	if pcall(obj.SetColorTexture, obj, rr, gg, bb, aa) then return true end
	if pcall(obj.SetColorTexture, obj, color, aa) then return true end
	if pcall(obj.SetColorTexture, obj, color) then return true end
	return false
end


---------------------------------------------------------------------------
-- Super-track / quest-POI / watch / share / abandon (Forever 16001, when present)
---------------------------------------------------------------------------
local function call(fn, ...)
	if type(fn) ~= "function" then return false end
	return pcall(fn, ...)
end

function Compat.HasSuperTrack()
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then return true end
	if type(SetSuperTrackedQuestID) == "function" then return true end
	return false
end

function Compat.SetSuperTrackedQuestID(questID)
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
		local ok = pcall(C_SuperTrack.SetSuperTrackedQuestID, questID)
		if ok then
			if type(QuestPOIUpdateIcons) == "function" then pcall(QuestPOIUpdateIcons) end
			return true
		end
	end
	if type(SetSuperTrackedQuestID) == "function" then
		local ok = pcall(SetSuperTrackedQuestID, questID)
		if ok then
			if type(QuestPOIUpdateIcons) == "function" then pcall(QuestPOIUpdateIcons) end
			return true
		end
	end
	return false
end

function Compat.GetSuperTrackedQuestID()
	if C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID then
		local ok, id = pcall(C_SuperTrack.GetSuperTrackedQuestID)
		if ok then return tonumber(id) or id end
	end
	if type(GetSuperTrackedQuestID) == "function" then
		local ok, id = pcall(GetSuperTrackedQuestID)
		if ok then return tonumber(id) or id end
	end
	return nil
end

function Compat.UpdateQuestPOI(questID)
	if type(QuestPOIUpdateIcons) == "function" then pcall(QuestPOIUpdateIcons) end
	if type(QuestPOI_SelectButtonByQuestId) == "function" and questID then
		pcall(QuestPOI_SelectButtonByQuestId, questID)
	end
	return true
end

-- Watch list: retail C_QuestLog, then classic AddQuestWatch(logIndex).
function Compat.IsQuestWatched(questID)
	if C_QuestLog and C_QuestLog.GetQuestWatchType then
		local ok, w = pcall(C_QuestLog.GetQuestWatchType, questID)
		if ok and w ~= nil then return w and true or false end
	end
	if C_QuestLog and C_QuestLog.GetNumQuestWatches and C_QuestLog.GetQuestIDForQuestWatchIndex then
		local ok, n = pcall(C_QuestLog.GetNumQuestWatches)
		n = (ok and tonumber(n)) or 0
		for i = 1, math.min(n, 100) do
			local ok2, id = pcall(C_QuestLog.GetQuestIDForQuestWatchIndex, i)
			if ok2 and id == questID then return true end
		end
		return false
	end
	local idx
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
		if ok then idx = i end
	end
	if idx and type(IsQuestWatched) == "function" then
		local ok, v = pcall(IsQuestWatched, idx)
		if ok then return v and true or false end
	end
	return false
end

function Compat.AddQuestWatch(questID)
	if C_QuestLog and C_QuestLog.AddQuestWatch then
		local ok = pcall(C_QuestLog.AddQuestWatch, questID)
		if ok then return true end
	end
	local idx
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
		if ok then idx = i end
	end
	if idx and type(AddQuestWatch) == "function" then
		return pcall(AddQuestWatch, idx) and true or false
	end
	return false
end

function Compat.RemoveQuestWatch(questID)
	if C_QuestLog and C_QuestLog.RemoveQuestWatch then
		local ok = pcall(C_QuestLog.RemoveQuestWatch, questID)
		if ok then return true end
	end
	local idx
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
		if ok then idx = i end
	end
	if idx and type(RemoveQuestWatch) == "function" then
		return pcall(RemoveQuestWatch, idx) and true or false
	end
	return false
end

function Compat.SetAbandonQuest(questID)
	if C_QuestLog and C_QuestLog.SetSelectedQuest and questID then
		pcall(C_QuestLog.SetSelectedQuest, questID)
	end
	if C_QuestLog and C_QuestLog.SetAbandonQuest then
		local ok = pcall(C_QuestLog.SetAbandonQuest, questID)
		if ok then return true end
	end
	if type(SetAbandonQuest) == "function" then
		return pcall(SetAbandonQuest) and true or false
	end
	return false
end

function Compat.AbandonQuest()
	if C_QuestLog and C_QuestLog.AbandonQuest then
		local ok = pcall(C_QuestLog.AbandonQuest)
		if ok then return true end
	end
	if type(AbandonQuest) == "function" then
		return pcall(AbandonQuest) and true or false
	end
	return false
end

function Compat.ShowAbandonPopup()
	if type(StaticPopup_Show) == "function" then
		local ok, frame = pcall(StaticPopup_Show, "ABANDON_QUEST")
		if ok and frame ~= false then return true, "blizzard" end
	end
	return false
end

function Compat.ShareQuest(questID)
	if C_QuestLog and C_QuestLog.SetSelectedQuest and questID then
		pcall(C_QuestLog.SetSelectedQuest, questID)
	end
	if type(QuestLogPushQuest) == "function" then
		local ok = pcall(QuestLogPushQuest)
		if ok then return true end
	end
	if type(ShareQuest) == "function" then
		local ok = pcall(ShareQuest, questID)
		if ok then return true end
		ok = pcall(ShareQuest)
		if ok then return true end
	end
	return false
end

function Compat.IsQuestSharable(questID)
	if C_QuestLog and C_QuestLog.IsPushableQuest then
		local ok, v = pcall(C_QuestLog.IsPushableQuest, questID)
		if ok and v ~= nil then return v and true or false end
	end
	if type(GetQuestLogPushable) == "function" then
		if C_QuestLog and C_QuestLog.SetSelectedQuest and questID then
			pcall(C_QuestLog.SetSelectedQuest, questID)
		end
		local ok, v = pcall(GetQuestLogPushable)
		if ok and v ~= nil then return v and true or false end
	end
	return nil
end


function Compat.SetShadowColor(obj, r, g, b, a)
	if not obj or not obj.SetShadowColor then return false end
	local color, rr, gg, bb, aa = Compat.Color(r, g, b, a)
	if pcall(obj.SetShadowColor, obj, rr, gg, bb, aa) then return true end
	if pcall(obj.SetShadowColor, obj, color, aa) then return true end
	if pcall(obj.SetShadowColor, obj, color) then return true end
	return false
end

function Compat.SetShadowOffset(obj, x, y)
	if not obj or not obj.SetShadowOffset then return false end
	return pcall(obj.SetShadowOffset, obj, x or 1, y or -1)
end

function Compat.SetBackdropColor(obj, r, g, b, a)
	if not obj or not obj.SetBackdropColor then return false end
	local color, rr, gg, bb, aa = Compat.Color(r, g, b, a)
	if pcall(obj.SetBackdropColor, obj, rr, gg, bb, aa) then return true end
	if pcall(obj.SetBackdropColor, obj, color, aa) then return true end
	if pcall(obj.SetBackdropColor, obj, color) then return true end
	return false
end

function Compat.SetBackdropBorderColor(obj, r, g, b, a)
	if not obj or not obj.SetBackdropBorderColor then return false end
	local color, rr, gg, bb, aa = Compat.Color(r, g, b, a)
	if pcall(obj.SetBackdropBorderColor, obj, rr, gg, bb, aa) then return true end
	if pcall(obj.SetBackdropBorderColor, obj, color, aa) then return true end
	if pcall(obj.SetBackdropBorderColor, obj, color) then return true end
	return false
end

return Compat
