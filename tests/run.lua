local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
local H = dofile(HERE .. "/helpers.lua")

local SUITES = { "cvar", "locale", "language", "profiles", "fog", "image", "night", "lowsun", "tiers", "setup",
	"machines", "bench", "panel", "command" }

local wanted = {}
for index = 1, #arg do
	wanted[#wanted + 1] = arg[index]
end
if #wanted == 0 then
	wanted = SUITES
end

for _, name in ipairs(wanted) do
	local chunk, err = loadfile(("%s/suites/%s.lua"):format(HERE, name))
	if not chunk then
		H.World.print("cannot load suite " .. name .. ": " .. tostring(err))
		os.exit(2)
	end
	H.World.print("== " .. name)
	chunk(H)
end

os.exit(H.World.report(table.concat(wanted, " ")))
