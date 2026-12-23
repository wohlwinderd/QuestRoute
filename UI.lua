-- QuestRoute: UI.lua
-- The guide window. Its look follows the player's UI:
--   clean     (1.19.0, the default) a calm dark panel with soft rounded corners, one gold
--             accent, quest icons instead of dots and quieter grey secondary text.
--   blizzard  Blizzard's own tooltip frame (backdrop + border), gold GameFontNormal header,
--             Blizzard status bars (the default before 1.19.0).
--   elvui     when ElvUI is loaded: its backdrop, border, status-bar texture, font and value colour.
--   tukui     when Tukui is loaded: the same idea from its media and colours.
-- /qroute skin auto|clean|blizzard|elvui|tukui picks one (auto = whichever UI suite is loaded,
-- else clean). The
-- older colour themes (class, blue, dark, horde, parchment) tint the Blizzard frame instead.
--
-- Layout:
--   header   zone, "Step n / m", level and route time; hover for the tools
--   XP bar   your level progress, plus what the route would add
--   NOW      the current step and any steps at the same spot, live objective counts
--   NEXT     one compact line per upcoming step, "+ n steps..." to expand
--   footer   distance / time / skipped, and the Nearby button
-- The NOW / NEXT arrangement and the tools-on-hover idea were inspired by the Factoruide Guide
-- addon (MIT, see THIRD_PARTY.md). No Factoruide code, art, colours or fonts are used.
local ADDON, ns = ...
local UI = {}
ns.UI = UI

local DEFAULT_W, DEFAULT_H = 320, 330
local MIN_W, MIN_H = 260, 140
local MAX_W, MAX_H = 700, 800
local SCROLL_GUTTER = 6
local PADX = 8              -- inner padding from the frame edge
local NEXT_SHOWN = 4        -- compact lines under NEXT before "+ n steps..."
local MAX_NOW = 4           -- most rows in the NOW group
local SAME_SPOT_YD = 40     -- steps this close to the current one join the NOW group
local MINI_H = 16
local CLEAN_MINI_H = 18
local BLIZZ_BAR = "Interface\\TargetingFrame\\UI-StatusBar"
UI.DEFAULT_W, UI.DEFAULT_H = DEFAULT_W, DEFAULT_H
UI.MIN_W, UI.MIN_H, UI.MAX_W, UI.MAX_H = MIN_W, MIN_H, MAX_W, MAX_H

