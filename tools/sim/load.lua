-- tools/sim/load.lua: load the QuestRoute addon files (in .toc order) into this Lua state.
-- Usage (from another script): local W, ns = dofile("tools/sim/load.lua")
local ROOT = W_ROOT or "."
W_SIM_DIR = W_SIM_DIR or (ROOT .. "/tools/sim")
local W = dofile(W_SIM_DIR .. "/wow.lua")
local ns = {}
local files = {}
for line in io.lines(ROOT .. "/QuestRoute.toc") do
	line = line:gsub("\r", "")
	if line ~= "" and not line:match("^#") then files[#files + 1] = (line:gsub("\\", "/")) end
end
W.loadErrors = {}
for _, f in ipairs(files) do
	if f:match("%.lua$") then
		local chunk, err = loadfile(ROOT .. "/" .. f)
		if not chunk then
			W.loadErrors[#W.loadErrors + 1] = f .. ": " .. tostring(err)
		else
			local ok, e = pcall(chunk, "QuestRoute", ns)
			if not ok then W.loadErrors[#W.loadErrors + 1] = f .. ": " .. tostring(e) end
		end
	end
end
return W, ns
