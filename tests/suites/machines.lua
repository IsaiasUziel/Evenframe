-- The first setup on different computers: screens of 60, 144 and 240 Hz with a slow, a
-- medium and a fast machine, and machines held back by a cap or by vertical sync.

local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

-- The rule, written here on its own: a whole number of refreshes per frame.
local function capFor(hz, target)
	return math.floor(hz / math.max(1, math.floor(hz / target + 0.5)))
end

local MACHINES = {
	{ name = "slow", fps = 24, tier = "light", reason = "slow", relief = 0.85 },
	{ name = "medium", fps = 55, tier = "medium", reason = "medium" },
	{ name = "fast", fps = 200, tier = "high" },
}
local SCREENS = {
	{ hz = 60, window = { x = 1920, y = 1080 } },
	{ hz = 144, window = { x = 2560, y = 1440 } },
	{ hz = 240, window = { x = 3840, y = 2160 } },
}
local LIGHT_TARGETS = { sharp = 50, balanced = 50, performance = 35, city = 35 }
-- Render scale of the light tier on each screen: sharp, balanced, performance, city.
local LIGHT_SCALES = {
	[60] = { 1, 1, 1, 1 },
	[144] = { 1, 1, 0.85, 1 },
	[240] = { 1, 0.75, 0.75, 0.75 },
}

for _, screen in ipairs(SCREENS) do
	for _, machine in ipairs(MACHINES) do
		scenario(("machines: %d Hz screen, %s computer (%d fps)"):format(screen.hz, machine.name, machine.fps), function()
			local w = World.New({ window = screen.window, vsync = "0", cvars = { componentTextureLevel = "0" } })
			local ns = w.ns
			local P, Setup = ns.Profiles, ns.Setup
			w.login()
			local db = ns.db
			Setup.SetHz(screen.hz)
			Setup.Measure()
			H.play(w, Setup.MEASURE_SECONDS + 1, machine.fps)
			w.advance(1)
			eq("0 writes before accepting", w.totalWrites(), 0)
			local advice = Setup.State().advice
			local atRefresh = machine.fps >= screen.hz * 0.97
			eq("recommended tier", advice.tier, machine.tier)
			if machine.name == "fast" then
				eq("reason", advice.reason, atRefresh and "refresh" or "fast")
				eq("target", advice.target, atRefresh and screen.hz or math.min(screen.hz, machine.fps))
				local text = Setup.AdviceText(advice)
				check("the words: reaches the refresh rate, or plenty", text:find(atRefresh and "already reaches the " .. screen.hz .. " Hz"
					or "is plenty", 1, true) ~= nil, text)
			else
				eq("reason", advice.reason, machine.reason)
				eq("target", advice.target, math.max(30, machine.fps))
			end
			eq("relief", tostring(advice.relief), tostring(machine.relief))
			eq("measured fps", math.floor(advice.fps + 0.5), machine.fps)
			eq("ceiling noted in the measurement", tostring(db.last.ceiling), atRefresh and "refresh" or "nil")

			check("accepted", Setup.Accept())
			Setup.Keep()
			eq("tier saved", P.Tier(), machine.tier)
			eq("refresh rate saved", db.hz, screen.hz)
			eq("first profile", db.active, "balanced")

			-- Caps: hz / n, from the fixed targets on light and from the measurement above it.
			local target = advice.target
			for _, id in ipairs(H.ORDER) do
				local want
				if machine.tier == "light" then
					want = capFor(screen.hz, LIGHT_TARGETS[id])
				elseif id == "city" then
					want = capFor(screen.hz, math.max(30, target * 0.7))
				else
					want = capFor(screen.hz, target)
				end
				eq("cap of " .. id, P.Cap(id), want)
				local frames = screen.hz / P.Cap(id)
				check("cap of " .. id .. " lasts a whole number of refreshes", math.floor(frames) == math.floor(screen.hz / P.Cap(id))
					and P.Cap(id) == math.floor(screen.hz / math.floor(frames)), P.Cap(id))
				check("cap of " .. id .. " never above the refresh rate", P.Cap(id) <= screen.hz)
			end
			if machine.tier ~= "light" then
				check("Performance never capped under Sharp", P.Cap("performance") >= P.Cap("sharp"))
			end

			-- Every profile: the cap and the scale really written.
			for index, id in ipairs(H.ORDER) do
				H.run(w, id)
				eq(id .. ": cap written", w.get("maxFPS") .. "/" .. w.get("useMaxFPS"), P.Cap(id) .. "/1")
				local scale = tonumber(w.get("RenderScale"))
				if machine.tier == "light" then
					local want = LIGHT_SCALES[screen.hz][index]
					if id == "performance" and machine.relief and machine.relief < want then
						want = machine.relief
					end
					eq(id .. ": light scale (pixel rule, plus relief in Performance)", scale, want)
				else
					eq(id .. ": full render scale whatever the screen", scale, 1)
				end
			end
			if machine.tier == "light" then
				eq("light: character textures at half resolution", w.get("componentTextureLevel"), "1")
			else
				eq(machine.tier .. ": character textures as the player had them", w.get("componentTextureLevel"), "0")
			end
			-- The benchmark afterwards judges against the new refresh rate.
			H.run(w, "balanced")
			w.slash("measure 5")
			H.play(w, 6, P.Cap("balanced"))
			w.advance(1)
			eq("a measurement sitting at the cap says so", tostring(db.last.ceiling), P.Cap("balanced") >= screen.hz * 0.97
				and "refresh" or "cap")
			check("and does not blame the computer", not w.logHas("lighter profile") and not w.logHas("does not reach"))
			w.finalChecks()
		end)
	end