-- Blizzard's own colours (NORMAL / HIGHLIGHT / GRAY / GREEN / XP bar purple).
-- Central colour palette (easy to tune). Secondary text is near-white so it
-- stays readable over bright terrain when the window is semi-transparent.
local PAL = {
	gold      = { 1, 0.82, 0 },
	white     = { 1, 1, 1 },
	-- header subline, footer, "..." icons, NOW/NEXT labels
	text2     = { 0.90, 0.90, 0.90 },
	-- in-progress objective lines
	objective = { 0.95, 0.95, 0.95 },
	-- finished / skipped body lines (still readable)
	muted     = { 0.88, 0.88, 0.88 },
	-- alias used for unknown-location marks; same as text2
	grey      = { 0.90, 0.90, 0.90 },
	-- trivial (below-level) quest [level] tags: grey, but legible
	trivial   = { 0.75, 0.75, 0.75 },
	green     = { 0.1, 1, 0.1 },
	xp        = { 0.58, 0, 0.55 },
	plan      = { 1, 0.82, 0 },
	shadow    = { 0, 0, 0, 1 },
}
-- The clean skin's quieter greys (1.19.0): labels, secondary text, body lines, track.
local CLEAN = {
	dim   = { 0.45, 0.48, 0.53 },  -- NOW / NEXT labels, distances, "n more"
	sub   = { 0.62, 0.65, 0.70 },  -- step line, level, footer, verbs
	body  = { 0.72, 0.74, 0.78 },  -- objective lines
	card  = { 1, 1, 1, 0.05 },     -- the current step's card
	track = { 1, 1, 1, 0.08 },     -- bar tracks
	xp    = { 0.61, 0.35, 0.91 },  -- XP bar
}
local function hexOf(c)
	if type(c) ~= "table" then return "ffffffff" end
	local r, g, b = tonumber(c[1]) or 1, tonumber(c[2]) or 1, tonumber(c[3]) or 1
	return string.format("ff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end
PAL.HEX = {
	gold = hexOf(PAL.gold), white = hexOf(PAL.white), text2 = hexOf(PAL.text2),
	objective = hexOf(PAL.objective), muted = hexOf(PAL.muted), grey = hexOf(PAL.grey),
	trivial = hexOf(PAL.trivial), green = "ff33ff66",
}
CLEAN.HEX = { dim = hexOf(CLEAN.dim), sub = hexOf(CLEAN.sub), body = hexOf(CLEAN.body) }
UI.CLEAN = CLEAN
UI.PAL = PAL
UI.HexOf = hexOf

local function fontSize()
	local fs = tonumber(QuestRouteDB and QuestRouteDB.fontSize) or 10
	if fs < 8 then fs = 8 elseif fs > 16 then fs = 16 end
	return fs
end

local function clamp(n, lo, hi)
	if n < lo then return lo end
	if n > hi then return hi end
	return n
end

-- Backdrop alpha for the guide window (Options slider). Default 0.80, a bit
-- more coverage than a washed-out look over bright terrain, still adjustable.
function UI.WindowOpacity()
	local a = tonumber(QuestRouteDB and QuestRouteDB.windowOpacity)
	if not a then a = 0.80 end
	return clamp(a, 0.40, 1)
end

---------------------------------------------------------------------------
-- Skins
---------------------------------------------------------------------------
-- A skin is resolved into a plain spec table:
--   name, backdrop (SetBackdrop table), bg / border ({r,g,b,a}), bar (status-bar texture),
--   font (path or nil), head ({r,g,b} header ink, nil = Blizzard gold), accent ({r,g,b}),
--   rowTexture (Blizzard highlight texture for the current step, nil = a flat colour wash),
--   divider ({r,g,b,a}).
local function colorOf(c, fallback)
	if type(c) ~= "table" then return fallback end
	local r, g, b, a = c.r or c[1], c.g or c[2], c.b or c[3], c.a or c[4]
	if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return fallback end
	return { r, g, b, type(a) == "number" and a or (fallback and fallback[4]) or 1 }
end

local function copyTable(t)
	local out = {}
	for k, v in pairs(t) do out[k] = type(v) == "table" and copyTable(v) or v end
	return out
end

local TOOLTIP_BACKDROP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 12,
	insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local function blizzardBackdrop()
	-- The game's own default tooltip style, when this client defines it.
	local src = rawget(_G, "TOOLTIP_BACKDROP_STYLE_DEFAULT")
	if type(src) == "table" and type(src.bgFile) == "string" and type(src.edgeFile) == "string"
		and type(src.insets) == "table" and type(src.edgeSize) == "number" then
		local b = copyTable(TOOLTIP_BACKDROP)
		b.bgFile, b.edgeFile, b.edgeSize = src.bgFile, src.edgeFile, src.edgeSize
		if src.tile ~= nil then b.tile = src.tile end
		if src.tileEdge ~= nil then b.tileEdge = src.tileEdge end
		if type(src.tileSize) == "number" then b.tileSize = src.tileSize end
		local i = src.insets
		if type(i.left) == "number" and type(i.right) == "number" and type(i.top) == "number" and type(i.bottom) == "number" then
			b.insets = { left = i.left, right = i.right, top = i.top, bottom = i.bottom }
		end
		return b
	end
	return copyTable(TOOLTIP_BACKDROP)
end

local function buildBlizzard()
	local bg = colorOf(rawget(_G, "TOOLTIP_DEFAULT_BACKGROUND_COLOR"), { 0.09, 0.09, 0.19, 1 })
	local border = colorOf(rawget(_G, "TOOLTIP_DEFAULT_COLOR"), { 1, 1, 1, 1 })
	return {
		name = "blizzard",
		backdrop = blizzardBackdrop(),
		bg = { bg[1], bg[2], bg[3], 0.94 },
		border = { border[1], border[2], border[3], 1 },
		bar = BLIZZ_BAR,
		head = nil,
		accent = { PAL.gold[1], PAL.gold[2], PAL.gold[3] },
		rowTexture = "Interface\\QuestFrame\\UI-QuestTitleHighlight",
		divider = { PAL.gold[1], PAL.gold[2], PAL.gold[3], 0.35 },
	}
end

local function flatSpec(name, blank, bar, font, bg, border, head, accent, edge)
	edge = edge or 1
	return {
		name = name,
		backdrop = { bgFile = blank, edgeFile = blank, edgeSize = edge, insets = { left = 1, right = 1, top = 1, bottom = 1 } },
		bg = bg, border = border,
		bar = (type(bar) == "string" and bar ~= "") and bar or BLIZZ_BAR,
		font = (type(font) == "string" and font ~= "") and font or nil,
		head = head,
		accent = accent or { PAL.gold[1], PAL.gold[2], PAL.gold[3] },
		rowTexture = nil,
		divider = { border[1], border[2], border[3], 0.8 },
	}
end

-- ElvUI keeps its look in E.media (blank / status-bar texture, font, backdrop / border /
-- value colours). ElvUI is the global table { E, L, V, P, G }.
local function buildElvUI()
	local eng = rawget(_G, "ElvUI")
	local E = type(eng) == "table" and eng[1]
	local m = type(E) == "table" and E.media
	if type(m) ~= "table" or type(m.blankTex) ~= "string" or m.blankTex == "" then return nil end
	local bg = colorOf(m.backdropfadecolor, { 0.06, 0.06, 0.06, 0.8 })
	local border = colorOf(m.bordercolor, { 0, 0, 0, 1 })
	local value = colorOf(m.rgbvaluecolor, nil)
	local mult = tonumber(E.mult)
	local edge = (mult and mult > 0 and mult < 4) and mult or 1
	return flatSpec("elvui", m.blankTex, m.normTex, m.normFont, bg, border,
		value and { value[1], value[2], value[3] } or nil, value and { value[1], value[2], value[3] } or nil, edge)
end

-- Tukui: the global Tukui is { T, C, L }; C.Medias holds Blank / Normal (status bar) / Font and
-- C.General the backdrop and border colours.
local function buildTukui()
	local eng = rawget(_G, "Tukui")
	local C = type(eng) == "table" and eng[2]
	local med = type(C) == "table" and C.Medias
	if type(med) ~= "table" or type(med.Blank) ~= "string" or med.Blank == "" then return nil end
	local gen = type(C.General) == "table" and C.General or {}
	local bg = colorOf(gen.BackdropColor, { 0.11, 0.11, 0.11, 1 })
	bg = { bg[1], bg[2], bg[3], 0.9 }
	local border = colorOf(gen.BorderColor, { 0, 0, 0, 1 })
	local cr, cg, cb = UI.ClassRGB and UI.ClassRGB()
	return flatSpec("tukui", med.Blank, med.Normal, med.Font, bg, border, nil, cr and { cr, cg, cb } or nil, 1)
end

-- Detection order for "auto". NDui and GW2 UI were left out: neither exposes its media through a
-- stable global the way ElvUI and Tukui do.
UI.SKIN_BUILDERS = { elvui = buildElvUI, tukui = buildTukui }

-- The clean skin (1.19.0): a flat dark fill inside the tooltip's rounded edge, tinted dark grey,
-- flat bars, no divider under the header and a faint one above the footer.
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"
local function buildClean()
	return {
		name = "clean",
		clean = true,
		backdrop = {
			bgFile = WHITE_TEX,
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = false, edgeSize = 10,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		},
		bg = { 0.055, 0.06, 0.08, 0.94 },
		border = { 0.24, 0.25, 0.28, 0.9 },
		bar = WHITE_TEX,
		head = nil,
		accent = { PAL.gold[1], PAL.gold[2], PAL.gold[3] },
		rowTexture = nil,
		divider = { 1, 1, 1, 0.06 },
	}
end
UI.SKIN_ORDER = { "elvui", "tukui" }

local function tryBuild(name)
	local fn = UI.SKIN_BUILDERS[name]
	if not fn then return nil end
	local ok, spec = pcall(fn)
	if ok and type(spec) == "table" and spec.backdrop and spec.bg and spec.border then return spec end
	return nil
end

-- Names of the supported UI suites that are loaded right now.
function UI.DetectSkins()
	local out = {}
	for _, name in ipairs(UI.SKIN_ORDER) do
		if tryBuild(name) then out[#out + 1] = name end
	end
	return out
end

-- Skin for the theme "native": the one chosen with /qroute skin, or the first detected suite;
-- anything missing or broken falls back to Blizzard's own look.
local function nativeSpec()
	local want = (QuestRouteDB and QuestRouteDB.skin) or "auto"
	local spec
	if want == "auto" then
		for _, name in ipairs(UI.SKIN_ORDER) do
			spec = tryBuild(name)
			if spec then break end
		end
	elseif want == "blizzard" then
		spec = buildBlizzard()
	elseif want ~= "clean" then
		spec = tryBuild(want)
	end
	return spec or buildClean()
end

-- Colour themes (everything but "native") tint Blizzard's frame.
-- bg window fill, border frame edge, cur wash behind the current step, bar accent (links, bars).
UI.THEMES = {
	native    = { bg = { 0.09, 0.09, 0.19, 0.94 }, border = { 1, 1, 1, 1 }, cur = { 1, 0.82, 0, 0.30 }, bar = { 1, 0.82, 0, 1 } },
	blue      = { bg = { 0.04, 0.06, 0.10, 0.85 }, border = { 0.30, 0.55, 0.90, 0.90 }, cur = { 0.15, 0.45, 0.90, 0.30 }, bar = { 0.35, 0.65, 1.00, 1 } },
	dark      = { bg = { 0.02, 0.02, 0.02, 0.88 }, border = { 0.35, 0.35, 0.35, 0.90 }, cur = { 1.00, 1.00, 1.00, 0.10 }, bar = { 1.00, 0.82, 0.00, 1 } },
	horde     = { bg = { 0.10, 0.03, 0.02, 0.88 }, border = { 0.75, 0.20, 0.10, 0.90 }, cur = { 0.80, 0.20, 0.10, 0.30 }, bar = { 1.00, 0.40, 0.20, 1 } },
	parchment = { bg = { 0.24, 0.18, 0.10, 0.92 }, border = { 0.70, 0.55, 0.30, 0.90 }, cur = { 1.00, 0.85, 0.40, 0.22 }, bar = { 1.00, 0.82, 0.00, 1 } },
}

-- Class colour via C_ClassColor, then RAID_CLASS_COLORS. Unknown or Forever-new classes
-- (Traveler, Adventurer, ...) fall back gracefully if the client doesn't have a colour yet.
function UI.ClassRGB()
	local file
	if UnitClass then
		local ok, _, f = pcall(UnitClass, "player")
		if ok then file = f end
	end
	local c
	if file and C_ClassColor and C_ClassColor.GetClassColor then
		local ok, r = pcall(C_ClassColor.GetClassColor, file)
		if ok then c = r end
	end
	if not c and file and RAID_CLASS_COLORS then c = RAID_CLASS_COLORS[file] end
	if not c then return nil end
	local r, g, b = c.r, c.g, c.b
	if (not r) and c.GetRGB then
		local ok, r2, g2, b2 = pcall(c.GetRGB, c)
		if ok then r, g, b = r2, g2, b2 end
	end
	if type(r) ~= "number" then return nil end
	return r, g, b
end

function UI.ClassTheme()
	local r, g, b = UI.ClassRGB()
	if not r then return UI.THEMES.blue end
	return {
		bg     = { r * 0.12, g * 0.12, b * 0.12, 0.90 },
		border = { r, g, b, 0.92 },
		cur    = { r, g, b, 0.28 },
		bar    = { r, g, b, 1 },
	}
end

local activeSpec, nativeActive, appliedSig

local function themeName()
	local name = (QuestRouteDB and QuestRouteDB.theme) or "native"
	if name == "navy" then name = "native" end -- the 1.9.0 theme name; it is native now
	return name
end

local function nativeColors()
	local s = nativeActive or nativeSpec()
	local a = s.accent
	return { bg = s.bg, border = s.border, cur = { a[1], a[2], a[3], 0.30 }, bar = { a[1], a[2], a[3], 1 } }
end

-- bg / border / cur / bar for the current theme. For "native" these come from the active skin.
function UI.ThemeColors()
	local name = themeName()
	if name == "class" then return UI.ClassTheme() end
	if name == "native" then return nativeColors() end
	return UI.THEMES[name] or nativeColors()
end

-- The spec the window is drawn with: the skin for "native", Blizzard's frame tinted by the theme
-- for every other theme.
function UI.ResolveSkin()
	if themeName() == "native" then return nativeSpec() end
	local spec = buildBlizzard()
	local t = UI.ThemeColors()
	spec.bg, spec.border = t.bg, t.border
	spec.accent = { t.bar[1], t.bar[2], t.bar[3] }
	spec.rowTexture = nil
	spec.divider = { t.border[1], t.border[2], t.border[3], 0.5 }
	return spec
end

function UI.ActiveSkin()
	return (activeSpec or UI.ResolveSkin()).name
end

local function byte(c)
	c = tonumber(c) or 0
	if c < 0 then c = 0 elseif c > 1 then c = 1 end
	return math.floor(c * 255 + 0.5)
end

-- 6-digit hex (no pipes) for a theme colour: "bar", "hi", "dim", "bg".
function UI.ThemeHex(which)
	local th = UI.ThemeColors()
	local c = (th and th[which or "bar"]) or { 0.4, 0.7, 1 }
	return string.format("%02x%02x%02x", byte(c[1]), byte(c[2]), byte(c[3]))
end

local function spec() return activeSpec or UI.ResolveSkin() end
local function isClean() return spec().clean == true end
UI.IsClean = isClean
-- Ink for the "Muted" font: near-white on the Blizzard frame, a quieter grey on the clean skin.
local function mutedInk() return isClean() and CLEAN.sub or PAL.text2 end
local function edge()
	local i = spec().backdrop and spec().backdrop.insets
	return (i and tonumber(i.left)) or 1
end

local function skinSig(s)
	local b = s.backdrop or {}
	return table.concat({ s.name, tostring(b.bgFile), tostring(b.edgeFile), tostring(b.edgeSize), tostring(s.bar), tostring(s.font),
		table.concat(s.bg, ","), table.concat(s.border, ",") }, "|")
end

---------------------------------------------------------------------------
-- Fonts
---------------------------------------------------------------------------
-- Our own font objects (so the font-size option doesn't touch Blizzard's). They start from
-- Blizzard's font objects, so the player's chosen UI font is picked up, and take the skin's font
-- (ElvUI / Tukui) when it is readable.
local fonts = {}
local sizes = { name = 12, small = 10 }
local function fontObj(name, base)
	if fonts[name] == nil then
		fonts[name] = false
		if CreateFont then
			local f = CreateFont("QuestRouteFont" .. name)
			if f and base and f.SetFontObject then pcall(f.SetFontObject, f, base) end
			fonts[name] = f or false
		end
	end
	return fonts[name] or nil
end

-- A font that is fine for small body text: not decorative or runic.
local function readableFont(path)
	if type(path) ~= "string" or path == "" then return false end
	local p = path:lower()
	if p:find("morpheus", 1, true) or p:find("runic", 1, true) or p:find("skurri", 1, true) or p:find("rune", 1, true) then return false end
	return true
end
UI._readableFont = readableFont

local function pickFont(basePath, skinFont)
	if readableFont(skinFont) then return skinFont end
	if readableFont(basePath) then return basePath end
	local std = rawget(_G, "STANDARD_TEXT_FONT")
	if readableFont(std) then return std end
	return basePath
end
UI._pickFont = pickFont

function UI.ApplyFonts()
	local s = spec()
	local off = fontSize() - 10
	-- name, Blizzard base font object, fallback size, ink override
	local list = {
		{ "Head",  GameFontNormal,         12, s.head },
		{ "Name",  GameFontHighlight,      12, nil },
		{ "Small", GameFontHighlightSmall, 10, nil },
		{ "Muted", GameFontDisableSmall,   10, nil },
		{ "Link",  GameFontNormalSmall,    10, s.head },
		{ "Lvl",   GameFontHighlight,      12, nil },
	}
	for _, spec_ in ipairs(list) do
		local name, base, baseSize, ink = spec_[1], spec_[2], spec_[3], spec_[4]
		local f = fontObj(name, base)
		if f then
			if base and f.SetFontObject then pcall(f.SetFontObject, f, base) end
			local path, size, flags
			if base and base.GetFont then path, size, flags = base:GetFont() end
			size = clamp((tonumber(size) or baseSize) + off, 8, 24)
			if name == "Name" then sizes.name = size end
			if name == "Small" then sizes.small = size end
			local use = pickFont(path, s.font)
			flags = flags or ""
			if QuestRouteDB and QuestRouteDB.textOutline then
				if not string.upper(flags):find("OUTLINE", 1, true) then
					flags = (flags ~= "" and (flags .. ", OUTLINE")) or "OUTLINE"
				end
			end
			if use and f.SetFont then pcall(f.SetFont, f, use, size, flags) end
			-- Muted used to inherit GameFontDisableSmall's 0.5 grey; paint it near-white
			-- (a quieter grey on the clean skin, which also greys the level readout).
			if name == "Muted" then ink = mutedInk() end
			if name == "Lvl" and isClean() then ink = CLEAN.sub end
			if ink then ns.Compat.SetTextColor(f, ink[1], ink[2], ink[3], 1) end
			if ns.Compat.SetShadowColor then ns.Compat.SetShadowColor(f, 0, 0, 0, 1) end
			if f.SetShadowOffset then pcall(f.SetShadowOffset, f, 1, -1) end
		end
	end
	if UI._reuseFonts then UI._reuseFonts() end
end

local function flagList(flags)
	local out, seen = {}, {}
	for part in (tostring(flags or "") .. ","):gmatch("%s*([^,]+)%s*,") do
		if part ~= "" then
			local key = string.upper(part)
			if not seen[key] then seen[key] = true; out[#out + 1] = part end
		end
	end
	return out
end
local function withOutline(flags, on)
	local parts = {}
	for _, p_ in ipairs(flagList(flags)) do
		if string.upper(p_) ~= "OUTLINE" then parts[#parts + 1] = p_ end
	end
	if on then parts[#parts + 1] = "OUTLINE" end
	return table.concat(parts, ", ")
end

local function applyTextStyle(fs)
	if not fs then return end
	if ns.Compat and ns.Compat.SetShadowColor then ns.Compat.SetShadowColor(fs, 0, 0, 0, 1) end
	if ns.Compat and ns.Compat.SetShadowOffset then ns.Compat.SetShadowOffset(fs, 1, -1)
	elseif fs.SetShadowOffset then pcall(fs.SetShadowOffset, fs, 1, -1) end
	if fs.GetFont and fs.SetFont then
		local path, size, flags = fs:GetFont()
		local want = QuestRouteDB and QuestRouteDB.textOutline and true or false
		pcall(fs.SetFont, fs, path or "Fonts\\FRIZQT__.TTF", size or fontSize(), withOutline(flags, want))
	end
end
UI.ApplyTextStyle = applyTextStyle

local fontUsers = setmetatable({}, { __mode = "k" }) -- font string -> font name
local function useFont(fs, name)
	fontUsers[fs] = name
	local f = fontObj(name)
	if f and fs.SetFontObject then fs:SetFontObject(f) end
	applyTextStyle(fs)
	-- Re-assert muted ink on the string (some clients ignore font-object colour).
	if name == "Muted" then local c = mutedInk(); ns.Compat.SetTextColor(fs, c[1], c[2], c[3], 1) end
end

-- applyTextStyle gives each string its own SetFont, which cuts it off from the font object:
-- a new size or font has to be set on every string again.
function UI._reuseFonts()
	for fs, name in pairs(fontUsers) do useFont(fs, name) end
end

-- Tallest footer: 56 px at normal sizes, five lines of text with a larger font.
local function footerMax()
	local sm = sizes.small
	return sm <= 11 and 56 or 5 * math.ceil(sm * 1.25) + 8
end

local function metrics() return sizes.small + 2, sizes.name + 3 end -- line height, title height

-- Height of a one-line row or label: as designed, taller when the font is larger.
local function rowH(base) return math.max(base, math.ceil(sizes.small * 1.25) + 3) end

function UI.IsMinimized()
	if QuestRouteCharDB and QuestRouteCharDB.minimized ~= nil then
		return QuestRouteCharDB.minimized and true or false
	end
	return QuestRouteDB and QuestRouteDB.minimized == true or false
end

-- Top of the scroll area: zone line + step line + XP bar, inside the frame's edge.
-- Minimized: just the zone + level row.
local function headH()
	if UI.IsMinimized() then return edge() + sizes.name + 10 end
	return edge() + sizes.name + sizes.small + 24
end

local frameFooterHeight
local function footerH()
	if frameFooterHeight and frameFooterHeight > 0 then return frameFooterHeight end
	return (QuestRouteDB and QuestRouteDB.xpInfo ~= false) and 30 or 20
end

local rows, minis, heads = {}, {}, {}
local objHeads, objRows = {}, {}
local foldedObj = {} -- session: collapsed zones / the whole section in the objectives list
local foldedZones = {} -- session: collapsed zone headers in the NEXT list
local frame, scrollOffset, lastCurrentKey = nil, 0, nil
local applyingSize = false
local expandedNext = false -- "+ n steps..." state (session only)
local toolsShown = false
local lastSkinCheck = 0

-- Built-in atlases (all referenced by Forever 1.60.1.70862's own UI code).
UI.ICONS = {
	ACCEPT = "QuestNormal",
	DO = "Quest-In-Progress-Icon-yellow",
	TURNIN = "UI-QuestPoi-QuestBangTurnIn",
	CHECK = "ui-questtracker-tracker-check",
}
UI.VERB = { ACCEPT = "Accept", DO = "Complete", TURNIN = "Turn in" }
UI.COLOR = { ACCEPT = "ffffd100", DO = "ffffffff", TURNIN = "ff33ff66" }
local DOT = { ACCEPT = PAL.gold, DO = PAL.white, TURNIN = PAL.green }

local CUSTOM_ICONS = {
	ACCEPT = "Interface\\AddOns\\QuestRoute\\Textures\\icon_accept",
	TURNIN = "Interface\\AddOns\\QuestRoute\\Textures\\icon_turnin",
	DO     = "Interface\\AddOns\\QuestRoute\\Textures\\icon_objective",
	TRAVEL = "Interface\\AddOns\\QuestRoute\\Textures\\icon_travel",
	FLIGHT = "Interface\\AddOns\\QuestRoute\\Textures\\icon_travel",
	HEARTH = "Interface\\AddOns\\QuestRoute\\Textures\\icon_hearth",
	CHECK  = "Interface\\AddOns\\QuestRoute\\Textures\\arrive",
}

function UI.SetIcon(tex, kind)
	local custom = CUSTOM_ICONS[kind]
	if custom and tex.SetTexture and pcall(tex.SetTexture, tex, custom) then return end
	local atlas = UI.ICONS[kind] or UI.ICONS.DO
	local ok = tex.SetAtlas and pcall(tex.SetAtlas, tex, atlas, false)
	if not ok then
		-- fallback: plain textures that exist on every client
		if kind == "CHECK" then tex:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
		else tex:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon") end
	end
end

local function fmtDist(d, approx)
	if not d then return "" end
	if ns.Route and d >= ns.Route.OTHER_CONTINENT then return "other continent" end
	local s
	if d >= 1000 then s = string.format("%.1fk yd", d / 1000) else s = string.format("%d yd", math.floor(d + 0.5)) end
	return approx and ("~" .. s) or s
end
UI.FormatDist = fmtDist

local function charDB()
	QuestRouteCharDB = QuestRouteCharDB or {}
	return QuestRouteCharDB
end

function UI.GetSavedSize()
	local c = charDB()
	local w = tonumber(c.width) or DEFAULT_W
	local h = tonumber(c.height) or DEFAULT_H
	return clamp(math.floor(w + 0.5), MIN_W, MAX_W), clamp(math.floor(h + 0.5), MIN_H, MAX_H)
end

local savePosition

local function saveSize()
	if not frame or applyingSize or (QuestRouteDB and QuestRouteDB.collapsed) then return end
	local w = frame.GetWidth and frame:GetWidth()
	local h = frame.GetHeight and frame:GetHeight()
	if type(w) ~= "number" or type(h) ~= "number" then return end
	local c = charDB()
	c.width = clamp(math.floor(w + 0.5), MIN_W, MAX_W)
	c.height = clamp(math.floor(h + 0.5), MIN_H, MAX_H)
end

local function frameWidth()
	if frame and frame.GetWidth then
		local w = frame:GetWidth()
		if type(w) == "number" and w >= MIN_W then return w end
	end
	return (select(1, UI.GetSavedSize()))
end
local function contentWidth() return math.max(40, frameWidth() - 2 * edge() - SCROLL_GUTTER) end

local pendingLayout = false

local function inLockdown()
	return InCombatLockdown and InCombatLockdown() and true or false
end

local function notePendingLayout()
	pendingLayout = true
end

function UI.HasPendingLayout()
	return pendingLayout and true or false
end

-- Edges and offsets are in UIParent coordinate space (GetLeft/GetTop/GetRight
-- multiplied by frame:GetEffectiveScale() / UIParent:GetEffectiveScale()).
local function uiScaleOf(f)
	if not (f and f.GetEffectiveScale) then return 1 end
	local ok, s = pcall(f.GetEffectiveScale, f)
	if ok and type(s) == "number" and s > 0 then return s end
	return 1
end

local function toParentSpace(f, v)
	if type(v) ~= "number" then return nil end
	return v * uiScaleOf(f) / uiScaleOf(UIParent)
end

local function parentSize()
	if not UIParent then return 0, 0 end
	local w, h
	if UIParent.GetWidth then
		local ok, v = pcall(UIParent.GetWidth, UIParent)
		if ok then w = tonumber(v) end
	end
	if UIParent.GetHeight then
		local ok, v = pcall(UIParent.GetHeight, UIParent)
		if ok then h = tonumber(v) end
	end
	if (not w or w <= 0) and UIParent.GetRight then
		local ok, v = pcall(UIParent.GetRight, UIParent)
		if ok then w = tonumber(v) end
	end
	if (not h or h <= 0) and UIParent.GetTop then
		local ok, v = pcall(UIParent.GetTop, UIParent)
		if ok then h = tonumber(v) end
	end
	return w or 0, h or 0
end

local function frameSizeUI()
	if not frame then return 0, 0 end
	local w, h = 0, 0
	if frame.GetWidth then
		local ok, v = pcall(frame.GetWidth, frame)
		if ok then w = tonumber(v) or 0 end
	end
	if frame.GetHeight then
		local ok, v = pcall(frame.GetHeight, frame)
		if ok then h = tonumber(v) or 0 end
	end
	local k = uiScaleOf(frame) / uiScaleOf(UIParent)
	return w * k, h * k
end

local function anchorOnRect(l, b, r, t, name)
	name = (type(name) == "string" and name) or "CENTER"
	local x, y
	if name:find("LEFT", 1, true) then x = l
	elseif name:find("RIGHT", 1, true) then x = r
	else x = (l + r) / 2 end
	if name:find("TOP", 1, true) then y = t
	elseif name:find("BOTTOM", 1, true) then y = b
	else y = (b + t) / 2 end
	return x, y
end

-- Screen edges of the guide from a SetPoint on UIParent (fallback when GetLeft is nil).
local function edgesFromPoint(point, relPoint, x, y, fw, fh, sw, sh)
	if type(point) ~= "string" or not fw or not fh or fw <= 0 or fh <= 0 then return end
	if not sw or not sh or sw <= 0 or sh <= 0 then return end
	x, y = tonumber(x) or 0, tonumber(y) or 0
	local rx, ry = anchorOnRect(0, 0, sw, sh, relPoint or point)
	local fx, fy = anchorOnRect(0, 0, fw, fh, point)
	local left, bottom = rx + x - fx, ry + y - fy
	return left, left + fw, bottom + fh, bottom
end

local function readFrameEdges()
	if not frame then return end
	local left = frame.GetLeft and toParentSpace(frame, frame:GetLeft())
	local right = frame.GetRight and toParentSpace(frame, frame:GetRight())
	local top = frame.GetTop and toParentSpace(frame, frame:GetTop())
	local bottom = frame.GetBottom and toParentSpace(frame, frame:GetBottom())
	local fw, fh = frameSizeUI()
	if left and not right and fw > 0 then right = left + fw end
	if right and not left and fw > 0 then left = right - fw end
	if top and not bottom and fh > 0 then bottom = top - fh end
	if bottom and not top and fh > 0 then top = bottom + fh end
	if (not top) or (not left and not right) then
		local point, relPoint, x, y
		if frame.GetPoint then
			local ok, a, b, c, d, e = pcall(frame.GetPoint, frame, 1)
			if ok and type(a) == "string" then
				if type(c) == "string" then
					point, relPoint, x, y = a, c, d, e
				elseif type(b) == "string" then
					point, relPoint, x, y = a, b, c, d
				else
					point, relPoint, x, y = a, a, b, c
				end
			end
		end
		if not point and QuestRouteDB and QuestRouteDB.pos and QuestRouteDB.pos.point then
			local p = QuestRouteDB.pos
			point, relPoint, x, y = p.point, p.relPoint or p.point, p.x, p.y
		end
		if point then
			local sw, sh = parentSize()
			if fw <= 0 or fh <= 0 then
				fw, fh = UI.GetSavedSize()
				local k = uiScaleOf(frame) / uiScaleOf(UIParent)
				fw, fh = fw * k, fh * k
			end
			left, right, top, bottom = edgesFromPoint(point, relPoint, x, y, fw, fh, sw, sh)
		end
	end
	return left, right, top, bottom
end

-- Re-anchor the guide to TOPLEFT or TOPRIGHT (right half of the screen) on
-- UIParent, keeping the current top and left/right edges. Then SetHeight
-- shrinks or grows the bottom instead of moving the header.
local function pinTop(save)
	if not frame then return end
	if inLockdown() then notePendingLayout(); return end
	local left, right, top = readFrameEdges()
	if type(top) ~= "number" then return end
	local fw = frameSizeUI()
	if (not fw or fw <= 0) and left and right then fw = right - left end
	if type(fw) ~= "number" or fw <= 0 then
		fw = select(1, UI.GetSavedSize())
	end
	if (not right) and left then right = left + fw end
	if (not left) and right then left = right - fw end
	if not left and not right then return end
	local sw, sh = parentSize()
	local mid = (left + right) / 2
	local useRight = (sw > 0 and mid >= sw / 2)
	if sh and sh > 0 then
		if top > sh then top = sh end
		if top < 0 then top = 0 end
	end
	if sw and sw > 0 and fw > 0 and fw <= sw then
		if useRight then
			if right > sw then right = sw end
			if right - fw < 0 then right = fw end
		else
			if left < 0 then left = 0 end
			if left + fw > sw then left = sw - fw end
		end
	end
	local point, rel, x, y
	if useRight then
		point, rel, x, y = "TOPRIGHT", "BOTTOMLEFT", right, top
	else
		point, rel, x, y = "TOPLEFT", "BOTTOMLEFT", left, top
	end
	frame:ClearAllPoints()
	frame:SetPoint(point, UIParent, rel, x, y)
	if save ~= false then
		QuestRouteDB = QuestRouteDB or {}
		QuestRouteDB.pos = { point = point, relPoint = rel, x = x, y = y }
	end
	return point, rel, x, y
end

function savePosition()
	if not frame then return end
	pinTop(true)
end

-- In combat, skip Show/Hide/SetSize/SetPoint (and similar) on the guide window
-- and its children. Text/colour/texture updates are still allowed. The deferred
-- layout is applied on PLAYER_REGEN_ENABLED.
function UI.FlushPendingLayout()
	if inLockdown() then return end
	if not pendingLayout then return end
	if not frame then pendingLayout = false; return end
	local show
	if UI.GuideOpen then
		show = UI.GuideOpen() and true or false
	else
		show = frame:IsShown() and true or false
	end
	frame:SetShown(show)
	UI.ApplySize()
	UI.Refresh(true)
	if UI.SyncCompanions then UI.SyncCompanions(show) end
	if ns.Item and ns.Item.Update then pcall(ns.Item.Update) end
	if ns.Objectives and ns.Objectives.Apply then pcall(ns.Objectives.Apply) end
	pendingLayout = false
end

local function layoutChrome()
	if not frame then return end
	if inLockdown() then notePendingLayout(); return end
	local w = frameWidth()
	local e = edge()
	local fh = footerH()
	local hh = headH()
	local top = e + 4
	local x0 = e + PADX
	if frame.title and frame.prevB then
		frame.title:ClearAllPoints()
		frame.title:SetPoint("TOPLEFT", x0, -top)
		frame.title:SetPoint("RIGHT", frame.prevB, "LEFT", -6, 0)
		frame.title:SetJustifyH("LEFT")
		if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end
	end
	if frame.stepText then
		frame.stepText:ClearAllPoints()
		frame.stepText:SetPoint("TOPLEFT", x0, -(top + sizes.name + 3))
		frame.stepText:SetPoint("RIGHT", frame, "RIGHT", -(x0 + 74), 0)
		frame.stepText:SetJustifyH("LEFT")
		if frame.stepText.SetWordWrap then frame.stepText:SetWordWrap(false) end
	end
	local mini = UI.IsMinimized()
	if frame.minBtn then
		frame.minBtn:ClearAllPoints()
		frame.minBtn:SetPoint("TOPRIGHT", -x0, -(top - 1))
		frame.minBtn:SetShown(true)
	end
	local rightAnchor = (frame.minBtn and "minBtn") or nil
	if frame.lvl then
		frame.lvl:ClearAllPoints()
		if frame.minBtn then
			frame.lvl:SetPoint("TOPRIGHT", frame.minBtn, "TOPLEFT", -4, -1)
		else
			frame.lvl:SetPoint("TOPRIGHT", -x0, -top)
		end
		frame.lvlSub:ClearAllPoints()
		if frame.minBtn then
			frame.lvlSub:SetPoint("TOPRIGHT", frame.minBtn, "TOPLEFT", -4, -(sizes.name + 2))
		else
			frame.lvlSub:SetPoint("TOPRIGHT", -x0, -(top + sizes.name + 3))
		end
		frame.lvl:SetShown((not toolsShown) and (not mini or true))
		-- Minimized: keep zone + level; hide the step/eta subline.
		if frame.lvlSub then frame.lvlSub:SetShown((not toolsShown) and not mini) end
	end
	if frame.close then
		frame.close:ClearAllPoints()
		if frame.minBtn then
			frame.close:SetPoint("RIGHT", frame.minBtn, "LEFT", -2, 0)
		else
			frame.close:SetPoint("TOPRIGHT", -x0, -(top - 1))
		end
	end
	if frame.title and mini then
		-- Leave room on the right for Level + the min button.
		frame.title:ClearAllPoints()
		frame.title:SetPoint("TOPLEFT", x0, -top)
		if frame.lvl then
			frame.title:SetPoint("RIGHT", frame.lvl, "LEFT", -8, 0)
		elseif frame.minBtn then
			frame.title:SetPoint("RIGHT", frame.minBtn, "LEFT", -8, 0)
		end
		frame.title:SetJustifyH("LEFT")
		if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end
	end
	if frame.stepText then frame.stepText:SetShown(not mini) end
	for _, bar in ipairs({ frame.xpPlan, frame.xpBar, frame.xpTrack }) do
		if bar and mini then bar:SetShown(false) end
	end
	if frame.hdiv then frame.hdiv:SetShown(not mini) end
	if frame.scroll then frame.scroll:SetShown(not mini) end
	if frame.sep then frame.sep:SetShown(not mini) end
	if frame.nearby then frame.nearby:SetShown(not mini) end
	if frame.sb and mini then frame.sb:Hide() end
	if frame.grip then frame.grip:SetShown(not mini and not (QuestRouteDB and QuestRouteDB.locked)) end
	if frame.footer and mini then frame.footer:SetShown(false) end
	for _, bar in ipairs({ frame.xpPlan, frame.xpBar }) do
		if bar then
			bar:ClearAllPoints()
			local clean = isClean()
			bar:SetPoint("TOPLEFT", frame, "TOPLEFT", x0, -(hh - (clean and 10 or 11)))
			bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -x0, -(hh - (clean and 10 or 11)))
			bar:SetHeight(clean and 3 or 6)
		end
	end
	if frame.hdiv then
		frame.hdiv:ClearAllPoints()
		frame.hdiv:SetPoint("TOPLEFT", frame, "TOPLEFT", e + 2, -(hh - 1))
		frame.hdiv:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(e + 2), -(hh - 1))
		frame.hdiv:SetHeight(1)
	end
	if frame.scroll then
		frame.scroll:ClearAllPoints()
		frame.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", e, -hh)
		frame.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -e, e + fh + 1)
	end
	if frame.sep then
		frame.sep:ClearAllPoints()
		frame.sep:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", e + 2, e + fh)
		frame.sep:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(e + 2), e + fh)
		frame.sep:SetHeight(1)
	end
	if frame.nearby then
		frame.nearby:ClearAllPoints()
		frame.nearby:SetPoint("BOTTOMRIGHT", -(e + 18), e + (isClean() and 4 or 3))
		if frame.nearby.styleOutline then frame.nearby.styleOutline() end
	end
	if frame.grip then
		frame.grip:ClearAllPoints()
		frame.grip:SetPoint("BOTTOMRIGHT", -e, e)
	end
	if frame.footer then
		frame.footer:ClearAllPoints()
		frame.footer:SetPoint("BOTTOMLEFT", x0, e + 4)
		if frame.nearby then
			frame.footer:SetPoint("RIGHT", frame.nearby, "LEFT", -6, 0)
		else
			frame.footer:SetPoint("RIGHT", frame, "RIGHT", -20, 0)
		end
		if frame.footer.SetWidth then frame.footer:SetWidth(math.max(40, w - 100)) end
		if frame.footer.SetWordWrap then frame.footer:SetWordWrap(true) end
	end
	if frame.content then
		frame.content:SetWidth(contentWidth())
	end
end

function UI.ApplySize()
	if not frame then return end
	if inLockdown() then notePendingLayout(); return end
	local w, h = UI.GetSavedSize()
	if UI.IsMinimized() then
		h = headH() + edge() + 2
	elseif QuestRouteDB and QuestRouteDB.collapsed then
		h = headH() + footerH() + 2 * edge() + 10
	end
	-- Pin the top edge first so shrinking/growing does not move the header.
	pinTop(true)
	applyingSize = true
	frame:SetSize(w, h)
	applyingSize = false
	layoutChrome()
end

function UI.ApplyPosition()
	if not frame then return end
	if inLockdown() then notePendingLayout(); return end
	frame:ClearAllPoints()
	local p = QuestRouteDB and QuestRouteDB.pos
	if p and p.point then
		frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
	else
		-- Legacy default (mid-right). pinTop migrates it to a top-based anchor
		-- at the same visible position so a later minimize does not sink the header.
		frame:SetPoint("RIGHT", UIParent, "RIGHT", -260, 80)
	end
	frame:SetScale(QuestRouteDB and QuestRouteDB.scale or 1)
	pinTop(true)
end

function UI.ResetSize()
	local c = charDB()
	c.width, c.height = nil, nil
	UI.Create()
	UI.ApplySize()
	UI.Refresh(true)
end

-- Flat text buttons (no template): a gold label that brightens under the mouse.
local function tipOn(b, tip)
	if not tip then return end
	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tip); GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)
