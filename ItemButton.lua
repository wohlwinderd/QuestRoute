-- QuestRoute: ItemButton.lua
-- Secure "use this item" button next to the NOW step, for a quest item or the
-- hearthstone (or an owned hearth toy). Secure attributes and visibility can
-- only change out of combat; changes made during combat are applied on
-- PLAYER_REGEN_ENABLED. Never touch the button in combat.
local ADDON, ns = ...
local Item = {}
ns.Item = Item

local btn, pendingUpdate, pendingHost
local currentLink, currentID, wanted, hostRow
local SIZE = 28

local HEARTH_ITEM = 6948
-- Common hearth toys (Retail / Forever). Only used when the player actually owns one.
local HEARTH_TOYS = {
	64488, 142542, 162973, 163045, 165669, 165670, 165802, 166746, 166747,
	168907, 172179, 180290, 182773, 183716, 184353, 188952, 190196, 190237,
	193588, 200630, 206195, 208704, 209035, 212337, 163206, 166559,
	140192, 110560, 184871, 210864,
}

local function db() return QuestRouteDB end
local function inCombat() return InCombatLockdown and InCombatLockdown() end
local function num(v) return ns.num and ns.num(v) or tonumber(v) end
local function str(v) return ns.str and ns.str(v) or (type(v) == "string" and v ~= "" and v or nil) end

local function itemCount(id)
	if not id then return 0 end
	if C_Item and C_Item.GetItemCount then
		local ok, n = pcall(C_Item.GetItemCount, id, false, true)
		if ok and type(n) == "number" then return n end
	end
	if GetItemCount then
		local ok, n = pcall(GetItemCount, id, false, true)
		if ok and type(n) == "number" then return n end
	end
	return 0
end

local function hasToy(id)
	if not id or not PlayerHasToy then return false end
	local ok, v = pcall(PlayerHasToy, id)
	return ok and v == true
end

local function owned(id)
	if not id then return false end
	if itemCount(id) > 0 then return true end
	return hasToy(id)
end

local function itemIcon(id)
	if not id then return nil end
	if C_Item and C_Item.GetItemIconByID then
		local ok, tex = pcall(C_Item.GetItemIconByID, id)
		if ok and tex then return tex end
	end
	if GetItemIcon then
		local ok, tex = pcall(GetItemIcon, id)
		if ok and tex then return tex end
	end
	return nil
end

local function itemName(id)
	if not id then return nil end
	if C_Item and C_Item.GetItemNameByID then
		local ok, n = pcall(C_Item.GetItemNameByID, id)
		if ok then n = str(n) end
		if n then return n end
	end
	if GetItemInfo then
		local ok, n = pcall(GetItemInfo, id)
		if ok then n = str(n) end
		if n then return n end
	end
	return nil
end

local function itemCooldown(id, logIndex)
	if logIndex and GetQuestLogSpecialItemCooldown then
		local start, duration, enable = ns.safe(GetQuestLogSpecialItemCooldown, logIndex)
		start, duration = num(start), num(duration)
		if start and duration and duration > 0 and enable ~= 0 then
			return start, duration
		end
	end
	if not id then return nil end
	local start, dur
	if C_Container and C_Container.GetItemCooldown then
		start, dur = ns.safe(C_Container.GetItemCooldown, id)
	elseif GetItemCooldown then
		start, dur = ns.safe(GetItemCooldown, id)
	end
	start, dur = num(start), num(dur)
	if start and dur and dur > 0 then return start, dur end
	return nil
end

local function attrFor(id, link, name)
	if link and tostring(link):find("item:", 1, true) then return link end
	if id then return "item:" .. tostring(id) end
	return name
end

local function namedInStep(stop, name)
	if not (stop and name and name ~= "") then return false end
	local needle = name:lower()
	local function hit(s)
		return type(s) == "string" and s:lower():find(needle, 1, true) ~= nil
	end
	if hit(stop.title) or hit(stop.objText) then return true end
	if stop.travel then
		if hit(stop.travel.text) then return true end
		for _, st in ipairs(stop.travel.steps or {}) do
			if hit(st.text) then return true end
		end
	end
	return false
