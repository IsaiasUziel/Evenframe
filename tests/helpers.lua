-- Evenframe test harness: what the suites share.

local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
local World = dofile(HERE .. "/world.lua")

local H = { World = World, HERE = HERE, ROOT = HERE .. "/../" }
H.check, H.eq, H.near, H.scenario = World.check, World.eq, World.near, World.scenario
H.deepcopy, H.deepequal = World.deepcopy, World.deepequal

H.ORDER = { "sharp", "balanced", "performance", "city" }
H.TIERS = { "light", "medium", "high" }
-- Effects the addon only manages once the player touches their control.
H.EXTRAS = { "bloomUserMult", "ffxDeath", "ffxNether", "cameraDistanceMaxZoomFactor" }
H.CAPITAL, H.OTHER_CAPITAL, H.OUTSIDE = "Stormwind City", "Orgrimmar", "Quiet Meadow"

-- A command and the time its deferred work needs.
function H.run(w, command)
	w.slash(command)
	w.advance(3)
end

-- A session of someone who skipped the first setup and picked a profile by hand: the light
-- tier, as on a computer nobody measured. opts: as World.New, plus
--   profile   the profile picked ("balanced" by default; false: none, setup only skipped)
--   tier      a tier picked by hand afterwards
--   hz        refresh rate (/ef hz)
function H.Installed(opts)
	opts = opts or {}
	local w = World.New(opts)
	w.login()
	if w.ns.Setup.IsRunning() then
		w.ns.Setup.Skip()
	end
	w.ns.Panel.Hide()
	if opts.hz then
		H.run(w, "hz " .. opts.hz)
	end
	if opts.profile ~= false then
		H.run(w, opts.profile or "balanced")
	end
	if opts.tier and opts.tier ~= "light" then
		H.run(w, "tier " .. opts.tier)
	end
	w.resetWrites()
	return w
end

-- The next session (/reload or a new login): the same saved data and the same CVars.
function H.Reload(w, opts)
	opts = opts or {}
	local saved = World.deepcopy(w.ns.db)
	opts.db = function()
		return saved
	end
	opts.inherit = w
	opts.zone = opts.zone or w.zone
	local again = World.New(opts)
	again.backup0 = World.deepcopy(saved.backup)
	return again
end

-- An install whose backup was taken before the addon knew the optional effects and the crowd
-- setting: the backup and the captures do not have them (they are never appended later).
function H.Veteran(opts)
	opts = opts or {}
	local first = H.Installed({ cvars = opts.cvars, zone = opts.zone, window = opts.window })
	H.run(first, "save Going well")
	H.run(first, "sharp")
	H.run(first, "performance")
	H.run(first, opts.profile or "balanced")
	local saved = World.deepcopy(first.ns.db)
	local function strip(values)
		for _, name in ipairs(H.EXTRAS) do
			values[name] = nil
		end
		values.animFrameSkipLOD = nil
	end
	strip(saved.backup)
	for _, entry in ipairs(saved.snapshots) do
		strip(entry.cvars)
		entry.state.image = nil
	end
	for _, entry in ipairs(saved.undo) do
		strip(entry.cvars)
		entry.state.image = nil
	end
	for _, key in ipairs({ "lookDay", "lookNight", "customDay", "customNight", "appliedPeriod", "previous" }) do
		saved[key] = nil
	end
	if opts.mutate then
		opts.mutate(saved)
	end
	local again = {}
	for key, value in pairs(opts) do
		again[key] = value
	end
	again.cvars, again.mutate, again.profile = nil, nil, nil
	again.db = function()
		return saved
	end
	again.inherit = first
	again.zone = opts.zone or first.zone
	local w = World.New(again)
	w.backup0 = World.deepcopy(saved.backup)
	return w
end

-- Brightness / contrast / gamma on screen, and those of a preset look.
function H.look(w)
	return ("%s/%s/%s"):format(tostring(tonumber(w.get("Brightness"))), tostring(tonumber(w.get("Contrast"))),
		tostring(tonumber(w.get("Gamma"))))
end

function H.lookOf(P, id)
	local preset = P.LOOKS[id]
	return ("%s/%s/%s"):format(tostring(preset.Brightness), tostring(preset.Contrast), tostring(preset.Gamma))
end

function H.undoCount(w)
	return #w.ns.db.undo
end

function H.pictureWrites(w)
	return w.count("Brightness") + w.count("Contrast") + w.count("Gamma")
end

function H.extraWrites(w)
	local total = 0
	for _, name in ipairs(H.EXTRAS) do
		total = total + w.count(name)
	end
	return total
end

-- Every profile, then into a capital and out again.
function H.cycle(w)
	for _, id in ipairs({ "sharp", "performance", "city", "balanced" }) do
		H.run(w, id)
	end
	w.enterZone(H.CAPITAL)
	w.enterZone(H.OUTSIDE)
end

function H.setNight(w, night)
	w.isDay = not night
	w.hour, w.minute = night and 22 or 13, 30
end

-- Frames drawn at a steady rate for some seconds (the benchmark measures them).
function H.play(w, seconds, fps)
	w.frames_for(seconds, 1 / fps)
end

-- Reads a file of the repository.
function H.read(path)
	local file = assert(io.open(H.ROOT .. path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

-- Reads a file of the addon (the same place, unless a changed copy of the addon is under test).
function H.readAddon(path)
	local file = assert(io.open(World.ADDON.dir .. path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

-- Every Lua file the .toc loads, in order.
function H.sources()
	return (World.tocFiles())
end

return H