end
local function makeText(parent, text, w, h, tip, onClick, fontName)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	useFont(b.label, fontName or "Link")
	b.label:SetPoint("CENTER")
	b.label:SetText(text)
	b:SetScript("OnClick", onClick)
	b:HookScript("OnEnter", function(self) self.label:SetAlpha(1) end)
	b:HookScript("OnLeave", function(self) self.label:SetAlpha(0.75) end)
	b.label:SetAlpha(0.75)
	tipOn(b, tip)
	return b
end

-- A Blizzard-style status bar: StatusBar widget, the skin's bar texture, dark track behind.
local function makeBar(parent, r, g, b, a)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)
	bar.bg = bar:CreateTexture(nil, "BACKGROUND")
	bar.bg:SetAllPoints()
	ns.Compat.SetColorTexture(bar.bg, 0, 0, 0, 0.55)
	bar:SetStatusBarTexture(spec().bar or BLIZZ_BAR)
	if bar.SetStatusBarColor then bar:SetStatusBarColor(r, g, b, a or 1) end
	return bar
end
local function skinBar(bar)
	if not bar then return end
	if bar.SetStatusBarTexture then bar:SetStatusBarTexture(spec().bar or BLIZZ_BAR) end
end

local function scrollBy(delta)
	if not frame or not frame.scroll then return end
	local cur = 0
	if frame.scroll.GetVerticalScroll then
		local ok, v = pcall(frame.scroll.GetVerticalScroll, frame.scroll)
		if ok and type(v) == "number" then cur = v end
	end
	local range = 0
	if frame.scroll.GetVerticalScrollRange then
		local ok, v = pcall(frame.scroll.GetVerticalScrollRange, frame.scroll)
		if ok and type(v) == "number" then range = v end
	end
	if range <= 0 and frame.content and frame.scroll.GetHeight then
		local ch = frame.content.GetHeight and frame.content:GetHeight()
		local sh = frame.scroll:GetHeight()
		if type(ch) == "number" and type(sh) == "number" then range = math.max(0, ch - sh) end
	end
	local dest = cur - delta * 28
	if dest < 0 then dest = 0 end
	if dest > range then dest = range end
	if frame.scroll.SetVerticalScroll then frame.scroll:SetVerticalScroll(dest) end
	scrollOffset = dest
	if UI.UpdateScrollBar then UI.UpdateScrollBar() end
end

-- Mouse wheel scrolls; Ctrl + wheel scales the whole window (unless locked).
local function onWheel(_, delta)
	if IsControlKeyDown and IsControlKeyDown() then
		if frame and QuestRouteDB and not QuestRouteDB.locked and type(delta) == "number" then
			local s = clamp(math.floor(((QuestRouteDB.scale or 1) + (delta > 0 and 0.05 or -0.05)) * 100 + 0.5) / 100, 0.5, 2)
			QuestRouteDB.scale = s
			frame:SetScale(s)
			savePosition()
		end
		return
	end
	scrollBy(delta)
end

function UI.UpdateScrollBar()
	if inLockdown() then return end
	if not (frame and frame.sb and frame.scroll and frame.content) then return end
	local sh = frame.scroll.GetHeight and frame.scroll:GetHeight()
	local ch = frame.content.GetHeight and frame.content:GetHeight()
	if UI.IsMinimized() or type(sh) ~= "number" or type(ch) ~= "number" or ch <= sh + 1 then
		frame.sb:Hide()
		return
	end
	frame.sb:Show()
	local range = ch - sh
	local cur = 0
	if frame.scroll.GetVerticalScroll then
		local ok, v = pcall(frame.scroll.GetVerticalScroll, frame.scroll)
		if ok and type(v) == "number" then cur = v end
	end
	local thumbH = math.max(16, sh * (sh / ch))
	local track = math.max(1, sh - thumbH)
	local y = -math.floor((cur / range) * track + 0.5)
	if frame.sb.thumb then
		frame.sb.thumb:ClearAllPoints()
		frame.sb.thumb:SetHeight(thumbH)
		frame.sb.thumb:SetPoint("TOPLEFT", frame.sb, "TOPLEFT", 0, y)
	end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function rowOnEnter(self)
	local it = self.item
	if not it then return end
	local s = it.stop
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine((UI.VERB[s.stepType] or "") .. ": " .. (s.title or "?"), 1, 0.82, 0)
	for _, o in ipairs(s.objectives or {}) do
		if o.finished then GameTooltip:AddLine(o.text, 0.5, 0.5, 0.5) else GameTooltip:AddLine(o.text, 1, 1, 1) end
	end
	if s.zoneName then GameTooltip:AddLine(string.format("%s  %.1f, %.1f", s.zoneName, (s.x or 0) * 100, (s.y or 0) * 100), 0.6, 0.8, 1) end
	if it.pickup then
		if s.classQuest then GameTooltip:AddLine("Class quest", 0.55, 0.77, 1) end
		GameTooltip:AddLine("Suggested pick-up. Left-click: point the arrow at the quest giver. Shift-click: never suggest it again.", 0.6, 0.6, 0.6, true)
	elseif not it.history then
		GameTooltip:AddLine("Left-click: make this the current step.  Right-click: open in quest log.  Shift-click: skip.", 0.6, 0.6, 0.6, true)
	end
	GameTooltip:Show()