end

scenario("machines: a cap or vertical sync is not mistaken for a slow computer", function()
	-- The player already capped the game at 60 on a 144 Hz screen.
	local w = World.New({ vsync = "0", cvars = { maxFPS = "60", useMaxFPS = "1" } })
	local Setup = w.ns.Setup
	w.login()
	Setup.SetHz(144)
	Setup.Measure()
	H.play(w, 21, 60)
	w.advance(1)
	local advice = Setup.State().advice
	eq("capped at 60: judged by what was measured", advice.tier .. "/" .. tostring(advice.limited) .. "/" .. tostring(advice.limit),
		"medium/cap/60")
	local _, ui = Setup.Debug()
	check("the window says the real limit is unknown", tostring(ui.body:GetText()):find("real limit of this computer is unknown", 1, true)
		~= nil, ui.body:GetText())
	check("chat: at the cap, with headroom", w.logHas("It sits at the cap (60 fps): there is headroom."))
	eq("no relief from a capped measurement", tostring(advice.relief), "nil")
	-- They know better: they pick High themselves.
	Setup.Choose("high")
	Setup.Accept()
	Setup.Keep()
	eq("their choice is applied", w.ns.Profiles.Tier() .. "/" .. w.get("graphicsShadowQuality"), "high/3")
	eq("the target is the measured one", w.ns.db.fpsTarget, 60)
	w.finalChecks()

	-- Vertical sync at half the refresh rate.
	local w2 = World.New({ vsync = "1" })
	local Setup2 = w2.ns.Setup
	w2.login()
	Setup2.SetHz(144)
	Setup2.Measure()
	H.play(w2, 21, 72)
	w2.advance(1)
	local advice2 = Setup2.State().advice
	eq("vertical sync at 72", advice2.tier .. "/" .. tostring(advice2.limited) .. "/" .. tostring(advice2.limit), "medium/vsync/72")
	eq("vsync was only read", w2.get("vsync") .. w2.count("vsync"), "10")
	Setup2.Accept()
	Setup2.Keep()
	eq("vsync never written", w2.get("vsync") .. w2.count("vsync"), "10")
	w2.finalChecks()

	-- Without vertical sync the same 72 fps is just the speed of the computer.
	local w3 = World.New({ vsync = "0" })
	w3.login()
	w3.ns.Setup.SetHz(144)
	w3.ns.Setup.Measure()
	H.play(w3, 21, 72)
	w3.advance(1)
	eq("no vsync: no limit noted", tostring(w3.ns.Setup.State().advice.limited), "nil")
	w3.finalChecks()

	-- A client that has no vsync CVar at all.
	local w4 = World.New({})
	w4.login()
	eq("no vsync CVar: nothing held it", tostring((w4.ns.Bench.Ceiling(72, nil, 144))), "nil")
	w4.finalChecks()
end)

scenario("machines: what holds the frame rate", function()
	local w = World.New({ vsync = "1" })
	local Bench = w.ns.Bench
	w.login()
	local function ceiling(fps, cap, hz)
		local kind, value = Bench.Ceiling(fps, cap, hz)
		return tostring(kind) .. "/" .. tostring(value)
	end
	eq("at the refresh rate", ceiling(60, nil, 60), "refresh/60")
	eq("within 3% of it", ceiling(58.3, nil, 60), "refresh/60")
	eq("just under that", ceiling(58, nil, 60), "nil/nil")
	eq("above the refresh rate", ceiling(200, nil, 144), "refresh/144")
	eq("the refresh rate wins over a cap at the same value", ceiling(144, 144, 144), "refresh/144")
	eq("at the cap", ceiling(48, 48, 144), "cap/48")
	eq("within 3% of the cap", ceiling(46.6, 48, 144), "cap/48")
	eq("under the cap", ceiling(40, 48, 144), "nil/nil")
	eq("vertical sync: half", ceiling(72, nil, 144), "vsync/72")
	eq("vertical sync: a third", ceiling(48, nil, 144), "vsync/48")
	eq("vertical sync: a quarter", ceiling(36, nil, 144), "vsync/36")
	eq("vertical sync: between steps", ceiling(60, nil, 144), "nil/nil")
	eq("no measurement", ceiling(nil, 48, 144), "nil/nil")
	eq("zero", ceiling(0, 48, 144), "nil/nil")
	w.raw("vsync", "0")
	eq("vertical sync off: 72 is just 72", ceiling(72, nil, 144), "nil/nil")
	w.finalChecks()
end)
