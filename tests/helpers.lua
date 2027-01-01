local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
local World = dofile(HERE .. "/world.lua")

local H = { World = World, HERE = HERE, ROOT = HERE .. "/../" }
H.check, H.eq, H.near, H.scenario = World.check, World.eq, World.near, World.scenario
H.deepcopy, H.deepequal = World.deepcopy, World.deepequal

H.ORDER = { "sharp", "balanced", "performance", "city" }
H.TIERS = { "light", "medium", "high" }
H.EXTRAS = { "bloomUserMult", "ffxDeath", "ffxNether", "cameraDistanceMaxZoomFactor" }
H.CAPITAL, H.OTHER_CAPITAL, H.OUTSIDE = "Stormwind City", "Orgrimmar", "Quiet Meadow"

function H.run(w, command)
	w.slash(command)
	w.advance(3)
end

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

function H.play(w, seconds, fps)
	w.frames_for(seconds, 1 / fps)
end

function H.read(path)
	local file = assert(io.open(H.ROOT .. path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

function H.readAddon(path)
	local file = assert(io.open(World.ADDON.dir .. path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

function H.sources()
	return (World.tocFiles())
end

return H
