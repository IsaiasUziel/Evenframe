-- Evenframe tests. Runs outside the game, with LuaJIT or Lua 5.1:
--
--   luajit tests/run.lua            every suite
--   luajit tests/run.lua tiers      only tests/suites/tiers.lua (several names can be given)
--
-- The exit code is 0 when every check passed.

local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
local H = dofile(HERE .. "/helpers.lua")

local SUITES = { "cvar", "locale", "language", "profiles", "fog", "image", "night", "tiers", "setup", "machines",
	"bench", "panel" }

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
