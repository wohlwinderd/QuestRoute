-- QuestRoute: Automation.lua
-- Optional auto-accept / auto-turn-in (both OFF by default).
-- Hold the bypass key (Shift by default) while talking to an NPC to do it by hand.
-- Never chooses a reward: if a quest offers a choice, the window stays open for you.
local ADDON, ns = ...
local Auto = {}
ns.Auto = Auto

local function db() return QuestRouteDB end
local safe, num = ns.safe, ns.num

function Auto.Bypassed()
	local k = db().bypassKey or "SHIFT"
	if k == "SHIFT" then return IsShiftKeyDown and IsShiftKeyDown() end
	if k == "CTRL" then return IsControlKeyDown and IsControlKeyDown() end
	if k == "ALT" then return IsAltKeyDown and IsAltKeyDown() end
	return false
end

local function active(which)
	local d = db()
	if not d or not d[which] then return false end
	if Auto.Bypassed() then return false end
	return true
end

local function questMoney()
	local m = GetQuestMoneyToGet and num(safe(GetQuestMoneyToGet))
	return m or 0
end

local handlers = {}

-- Quest text window: accept
handlers.QUEST_DETAIL = function()
	if not active("autoAccept") then return end
	if QuestGetAutoAccept and safe(QuestGetAutoAccept) then
		if AcknowledgeAutoAcceptQuest then safe(AcknowledgeAutoAcceptQuest) end
	elseif AcceptQuest then
		safe(AcceptQuest)
	end
end

-- "Do you have the items?" window: continue
handlers.QUEST_PROGRESS = function()
	if not active("autoTurnIn") then return end
	if IsQuestCompletable and safe(IsQuestCompletable) and CompleteQuest then safe(CompleteQuest) end
end

-- Reward window: only finish when there is no choice to make and nothing to pay
handlers.QUEST_COMPLETE = function()
	if not active("autoTurnIn") then return end
	local choices = GetNumQuestChoices and num(safe(GetNumQuestChoices)) or 0
	if choices > 1 then
		ns.Print("choose your reward - QuestRoute never picks one for you.")
		return
	end
	if questMoney() > 0 then return end
	if GetQuestReward then safe(GetQuestReward, choices == 1 and 1 or 0) end
end

-- Modern gossip window: turn in a completed quest first, otherwise take an available one.
handlers.GOSSIP_SHOW = function()
	if not C_GossipInfo then return end
	if active("autoTurnIn") and C_GossipInfo.GetActiveQuests then
		for _, q in ipairs(safe(C_GossipInfo.GetActiveQuests) or {}) do
			if q.isComplete and num(q.questID) then safe(C_GossipInfo.SelectActiveQuest, q.questID); return end
		end
	end
	if active("autoAccept") and C_GossipInfo.GetAvailableQuests then
		for _, q in ipairs(safe(C_GossipInfo.GetAvailableQuests) or {}) do
			if not q.isTrivial and not q.isIgnored and num(q.questID) then safe(C_GossipInfo.SelectAvailableQuest, q.questID); return end
		end
	end
end

-- Older greeting window (NPC with several quests and no gossip).
handlers.QUEST_GREETING = function()
	if active("autoTurnIn") and GetNumActiveQuests and GetActiveTitle and SelectActiveQuest then
		for i = 1, num(safe(GetNumActiveQuests)) or 0 do
			local _, isComplete = safe(GetActiveTitle, i)
			if isComplete then safe(SelectActiveQuest, i); return end
		end
	end
	if active("autoAccept") and GetNumAvailableQuests and SelectAvailableQuest then
		local n = num(safe(GetNumAvailableQuests)) or 0
		for i = 1, n do
			local isTrivial = GetAvailableQuestInfo and safe(GetAvailableQuestInfo, i)
			if not isTrivial then safe(SelectAvailableQuest, i); return end
		end
	end
end

Auto.handlers = handlers

local f = CreateFrame("Frame")
for ev in pairs(handlers) do pcall(f.RegisterEvent, f, ev) end
f:SetScript("OnEvent", function(_, event, ...)
	if not db() then return end
	local ok, err = pcall(handlers[event], ...)
	if not ok and db().debug then ns.Print(err) end
end)