end

local function resolveHearth(stop)
	-- Prefer a hearth toy the step actually names, if the player owns it.
	for _, id in ipairs(HEARTH_TOYS) do
		local n = itemName(id)
		if n and namedInStep(stop, n) and owned(id) then
			return { id = id, name = n, texture = itemIcon(id), charges = itemCount(id), hearth = true }
		end
	end
	if owned(HEARTH_ITEM) or itemCount(HEARTH_ITEM) >= 0 then
		-- Always offer the stone if the step is a hearth; ownership check can fail
		-- in a mock or when the item is on the action bar only. Prefer it when owned.
		if owned(HEARTH_ITEM) or not (function()
			for _, id in ipairs(HEARTH_TOYS) do if owned(id) then return true end end
		end)() then
			return {
				id = HEARTH_ITEM,
				name = itemName(HEARTH_ITEM) or "Hearthstone",
				texture = itemIcon(HEARTH_ITEM) or 134414,
				charges = itemCount(HEARTH_ITEM),
				hearth = true,
			}
		end
	end
	for _, id in ipairs(HEARTH_TOYS) do
		if owned(id) then
			return { id = id, name = itemName(id), texture = itemIcon(id), charges = itemCount(id), hearth = true }
		end
	end
	-- Still show the hearthstone icon so the player can click it if it is on a keybind / bag
	-- the count APIs missed.
	return {
		id = HEARTH_ITEM,
		name = "Hearthstone",
		texture = itemIcon(HEARTH_ITEM) or 134414,
		charges = 1,
		hearth = true,
	}
end

local function stepWantsHearth(stop)
	if ns.Data and ns.Data.StepWantsHearth then return ns.Data.StepWantsHearth(stop) end
	if not stop or not stop.travel then return false end
	if stop.travel.mode == "hearth" then return true end
	for _, st in ipairs(stop.travel.steps or {}) do
		if st.mode == "hearth" then return true end
	end
	return false
end

function Item.Resolve(stop)
	if not stop then return nil end
	-- A quest's special item or an item id on the step comes first, unless the
	-- step is explicitly a hearth suggestion and names no other item.
	local fromData = ns.Data and ns.Data.GetQuestItem and ns.Data.GetQuestItem(stop)
	if fromData then
		fromData.id = fromData.id or num((fromData.link or ""):match("item:(%d+)"))
		fromData.macro = attrFor(fromData.id, fromData.link, fromData.name)
		return fromData
	end
	if stepWantsHearth(stop) then
		local h = resolveHearth(stop)
		h.macro = attrFor(h.id, nil, h.name)
		h.link = h.link or (h.id and ("item:" .. h.id))
		return h
	end
	return nil
end

local function savePos()
	if not btn then return end
	local point, _, relPoint, x, y = btn:GetPoint(1)
	db().itemPos = { point = point, relPoint = relPoint, x = x, y = y, free = true }
end

function Item.ApplySkin()
	if not btn then return end
	local s = ns.UI and ns.UI.ResolveSkin and ns.UI.ResolveSkin()
	if type(s) ~= "table" then return end
	if btn.SetBackdrop and s.backdrop then
		pcall(btn.SetBackdrop, btn, {
			bgFile = (s.backdrop and s.backdrop.bgFile) or "Interface\\Buttons\\WHITE8x8",
			edgeFile = (s.backdrop and s.backdrop.edgeFile) or "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 8, edgeSize = s.flat and (s.backdrop.edgeSize or 1) or 12, -- a flat skin has a thin line, not border art
			insets = { left = 2, right = 2, top = 2, bottom = 2 },
		})
		if btn.SetBackdropColor and s.bg then
			pcall(btn.SetBackdropColor, btn, s.bg[1] or 0, s.bg[2] or 0, s.bg[3] or 0, 0.9)
		end
		if btn.SetBackdropBorderColor and s.border then
			pcall(btn.SetBackdropBorderColor, btn, s.border[1] or 0.5, s.border[2] or 0.5, s.border[3] or 0.5, 1)
		end
	end
	if btn.count and ns.UI and ns.UI.IsModern then
		if ns.UI.IsModern() then
			pcall(ns.UI.ApplyFontTo, btn.count, "Small")
			btn.count._modern = true
		elseif btn.count._modern then
			ns.UI.ForgetFont(btn.count)
			btn.count:SetFontObject(NumberFontNormal)
			btn.count._modern = nil
		end
	end
