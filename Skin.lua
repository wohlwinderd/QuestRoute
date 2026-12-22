-- QuestRoute: Skin.lua
-- The modern theme for everything outside the guide window: options panel, menus, small
-- windows, buttons, check boxes and sliders. Widgets register here once; Skin.Apply (called
-- by UI.ApplyTheme) turns the flat look on or puts the original one back, so changing the
-- theme needs no reload. Only textures we add are drawn; Blizzard's own are made
-- transparent, never replaced or hidden, so templates keep working.
local ADDON, ns = ...
local Skin = {}
ns.Skin = Skin

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local entries, byWidget = {}, setmetatable({}, { __mode = "k" })
local P = ns.UI.MODERN

function Skin.On() return ns.UI.IsModern() end

local function add(w, fn)
	if not w or byWidget[w] then return end
	byWidget[w] = fn
	entries[#entries + 1] = w
	pcall(fn, w, Skin.On())
end
function Skin.Apply()
	local on = Skin.On()
	for _, w in ipairs(entries) do pcall(byWidget[w], w, on) end
	if ns.Options and ns.Options.RefreshLook then ns.Options.RefreshLook() end -- tab and chip inks last
end

local function paint(t, c, a) ns.Compat.SetColorTexture(t, c[1], c[2], c[3], a or c[4] or 1) end
local function each(f, fn)
	if not (f and f.GetRegions) then return end
	for _, r in ipairs({ f:GetRegions() }) do if not r._qrSkin then fn(r) end end
end
-- Fade the template's own textures out (or back in).
local function art(f, visible)
	each(f, function(r)
		if r.IsObjectType and r:IsObjectType("Texture") and r.SetAlpha then r:SetAlpha(visible and 1 or 0) end
	end)
end
local function tex(f, layer)
	local t = f:CreateTexture(nil, layer)
	t._qrSkin = true
	return t
end

-- Text: keep the original font object and ink, so turning the theme off restores both.
local function styleText(fs, on)
	local o = fs._qrText
	if on then
		if not o then
			local r, g, b, a = fs:GetTextColor()
			local face, size, flags = fs:GetFont()
			if type(r) ~= "number" or type(size) ~= "number" then return end
			o = { face = face, obj = fs:GetFontObject(), r = r, g = g, b = b, a = a, size = size, flags = flags }
			fs._qrText = o
		end
		local face = ns.UI.ModernFont()
		if face then fs:SetFont(face, o.size + 1, o.flags or "") end
		local gold = o.r > 0.9 and o.g > 0.7 and o.g < 0.9 and o.b < 0.2
		local grey = o.r < 0.7 and o.g < 0.7 and o.b < 0.7
		local c = (gold and P.text) or (grey and ns.UI.PAL.muted) or P.text
		ns.Compat.SetTextColor(fs, c[1], c[2], c[3], 1)
	elseif o then
		if o.obj then fs:SetFontObject(o.obj) elseif o.face then fs:SetFont(o.face, o.size, o.flags or "") end
		ns.Compat.SetTextColor(fs, o.r, o.g, o.b, o.a or 1)
		fs._qrText = nil
	end
end
local function walk(f, on)
	each(f, function(r) if r.IsObjectType and r:IsObjectType("FontString") then styleText(r, on) end end)
	if f.GetChildren then for _, k in ipairs({ f:GetChildren() }) do walk(k, on) end end
end
-- Style every string under f. Call again after adding strings.
function Skin.Texts(f) if f then walk(f, Skin.On()) end end

-- A window or menu. restore() draws the look every other theme uses; without it only the
-- text is styled (the options pages paint their own background).
function Skin.Window(f, restore)
	add(f, function(w, on)
		if on and restore and w.SetBackdrop then
			w:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
			ns.Compat.SetBackdropColor(w, P.bg[1], P.bg[2], P.bg[3], 0.97)
			ns.Compat.SetBackdropBorderColor(w, P.border[1], P.border[2], P.border[3], 1)
		elseif restore then restore(w) end
		walk(w, on)
	end)
end

-- A flat push button over UIPanelButtonTemplate (or a bare button).
function Skin.Button(b)
	add(b, function(w, on)
		if not w._qrBg then
			w._qrBg = tex(w, "BACKGROUND"); w._qrBg:SetAllPoints()
			w._qrHi = tex(w, "BORDER"); w._qrHi:SetAllPoints(); paint(w._qrHi, P.controlHi); w._qrHi:Hide()
			paint(w._qrBg, P.control)
			w:HookScript("OnEnter", function(self) self._qrHi:SetShown(Skin.On()) end)
			w:HookScript("OnLeave", function(self) self._qrHi:Hide() end)
			w:HookScript("OnShow", function(self) if Skin.On() then art(self, false) end end)
		end
		art(w, not on)
		w._qrBg:SetShown(on)
		if not on then w._qrHi:Hide() end
		walk(w, on)
	end)
end

-- The red close button becomes a plain x.
function Skin.Close(b)
	add(b, function(w, on)
		if not w._qrX then
			w._qrX = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			w._qrX._qrSkin = true
			w._qrX:SetPoint("CENTER"); w._qrX:SetText("x")
			w:HookScript("OnEnter", function(self) ns.Compat.SetTextColor(self._qrX, P.text[1], P.text[2], P.text[3], 1) end)
			w:HookScript("OnLeave", function(self) local m = ns.UI.PAL.text2; ns.Compat.SetTextColor(self._qrX, m[1], m[2], m[3], 1) end)
		end
		art(w, not on)
		w._qrX:SetShown(on)
		local m = ns.UI.PAL.text2
		ns.Compat.SetTextColor(w._qrX, m[1], m[2], m[3], 1)
	end)
end

-- Check box: a small flat square, filled with the accent and ticked when on.
-- dy moves the square up or down to line up with its label.
function Skin.Check(cb, size, dy)
	add(cb, function(w, on)
		local function sync()
			local v = Skin.On() and w:GetChecked() and true or false
			w._qrFill:SetShown(v); w._qrTick:SetShown(v)
		end
		if not w._qrBox then
			local s = size or 14
			w._qrBox = tex(w, "BACKGROUND"); w._qrBox:SetSize(s, s); w._qrBox:SetPoint("CENTER", 0, dy or 0); paint(w._qrBox, { 1, 1, 1, 0.16 })
			w._qrFill = tex(w, "BORDER"); w._qrFill:SetSize(s, s); w._qrFill:SetPoint("CENTER", 0, dy or 0); paint(w._qrFill, P.accent)
			w._qrTick = tex(w, "OVERLAY"); w._qrTick:SetSize(s + 4, s + 4); w._qrTick:SetPoint("CENTER", 0, dy or 0)
			w._qrTick:SetTexture(CHECK)
			if w._qrTick.SetDesaturated then w._qrTick:SetDesaturated(true) end
			ns.Compat.SetVertexColor(w._qrTick, 0.03, 0.05, 0.08, 1)
			if hooksecurefunc then hooksecurefunc(w, "SetChecked", sync) end
			w:HookScript("OnClick", sync)
			w:HookScript("OnShow", function(self) if Skin.On() then art(self, false) end; sync() end)
		end
		art(w, not on)
		w._qrBox:SetShown(on)
		sync()
	end)
end

-- Sliders are bare Slider frames, so the track and handle are ours in every theme.
function Skin.Slider(sl)
	local track = tex(sl, "BACKGROUND")
	track:SetPoint("LEFT", 0, 0); track:SetPoint("RIGHT", 0, 0); track:SetHeight(4)
	local thumb = tex(sl, "ARTWORK")
	thumb:SetSize(8, 14)
	paint(thumb, { 1, 0.82, 0, 1 })
	if sl.SetThumbTexture then sl:SetThumbTexture(thumb) end
	add(sl, function(_, on)
		paint(track, on and P.track or { 1, 1, 1, 0.25 })
		paint(thumb, on and P.accent or { 1, 0.82, 0 }, 1)
	end)
end

-- Tabs and choice chips: text that is underlined / filled when selected.
function Skin.Choice(b, on, chip)
	if not b._qrLine then
		b._qrLine = tex(b, "ARTWORK"); b._qrLine:SetHeight(2)
		b._qrLine:SetPoint("BOTTOMLEFT", 0, 0); b._qrLine:SetPoint("BOTTOMRIGHT", 0, 0)
		b._qrFillBg = tex(b, "BACKGROUND"); b._qrFillBg:SetAllPoints()
	end
	local modern = Skin.On()
	local a = modern and P.accent or { 1, 0.82, 0 }
	paint(b._qrLine, a, 1)
	b._qrLine:SetShown(on and (modern or chip) and true or false)
	b._qrFillBg:SetShown(chip and true or false)
	if chip then paint(b._qrFillBg, on and a or { 1, 1, 1 }, on and 0.16 or 0.07) end
	local ink = (on and (modern and P.text or a)) or (modern and ns.UI.PAL.text2) or { 0.8, 0.8, 0.8 }
	if b._label then ns.Compat.SetTextColor(b._label, ink[1], ink[2], ink[3], 1) end
end

return Skin
