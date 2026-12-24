-- tools/ui/widgets.lua: a small stand-in for WoW's widget layout, enough to draw
-- QuestRoute's windows outside the game. Replaces wow.lua's inert CreateFrame with
-- frames that keep their anchors, sizes, textures and text, and can be dumped as a
-- draw list (preview.py turns that into a PNG). Fonts are measured with the widths in
-- FONTS (written by preview.py), so wrapping matches the picture.
local V = {}
local FONTS = V_FONTS -- path(lower) -> { [byte]=advance per 1 px of size, asc=, line= }

local function fontFor(path)
	path = tostring(path or ""):lower()
	if path:find("arialn") then return FONTS.narrow, "narrow" end
	return FONTS.friz, "friz"
end

local M = {}            -- methods shared by every object
local MT = {}
MT.__index = function(_, k)
	local m = M[k]
	if m then return m end
	-- Unknown API methods do nothing; lower-case fields are the addon's own and stay nil.
	if type(k) == "string" and k:match("^%u%l") then return function() return nil end end
	return nil
end
local seq = 0
local function new(kind, name, parent)
	seq = seq + 1
	local o = setmetatable({ _kind = kind, _name = name, _parent = parent, _points = {}, _kids = {}, _regs = {},
		_scripts = {}, _shown = true, _alpha = 1, _seq = seq, _level = parent and (parent._level + 1) or 0, _scale = 1 }, MT)
	if name then _G[name] = o end
	return o
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
local PF = { TOPLEFT = { 0, 1 }, TOP = { .5, 1 }, TOPRIGHT = { 1, 1 }, LEFT = { 0, .5 }, CENTER = { .5, .5 }, RIGHT = { 1, .5 },
	BOTTOMLEFT = { 0, 0 }, BOTTOM = { .5, 0 }, BOTTOMRIGHT = { 1, 0 } }
local rectOf
local gen = 0
local function dirty() gen = gen + 1 end
V.dirty = dirty

local function advance(f, s)
	local w = 0
	local i = 1
	while i <= #s do
		local b = s:byte(i)
		local n = b < 128 and 1 or b < 224 and 2 or b < 240 and 3 or 4
		w = w + (n == 1 and f[b] or f.other)
		i = i + n
	end
	return w
end
local function strip(s) return (s:gsub("||", "!"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "  ")) end

