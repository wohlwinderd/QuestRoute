-- tools/ui/preview.lua: open QuestRoute's windows with a sample character and write their
-- draw lists. Run through preview.py:  python3 tools/ui/preview.py OUT.png --theme modern --view guide
-- arg: fonts.lua, output file, view, theme, then key=value QuestRouteDB settings
local fontsFile, outFile, view, theme = arg[1], arg[2], arg[3], arg[4]
W_ROOT = W_ROOT or "."
W_SIM_DIR = W_ROOT .. "/tools/sim"
V_FONTS = dofile(fontsFile)
local W = dofile(W_SIM_DIR .. "/wow.lua")
local V = dofile(W_ROOT .. "/tools/ui/widgets.lua")
local ns = {}
for line in io.lines(W_ROOT .. "/QuestRoute.toc") do
	line = line:gsub("\r", ""):gsub("\\", "/")
	if line:match("^[^#].*%.lua$") then assert(loadfile(W_ROOT .. "/" .. line))("QuestRoute", ns) end
end

-- A level 12 Human in Westfall, part-way through a few real quests.
W.race, W.class, W.faction = "Human", "WARRIOR", "Alliance"
W.level, W.xp, W.xpMax = 12, 4100, 9800
W.time, W.log, W.order, W.done, W.skipped = 1000, {}, {}, {}, {}
RAID_CLASS_COLORS = { WARRIOR = { r = .78, g = .61, b = .43 } }
C_ClassColor = nil
W.pos = { mapID = 1436, x = 0.55, y = 0.47 }
local LOG = {
	{ 12, "Westfall", { { "Defias Trapper slain", 15, 9 }, { "Defias Smuggler slain", 15, 4 } } },
	{ 22, "Westfall", { { "Goretusk Liver", 8, 5 } } },
	{ 38, "Westfall", { { "Stringy Vulture Meat", 3, 3 }, { "Goretusk Snout", 3, 1 }, { "Murloc Eye", 3, 0 }, { "Okra", 3, 3 } } },
	{ 102, "Westfall", { { "Gnoll Paw", 8, 8 } }, true },
	{ 176, "Elwynn Forest", { { "Huge Gnoll Claw", 1, 0 } } },
}
for _, e in ipairs(LOG) do
	local q = ns.Forever.Quest(e[1]) or {}
	local objs = {}
	for i, o in ipairs(e[3]) do objs[i] = { text = o[1] .. ": " .. o[3] .. "/" .. o[2], type = "monster", need = o[2], have = o[3] } end
	local title = (ns.QuestDB and ns.QuestDB.Title and ns.QuestDB.Title(e[1])) or ({ [12] = "The People's Militia", [22] = "Goretusk Liver Pie", [38] = "Westfall Stew", [102] = "Patrolling Westfall", [176] = "Wanted: \"Hogger\"" })[e[1]]
	W.log[e[1]] = { title = title, level = q.l or 12, header = e[2], objectives = objs, complete = e[4] or false }
	W.order[#W.order + 1] = e[1]
end
W.RebuildRows()
QuestRouteDB, QuestRouteCharDB, QuestRouteLearnDB = { theme = theme, tutorialDone = true }, { shown = true }, nil
V.Fire("ADDON_LOADED", "QuestRoute")
V.Fire("PLAYER_LOGIN")
V.Fire("PLAYER_ENTERING_WORLD", true, false)
for i = 5, #arg do
	local k, v = arg[i]:match("^([%w_]+)=(.*)$")
	QuestRouteDB[k] = tonumber(v) or (v == "true" and true) or (v ~= "false" and v) or false
end
local function run() for _ = 1, 6 do local t = W.timers; W.timers = {}; W.time = W.time + 1; for _, x in ipairs(t) do x.fn() end end end
run()
ns.Recompute()
ns.UI.SetShown(true)
ns.UI.ApplyTheme()
run()

local root
if view == "guide" or view == "hover" or view == "mini" then
	if view == "mini" then ns.UI.SetMinimized(true) end
	root = QuestRouteFrame
	if view == "hover" then V.hover = root; root._scripts.OnUpdate(root, 1) end
	root:ClearAllPoints(); root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 24, -24)
	if view ~= "mini" then root:SetSize(QuestRouteCharDB.width or 320, tonumber(QuestRouteDB.previewH) or 520) end
	ns.UI.Refresh(true)
elseif view:match("^options") then
	ns.Options.Open()
	ns.Options.ShowSection(view:match("^options:(%w+)") or "general")
	root = ns.Options.GetPanel()
elseif view == "changelog" or view == "commands" then
	ns.Options.Open(view)
	root = view == "changelog" and ns.Options.GetChangelogPanel() or ns.Options.GetCommandsPanel()
elseif view == "nearby" then ns.Nearby.Toggle(); root = QuestRouteNearby
elseif view == "skipped" then
	ns.Steps.Skip(); ns.Steps.Skip(); ns.Skipped.Open(); root = QuestRouteSkipped
elseif view == "menu" then
	local b = QuestRouteMinimapButton
	b._scripts.OnClick(b, "RightButton"); root = QuestRouteMinimapMenu
elseif view == "questmenu" then
	GetCursorPosition = function() return 300, 500 end
	root = ns.Objectives.OpenMenu({ questID = 12, title = "The People's Militia" })
elseif view == "abandon" then root = ns.Objectives.ShowAbandonConfirm(12, "The People's Militia")
elseif view == "tutorial" then ns.Tutorial.Start("replay"); root = QuestRouteTutorialFrame
end
assert(root, "nothing to draw for " .. view)
-- switch=NAME changes the theme with the window open; the result must equal opening it that way.
if QuestRouteDB.switch then
	for name in tostring(QuestRouteDB.switch):gmatch("%a+") do QuestRouteDB.theme = name; ns.UI.ApplyTheme() end
	if view == "nearby" and ns.Nearby.Refresh then ns.Nearby.Refresh() end
end
local out = {}
local l, b, r, t = V.rectOf(root)
out[1] = string.format("VIEW\t%.2f\t%.2f\t%.2f\t%.2f", l, b, r, t)
V.Dump(root, out)
local fh = assert(io.open(outFile, "w")); fh:write(table.concat(out, "\n"), "\n"); fh:close()