end

local function rowOnClick(self, button)
	local it = self.item
	if not it or it.history then return end
	local s = it.stop
	if it.pickup then
		if IsShiftKeyDown and IsShiftKeyDown() and ns.Steps and ns.Steps.SkipStep then
			ns.Steps.SkipStep(s)
		elseif ns.Arrow and ns.Arrow.SetManual and s.mapID and s.x and s.y then
			ns.Arrow.SetManual(s.mapID, s.x, s.y, "Accept " .. (s.title or "?"))
		end
		return
	end
	if IsShiftKeyDown and IsShiftKeyDown() and not it.unknown then
		ns.Steps.Select(s); ns.Steps.Skip(); return
	end
	if button == "RightButton" then
		if s.questID and s.questID > 0 and s.stepType ~= "ACCEPT" and QuestMapFrame_OpenToQuestDetails then
			pcall(QuestMapFrame_OpenToQuestDetails, s.questID)
		end
		return
	end
	if not it.unknown then
		ns.Steps.Select(s)
		if QuestRouteDB.track and s.stepType ~= "ACCEPT" then ns.SuperTrack(s.questID, true) end
	end
end

local function contentParent() return (frame and frame.content) or (frame and frame.list) or frame end

-- The current step is marked with Blizzard's quest-title highlight (native frame) or a flat
-- wash of the skin's accent colour (flat skins and colour themes).
-- The clean skin draws the current step as a soft card inset from the window edge, with no
-- accent stripe, a 3 px progress bar and an 18 px icon.
local function styleRow(r)
	local s = spec()
	local a = s.accent
	local clean = s.clean == true
	r.bg:ClearAllPoints()
	if clean then
		r.bg:SetPoint("TOPLEFT", 4, 0); r.bg:SetPoint("BOTTOMRIGHT", -4, 0)
	else
		r.bg:SetAllPoints()
	end
	if r.icon then r.icon:SetSize(clean and 18 or 20, clean and 18 or 20) end
	if r.pbar then
		r.pbar:SetHeight(clean and 3 or 5)
		if r.pbar.bg then
			local t = clean and CLEAN.track or { 0, 0, 0, 0.55 }
			ns.Compat.SetColorTexture(r.pbar.bg, t[1], t[2], t[3], t[4])
		end
	end
	if r.count then
		local c = clean and { 0.88, 0.88, 0.88 } or PAL.white
		ns.Compat.SetTextColor(r.count, c[1], c[2], c[3], 1)
	end
	if clean then
		if r.bg.SetBlendMode then r.bg:SetBlendMode("BLEND") end
		local c = CLEAN.card
		ns.Compat.SetColorTexture(r.bg, c[1], c[2], c[3], c[4])
		r.flat = false
	elseif s.rowTexture then
		r.bg:SetTexture(s.rowTexture)
		if r.bg.SetBlendMode then r.bg:SetBlendMode("ADD") end
		ns.Compat.SetVertexColor(r.bg, a[1], a[2], a[3], 0.55)
		r.flat = false
	else
		if r.bg.SetBlendMode then r.bg:SetBlendMode("BLEND") end
		ns.Compat.SetColorTexture(r.bg, a[1], a[2], a[3], 0.16)
		ns.Compat.SetColorTexture(r.bar, a[1], a[2], a[3], 1)
		r.flat = true
	end
end

-- A full row (NOW group): 20px icon, name, count, detail lines, thin progress bar.
local function getRow(i)
	if rows[i] then return rows[i] end
	local r = CreateFrame("Button", nil, contentParent())
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints()
	r.bar = r:CreateTexture(nil, "BORDER")
	r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
	r.bar:SetWidth(2)
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.06)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(20, 20)
	r.icon:SetPoint("TOPLEFT", PADX, -4)
	r.count = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	useFont(r.count, "Small")
	r.count:SetPoint("TOPRIGHT", -PADX, -6)
	r.count:SetJustifyH("RIGHT")
	r.title = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	useFont(r.title, "Name")
	r.title:SetPoint("TOPLEFT", PADX + 28, -5)
	r.title:SetPoint("RIGHT", r.count, "LEFT", -6, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.body = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	useFont(r.body, "Small")
	r.body:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -2)
	r.body:SetPoint("RIGHT", r, "RIGHT", -PADX, 0)
	r.body:SetJustifyH("LEFT")
	if r.body.SetJustifyV then r.body:SetJustifyV("TOP") end
	if r.body.SetWordWrap then r.body:SetWordWrap(true) end
	r.pbar = makeBar(r, PAL.gold[1], PAL.gold[2], PAL.gold[3])
	r.pbar:SetPoint("BOTTOMLEFT", PADX + 28, 4)
	r.pbar:SetPoint("BOTTOMRIGHT", -PADX, 4)
	r.pbar:SetHeight(5)
	styleRow(r)
	r:SetScript("OnEnter", rowOnEnter)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", rowOnClick)
	rows[i] = r
	return r
end

-- A compact line (NEXT / done): coloured dot, one line of text, distance at the right.
local function getMini(i)
	if minis[i] then return minis[i] end
	local m = CreateFrame("Button", nil, contentParent())
	m:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	m:SetHeight(MINI_H)
	local hl = m:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.06)
	m.dot = m:CreateTexture(nil, "ARTWORK")
	m.dot:SetSize(5, 5)
	m.dot:SetPoint("LEFT", PADX + 4, 0)
	m.check = m:CreateTexture(nil, "OVERLAY")
	m.check:SetSize(10, 10)
	m.check:SetPoint("LEFT", PADX + 2, 0)
	pcall(m.check.SetTexture, m.check, "Interface\\RaidFrame\\ReadyCheck-Ready")
	-- Clean skin: the step's quest icon in place of the dot.
	m.icon = m:CreateTexture(nil, "ARTWORK")
	m.icon:SetSize(13, 13)
	m.icon:SetPoint("LEFT", PADX + 2, 0)
	m.icon:Hide()
	m.right = m:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(m.right, "Muted")
	m.right:SetPoint("RIGHT", -PADX, 0)
	m.right:SetJustifyH("RIGHT")
	m.text = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	useFont(m.text, "Small")
	m.text:SetPoint("LEFT", PADX + 16, 0)
	m.text:SetPoint("RIGHT", m.right, "LEFT", -6, 0)
	m.text:SetJustifyH("LEFT")
	if m.text.SetWordWrap then m.text:SetWordWrap(false) end
	m:SetScript("OnEnter", rowOnEnter)
	m:SetScript("OnLeave", function() GameTooltip:Hide() end)
	m:SetScript("OnClick", rowOnClick)
	minis[i] = m
	return m
end

local function getHead(i)
	if heads[i] then return heads[i] end
	local h = CreateFrame("Button", nil, contentParent())
	if h.RegisterForClicks then pcall(h.RegisterForClicks, h, "LeftButtonUp") end
	if h.EnableMouse then h:EnableMouse(true) end
	h:SetHeight(16)
	local hl = h:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.06)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	useFont(h.text, "Link")
	h.text:SetPoint("LEFT", 10, 0)
	h.text:SetPoint("RIGHT", -10, 0)
	h.text:SetJustifyH("LEFT")
	if h.text.SetWordWrap then h.text:SetWordWrap(false) end
	h:SetScript("OnClick", function(self)
		if self.zoneKey then
			foldedZones[self.zoneKey] = not foldedZones[self.zoneKey]
			UI.Refresh(false, true)
		end
	end)
	heads[i] = h
	return h
end

-- Body lines: objective counts (done ones greyed), travel hint, location + source, XP/time.
local SOURCE_TAG = { learned = " |cff999999(learned)|r", forever = " |cff999999(Forever data)|r" }
-- Why a step waits at the bottom of the list.
local PARKED_TEXT = {
	gather = "|cffaaaaaagather separately|r", logfull = "|cffaaaaaaquest log full|r",
	hostile = "|cffff6666in an enemy city|r", away = "|cffaaaaaaother zone|r",
	low = "|cffaaaaaabelow your level|r", failed = "|cffff6666failed: abandon it to try again|r",
	far = "|cffaaaaaalong trip, little XP|r", noxp = "|cffaaaaaano XP (event / repeatable)|r",
}
local TAG_TEXT = { dungeon = "|cffff9933[Dungeon]|r", raid = "|cffff6633[Raid]|r", group = "|cffffcc33[Group]|r", elite = "|cffffcc33[Elite]|r" }