-- Wrap keeping colour codes: returns lines (with codes) and the widest line's width.
local function wrap(fs, maxW)
	local f = fontFor(fs._font.path)
	local size = fs._font.size
	local lines, widest = {}, 0
	for para in ((fs._text or "") .. "\n"):gmatch("(.-)\n") do
		if maxW and fs._wrap ~= false then
			local cur, curW = "", 0
			for word, sp in para:gmatch("(%S+)(%s*)") do
				local w = advance(f, strip(word)) * size
				if cur ~= "" and curW + w > maxW + 0.01 then
					lines[#lines + 1] = cur; widest = math.max(widest, curW); cur, curW = "", 0
				end
				cur, curW = cur .. word .. sp, curW + w + advance(f, sp) * size
			end
			lines[#lines + 1] = cur; widest = math.max(widest, curW)
		else
			lines[#lines + 1] = para; widest = math.max(widest, advance(f, strip(para)) * size)
		end
	end
	return lines, widest, size * f.line
end

local function spanX(o)
	-- width given by two horizontal anchors, else nil
	local r = o._busy
	if r then return nil end
	o._busy = true
	local l, rr
	for _, p in ipairs(o._points) do
		local fx = PF[p[1]][1]
		if fx ~= .5 and p[2] then
			local L, _, R = rectOf(p[2], true)
			if L then
				local x = L + (R - L) * PF[p[3]][1] + p[4]
				if fx == 0 then l = x else rr = x end
			end
		end
	end
	o._busy = nil
	return l and rr and math.max(0, rr - l) or nil
end

local function naturalSize(o)
	if o._kind == "FontString" then
		local w = o._w and o._w > 0 and o._w or spanX(o)
		local lines, widest, lh = wrap(o, w)
		return w or widest, (o._h and o._h > 0) and o._h or ((o._text or "") == "" and 0 or #lines * lh)
	end
	return o._w or 0, o._h or 0
end

-- left, bottom, right, top in UIParent units
function rectOf(o)
	if o._gen == gen and o._rect then return unpack(o._rect) end
	if o == UIParent then return 0, 0, o._w, o._h end
	if #o._points == 0 or o._inRect then return nil end
	o._inRect = true
	local X, Y = {}, {}
	for _, p in ipairs(o._points) do
		local rel = p[2]
		if rel then
			local L, B, R, T = rectOf(rel)
			if L then
				local rf, pf = PF[p[3]], PF[p[1]]
				X[pf[1]] = L + (R - L) * rf[1] + p[4]
				-- a point that only fixes the side still fixes the height (LEFT = middle)
				Y[pf[2]] = Y[pf[2]] or (B + (T - B) * rf[2] + p[5])
			end
		end
	end
	o._inRect = nil
	local w, h = naturalSize(o)
	local l, r, b, t
	if X[0] and X[1] then l, r = X[0], X[1]
	elseif X[0] then l, r = X[0], X[0] + w
	elseif X[1] then l, r = X[1] - w, X[1]
	elseif X[.5] then l, r = X[.5] - w / 2, X[.5] + w / 2 end
	if Y[0] and Y[1] then b, t = Y[0], Y[1]
	elseif Y[1] then b, t = Y[1] - h, Y[1]
	elseif Y[0] then b, t = Y[0], Y[0] + h
	elseif Y[.5] then b, t = Y[.5] - h / 2, Y[.5] + h / 2 end
	if not l or not b then return nil end
	o._rect, o._gen = { l, b, r, t }, gen
	return l, b, r, t
end
V.rectOf = rectOf

function M:SetPoint(p, a, b, c, d)
	local rel, rp, x, y
	if type(a) == "table" then rel, rp, x, y = a, b, c, d
	elseif type(a) == "string" then rel, rp, x, y = nil, a, b, c
	else rel, rp, x, y = nil, nil, a, b end
	if type(rp) == "number" then rp, x, y = nil, rp, x end
	rel = rel or self._parent
	for i = #self._points, 1, -1 do if self._points[i][1] == p then table.remove(self._points, i) end end
	table.insert(self._points, { p, rel, rp or p, x or 0, y or 0 })
	dirty()
end
function M:ClearAllPoints() self._points = {}; self._rect = nil; dirty() end
function M:SetAllPoints(o) o = o or self._parent; self:ClearAllPoints(); self:SetPoint("TOPLEFT", o, "TOPLEFT", 0, 0); self:SetPoint("BOTTOMRIGHT", o, "BOTTOMRIGHT", 0, 0) end
function M:GetPoint(i) local p = self._points[i or 1]; if p then return unpack(p) end end
function M:GetNumPoints() return #self._points end
function M:SetSize(w, h) self._w, self._h = w, h; dirty(); if self._scripts.OnSizeChanged then self._scripts.OnSizeChanged(self, w, h) end end
function M:SetWidth(w) self._w = w; dirty() end
function M:SetHeight(h) self._h = h; dirty() end
function M:GetWidth() local l, _, r = rectOf(self); if l then return r - l end return (naturalSize(self)) end
function M:GetHeight() local _, b, _, t = rectOf(self); if b then return t - b end local _, h = naturalSize(self); return h end
function M:GetSize() return self:GetWidth(), self:GetHeight() end
function M:GetLeft() return (rectOf(self)) end
function M:GetBottom() local _, b = rectOf(self); return b end
function M:GetRight() local _, _, r = rectOf(self); return r end
function M:GetTop() local _, _, _, t = rectOf(self); return t end
function M:GetScale() return 1 end
function M:GetEffectiveScale() return 1 end
function M:GetParent() return self._parent end
function M:SetParent(p)
	if self._parent then for i, k in ipairs(self._parent._kids) do if k == self then table.remove(self._parent._kids, i); break end end end
	self._parent = p; if p then p._kids[#p._kids + 1] = self; self._level = p._level + 1 end; dirty()
end
function M:GetName() return self._name end
function M:GetObjectType() return self._kind end
function M:IsObjectType(k) return self._kind == k end
function M:SetFrameLevel(v)
	local d = (tonumber(v) or 0) - self._level
	local function shift(f) f._level = f._level + d; for _, k in ipairs({ f:GetChildren() }) do shift(k) end end
	shift(self)
end
function M:GetFrameLevel() return self._level end
function M:SetAlpha(a) self._alpha = a end
function M:GetAlpha() return self._alpha end
function M:Show() local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end
function M:Hide() local was = self._shown; self._shown = false; if was and self._scripts.OnHide then self._scripts.OnHide(self) end end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:IsShown() return self._shown end
function M:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) end
function M:SetScript(k, f) self._scripts[k] = f end
function M:GetScript(k) return self._scripts[k] end
function M:HookScript(k, f) local o = self._scripts[k]; self._scripts[k] = o and function(...) o(...); f(...) end or f end
function M:GetRegions() return unpack(self._regs) end
function M:GetChildren() return unpack(self._kids) end
V.events = {}
function M:RegisterEvent(e) V.events[e] = V.events[e] or {}; V.events[e][self] = true end
function M:UnregisterEvent(e) if V.events[e] then V.events[e][self] = nil end end
function V.Fire(e, ...)
	local fs = {}
	for f in pairs(V.events[e] or {}) do fs[#fs + 1] = f end
	table.sort(fs, function(a, b) return a._seq < b._seq end)
	for _, f in ipairs(fs) do if f._scripts.OnEvent then f._scripts.OnEvent(f, e, ...) end end
end
function M:IsMouseOver() return V.hover == self end

---------------------------------------------------------------------------
-- Regions
---------------------------------------------------------------------------
local function region(kind, parent, layer)
	local r = new(kind, nil, parent)
	r._layer = layer or "ARTWORK"
	parent._regs[#parent._regs + 1] = r
	return r
end
function M:CreateTexture(_, layer) return region("Texture", self, layer) end
function M:CreateFontString(_, layer, base)
	local r = region("FontString", self, layer)
	r._font = { path = "Fonts\\FRIZQT__.TTF", size = 12, flags = "" }
	r._color = { 1, 1, 1, 1 }
	if base and _G[base] then r:SetFontObject(_G[base]) end
	return r
end
function M:SetTexture(t) self._tex, self._ctex, self._atlas = t, nil, nil end
function M:GetTexture() return self._tex end
function M:SetColorTexture(r, g, b, a) assert(type(r) == "number"); self._ctex, self._tex = { r, g, b, a or 1 }, nil end
function M:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 } end
function M:SetAtlas(a) error("no atlas " .. tostring(a)) end
function M:SetBlendMode(m) self._blend = m end

function M:SetFontObject(f)
	if type(f) == "string" then f = _G[f] end
	if not f then return end
	self._fobj = f
	self._font = { path = f._font.path, size = f._font.size, flags = f._font.flags }
	self._color = { unpack(f._color) }
	dirty()
end
function M:GetFontObject() return self._fobj end
function M:SetFont(p, s, fl) self._font = { path = p, size = s, flags = fl or "" }; dirty(); return true end
function M:GetFont() return self._font.path, self._font.size, self._font.flags end
function M:SetTextColor(r, g, b, a) assert(type(r) == "number"); self._color = { r, g, b, a or 1 } end
function M:GetTextColor() return unpack(self._color) end
function M:SetText(t)
	if self._kind ~= "FontString" and rawget(self, "Text") then self.Text:SetText(t); return end
	self._text = t and (tostring(t):gsub("||", "\1"):gsub("|n", "\n"):gsub("\1", "||")) or ""; dirty()
end
function M:GetText() return self._text end
function M:SetWordWrap(v) self._wrap = v; dirty() end
function M:SetJustifyH(j) self._jh = j end
function M:SetJustifyV(j) self._jv = j end
function M:GetStringHeight() local _, h = naturalSize(self); local lines, _, lh = wrap(self, self._w and self._w > 0 and self._w or spanX(self)); return self._text == "" and 0 or #lines * lh end
function M:GetStringWidth() local _, w = wrap(self, nil); return w end

---------------------------------------------------------------------------
-- Frames and templates
---------------------------------------------------------------------------
function M:SetBackdrop(b) self._backdrop = b end
function M:SetBackdropColor(r, g, b, a) assert(type(r) == "number"); self._bdc = { r, g, b, a or 1 } end
function M:SetBackdropBorderColor(r, g, b, a) assert(type(r) == "number"); self._bdb = { r, g, b, a or 1 } end
function M:SetScrollChild(c) self._child = c; c:ClearAllPoints(); c._scrollOf = self; c:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0) end
function M:SetVerticalScroll(v) self._scroll = v; if self._child then self._child._points[1][5] = v; dirty() end end
function M:GetVerticalScroll() return self._scroll or 0 end
function M:GetVerticalScrollRange() return self._child and math.max(0, self._child:GetHeight() - self:GetHeight()) or 0 end
function M:SetMinMaxValues(a, b) self._min, self._max = a, b end
function M:SetValue(v)
	self._value = v
	if self._scripts.OnValueChanged and not self._inVC then self._inVC = true; self._scripts.OnValueChanged(self, v); self._inVC = nil end
end
function M:GetValue() return self._value or 0 end
function M:SetStatusBarTexture(t) self._barTex = t end
function M:SetStatusBarColor(r, g, b, a) self._barCol = { r, g, b, a or 1 } end
function M:SetThumbTexture(t) self._thumb = t end
function M:GetThumbTexture() return type(self._thumb) == "table" and self._thumb or nil end
local function btnTex(slot, layer)
	return function(self, t)
		local r = rawget(self, slot)
		if not r then r = self:CreateTexture(nil, layer); r:SetAllPoints(); self[slot] = r end
		r:SetTexture(t)
	end
end
M.SetNormalTexture = btnTex("_normal", "ARTWORK")
function M:GetNormalTexture() return rawget(self, "_normal") end
function M:SetChecked(v) self._checked = v and true or false; if rawget(self, "_checkedTex") then self._checkedTex:SetShown(self._checked) end end
function M:GetChecked() return self._checked or false end
function M:GetFontString() return rawget(self, "Text") end

function CreateFrame(kind, name, parent, template)
	local f = new(kind, name, parent)
	if parent then parent._kids[#parent._kids + 1] = f end
	if kind == "CheckButton" then f._w, f._h = 26, 26 end
	template = template or ""
	if template == "UIPanelButtonTemplate" then
		local t = f:CreateTexture(nil, "BACKGROUND"); t:SetAllPoints(); t:SetTexture("sim:redbutton")
		f.Text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal"); f.Text:SetPoint("CENTER")
	elseif template == "UICheckButtonTemplate" then
		local t = f:CreateTexture(nil, "ARTWORK"); t:SetAllPoints(); t:SetTexture("sim:checkbox")
		local c = f:CreateTexture(nil, "OVERLAY"); c:SetAllPoints(); c:SetTexture("sim:checkmark"); c._shown = false; f._checkedTex = c
		f.Text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); f.Text:SetPoint("LEFT", f, "RIGHT", 0, 0)
	elseif template == "UIPanelCloseButton" then
		f._w, f._h = 28, 28
		local t = f:CreateTexture(nil, "ARTWORK"); t:SetAllPoints(); t:SetTexture("sim:close")
	end
	return f
end
function hooksecurefunc(o, k, fn)
	if type(o) == "string" then return end
	local orig = o[k]
	o[k] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end

local function fontObj(name, size, color)
	local f = new("Font", name)
	f._font = { path = "Fonts\\FRIZQT__.TTF", size = size, flags = "" }
	f._color = color
end
local GOLD, WHITE, GREY = { 1, .82, 0, 1 }, { 1, 1, 1, 1 }, { .5, .5, .5, 1 }
fontObj("GameFontNormal", 12, GOLD); fontObj("GameFontNormalSmall", 10, GOLD); fontObj("GameFontNormalLarge", 16, GOLD)
fontObj("GameFontHighlight", 12, WHITE); fontObj("GameFontHighlightSmall", 10, WHITE)
fontObj("GameFontDisableSmall", 10, GREY); fontObj("NumberFontNormal", 12, WHITE)
fontObj("ChatFontSmall", 10, WHITE)
function CreateFont(name) local f = new("Font", name); f._font = { path = "Fonts\\FRIZQT__.TTF", size = 12, flags = "" }; f._color = { 1, 1, 1, 1 }; return f end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"

UIParent = new("Frame", "UIParent"); UIParent._w, UIParent._h = V_W or 1280, V_H or 800
Minimap = CreateFrame("Frame", "Minimap", UIParent); Minimap:SetSize(140, 140); Minimap:SetPoint("TOPRIGHT", -10, -10)
GameTooltip = CreateFrame("Frame", "GameTooltip", nil)
WorldFrame = CreateFrame("Frame", "WorldFrame", nil)
Settings, InterfaceOptions_AddCategory, InterfaceOptionsFrame_OpenToCategory = false, false, false

---------------------------------------------------------------------------
-- Draw list
---------------------------------------------------------------------------
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4 }
local function esc(s) return (tostring(s):gsub("\\", "/"):gsub("\t", " "):gsub("\n", " ")) end
function V.Dump(root, out)
	local function num(...) local t = {}; for i = 1, select("#", ...) do t[i] = string.format("%.3f", (select(i, ...)) or 0) end return table.concat(t, "\t") end
	local list = {}
	local function walk(f, alpha, clip)
		if not f._shown then return end
		alpha = alpha * f._alpha
		list[#list + 1] = { f, alpha, clip }
		local c2 = clip
		if f._kind == "ScrollFrame" then
			local l, b, r, t = rectOf(f)
			if l then c2 = clip and { math.max(l, clip[1]), math.max(b, clip[2]), math.min(r, clip[3]), math.min(t, clip[4]) } or { l, b, r, t } end
		end
		for _, k in ipairs(f._kids) do walk(k, alpha, c2) end
	end
	walk(root, 1, nil)
	table.sort(list, function(a, b) if a[1]._level ~= b[1]._level then return a[1]._level < b[1]._level end return a[1]._seq < b[1]._seq end)
	for _, e in ipairs(list) do
		local f, alpha, clip = e[1], e[2], e[3]
		-- a ScrollFrame's own regions (the empty text) are clipped to it as well
		if f._kind == "ScrollFrame" and not clip then local l, b, r, t = rectOf(f); if l then clip = { l, b, r, t } end end
		local cs = clip and num(unpack(clip)) or num(-1, -1, 99999, 99999)
		local l, b, r, t = rectOf(f)
		if l and f._backdrop then
			out[#out + 1] = table.concat({ "BD", num(l, b, r, t), cs, esc(f._backdrop.edgeFile), num(f._backdrop.edgeSize or 0), num(unpack(f._bdc or { 1, 1, 1, 1 })), num(unpack(f._bdb or { 1, 1, 1, 1 })), num(alpha) }, "\t")
		end
		local regs = {}
		for _, g in ipairs(f._regs) do regs[#regs + 1] = g end
		table.sort(regs, function(x, y) local a_, b_ = LAYER[x._layer] or 5, LAYER[y._layer] or 5; if a_ ~= b_ then return a_ < b_ end return x._seq < y._seq end)
		local barDone = f._kind ~= "StatusBar"
		local function bar()
			barDone = true
			if l and f._barCol then
				local v = ((f._value or 0) - (f._min or 0)) / ((f._max or 1) - (f._min or 0))
				out[#out + 1] = table.concat({ "TX", num(l, b, l + (r - l) * v, t), cs, esc(f._barTex), num(unpack(f._barCol)), num(alpha), "BLEND" }, "\t")
			end
		end
		for _, g in ipairs(regs) do
			if not barDone and (LAYER[g._layer] or 5) > 1 then bar() end
			if g._shown and g._layer ~= "HIGHLIGHT" or (g._layer == "HIGHLIGHT" and V.hover == f) then
				local L, B, R, T = rectOf(g)
				if L and g._kind == "Texture" and (g._tex or g._ctex) then
					local c = g._ctex or g._vc or { 1, 1, 1, 1 }
					out[#out + 1] = table.concat({ "TX", num(L, B, R, T), cs, esc(g._ctex and "color" or g._tex), num(unpack(c)), num(alpha * g._alpha), g._blend or "BLEND" }, "\t")
				elseif L and g._kind == "FontString" and (g._text or "") ~= "" then
					local _, face = fontFor(g._font.path)
					local lines, _, lh = wrap(g, R - L)
					if g._wrap == false then lines = { (g._text:gsub("\n", " ")) } end
					local jv = g._jv or "MIDDLE"
					local y = jv == "TOP" and T or (T + B) / 2 + #lines * lh / 2
					for i, s in ipairs(lines) do
						out[#out + 1] = table.concat({ "FS", num(L, y - i * lh, R, y - (i - 1) * lh), cs, face, num(g._font.size), num(unpack(g._color)), num(alpha * g._alpha), g._jh or "CENTER", esc(s),
							g._wrap == false and "1" or "0" }, "\t")
					end
				end
			end
		end
		if not barDone then bar() end
		if f._kind == "Slider" and l then
			local th = f:GetThumbTexture()
			if th and th._shown then
				local v = ((f._value or 0) - (f._min or 0)) / ((f._max or 1) - (f._min or 0))
				local w, h = th._w or 8, th._h or 14
				local cx, cy = l + w / 2 + (r - l - w) * v, (t + b) / 2
				out[#out + 1] = table.concat({ "TX", num(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2), cs, esc(th._ctex and "color" or th._tex), num(unpack(th._ctex or th._vc or { 1, 1, 1, 1 })), num(alpha), "BLEND" }, "\t")
			end
		end
	end
	return out
end
return V