end

-- Never parent the secure item button to the guide window (or the scroll/content).
-- A SecureActionButton child makes its ancestors protected in combat, which is what
-- blocked QuestRouteScroll:SetShown from the distance ticker in 1.13.4.
local function holderParent()
	return UIParent or _G.UIParent
end

local function ensureFreeParent()
	if not btn or inCombat() then return end
	local want = holderParent()
	if not want then return end
	local p = (btn.GetParent and btn:GetParent()) or btn._parent
	if p ~= want and btn.SetParent then
		btn:SetParent(want)
	end
end

function Item.Create()
	if btn then
		ensureFreeParent()
		return btn
	end
	if inCombat() then return btn end
	local parent = holderParent()
	btn = CreateFrame("Button", "QuestRouteItemButton", parent, "SecureActionButtonTemplate")
	btn:SetSize(SIZE, SIZE)
	btn:SetClampedToScreen(true)
	btn:SetMovable(true)
	btn:RegisterForClicks("AnyUp", "AnyDown") -- works with ActionButtonUseKeyDown on or off
	btn:RegisterForDrag("LeftButton")
	btn:SetScript("OnDragStart", function(self) if IsAltKeyDown and IsAltKeyDown() and not inCombat() then self:StartMoving() end end)
	btn:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos() end)
	btn:SetAttribute("type", "item")
	btn.icon = btn:CreateTexture(nil, "ARTWORK")
	btn.icon:SetPoint("TOPLEFT", 2, -2)
	btn.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	btn.border = btn:CreateTexture(nil, "OVERLAY")
	btn.border:SetPoint("CENTER"); btn.border:SetSize(SIZE + 8, SIZE + 8)
	if not (btn.border.SetAtlas and pcall(btn.border.SetAtlas, btn.border, "UI-QuestTrackerButton-QuestItem-Frame", false)) then
		btn.border:Hide()
	end
	btn.count = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	btn.count:SetPoint("BOTTOMRIGHT", -1, 1)
	btn.cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
	btn.cd:SetAllPoints()
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		local shown
		if currentLink and GameTooltip.SetHyperlink then
			shown = pcall(GameTooltip.SetHyperlink, GameTooltip, currentLink)
		end
		if not shown and currentID and GameTooltip.SetItemByID then
			shown = pcall(GameTooltip.SetItemByID, GameTooltip, currentID)
		end
		if not shown then
			GameTooltip:AddLine(wanted and (wanted.name or "Use item") or "Use item", 1, 0.82, 0)
		end
		GameTooltip:AddLine("Click to use. Alt-drag to move.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Secure use happens on the hardware click; this only reports a click the secure
	-- handler could not act on (no item attribute), so a dead click is never silent.
	btn:HookScript("OnClick", function(self)
		local item = self.GetAttribute and self:GetAttribute("item")
		if item == nil or item == "" then
			if ns.Print then ns.Print("the step item button has no item set right now.") end
		end
	end)
	Item.ApplySkin()
	Item.ApplyPosition()
	btn:Hide()
	return btn
end

local function pointAtHost(row)
	if not btn or inCombat() then return end
	btn:ClearAllPoints()
	if row then
		btn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	elseif _G.QuestRouteFrame then
		btn:SetPoint("TOPRIGHT", _G.QuestRouteFrame, "TOPRIGHT", -8, -40)
	else
		btn:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
	end
end

-- 1.17.2: the button lives on UIParent (so the guide stays unprotected in combat),
-- which puts it at the guide window's own frame level. The NOW row is a clickable
-- Button several levels deeper (frame > scroll > content > row). The row is
-- see-through where the icon sits, so the icon shows, but the row is on top and
-- takes the click, and a left click on the current NOW row does nothing.
-- Keep the button on the guide's strata and lift it above the NOW row.
local function raiseAboveGuide()
	if not btn or inCombat() then return end
	local guide = _G.QuestRouteFrame
	local strata = "MEDIUM"
	if guide and guide.GetFrameStrata then
		local ok, s = pcall(guide.GetFrameStrata, guide)
		if ok and type(s) == "string" and s ~= "" then strata = s end
	end
	if btn.SetFrameStrata then pcall(btn.SetFrameStrata, btn, strata) end
	local top = 0
	for _, f in ipairs({ guide, hostRow }) do
		if f and f.GetFrameLevel then
			local ok, l = pcall(f.GetFrameLevel, f)
			if ok and type(l) == "number" and l > top then top = l end
		end
	end
	if top == 0 then top = 1 end
	if btn.SetFrameLevel then pcall(btn.SetFrameLevel, btn, top + 20) end
end

function Item.ApplyPosition()
	if not btn or inCombat() then return end
	ensureFreeParent()
	raiseAboveGuide()
	local p = db() and db().itemPos
	if p and p.free and p.point then
		btn:ClearAllPoints()
		btn:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
		return
	end
	pointAtHost(hostRow)
end

function Item.AttachTo(row)
	-- hostRow may be a guide row; the button stays parented to UIParent.
	hostRow = row
	if inCombat() then pendingHost = true; return end
	ensureFreeParent()
	pendingHost = false
	if btn then Item.ApplyPosition() end
end

function Item.ReserveWidth()
	if not (db() and db().itemButton) then return 0 end
	if wanted or (btn and btn:IsShown()) then return SIZE + 8 end
	return 0
end

function Item.Wanted() return wanted end

function Item.Update()
	if not db() then return end
	if inCombat() then pendingUpdate = true; return end
	pendingUpdate = false
	if ns.UI and ns.UI.GuideOpen and not ns.UI.GuideOpen() then
		currentLink, currentID, wanted = nil, nil, nil
		if btn then btn:SetAttribute("item", nil); btn:Hide() end
		return
	end
	local stop = ns.Steps and ns.Steps.GetCurrent and ns.Steps.GetCurrent()
	wanted = db().itemButton ~= false and Item.Resolve(stop) or nil
	if not wanted or not wanted.macro then
		currentLink, currentID, wanted = nil, nil, nil
		if btn then btn:SetAttribute("item", nil); btn:Hide() end
		return
	end
	Item.Create()
	if not btn then return end
	currentLink = wanted.link or wanted.macro
	currentID = wanted.id
	btn:SetAttribute("item", wanted.macro)
	if wanted.texture and btn.icon and btn.icon.SetTexture then
		pcall(btn.icon.SetTexture, btn.icon, wanted.texture)
	end
	local charges = num(wanted.charges)
	if btn.count then
		btn.count:SetText((charges and charges > 1) and tostring(charges) or "")
	end
	local start, duration = itemCooldown(wanted.id, wanted.logIndex)
	if start and duration and btn.cd and btn.cd.SetCooldown then
		pcall(btn.cd.SetCooldown, btn.cd, start, duration)
	end
	Item.ApplyPosition()
	btn:Show()
end

function Item.ResetPosition()
	if inCombat() then
		if ns.Print then ns.Print("can't move the item button in combat.") end
		return
	end
	if db() then db().itemPos = nil end
	Item.ApplyPosition()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(ev.RegisterEvent, ev, "BAG_UPDATE_COOLDOWN")
pcall(ev.RegisterEvent, ev, "BAG_UPDATE")
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_ENABLED" then
		if pendingUpdate or pendingHost then Item.Update(); Item.ApplyPosition() end
	elseif btn and not inCombat() then
		Item.Update()
	end
end)