local function xpLine(s)
	if not (QuestRouteDB.xpInfo ~= false) then return nil end
	local parts = {}
	if s.xp then parts[#parts + 1] = "|cffc8a0ff+" .. ns.XP.Format(s.xp) .. " xp|r" end
	if s.secs and s.secs > 0 then parts[#parts + 1] = "|cffcccccc~" .. ns.XP.FormatTime(s.secs) .. "|r" end
	if s.xph then parts[#parts + 1] = "|c" .. PAL.HEX.muted .. "(" .. ns.XP.Format(s.xph / 1000) .. "k/h)|r" end
	if s.tag and TAG_TEXT[s.tag] then parts[#parts + 1] = TAG_TEXT[s.tag] end
	if s.lowValue then parts[#parts + 1] = "|cffff9933low value|r" end
	if s.parked and PARKED_TEXT[s.parked] then parts[#parts + 1] = PARKED_TEXT[s.parked] end
	if #parts == 0 then return nil end
	return table.concat(parts, "  ")
end

local function locationLine(s, player)
	local ink = isClean() and CLEAN.HEX.dim or "ff88bbff"
	local where = string.format("%s %.1f, %.1f", s.zoneName or "?", (s.x or 0) * 100, (s.y or 0) * 100)
	local d = ""
	if player and (player.wx or player.x) then d = "  " .. fmtDist(ns.Route.Dist(player, s)) end
	local extra = SOURCE_TAG[s.source or ""] or ""
	if s.areas and s.areas > 1 then extra = extra .. " |cff999999(" .. s.areas .. " areas)|r" end
	return "|c" .. ink .. where .. d .. "|r" .. extra .. (s.newContinent and " |cffff9933(other continent)|r" or "")
end

-- Clean skin: distance, XP and time on one quiet line ("28 yd  ·  +250 xp  ·  ~2m"). The
-- coordinates stay in the row's tooltip; tags (dungeon, elite, low value) keep their colour.
local function cleanMetaLine(s, player)
	local parts = {}
	if player and (player.wx or player.x) and ns.Route and ns.Route.Dist then
		local ok, d = pcall(ns.Route.Dist, player, s)
		if ok and type(d) == "number" then parts[#parts + 1] = fmtDist(d) end
	end
	if s.newContinent then parts[#parts + 1] = "other continent" end
	if QuestRouteDB.xpInfo ~= false and not QuestRouteDB.compact then
		if s.xp then parts[#parts + 1] = "+" .. ns.XP.Format(s.xp) .. " xp" end
		if s.secs and s.secs > 0 then parts[#parts + 1] = "~" .. ns.XP.FormatTime(s.secs) end
	end
	local line = (#parts > 0) and ("|c" .. CLEAN.HEX.dim .. table.concat(parts, "  \194\183  ") .. "|r") or ""
	local tags = {}
	if not QuestRouteDB.compact then
		if s.tag and TAG_TEXT[s.tag] then tags[#tags + 1] = TAG_TEXT[s.tag] end
		if s.lowValue then tags[#tags + 1] = "|cffff9933low value|r" end
		if s.parked and PARKED_TEXT[s.parked] then tags[#tags + 1] = PARKED_TEXT[s.parked] end
	end
	if #tags > 0 then line = line .. (line ~= "" and "  " or "") .. table.concat(tags, "  ") end
	return line ~= "" and line or nil
end

local function bodyLines(it, player)
	local s, lines = it.stop, {}
	if it.history then
		lines[1] = "|c" .. PAL.HEX.muted .. "" .. (it.how == "skipped" and "skipped" or "done") .. "|r"
		return lines
	end
	local compact = QuestRouteDB.compact
	-- Clean skin: no "- " bullets, open objectives in a soft grey, finished ones dimmer.
	local clean = isClean()
	local dash = clean and "" or "- "
	local hexOpen = clean and CLEAN.HEX.body or PAL.HEX.objective
	local hexDone = clean and CLEAN.HEX.dim or PAL.HEX.muted
	if s.stepType == "DO" then
		for _, o in ipairs(s.objectives or {}) do
			if o.text ~= "" then
				if o.finished then
					if not compact then lines[#lines + 1] = "|c" .. hexDone .. dash .. o.text .. "|r" end
				else
					lines[#lines + 1] = "|c" .. hexOpen .. dash .. o.text .. "|r"
					if compact then break end
				end
			end
		end
		if #lines == 0 then lines[1] = "|c" .. hexDone .. dash .. (s.objText or "In progress") .. "|r" end
	elseif s.stepType == "TURNIN" and not compact then
		lines[1] = "|cff33ff66" .. dash .. "Ready to turn in|r"
	end
	-- 1.14.0 legs: set-hearth tip at a town you will come back to; next-hub pick-up.
	if s.hearthTip then
		lines[#lines + 1] = "|c" .. PAL.HEX.objective .. "> Set your hearth here (you will be back)|r"
	end
	if s.nextHub then
		lines[#lines + 1] = "|c" .. PAL.HEX.muted .. "- Next quest hub in this zone|r"
	end
	if s.travel and (s.travel.text or s.travel.steps) then
		local hex = (UI.ThemeHex and UI.ThemeHex("bar")) or "66ddff"
		local function addTravel(text, secs)
			if not text or text == "" then return end
			local t = "> " .. text
			if secs then t = t .. " (~" .. ns.XP.FormatTime(secs) .. ")" end
			lines[#lines + 1] = "|cff" .. hex .. t .. "|r"
		end
		if s.travel.steps and #s.travel.steps > 0 then
			for _, step in ipairs(s.travel.steps) do
				addTravel(step.text, step.secs)
			end
		else
			addTravel(s.travel.text, s.travel.secs)
		end
	end
	if it.unknown then
		lines[#lines + 1] = "|cff999999" .. (s.header and (s.header .. ", ") or "") .. "location unknown" ..
			(s.distOnly and (" (" .. fmtDist(s.distOnly, true) .. ")") or "") .. "|r"
	elseif clean then
		local ml = cleanMetaLine(s, player)
		if ml then lines[#lines + 1] = ml end
		return lines
	elseif s.zoneName then
		lines[#lines + 1] = locationLine(s, player)
	end
	if not compact and not it.unknown then
		local xl = xpLine(s)
		if xl then lines[#lines + 1] = xl end
	end
	return lines
end
UI._bodyLines = bodyLines

local function measureTextHeight(fs, fallback)
	if fs and fs.GetStringHeight then
		local ok, h = pcall(fs.GetStringHeight, fs)
		if ok and type(h) == "number" and h > 0 then return h end
	end
	return fallback
end

-- Objective progress for the thin bar and the count: have/need over the open objectives.
-- Returns fraction (0..1) and a short count text ("3/8"), or nil when there is nothing to count.
local function progressOf(s)
	if s.stepType ~= "DO" then return nil end
	local objs = s.objectives or {}
	local have, need, nObj, nDone = 0, 0, 0, 0
	for _, o in ipairs(objs) do
		if o.text ~= "" then
			nObj = nObj + 1
			if o.finished then nDone = nDone + 1 end
			local n = tonumber(o.need)
			if n and n > 0 then
				need = need + n
				have = have + clamp(tonumber(o.have) or (o.finished and n) or 0, 0, n)
			end
		end
	end
	if nObj == 0 then return nil end
	local frac = need > 0 and (have / need) or (nDone / nObj)
	local text
	if nObj == 1 and need > 1 then text = string.format("%d/%d", have, need)
	elseif nObj > 1 then text = string.format("%d/%d", nDone, nObj) end
	return clamp(frac, 0, 1), text
end
UI._progressOf = progressOf

-- True when step b is at (almost) the same spot as step a: they join the NOW group.
local function sameSpot(a, b)
	if not (a and b and ns.Route and ns.Route.Dist) then return false end
	if a.newContinent or b.newContinent then return false end
	if not (a.mapID and a.mapID == b.mapID) then return false end
	local ok, d = pcall(ns.Route.Dist, a, b)
	return ok and type(d) == "number" and d <= SAME_SPOT_YD
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
-- Open/closed is remembered per character. Account-wide QuestRouteDB.shown is
-- kept in sync so the options checkbox and older saved vars keep working.
function UI.GuideOpen()
	if QuestRouteCharDB and QuestRouteCharDB.shown ~= nil then
		return QuestRouteCharDB.shown and true or false
	end
	if frame then return frame:IsShown() and true or false end
	return not QuestRouteDB or QuestRouteDB.shown ~= false
end

local function persistShown(show)
	show = show and true or false
	QuestRouteCharDB = QuestRouteCharDB or {}
	QuestRouteCharDB.shown = show
	if QuestRouteDB then QuestRouteDB.shown = show end
end

-- Hide or restore the arrow, pins, super-track and item button to match the window.
function UI.SyncCompanions(open)
	if ns.Arrow and ns.Arrow.Refresh then pcall(ns.Arrow.Refresh) end
	if ns.Pins then
		if open then
			pcall(ns.Pins.Refresh)
			pcall(ns.Pins.UpdateMinimap)
		elseif ns.Pins.Clear then
			pcall(ns.Pins.Clear)
		else
			pcall(ns.Pins.Refresh)
			pcall(ns.Pins.UpdateMinimap)
		end
	end
	if not open and ns.ClearOurSuperTrack then pcall(ns.ClearOurSuperTrack) end
	if ns.Item and ns.Item.Update then pcall(ns.Item.Update) end
end

function UI.SetShown(show)
	UI.Create()
	show = show and true or false
	persistShown(show)
	if inLockdown() then
		notePendingLayout()
		if ns.Objectives and ns.Objectives.Apply then pcall(ns.Objectives.Apply) end
		return
	end
	frame:SetShown(show)
	UI.SyncCompanions(show)
	if ns.Objectives and ns.Objectives.Apply then pcall(ns.Objectives.Apply) end
	if show then ns.RequestUpdate(0, true) end
end

-- The tools (previous / next / skip / options / collapse / hide) take the place of the level
-- readout while the mouse is over the window.
local function setTools(over)
	if inLockdown() then return end
	if UI.IsMinimized() then over = false end
	toolsShown = over and true or false
	if not frame then return end
	for _, b in ipairs(frame.tools or {}) do
		if b == frame.undoB then
			b:SetShown(toolsShown and ns.Steps and ns.Steps.NumSkipped and ns.Steps.NumSkipped() > 0)
		else
			b:SetShown(toolsShown)
		end
	end
	-- Keep Next tucked up against Skip when Undo is hidden, so there is no gap.
	if frame.nextB and frame.nextB.ClearAllPoints then
		frame.nextB:ClearAllPoints()
		local anchor = (frame.undoB and frame.undoB:IsShown()) and frame.undoB or frame.skip
		frame.nextB:SetPoint("RIGHT", anchor, "LEFT", -2, 0)
	end
	if frame.lvl then frame.lvl:SetShown(not toolsShown) end
	if frame.lvlSub then frame.lvlSub:SetShown((not toolsShown) and not UI.IsMinimized()) end
	if frame.minBtn then frame.minBtn:SetShown(true) end
end

function UI.Create()
	if frame then return frame end
	activeSpec = UI.ResolveSkin()
	nativeActive = nativeSpec()
	frame = CreateFrame("Frame", "QuestRouteFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	frame:SetSize(DEFAULT_W, DEFAULT_H)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:SetResizable(true)
	if frame.SetResizeBounds then
		frame:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
	else
		if frame.SetMinResize then frame:SetMinResize(MIN_W, MIN_H) end
		if frame.SetMaxResize then frame:SetMaxResize(MAX_W, MAX_H) end
	end
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) if not QuestRouteDB.locked then self:StartMoving() end end)
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition() end)
	frame:SetScript("OnSizeChanged", function(self, w, h)
		if inLockdown() then notePendingLayout(); return end
		if applyingSize or (QuestRouteDB and QuestRouteDB.collapsed) or UI.IsMinimized() then return end
		if type(w) == "number" and type(h) == "number" then
			local c = charDB()
			c.width = clamp(math.floor(w + 0.5), MIN_W, MAX_W)
			c.height = clamp(math.floor(h + 0.5), MIN_H, MAX_H)
			applyingSize = true
			self:SetSize(c.width, c.height)
			applyingSize = false
		else
			saveSize()
		end
		layoutChrome()
		UI.Refresh(false, true)
	end)
	UI.ApplyFonts()

	-- Header: zone (gold) + step line on the left, level on the right.
	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	useFont(frame.title, "Head")
	frame.title:SetPoint("TOPLEFT", 14, -10)
	frame.title:SetJustifyH("LEFT")
	if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end
	frame.title:SetText("QuestRoute")
	frame.stepText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.stepText, "Muted")
	frame.stepText:SetPoint("TOPLEFT", 14, -26)
	frame.lvl = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	useFont(frame.lvl, "Lvl")
	frame.lvl:SetPoint("TOPRIGHT", -14, -10)
	frame.lvl:SetJustifyH("RIGHT")
	frame.lvlSub = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.lvlSub, "Muted")
	frame.lvlSub:SetPoint("TOPRIGHT", -14, -26)
	frame.lvlSub:SetJustifyH("RIGHT")

	-- Minimize: always visible, just left of the right edge, next to the level text.
	frame.minBtn = makeText(frame, "-", 16, 16, "Minimize the guide to the header bar (also hides the navigation arrow). Click again to restore. /qroute min", function() UI.ToggleMinimized() end)
	frame.minBtn:SetPoint("TOPRIGHT", -14, -9)
	local function skinMinBtn()
		local b = frame.minBtn
		if not b then return end
		local mini = UI.IsMinimized()
		local up = mini and "Interface\\Buttons\\UI-Panel-BiggerButton-Up" or "Interface\\Buttons\\UI-Panel-SmallerButton-Up"
		local used
		if b.SetNormalTexture then used = pcall(b.SetNormalTexture, b, up) end
		if b.label then
			b.label:SetText(mini and "+" or "-")
			-- Keep the glyph visible if the atlas/texture is missing on this client.
			if b.label.SetAlpha then b.label:SetAlpha(0.95) end
		end
		if b.SetTooltip then end
	end
	frame._skinMinBtn = skinMinBtn
	skinMinBtn()

	-- Hover tools, right to left: gold text buttons (left of the min button).
	frame.close = makeText(frame, "x", 14, 16, "Hide (/qroute show)", function() UI.SetShown(false) end)
	frame.close:SetPoint("RIGHT", frame.minBtn, "LEFT", -2, 0)
	frame.collapse = makeText(frame, "-", 14, 16, "Collapse / expand", function() UI.ToggleCollapsed() end)
	frame.collapse:SetPoint("RIGHT", frame.close, "LEFT", -2, 0)
	frame.opts = makeText(frame, "Opt", 26, 16, "Options", function() if ns.Options then ns.Options.Open() end end)
	frame.opts:SetPoint("RIGHT", frame.collapse, "LEFT", -2, 0)
	frame.skip = makeText(frame, "Skip", 28, 16, "Skip current step. /qroute unskip restores the last skip; /qroute skipped lists them all.", function() ns.Steps.Skip() end)
	frame.skip:SetPoint("RIGHT", frame.opts, "LEFT", -2, 0)
	frame.undoB = makeText(frame, "Undo", 32, 16, "Restore the last skipped step (/qroute unskip). /qroute skipped lists every skipped quest.", function()
		if ns.Steps and ns.Steps.UnskipLast then ns.Steps.UnskipLast(true) end
	end)
	frame.undoB:SetPoint("RIGHT", frame.skip, "LEFT", -2, 0)
	frame.nextB = makeText(frame, ">", 14, 16, "Next step", function() ns.Steps.Next() end)
	frame.nextB:SetPoint("RIGHT", frame.undoB, "LEFT", -2, 0)
	frame.prevB = makeText(frame, "<", 14, 16, "Previous step. After a skip, this un-skips it and takes you back. Right-click: undo the last skip. /qroute skipped lists every skipped quest.", function(self, button)
		if button == "RightButton" then
			if ns.Steps and ns.Steps.UnskipLast then ns.Steps.UnskipLast(true) end
			return
		end
		ns.Steps.Prev()
	end)
	if frame.prevB.RegisterForClicks then pcall(frame.prevB.RegisterForClicks, frame.prevB, "LeftButtonUp", "RightButtonUp") end
	frame.prevB:SetPoint("RIGHT", frame.nextB, "LEFT", -2, 0)
	frame.title:SetPoint("RIGHT", frame.prevB, "LEFT", -6, 0)
	frame.tools = { frame.close, frame.collapse, frame.opts, frame.skip, frame.undoB, frame.nextB, frame.prevB }

	-- XP bar: what the route would add (behind, translucent) and your XP (in front).
	frame.xpPlan = makeBar(frame, PAL.plan[1], PAL.plan[2], PAL.plan[3], 0.6)
	frame.xpPlan.bg:Hide()
	frame.xpBar = makeBar(frame, PAL.xp[1], PAL.xp[2], PAL.xp[3], 1)
	frame.xpBar.bg:Hide()
	-- One shared dark track behind both.
	frame.xpTrack = frame:CreateTexture(nil, "BACKGROUND")
	ns.Compat.SetColorTexture(frame.xpTrack, 0, 0, 0, 0.55)
	frame.xpTrack:SetPoint("TOPLEFT", frame.xpBar, "TOPLEFT", 0, 0)
	frame.xpTrack:SetPoint("BOTTOMRIGHT", frame.xpBar, "BOTTOMRIGHT", 0, 0)
	if frame.xpBar.SetFrameLevel and frame.xpPlan.GetFrameLevel then
		pcall(frame.xpBar.SetFrameLevel, frame.xpBar, (frame.xpPlan:GetFrameLevel() or 1) + 1)
	end
	frame.hdiv = frame:CreateTexture(nil, "ARTWORK")

	frame.scroll = CreateFrame("ScrollFrame", "QuestRouteScroll", frame)
	frame.scroll:SetPoint("TOPLEFT", 5, -headH())
	frame.scroll:SetPoint("BOTTOMRIGHT", -5, 26)
	frame.scroll:EnableMouseWheel(true)
	frame.scroll:SetScript("OnMouseWheel", onWheel)

	frame.content = CreateFrame("Frame", "QuestRouteContent", frame.scroll)
	frame.content:SetSize(DEFAULT_W - 16, 10)
	if frame.scroll.SetScrollChild then frame.scroll:SetScrollChild(frame.content) end
	frame.list = frame.content

	-- Section labels and the "+ n steps..." toggle live inside the scrolled content.
	frame.nowLabel = frame.content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.nowLabel, "Muted")
	frame.nextLabel = frame.content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.nextLabel, "Muted")
	frame.pickLabel = frame.content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.pickLabel, "Muted")
	frame.more = makeText(frame.content, "", 120, 16, nil, function()
		expandedNext = not expandedNext
		UI.Refresh(false, true)
	end)
	frame.more.label:ClearAllPoints()
	frame.more.label:SetPoint("LEFT", PADX + 16, 0)
	frame.more.label:SetJustifyH("LEFT")
	frame.more:Hide()

	frame.empty = frame.scroll:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	useFont(frame.empty, "Muted")
	frame.empty:SetPoint("TOPLEFT", PADX + 2, -10)
	frame.empty:SetPoint("RIGHT", -(PADX + 2), 0)
	frame.empty:SetJustifyH("LEFT")
	if frame.empty.SetWordWrap then frame.empty:SetWordWrap(true) end

	frame.sb = CreateFrame("Frame", nil, frame)
	frame.sb:SetWidth(3)
	frame.sb:SetPoint("TOPRIGHT", frame.scroll, "TOPRIGHT", -1, 0)
	frame.sb:SetPoint("BOTTOMRIGHT", frame.scroll, "BOTTOMRIGHT", -1, 0)
	frame.sb.thumb = frame.sb:CreateTexture(nil, "ARTWORK")
	ns.Compat.SetColorTexture(frame.sb.thumb, 1, 1, 1, 0.3)
	frame.sb.thumb:SetWidth(3)
	frame.sb.thumb:SetHeight(20)
	frame.sb:Hide()

	-- Footer: separator, status text, Nearby button.
	frame.sep = frame:CreateTexture(nil, "ARTWORK")
	frame.nearby = makeText(frame, "Nearby", 46, 16, "Quests you could pick up near you (/qroute nearby)", function() if ns.Nearby then ns.Nearby.Toggle() end end)
	frame.nearby:SetPoint("BOTTOMRIGHT", -22, 8)
	-- Clean skin: a thin gold outline around the Nearby button (four 1 px edges).
	do
		local b = frame.nearby
		b.outline = {}
		for i = 1, 4 do
			local t = b:CreateTexture(nil, "BORDER")
			ns.Compat.SetColorTexture(t, PAL.gold[1], PAL.gold[2], PAL.gold[3], 0.35)
			b.outline[i] = t
		end
		local o = b.outline
		o[1]:SetPoint("TOPLEFT"); o[1]:SetPoint("TOPRIGHT"); o[1]:SetHeight(1)
		o[2]:SetPoint("BOTTOMLEFT"); o[2]:SetPoint("BOTTOMRIGHT"); o[2]:SetHeight(1)
		o[3]:SetPoint("TOPLEFT"); o[3]:SetPoint("BOTTOMLEFT"); o[3]:SetWidth(1)
		o[4]:SetPoint("TOPRIGHT"); o[4]:SetPoint("BOTTOMRIGHT"); o[4]:SetWidth(1)
		b.styleOutline = function()
			local clean = isClean()
			for i = 1, 4 do o[i]:SetShown(clean) end
			b:SetSize(clean and 54 or 46, clean and 18 or 16)
		end
		b.styleOutline()
	end
	frame.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.footer:SetPoint("BOTTOMLEFT", 14, 9)
	frame.footer:SetPoint("RIGHT", frame.nearby, "LEFT", -6, 0)
	frame.footer:SetJustifyH("LEFT")
	if frame.footer.SetWordWrap then frame.footer:SetWordWrap(true) end
	useFont(frame.footer, "Muted")

	-- Bottom-right drag-resize grip (Blizzard's chat-frame grip).
	frame.grip = CreateFrame("Button", "QuestRouteResizeGrip", frame)
	frame.grip:SetSize(16, 16)
	frame.grip:SetPoint("BOTTOMRIGHT", -4, 4)
	if frame.grip.SetFrameLevel and frame.GetFrameLevel then
		pcall(frame.grip.SetFrameLevel, frame.grip, (frame:GetFrameLevel() or 1) + 5)
	end
	local gtex = frame.grip:CreateTexture(nil, "ARTWORK")
	gtex:SetAllPoints()
	gtex:SetTexture("Interface\\ChatFrame\\UI-ChatFrame-ResizeGrip")
	frame.grip:SetScript("OnMouseDown", function()
		if QuestRouteDB and QuestRouteDB.locked then return end
		if frame.StartSizing then frame:StartSizing("BOTTOMRIGHT") end
	end)
	frame.grip:SetScript("OnMouseUp", function()
		if frame.StopMovingOrSizing then frame:StopMovingOrSizing() end
		saveSize()
		savePosition()
		layoutChrome()
		UI.Refresh(false, true)
	end)

	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", onWheel)

	-- Tools show on mouse-over (polled: child buttons would otherwise steal OnLeave).
	local acc = 0
	frame:SetScript("OnUpdate", function(self, elapsed)
		acc = acc + (tonumber(elapsed) or 0)
		if acc < 0.2 then return end
		acc = 0
		local over = false
		if self.IsMouseOver then
			local ok, r = pcall(self.IsMouseOver, self)
			over = ok and r and true or false
		end
		if over ~= toolsShown then setTools(over) end
	end)
	setTools(false)

	UI.ApplyTheme(true)
	UI.ApplyPosition()
	UI.ApplySize()
	-- Stay hidden until SetShown applies the per-character saved state.
	-- Hide before OnHide is hooked so Create doesn't record the window as closed.
	frame:Hide()

	-- Escape must not close the guide (or eat the key). Stay off UISpecialFrames
	-- and do not enable keyboard input, so Escape still opens the game menu.
	if UISpecialFrames then
		local drop = { QuestRouteFrame = true, QuestRouteArrowFrame = true }
		for i = #UISpecialFrames, 1, -1 do
			if drop[UISpecialFrames[i]] then table.remove(UISpecialFrames, i) end
		end
	end
	frame:SetScript("OnHide", function()
		-- Loading screens hide UIParent and its children; don't remember that as "closed".
		if UIParent and UIParent.IsShown and not UIParent:IsShown() then
			if ns.Arrow and ns.Arrow.Refresh then pcall(ns.Arrow.Refresh) end
			return
		end
		if QuestRouteCharDB and QuestRouteCharDB.shown == false then
			-- Already persisted by SetShown; companions already synced.
			return
		end
		persistShown(false)
		UI.SyncCompanions(false)
	end)
	frame:SetScript("OnShow", function()
		if QuestRouteCharDB and QuestRouteCharDB.shown == true then return end
		persistShown(true)
		UI.SyncCompanions(true)
	end)
	return frame
end

-- Apply the resolved skin to the window: backdrop, colours, bar textures, fonts, row marks.
-- noRefresh = true when the caller refreshes next (or the window is still being built).
function UI.ApplyTheme(noRefresh)
	nativeActive = nativeSpec()
	activeSpec = UI.ResolveSkin()
	appliedSig = skinSig(activeSpec)
	if not frame then return end
	local s = activeSpec
	UI.ApplyFonts()
	if frame._skinMinBtn then frame._skinMinBtn() end
	if frame.SetBackdrop then
		frame:SetBackdrop(s.backdrop)
		local a = UI.WindowOpacity()
		if ns.Compat and ns.Compat.SetBackdropColor then
			ns.Compat.SetBackdropColor(frame, s.bg[1], s.bg[2], s.bg[3], a)
			if ns.Compat.SetBackdropBorderColor then
				ns.Compat.SetBackdropBorderColor(frame, s.border[1], s.border[2], s.border[3], s.border[4] or 1)
			end
		elseif frame.SetBackdropColor then
			frame:SetBackdropColor(s.bg[1], s.bg[2], s.bg[3], a)
			frame:SetBackdropBorderColor(s.border[1], s.border[2], s.border[3], s.border[4] or 1)
		end
	end
	local d = s.divider
	local clean = s.clean == true
	-- The clean skin has no line under the header: the XP bar and spacing separate it.
	if frame.hdiv then ns.Compat.SetColorTexture(frame.hdiv, d[1], d[2], d[3], clean and 0 or (d[4] or 1)) end
	do
		local xp = clean and CLEAN.xp or PAL.xp
		local plan = clean and CLEAN.xp or PAL.plan
		if frame.xpBar and frame.xpBar.SetStatusBarColor then frame.xpBar:SetStatusBarColor(xp[1], xp[2], xp[3], 1) end
		if frame.xpPlan and frame.xpPlan.SetStatusBarColor then frame.xpPlan:SetStatusBarColor(plan[1], plan[2], plan[3], clean and 0.35 or 0.6) end
		if frame.xpTrack then
			local t = clean and CLEAN.track or { 0, 0, 0, 0.55 }
			ns.Compat.SetColorTexture(frame.xpTrack, t[1], t[2], t[3], t[4])
		end
	end
	if frame.sep then ns.Compat.SetColorTexture(frame.sep, d[1], d[2], d[3], d[4] or 1) end
	skinBar(frame.xpBar); skinBar(frame.xpPlan)
	for _, r in ipairs(rows) do
		styleRow(r)
		skinBar(r.pbar)
	end
	for _, h in ipairs(heads) do
		if h.text then useFont(h.text, "Link") end
	end
	layoutChrome()
	if ns.Item and ns.Item.ApplySkin then pcall(ns.Item.ApplySkin) end
	if ns.Tutorial and ns.Tutorial.ApplySkin then pcall(ns.Tutorial.ApplySkin) end
	if not noRefresh and frame:IsShown() then UI.Refresh(false, true) end
end

function UI.Toggle() UI.SetShown(not frame or not frame:IsShown()) end
function UI.ToggleCollapsed()
	QuestRouteDB.collapsed = not QuestRouteDB.collapsed
	if inLockdown() then notePendingLayout(); return end
	UI.ApplySize(); UI.Refresh(true)
end

local function persistMinimized(on)
	on = on and true or false
	QuestRouteCharDB = QuestRouteCharDB or {}
	QuestRouteCharDB.minimized = on
	if QuestRouteDB then QuestRouteDB.minimized = on end
end

function UI.SetMinimized(on)
	UI.Create()
	persistMinimized(on)
	if frame and frame._skinMinBtn then frame._skinMinBtn() end
	if inLockdown() then
		notePendingLayout()
		return
	end
	if toolsShown then setTools(false) end
	UI.ApplySize()
	UI.Refresh(true)
	-- The guide is still open: Blizzard's tracker stays hidden in QuestRoute mode.
	-- The arrow hides while minimized and comes back (if it is enabled) on restore.
	UI.SyncCompanions(UI.GuideOpen())
end

function UI.ToggleMinimized()
	UI.SetMinimized(not UI.IsMinimized())
end
function UI.ResetPosition() QuestRouteDB.pos = nil; UI.Create(); UI.ApplyPosition(); UI.SetShown(true) end

-- Build display items: history (checked) + route steps + unknown-location quests.
function UI.BuildItems()
	local st = ns.state or {}
	local items = {}
	-- 1.7.11: with no steps the window shows only the empty message; old checked-off
	-- rows are not drawn under it.
	local any = #(st.route or {}) + #(st.unknown or {}) > 0
	if any then
		for _, h in ipairs(ns.Steps.GetHistory(QuestRouteDB.historyLines or 2)) do
			items[#items + 1] = { stop = h, history = true, how = h.how }
		end
	end
	local current = ns.Steps.GetCurrent()
	local curIdx
	for i, s in ipairs(st.route or {}) do
		items[#items + 1] = { stop = s, n = i }
		if s == current then curIdx = #items end
	end
	for _, s in ipairs(st.unknown or {}) do items[#items + 1] = { stop = s, unknown = true } end
	return items, curIdx
end

-- Step title: coloured verb, then the quest name in its difficulty colour (as in the
-- game's quest log) unless /qroute colors is off, then the level in the same colour.
function UI.TitleText(s, verb)
	verb = verb or UI.VERB[s.stepType or "DO"] or ""
	local colour = s.colour
	if (not colour) and s.level and ns.XP and ns.XP.Colour then
		colour = ns.XP.Colour(s.level, nil, s.questID)
	end
	local hexFn = (ns.XP and (ns.XP.DisplayHex or ns.XP.Hex))
	local hex = (colour and hexFn) and hexFn(colour) or "ffffd100"
	local name = s.title or "?"
	if QuestRouteDB.questColors ~= false and colour then name = "|c" .. hex .. name .. "|r" end
	-- The level is always in the standard difficulty colour (grey/green/yellow/orange/red).
	local lvl = ""
	if s.level and s.level > 0 then lvl = " |c" .. hex .. "(" .. s.level .. ")|r" end
	if isClean() then
		-- The icon already says what the step is: "Complete" is left out and the other verbs are
		-- a quiet grey, so the quest name (difficulty colour) and its level stand out.
		if verb == "" or verb == UI.VERB.DO then return name .. lvl end
		return "|c" .. CLEAN.HEX.sub .. verb .. "|r " .. name .. lvl
	end
	return "|c" .. (UI.COLOR[s.stepType] or "ffffffff") .. verb .. "|r " .. name .. lvl
end

local function setRowColor(fs, c, a) ns.Compat.SetTextColor(fs, c[1], c[2], c[3], a or 1) end

-- All-objectives list (the NEXT section): group remaining steps by zone, current
-- zone first, then the zone table's level range (ties by name); within a zone,
-- easiest to hardest relative to the player, then by quest name.
local NONE_KEY = "\0none"

local function zoneRecord(mapID, zoneName)
	if not ns.Zones then return nil end
	if mapID and ns.Zones.ForMap then
		local z = ns.Zones.ForMap(mapID)
		if z then return z end
	end
	if ns.Zones.ForName then
		return ns.Zones.ForName(zoneName)
	end
	return nil
end

local function currentZoneKey(player)
	if not player then return nil end
	local rec = zoneRecord(player.zoneID or player.mapID, player.zoneName)
	if rec then return "z:" .. rec.mapID, rec end
	if player.zoneName and player.zoneName ~= "" then return "n:" .. player.zoneName:lower() end
	if player.zoneID then return "m:" .. player.zoneID end
	if player.mapID then return "m:" .. player.mapID end
	return nil
end

-- Describe the zone a list item belongs to. Unknown-location steps are a
-- trailing "No location" group, even if the stop still has a map id.
function UI.ObjectiveZone(it, player, curKey)
	if type(it) == "table" and it.stop and it.unknown then
		return { key = NONE_KEY, name = "No location", min = 999, max = 999, none = true, current = false }
	end
	local s = (type(it) == "table" and it.stop) or it
	if not s then
		return { key = NONE_KEY, name = "No location", min = 999, max = 999, none = true, current = false }
	end
	local rec = zoneRecord(s.zoneID or s.mapID, s.zoneName)
	if curKey == nil then curKey = currentZoneKey(player) end
	if rec then
		local key = "z:" .. rec.mapID
		local current = (curKey == key)
		-- When both sides resolved to a ZoneLevels row, the key is enough.
		-- SameZone is only needed if the player's current key is a raw map or name.
		if not current and player and type(curKey) == "string" and curKey:sub(1, 2) ~= "z:"
			and ns.Data and ns.Data.SameZone then
			current = ns.Data.SameZone(player.zoneID or player.mapID, rec.mapID) and true or false
		end
		return { key = key, name = rec.name, min = rec.min, max = rec.max, none = false, current = current, rec = rec }
	end
	local name = s.zoneName
	if (not name or name == "") and s.mapID and ns.Data and ns.Data.MapName then
		name = ns.Data.MapName(s.mapID)
	end
	if name and name ~= "" then
		local key = "n:" .. name:lower()
		return { key = key, name = name, min = 998, max = 998, none = false, current = (curKey == key) }
	end
	return { key = NONE_KEY, name = "No location", min = 999, max = 999, none = true, current = false }
end

local function itemLevel(it)
	local s = it and it.stop or it
	return (s and s.level and s.level > 0) and s.level or nil
end

local function itemTitle(it)
	local s = it and it.stop or it
	return (s and s.title) or ""
end

local STEP_SORT = { ACCEPT = 1, DO = 2, TURNIN = 3 }

-- Group and sort a list of display items (the NEXT / all-objectives list).
-- Returns an array of { key, name, min, max, current, none, count, items }.
function UI.GroupObjectives(items, player)
	local lvl = (ns.XP and ns.XP.PlayerLevel and ns.XP.PlayerLevel()) or 1
	-- Compute each item's zone and sort key once (decorate-sort). The comparator
	-- only compares those precomputed fields — it never calls ForMap or scans Data.
	local curKey = currentZoneKey(player)
	local groups, index = {}, {}
	local rows = {}
	for _, it in ipairs(items or {}) do
		local z = UI.ObjectiveZone(it, player, curKey)
		local s = (type(it) == "table" and it.stop) or it or {}
		rows[#rows + 1] = {
			it = it,
			z = z,
			level = itemLevel(it) or lvl,
			title = itemTitle(it):lower(),
			step = STEP_SORT[s.stepType or ""] or 9,
			questID = s.questID or 0,
		}
	end
	for _, d in ipairs(rows) do
		local z = d.z
		local g = index[z.key]
		if not g then
			g = { key = z.key, name = z.name, min = z.min, max = z.max, current = z.current, none = z.none, items = {}, _rows = {} }
			index[z.key] = g
			groups[#groups + 1] = g
		end
		g._rows[#g._rows + 1] = d
	end
	for _, g in ipairs(groups) do
		table.sort(g._rows, function(a, b)
			local da, db = a.level - lvl, b.level - lvl
			if da ~= db then return da < db end
			if a.title ~= b.title then return a.title < b.title end
			if a.step ~= b.step then return a.step < b.step end
			return a.questID < b.questID
		end)
		local seen, n = {}, 0
		g.items = {}
		for _, d in ipairs(g._rows) do
			g.items[#g.items + 1] = d.it
			local id = d.questID
			if id and id > 0 then
				if not seen[id] then seen[id] = true; n = n + 1 end
			else
				n = n + 1
			end
		end
		g._rows = nil
		g.count = n
	end
	table.sort(groups, function(a, b)
		if a.current ~= b.current then return a.current end
		if a.none ~= b.none then return not a.none end
		if a.min ~= b.min then return a.min < b.min end
		if a.max ~= b.max then return a.max < b.max end
		return (a.name or "") < (b.name or "")
	end)
	return groups
end

function UI.ObjectiveHeaders() return heads end
function UI.ObjectiveLines() return minis end

function UI.SortObjectives(items, player)
	local out = {}
	for _, g in ipairs(UI.GroupObjectives(items, player)) do
		for _, it in ipairs(g.items) do out[#out + 1] = it end
	end
	return out
end



-- Zone for the header: the current step's, else where you are.
local function headerZone(cur)
	if cur and cur.zoneName and cur.zoneName ~= "" then return cur.zoneName end
	local z = ns.str and ns.str(ns.safe(GetRealZoneText or GetZoneText))
	if (not z or z == "") and GetZoneText then z = ns.str and ns.str(ns.safe(GetZoneText)) end
	if z and z ~= "" then return z end
	return "QuestRoute"
end

local function updateXPBar(st)
	if not frame.xpBar then return end
	local have = UnitXP and ns.num(ns.safe(UnitXP, "player"))
	local max = UnitXPMax and ns.num(ns.safe(UnitXPMax, "player"))
	local show = have and max and max > 0 and QuestRouteDB.xpInfo ~= false
	frame.xpBar:SetShown(show and true or false)
	frame.xpTrack:SetShown(show and true or false)
	frame.xpPlan:SetShown(false)
	if not show then return end
	local f = clamp(have / max, 0, 1)
	frame.xpBar:SetValue(f)
	local gain = (st.xp and st.xp > 0) and (st.xp / max) or 0
	if gain > 0 and f < 1 then
		frame.xpPlan:SetValue(clamp(f + gain, 0, 1))
		frame.xpPlan:SetShown(true)
	end
end


---------------------------------------------------------------------------
-- Objectives list (1.13.0): quest-log quests by zone, inside the guide window.
---------------------------------------------------------------------------
local OBJ_SECTION = "__section"

local function getObjHead(i)
	if objHeads[i] then return objHeads[i] end
	local h = CreateFrame("Button", nil, contentParent())
	if h.RegisterForClicks then pcall(h.RegisterForClicks, h, "LeftButtonUp") end
	if h.EnableMouse then h:EnableMouse(true) end
	h:SetHeight(16)
	local hl = h:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.06)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	useFont(h.text, "Link")
	h.text:SetPoint("LEFT", 10, 0)
	h.text:SetPoint("RIGHT", -10, 0)
	h.text:SetJustifyH("LEFT")
	if h.text.SetWordWrap then h.text:SetWordWrap(false) end
	h:SetScript("OnClick", function(self)
		if self.foldKey then
			foldedObj[self.foldKey] = not foldedObj[self.foldKey]
			UI.Refresh(false, true)
		end
	end)
	objHeads[i] = h
	return h
end

local function objRowClick(self, button)
	local q = self.quest
	if not q or not ns.Objectives then return end
	ns.Objectives.OnRowClick(q, button)
end

local function getObjRow(i)
	if objRows[i] then return objRows[i] end
	local r = CreateFrame("Button", nil, contentParent())
	if r.RegisterForClicks then pcall(r.RegisterForClicks, r, "LeftButtonUp", "RightButtonUp") end
	if r.EnableMouse then r:EnableMouse(true) end
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); ns.Compat.SetColorTexture(hl, 1, 1, 1, 0.06)
	r.cur = r:CreateTexture(nil, "BACKGROUND")
	r.cur:SetAllPoints()
	r.foc = r:CreateTexture(nil, "BACKGROUND")
	r.foc:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
	r.foc:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
	r.foc:SetWidth(3)
	r.icon = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	useFont(r.icon, "Link")
	r.icon:SetPoint("TOPLEFT", PADX + 2, -3)
	r.icon:SetWidth(18)
	r.icon:SetJustifyH("LEFT")
	r.title = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	useFont(r.title, "Small")
	r.title:SetPoint("TOPLEFT", PADX + 22, -3)
	r.title:SetPoint("RIGHT", r, "RIGHT", -PADX, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.body = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	useFont(r.body, "Small")
	r.body:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -1)
	r.body:SetPoint("RIGHT", r, "RIGHT", -PADX, 0)
	r.body:SetJustifyH("LEFT")
	if r.body.SetJustifyV then r.body:SetJustifyV("TOP") end
	if r.body.SetWordWrap then r.body:SetWordWrap(true) end
	r:SetScript("OnEnter", function(self)
		if not self.quest then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(self.quest.title or "?", 1, 1, 1)
		GameTooltip:AddLine("Left-click: focus on the minimap and map.", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Right-click: menu (quest log, track, abandon, skip).", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Shift+Left: route to this quest.  Shift+Right: open in the quest log.", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", objRowClick)
	objRows[i] = r
	return r
end

-- Draw the section below NOW / NEXT. Returns the new y.
local function layoutObjectives(y, cw, lineH, titleH, st, cur)
	local O = ns.Objectives
	UI._lastObjHeads, UI._lastObjQuests = 0, 0
	local nHead, nRow = 0, 0
	local function hide()
		for k = nHead + 1, #objHeads do objHeads[k]:Hide(); objHeads[k].foldKey = nil end
		for k = nRow + 1, #objRows do objRows[k]:Hide(); objRows[k].quest = nil end
	end
	if not (O and O.ListEnabled()) or QuestRouteDB.collapsed then hide(); return y end
	local list = O.Select(st.quests or {}, { watched = (not O.ShowAll()) and O.WatchedSet() or nil })
	if #list == 0 then hide(); return y end
	local groups = O.Group(list, { player = st.player, steps = st.route })
	local curQuest = cur and cur.questID
	local inkOf = function() return (spec() and spec().head) or PAL.gold end

	local function head(label, key, greenInk)
		nHead = nHead + 1
		local h = getObjHead(nHead)
		h.foldKey = key
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
		h:SetPoint("RIGHT", frame.content, "RIGHT", 0, 0)
		h:SetHeight(rowH(16))
		h.text:SetText(label)
		local ink = greenInk or inkOf()
		useFont(h.text, "Link")
		ns.Compat.SetTextColor(h.text, ink[1], ink[2], ink[3], 1)
		h:Show()
		y = y + rowH(16)
		return h
	end

	y = y + 6
	local secFolded = foldedObj[OBJ_SECTION]
	head(string.format("%s  OBJECTIVES  (%d)", secFolded and "+" or "-", #list), OBJ_SECTION)
	if secFolded then hide(); UI._lastObjHeads = nHead; return y end

	local compact = QuestRouteDB.compact
	local function quest(v)
		nRow = nRow + 1
		local r = getObjRow(nRow)
		local q = v.q
		r.quest = q
		local lines = O.Lines(q, compact)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
		r:SetPoint("RIGHT", frame.content, "RIGHT", 0, 0)
		if q.complete then
			r.icon:SetText("?")
			ns.Compat.SetTextColor(r.icon, 1, 0.82, 0, 1)
		else
			r.icon:SetText("...")
			ns.Compat.SetTextColor(r.icon, PAL.text2[1], PAL.text2[2], PAL.text2[3], 1)
		end
		r.title:SetText(O.TitleText(v))
		r.body:SetWidth(math.max(40, cw - PADX - 22 - PADX))
		r.body:SetText(table.concat(lines, "\n"))
		local bodyH = (#lines > 0) and measureTextHeight(r.body, #lines * lineH) or 0
		local h = 3 + titleH + ((#lines > 0) and (1 + bodyH) or 0) + 5
		r:SetHeight(h)
		local isCur = curQuest ~= nil and curQuest == q.questID
		local isFoc = O.IsFocused and O.IsFocused(q.questID)
		if isCur then
			local c = inkOf()
			ns.Compat.SetColorTexture(r.cur, c[1], c[2], c[3], 0.18)
		end
		r.cur:SetShown(isCur)
		r.isCurrent = isCur
		if isFoc then
			ns.Compat.SetColorTexture(r.foc, 0.3, 0.75, 1, 0.95)
			-- A focused quest that is not the NOW step still gets a cool wash so it stands out.
			if not isCur then
				ns.Compat.SetColorTexture(r.cur, 0.15, 0.4, 0.7, 0.22)
				r.cur:SetShown(true)
			end
		end
		r.foc:SetShown(isFoc and true or false)
		r.isFocused = isFoc and true or false
		r:SetAlpha(1)
		r:Show()
		y = y + h
	end

	for _, g in ipairs(groups) do
		local folded = foldedObj[g.key]
		head(string.format("%s  %s  (%d)", folded and "+" or "-", g.name or "?", g.count or #g.quests), g.key)
		if not folded then
			if #g.ready > 0 then
				local G = { 0.2, 1, 0.4 }
				if #g.rest > 0 then head("    Ready to turn in", nil, G) end
				for _, v in ipairs(g.ready) do quest(v) end
				if #g.rest > 0 then head("    In progress", nil, PAL.text2) end
			end
			for _, v in ipairs(g.rest) do quest(v) end
		end
	end
	UI._lastObjHeads, UI._lastObjQuests = nHead, nRow
	hide()
	return y
end
function UI.ObjectiveHeadRows() return objHeads, objRows end

-- Footer text while there are steps. Blizzard / suite skins: "~dist  |  ~time" and an XP line.
-- Clean skin (1.19.0): one quiet line, "1.2k yd  ·  14m  ·  +1,050 xp".
local function routeFooter(st, nRoute, nUnknown)
	local clean = isClean()
	local parts = {}
	if st.total and st.total > 0 then parts[#parts + 1] = (clean and "" or "~") .. fmtDist(st.total) end
	if st.secs and st.secs > 0 then parts[#parts + 1] = (clean and "" or "~") .. ns.XP.FormatTime(st.secs) end
	if nUnknown > 0 and nRoute > 0 then parts[#parts + 1] = string.format("%d no location", nUnknown) end
	local showXP = QuestRouteDB.xpInfo ~= false and st.xp and st.xp > 0
	if clean then
		if showXP then parts[#parts + 1] = "+" .. ns.XP.Format(st.xp) .. " xp" end
		return table.concat(parts, "  \194\183  ")
	end
	local footer = table.concat(parts, "  |  ")
	if showXP then
		local line = "|cffc8a0ff~" .. ns.XP.Format(st.xp) .. " xp|r"
		local max = UnitXPMax and ns.num(ns.safe(UnitXPMax, "player"))
		if max and max > 0 then line = line .. string.format(" (%d%% of a level)", math.floor(st.xp / max * 100 + 0.5)) end
		if st.secs and st.secs > 0 then line = line .. string.format("  |  ~%sk xp/h", ns.XP.Format(st.xp / st.secs * 3.6)) end
		footer = (footer ~= "" and (footer .. "\n") or "") .. line
	end
	return footer
end

-- The suggested-zone line joins the footer: above it on the Blizzard frame, below it (dimmer)
-- on the clean skin.
local function joinSuggested(footer, sugLine)
	if not sugLine then return footer end
	if isClean() then
		local s = "|c" .. CLEAN.HEX.dim .. sugLine .. "|r"
		return (footer ~= "" and (footer .. "\n") or "") .. s
	end
	return sugLine .. (footer ~= "" and ("\n" .. footer) or "")
end

-- keepScroll = true when the user scrolled with the mouse wheel / resized.
local function rewriteVisibleTexts()
	if not frame then return end
	local st = ns.state or {}
	local player = st.player
	for _, r in ipairs(rows) do
		if r and r:IsShown() and r.item and r.body then
			local ok, lines = pcall(bodyLines, r.item, player)
			if ok and type(lines) == "table" then
				r.body:SetText(table.concat(lines, "\n"))
			end
			if r.title and r.item.stop then
				local s = r.item.stop
				local verb = UI.VERB[s.stepType or "DO"] or ""
				r.title:SetText(UI.TitleText(s, verb))
			end
		end
	end
	for _, m in ipairs(minis) do
		if m and m:IsShown() and m.item and m.right and not m.item.history then
			local s = m.item.stop
			local d = ""
			if m.item.unknown then
				d = "no location"
			elseif player and (player.wx or player.x) and ns.Route then
				local ok, dd = pcall(ns.Route.Dist, player, s)
				if ok and type(dd) == "number" then d = fmtDist(dd) end
			end
			m.right:SetText(d)
		end
	end
	if frame.title then
		local cur = ns.Steps and ns.Steps.GetCurrent and ns.Steps.GetCurrent()
		if cur and headerZone then
			local ok, z = pcall(headerZone, cur)
			if ok and type(z) == "string" then frame.title:SetText(z) end
		end
	end
	local nR, nU = #(st.route or {}), #(st.unknown or {})
	if frame.footer and frame.footer.SetText and isClean() then
		-- Rebuild the whole line: it is short and has no other state to keep.
		if nR > 0 then
			local footer = routeFooter(st, nR, nU)
			if st.dungeonHidden and st.dungeonHidden > 0 then
				footer = footer .. (footer ~= "" and "  \194\183  " or "") .. string.format("%d dungeon hidden", st.dungeonHidden)
			end
			local sug = ns.Zones and ns.Zones.AdviceLine and ns.Zones.AdviceLine()
			if sug == "" then sug = nil end
			frame.footer:SetText(joinSuggested(footer, sug))
		end
	elseif frame.footer and frame.footer.SetText then
		local parts = {}
		if st.total and st.total > 0 then parts[#parts + 1] = "~" .. fmtDist(st.total) end
		if st.secs and st.secs > 0 and ns.XP and ns.XP.FormatTime then
			parts[#parts + 1] = "~" .. ns.XP.FormatTime(st.secs)
		end
		if #parts > 0 then
			-- Replace only the leading distance/time line when we can; otherwise leave footer alone.
			local cur = frame.footer.GetText and frame.footer:GetText() or ""
			if type(cur) == "string" and cur ~= "" then
				local head = table.concat(parts, "  |  ")
				-- 1.17.1: the full refresh puts the "Suggested:" zone line first when there is
				-- one. Update the distance/time line under it, not the suggested line.
				-- 1.20.0: the zone advice line ("Outlevelled here", "Better for your level")
				-- sits in the same place as the old "Suggested:" line.
				local sug, body
				for _, pfx in ipairs({ "Suggested:", "Outlevelled", "Better for" }) do
					local p = "^(" .. pfx .. "[^\n]*)\n(.*)$"
					sug, body = cur:match(p)
					if not sug and cur:sub(1, #pfx) == pfx then sug, body = cur, "" end
					if sug then break end
				end
				if not sug then body = cur end
				local first, rest = body:match("^([^\n]*)\n(.*)$")
				if not first then first, rest = body, nil end
				local out
				if first == "" then
					-- only the suggested line so far: add the distance line under it
					out = head
				elseif first:find("yd", 1, true) or first:find("other continent", 1, true)
					or first:match("^~?%s*%d+[hms]") or first:find("no location", 1, true) then
					-- keep a "N dungeon hidden" note that shares the distance line
					local dung = first:match("(|%s*%d+ dungeon hidden%s*)$")
					if dung then head = head .. "  " .. dung end
					out = rest and (head .. "\n" .. rest) or head
				elseif first:find("xp", 1, true) then
					-- no distance line was drawn: put it above the XP line
					out = head .. "\n" .. body
				else
					-- empty-state or other message: leave the footer alone
					out = nil
				end
				if out then
					if sug then out = (out ~= "") and (sug .. "\n" .. out) or sug end
					frame.footer:SetText(out)
				end
			end
		end
	end
end

function UI.Refresh(forceScroll, keepScroll)
	if not frame then return end
	-- A UI suite can finish loading (or change its media) after us: re-skin when it differs.
	if type(GetTime) == "function" then
		local now = GetTime()
		if now - lastSkinCheck > 5 then
			lastSkinCheck = now
			local okS, ns_ = pcall(UI.ResolveSkin)
			if okS and ns_ and skinSig(ns_) ~= appliedSig and not inLockdown() then UI.ApplyTheme(true) end
		end
	end
	if inLockdown() then
		notePendingLayout()
		rewriteVisibleTexts()
		return
	end
	local st = ns.state or {}
	local items, curIdx = UI.BuildItems()
	local collapsed = QuestRouteDB.collapsed
	frame.collapse.label:SetText(collapsed and "+" or "-")
	if frame._skinMinBtn then frame._skinMinBtn() end
	if UI.IsMinimized() then
		-- Keep the header in the minimized size after a refresh.
		UI.ApplySize()
	end

	local cur = ns.Steps.GetCurrent()
	local curKey = ns.Steps.Key(cur)
	if not keepScroll and (forceScroll or curKey ~= lastCurrentKey) then
		scrollOffset = 0
		if frame.scroll and frame.scroll.SetVerticalScroll then frame.scroll:SetVerticalScroll(0) end
	end
	lastCurrentKey = curKey

	layoutChrome()

	local LINE_H, TITLE_H = metrics()
	local cw = contentWidth()
	local nRoute, nUnknown = #(st.route or {}), #(st.unknown or {})

	-- Partition: checked-off history, the NOW group (current step + steps at the same spot),
	-- and everything else (NEXT).
	local hist, nowList, nextList = {}, {}, {}
	local inNow = {}
	if curIdx then
		local first = items[curIdx]
		nowList[1] = first; inNow[first] = true
		if not collapsed then
			for k = curIdx + 1, #items do
				local it = items[k]
				if it.unknown or #nowList >= MAX_NOW or not sameSpot(first.stop, it.stop) then break end
				nowList[#nowList + 1] = it; inNow[it] = true
			end
		end
	elseif collapsed then
		for _, it in ipairs(items) do
			if not it.history then nowList[1] = it; inNow[it] = true; break end
		end
	end
	for _, it in ipairs(items) do
		if it.history then hist[#hist + 1] = it
		elseif not inNow[it] then nextList[#nextList + 1] = it end
	end

	local y = 0
	local nRows, nMini = 0, 0
	local function putMini(it)
		nMini = nMini + 1
		local m = getMini(nMini)
		local s = it.stop
		m.item = it
		m:ClearAllPoints()
		m:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
		m:SetPoint("RIGHT", frame.content, "RIGHT", 0, 0)
		local clean = isClean()
		local mh = rowH(clean and CLEAN_MINI_H or MINI_H)
		m:SetHeight(mh)
		m.text:ClearAllPoints()
		m.text:SetPoint("LEFT", PADX + (clean and 22 or 16), 0)
		m.text:SetPoint("RIGHT", m.right, "LEFT", -6, 0)
		local verb = UI.VERB[s.stepType or "DO"] or ""
		if m.icon then m.icon:Hide() end
		if it.history then
			m.dot:Hide(); m.check:Show()
			m.text:SetText("|c" .. PAL.HEX.muted .. verb .. " " .. (s.title or "?") .. "|r")
			m.right:SetText(it.how == "skipped" and "skipped" or "done")
			m:SetAlpha(0.55)
		else
			m.check:Hide()
			if clean and m.icon then
				m.dot:Hide()
				UI.SetIcon(m.icon, s.stepType or "DO")
				if m.icon.SetDesaturated then m.icon:SetDesaturated(it.unknown and true or false) end
				m.icon:SetAlpha(0.85)
				m.icon:Show()
			else
				m.dot:Show()
				local c = it.unknown and PAL.grey or (DOT[s.stepType] or PAL.text2)
				ns.Compat.SetColorTexture(m.dot, c[1], c[2], c[3], 1)
			end
			local rc = clean and CLEAN.dim or mutedInk()
			ns.Compat.SetTextColor(m.right, rc[1], rc[2], rc[3], 1)
			m.text:SetText(UI.TitleText(s, verb) .. ((it.pickup and s.classQuest) and "  |cff8cc4ffclass|r" or "")
				.. ((it.pickup and s.groupKind) and ("  |cffff9933" .. s.groupKind .. "|r") or ""))
			local d = ""
			if it.unknown then d = "no location"
			elseif st.player and (st.player.wx or st.player.x) and ns.Route then
				local ok, dd = pcall(ns.Route.Dist, st.player, s)
				if ok and type(dd) == "number" then d = fmtDist(dd) end
			end
			m.right:SetText(d)
			m:SetAlpha(1)
		end
		m:Show()
		y = y + mh
	end

	if not collapsed then
		for _, it in ipairs(hist) do putMini(it) end
		if #hist > 0 then y = y + 4 end
	end

	if frame.nowLabel then
		if not collapsed and #nowList > 0 then
			frame.nowLabel:ClearAllPoints()
			frame.nowLabel:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 10, -(y + 3))
			frame.nowLabel:SetText("NOW")
			do local c = isClean() and CLEAN.dim or mutedInk(); ns.Compat.SetTextColor(frame.nowLabel, c[1], c[2], c[3], 1) end
			frame.nowLabel:Show()
			y = y + rowH(16)
		else
			frame.nowLabel:SetText(""); frame.nowLabel:Hide()
		end
	end

	for _, it in ipairs(nowList) do
		local s = it.stop
		local lines = bodyLines(it, st.player)
		nRows = nRows + 1
		local r = getRow(nRows)
		r.item = it
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
		r:SetPoint("RIGHT", frame.content, "RIGHT", 0, 0)
		if r.title.SetHeight then r.title:SetHeight(TITLE_H - 1) end
		UI.SetIcon(r.icon, s.stepType or "DO")
		r.icon:SetDesaturated(false)
		local verb = UI.VERB[s.stepType or "DO"] or ""
		r.title:SetText(UI.TitleText(s, verb))
		r.body:SetText(table.concat(lines, "\n"))
		local frac, countText = progressOf(s)
		local reserve = (nRows == 1 and ns.Item and ns.Item.ReserveWidth and ns.Item.ReserveWidth()) or 0
		r.count:ClearAllPoints()
		r.count:SetPoint("TOPRIGHT", -(PADX + reserve), -6)
		r.count:SetText(countText or "")
		if r.title and r.title.SetPoint then
			r.title:SetPoint("RIGHT", r.count, "LEFT", -6, 0)
		end
		local bodyH = measureTextHeight(r.body, #lines * LINE_H)
		local h = 5 + TITLE_H + 2 + bodyH + 6
		if frac then
			h = h + 7
			r.pbar:SetValue(frac)
			local c = frac >= 1 and PAL.green or PAL.gold
			if r.pbar.SetStatusBarColor then r.pbar:SetStatusBarColor(c[1], c[2], c[3], 1) end
			r.pbar:Show()
		else
			r.pbar:Hide()
		end
		r:SetHeight(h)
		local isCur = (s == cur)
		r.bg:SetShown(isCur); r.bar:SetShown(isCur and r.flat == true)
		r:SetAlpha(1)
		r:Show()
		y = y + h
		if nRows == 1 and ns.Item and ns.Item.AttachTo then
			pcall(ns.Item.AttachTo, r)
		end
	end
	if nRows == 0 and ns.Item and ns.Item.AttachTo then
		pcall(ns.Item.AttachTo, nil)
	end
	if ns.Item and ns.Item.Update then pcall(ns.Item.Update) end

	-- 1.20.0: quests to pick up at the hub you stand in (suggestions, not route steps).
	local loopPlanner = ns.Loop and ns.Loop.Enabled()
	local pickups = (not collapsed and loopPlanner) and st.pickups or nil
	if frame.pickLabel then
		if pickups and #pickups > 0 then
			y = y + 4
			frame.pickLabel:ClearAllPoints()
			frame.pickLabel:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 10, -(y + 3))
			frame.pickLabel:SetText("PICK UP HERE")
			do local c = isClean() and CLEAN.dim or mutedInk(); ns.Compat.SetTextColor(frame.pickLabel, c[1], c[2], c[3], 1) end
			frame.pickLabel:Show()
			y = y + rowH(16)
			for _, s in ipairs(pickups) do putMini({ stop = s, pickup = true }) end
		else
			frame.pickLabel:SetText(""); frame.pickLabel:Hide()
		end
	end

	-- 1.17.0: compact "While you're here" drawer docked beneath NOW (isolated module, combat-safe).
	-- The loop planner suggests pick-ups at the hub instead, so the drawer is for classic only.
	if not collapsed and not loopPlanner and ns.WhileHere and ns.WhileHere.Render then
		local okW, newY = pcall(ns.WhileHere.Render, frame.content, y, st, cur)
		if okW and type(newY) == "number" then y = newY end
	elseif ns.WhileHere and ns.WhileHere.Hide then
		pcall(ns.WhileHere.Hide)
	end

	-- NEXT: compact lines, four by default.
	frame.more:Hide()
	if not collapsed and #nextList > 0 then
		y = y + 4
		if frame.nextLabel then
			frame.nextLabel:ClearAllPoints()
			frame.nextLabel:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 10, -(y + 3))
			frame.nextLabel:SetText((nRoute == 0) and "NO LOCATION" or "NEXT")
			do local c = isClean() and CLEAN.dim or mutedInk(); ns.Compat.SetTextColor(frame.nextLabel, c[1], c[2], c[3], 1) end
			frame.nextLabel:Show()
			y = y + rowH(16)
		end
		-- Remaining steps (the all-objectives list): by zone, easiest first.
		-- Group once (SortObjectives would group again) and flatten for the cap.
		local groups = UI.GroupObjectives(nextList, st.player)
		do
			local flat = {}
			for _, g in ipairs(groups) do
				for _, it in ipairs(g.items) do flat[#flat + 1] = it end
			end
			nextList = flat
		end
		local limit = QuestRouteDB.compact and (NEXT_SHOWN - 1) or NEXT_SHOWN
		local shownN = (expandedNext or #nextList <= limit) and #nextList or limit
		local nHead, seen = 0, 0
		-- Clean skin: with every remaining step in one zone, the zone header adds nothing.
		local oneZone = isClean() and #groups == 1
		for _, g in ipairs(groups) do
			local visible = {}
			for _, it in ipairs(g.items) do
				if seen < shownN then
					seen = seen + 1
					visible[#visible + 1] = it
				end
			end
			if #visible > 0 and oneZone then
				for _, it in ipairs(visible) do putMini(it) end
			elseif #visible > 0 then
				nHead = nHead + 1
				local h = getHead(nHead)
				h.zoneKey = g.key
				h.item = nil
				h:ClearAllPoints()
				h:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
				h:SetPoint("RIGHT", frame.content, "RIGHT", 0, 0)
				h:SetHeight(rowH(16))
				local mark = foldedZones[g.key] and "+" or "-"
				local label = string.format("%s  %s  (%d)", mark, g.name or "?", g.count or #g.items)
				h.text:SetText(label)
				useFont(h.text, "Link")
				local ink = isClean() and CLEAN.sub or ((spec() and spec().head) or PAL.gold)
				ns.Compat.SetTextColor(h.text, ink[1], ink[2], ink[3], 1)
				h:Show()
				y = y + rowH(16)
				if not foldedZones[g.key] then
					for _, it in ipairs(visible) do putMini(it) end
				end
			end
		end
		UI._lastHeads = nHead
		for k = nHead + 1, #heads do heads[k]:Hide(); heads[k].zoneKey = nil end
		if #nextList > limit then
			frame.more:ClearAllPoints()
			frame.more:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
			frame.more:SetHeight(rowH(MINI_H))
			local extra = #nextList - limit
			if isClean() then
				frame.more.label:ClearAllPoints()
				frame.more.label:SetPoint("LEFT", PADX + 22, 0)
				frame.more.label:SetText(expandedNext and "show less" or string.format("%d more", extra))
				ns.Compat.SetTextColor(frame.more.label, CLEAN.dim[1], CLEAN.dim[2], CLEAN.dim[3], 1)
			else
				frame.more.label:ClearAllPoints()
				frame.more.label:SetPoint("LEFT", PADX + 16, 0)
				frame.more.label:SetText(expandedNext and "less" or string.format("+ %d step%s...", extra, (extra == 1) and "" or "s"))
				local ink = (spec() and spec().head) or PAL.gold
				ns.Compat.SetTextColor(frame.more.label, ink[1], ink[2], ink[3], 1)
			end
			frame.more:Show()
			y = y + rowH(MINI_H)
		end
	elseif frame.nextLabel then
		frame.nextLabel:SetText(""); frame.nextLabel:Hide()
		UI._lastHeads = 0
		for k = 1, #heads do heads[k]:Hide(); heads[k].zoneKey = nil end
	end

	local yBeforeObj = y
	y = layoutObjectives(y, cw, LINE_H, TITLE_H, st, cur)
	local objDrawn = y > yBeforeObj
	UI._lastRows, UI._lastMinis = nRows, nMini
	for k = nRows + 1, #rows do rows[k]:Hide(); rows[k].item = nil end
	for k = nMini + 1, #minis do minis[k]:Hide(); minis[k].item = nil end
	if frame.content then frame.content:SetHeight(math.max(y + 4, 1)) end

	-- Header.
	local _, ci = ns.Steps.GetCurrent()
	frame.title:SetText(headerZone(cur))
	local nSkip = ns.Steps.NumSkipped()
	if nRoute > 0 then
		local line = string.format("Step %d / %d", ci or 0, nRoute)
		if nSkip > 0 then line = line .. string.format("  -  %d skipped", nSkip) end
		frame.stepText:SetText(line)
	else
		frame.stepText:SetText(nUnknown > 0 and string.format("%d quest%s, no location", nUnknown, nUnknown == 1 and "" or "s") or "No steps")
	end
	local lvl = UnitLevel and ns.num(ns.safe(UnitLevel, "player"))
	frame.lvl:SetText(lvl and ("Level " .. lvl) or "")
	if nRoute > 0 and st.secs and st.secs > 0 then
		frame.lvlSub:SetText("~" .. ns.XP.FormatTime(st.secs))
	else
		frame.lvlSub:SetText("")
	end
	updateXPBar(st)

	-- Footer text (also the empty-state message).
	local footer
	if nRoute + nUnknown == 0 then
		local pipe = st.pipeline or ns.pipeline or {}
		if (st.quests and #st.quests == 0) and (pipe.numQuests or 0) > 0 then
			footer = "Quests hidden: expand your quest log headers"
		elseif (st.quests and #st.quests == 0) then
			footer = "Quest log is empty."
		elseif QuestRouteDB.zoneFilter ~= false and ns.Data.InInstance() then
			footer = "No steps in here. Your route is back when you leave."
		elseif QuestRouteDB.zoneFilter ~= false then
			footer = "No quests in this zone"
		else
			footer = "No steps yet."
		end
	else
		footer = routeFooter(st, nRoute, nUnknown)
	end
	if nRoute == 0 and nUnknown > 0 and GetCVarBool and not GetCVarBool("questPOI") then
		footer = "Quest POIs are off: type /qroute poi"
	end
	if st.dungeonHidden and st.dungeonHidden > 0 then
		local sep = isClean() and "  \194\183  " or "  |  "
		footer = footer .. (footer ~= "" and sep or "") .. string.format("%d dungeon hidden", st.dungeonHidden)
	end
	-- 1.12.0: suggested zone from player level, difficulty and faction.
	-- 1.20.0: only when it matters (outlevelled, or a clearly better zone; Zones.AdviceLine),
	-- and the plain suggestion when there is nothing to do here.
	local sugLine
	if ns.Zones and ns.Zones.AdviceLine then sugLine = ns.Zones.AdviceLine() end
	if not sugLine and (nRoute + nUnknown) == 0 and ns.Zones and ns.Zones.Line and not ns.Data.InInstance() then sugLine = ns.Zones.Line() end
	if sugLine == "" then sugLine = nil end
	if sugLine and (nRoute + nUnknown) > 0 then
		footer = joinSuggested(footer, sugLine)
	end
	-- 1.18.0: with nothing routed, the empty-state message ("No quests in this zone | 1 dungeon
	-- hidden" plus the "Suggested:" zone line) used to be drawn at the top of the scroll area,
	-- on top of the OBJECTIVES headers. When the OBJECTIVES list is showing, put that message
	-- in the footer, next to the Nearby button, and leave the top of the list clear.
	local emptyState = (nRoute + nUnknown == 0)
	local emptyInFooter = emptyState and objDrawn
	if emptyInFooter then
		local msg = footer
		if sugLine then msg = msg .. "\n" .. sugLine end
		frame.footer:SetText(msg)
		frame.footer:SetShown(not UI.IsMinimized())
		frameFooterHeight = measureTextHeight(frame.footer, (msg:find("\n", 1, true) and 30 or 18)) + 8
		if frameFooterHeight < 26 then frameFooterHeight = 26 end
		frameFooterHeight = math.min(frameFooterHeight, footerMax())
	else
		frame.footer:SetText(footer)
		frame.footer:SetShown((not UI.IsMinimized()) and not emptyState)
		if emptyState then
			frameFooterHeight = 20
		else
			frameFooterHeight = measureTextHeight(frame.footer, (footer:find("\n", 1, true) and 30 or 18)) + 8
			if frameFooterHeight < 26 then frameFooterHeight = 26 end
			frameFooterHeight = math.min(frameFooterHeight, footerMax())
		end
	end

	if frame.empty then
		if emptyState and not emptyInFooter then
			local emptyMsg = footer:match("^[^\n]+") or footer
			if sugLine then emptyMsg = emptyMsg .. "\n" .. sugLine end
			frame.empty:SetText(emptyMsg)
			frame.empty:Show()
		else
			frame.empty:SetText("")
			frame.empty:Hide()
		end
	end

	if collapsed then
		applyingSize = true
		local w = select(1, UI.GetSavedSize())
		frame:SetSize(w, headH() + y + footerH() + 2 * edge() + 8)
		applyingSize = false
		if frame.scroll then frame.scroll:Show() end
	else
		-- Keep the user-chosen size; the scroll frame clips overflow.
		if frame.scroll then frame.scroll:Show() end
	end
	layoutChrome()
	UI.UpdateScrollBar()
	if toolsShown then setTools(true) end
	if ns.Skipped and ns.Skipped.Refresh then pcall(ns.Skipped.Refresh) end
end

-- Cheap refresh as the player moves (distances in the body text).
function UI.UpdateDistances()
	if not (frame and frame:IsShown()) then return end
	rewriteVisibleTexts()
end


-- Apply deferred layout (and any pending minimize / show) when combat ends.
local regenWatcher = CreateFrame("Frame")
regenWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
regenWatcher:SetScript("OnEvent", function()
	UI.FlushPendingLayout()
end)
