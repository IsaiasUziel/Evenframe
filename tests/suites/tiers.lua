-- Tiers: what light, medium and high write in each profile, and how switching behaves.

local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

-- Written by hand from the design, not read from the addon: a changed value must fail here.
-- view, environment, clutter, particles, liquid, spells, glow.
local WORLD = {
	light = {
		sharp = { 5, 5, 4, 3, 2, 2, 1 }, balanced = { 4, 4, 3, 2, 1, 1, 1 },
		performance = { 3, 2, 1, 1, 1, 0, 0 }, city = { 2, 2, 1, 1, 1, 0, 0 },
	},
	medium = {
		sharp = { 6, 6, 5, 3, 2, 2, 1 }, balanced = { 5, 5, 4, 3, 2, 1, 1 },
		performance = { 4, 3, 2, 2, 1, 1, 1 }, city = { 3, 3, 2, 1, 1, 1, 0 },
	},
	high = {
		sharp = { 7, 7, 6, 4, 2, 2, 1 }, balanced = { 6, 6, 5, 3, 2, 2, 1 },
		performance = { 5, 4, 3, 2, 2, 1, 1 }, city = { 4, 4, 3, 2, 1, 1, 1 },
	},
}
-- textures, shadows, ambient occlusion, depth effects, compute effects, filtering, background fps.
local COMMON = {
	light = { 2, 0, 0, 0, 1, 4, 15 },
	medium = { 2, 2, 1, 1, 1, 5, 30 },
	high = { 2, 3, 3, 3, 2, 5, 30 },
}
local WORLD_NAMES = { "graphicsViewDistance", "graphicsEnvironmentDetail", "graphicsGroundClutter",
	"graphicsParticleDensity", "graphicsLiquidDetail", "graphicsSpellDensity", "ffxGlow" }
local COMMON_NAMES = { "graphicsTextureResolution", "graphicsShadowQuality", "graphicsSSAO", "graphicsDepthEffects",
	"graphicsComputeEffects", "textureFilteringMode", "maxFPSBk" }
local RAID_NAMES = { "raidGraphicsViewDistance", "raidGraphicsEnvironmentDetail", "raidGraphicsGroundClutter",
	"raidGraphicsParticleDensity", "raidGraphicsLiquidDetail", "raidGraphicsSpellDensity" }

local function row(w, names)
	local out = {}
	for index, name in ipairs(names) do
		out[index] = tostring(tonumber(w.get(name)))
	end
	return table.concat(out, " ")
end

scenario("tiers: every value of every profile", function()
	for _, tier in ipairs(H.TIERS) do
		local w = H.Installed({ tier = tier, hz = 144, cvars = { shadowMode = "2", shadowSoft = "1" } })
		local ns = w.ns
		local P = ns.Profiles
		eq(tier .. ": tier in force", P.Tier(), tier)
		for round = 1, 2 do
			for _, id in ipairs(H.ORDER) do
				H.run(w, id)
				eq(("%s/%s: world values"):format(tier, id), row(w, WORLD_NAMES), table.concat(WORLD[tier][id], " "))
				eq(("%s/%s: common values"):format(tier, id), row(w, COMMON_NAMES), table.concat(COMMON[tier], " "))
				eq(("%s/%s: projected textures stay on"):format(tier, id), w.get("graphicsProjectedTextures"), "1")
				eq(("%s/%s: antialiasing is high FXAA"):format(tier, id), w.get("ffxAntiAliasingMode"), "2")
				-- What the benchmark takes as the expected values is the same thing.
				local expected = P.ExpectedValues(id)
				eq(("%s/%s: expected shadows"):format(tier, id), expected.graphicsShadowQuality, tostring(COMMON[tier][2]))
				eq(("%s/%s: expected view distance"):format(tier, id), expected.graphicsViewDistance, tostring(WORLD[tier][id][1]))
				if tier == "light" then
					eq(("light/%s: flat shadows"):format(id), w.get("shadowMode") .. w.get("shadowSoft"), "00")
					-- Raids and battlegrounds always get the City values.
					eq(("light/%s: raid values"):format(id), row(w, RAID_NAMES),
						table.concat({ 2, 2, 1, 1, 1, 0 }, " "))
					eq(("light/%s: raid settings on"):format(id), w.get("RAIDsettingsEnabled"), "1")
				else
					-- The flat values of the light tier were given back when it was left, and from
					-- then on the hidden shadow settings are the game's business.
					eq(("%s/%s: the hidden shadow settings are left to the game"):format(tier, id),
						w.get("shadowMode") .. w.get("shadowSoft") .. w.count("shadowMode") .. w.count("shadowSoft"), "2100")
					eq(("%s/%s: full render scale"):format(tier, id), w.get("RenderScale"), "1")
				end
			end
			if round == 1 then
				eq(tier .. ": animation of far characters only simplified in City", w.get("animFrameSkipLOD"), "1")
			end
		end
		-- Medium and high never cap Performance lower than Sharp.
		check(tier .. ": Performance never capped under Sharp", tier == "light" or P.Cap("performance") >= P.Cap("sharp"),
			P.CapsText())
		w.finalChecks()
	end
end)

scenario("tiers: character textures are pinned per tier and never flip between profiles", function()
	for _, original in ipairs({ "0", "1", "2" }) do
		local w = H.Installed({ cvars = { componentTextureLevel = original, RAIDcomponentTextureLevel = original } })
		local ns = w.ns
		local P = ns.Profiles
		eq("backup keeps the original " .. original, ns.db.backup.componentTextureLevel, original)
		eq("light pins 1 (original " .. original .. ")", w.get("componentTextureLevel") .. w.get("RAIDcomponentTextureLevel"), "11")
		for _, tier in ipairs({ "medium", "high" }) do
			H.run(w, "tier " .. tier)
			eq(tier .. " pins the original " .. original, w.get("componentTextureLevel") .. w.get("RAIDcomponentTextureLevel"),
				original .. original)
			eq(tier .. ": PinnedTexture", P.PinnedTexture(), tonumber(original))
			w.resetWrites()
			for _ = 1, 2 do
				H.cycle(w)
			end
			eq(tier .. ": 0 writes of it across profiles and capitals (original " .. original .. ")",
				w.count("componentTextureLevel") + w.count("RAIDcomponentTextureLevel"), 0)
			for _, id in ipairs(H.ORDER) do
				eq(tier .. ": expected value in " .. id, P.ExpectedValues(id).componentTextureLevel, original)
			end
		end
		H.run(w, "tier light")
		eq("back on light: 1", w.get("componentTextureLevel"), "1")
		w.finalChecks()
	end
	-- A backup that never had it (taken when the client lacked the CVar): the game default.
	local w = H.Installed({ defaults = { componentTextureLevel = "0" } })
	w.ns.db.backup.componentTextureLevel = nil
	w.backup0 = H.deepcopy(w.ns.db.backup)
	H.run(w, "tier medium")
	eq("no original: the game default", w.get("componentTextureLevel"), "0")
	w.finalChecks()
	-- A client without the CVar: nothing fails and nothing is written.
	local w2 = H.Installed({ missing = { "componentTextureLevel", "RAIDcomponentTextureLevel" } })
	H.run(w2, "tier high")
	H.cycle(w2)
	eq("client without the CVar: high tier applied", w2.get("graphicsShadowQuality"), "3")
	w2.finalChecks()
end)

scenario("tiers: switching, undo and saved setups", function()
	local w = H.Installed({ hz = 144, cvars = { componentTextureLevel = "0" } })
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	local db = ns.db
	local undo = H.undoCount(w)
	local from = #w.log + 1
	w.slash("tier")
	check("/ef tier alone says the tier", w.logHas("Quality tier: ", from) and w.logHas("Light", from))
	w.slash("tier enormous")
	check("unknown tier: usage", w.logHas("Choose: /ef tier light | medium | high", from))
	eq("unknown tier: nothing changes", P.Tier() .. H.undoCount(w), "light" .. undo)

	H.run(w, "tier medium")
	eq("medium", P.Tier() .. "/" .. db.tier, "medium/medium")
	eq("applied at once to the active profile", db.active .. "/" .. w.get("graphicsShadowQuality") .. "/" .. w.get("RenderScale"),
		"balanced/2/1")
	eq("one undo step", H.undoCount(w), undo + 1)
	eq("undo label", State.UndoLabel(), "Tier: Medium")
	check("chat line", w.logHas("Tier |cffffd200Medium|r", from))
	w.resetWrites()
	H.run(w, "tier medium")
	eq("the same tier again: nothing", w.totalWrites() .. "/" .. H.undoCount(w), "0/" .. (undo + 1))
	H.run(w, "tier h")
	eq("short name", P.Tier(), "high")
	H.run(w, "tier MEDIUM")
	eq("any case", P.Tier(), "medium")
	H.run(w, "tier high")
	eq("and high again", P.Tier(), "high")

	-- Undo goes back one tier at a time, values included.
	H.run(w, "undo")
	eq("undo: medium again", P.Tier() .. "/" .. w.get("graphicsShadowQuality") .. "/" .. w.get("graphicsSSAO"), "medium/2/1")
	H.run(w, "undo")
	eq("undo: high (the short name step)", P.Tier(), "high")
	H.run(w, "undo")
	H.run(w, "undo")
	eq("undo to the start: light", P.Tier() .. "/" .. w.get("graphicsShadowQuality") .. "/" .. w.get("RenderScale") .. "/"
		.. w.get("componentTextureLevel"), "light/0/1/1")

	-- A saved setup brings its tier back.
	H.run(w, "tier high")
	H.run(w, "sharp")
	H.run(w, "save High and sharp")
	local saved = db.snapshots[#db.snapshots]
	eq("the saved setup stores the tier", saved.state.tier, "high")
	H.run(w, "tier light")
	H.run(w, "performance")
	eq("changed", P.Tier() .. "/" .. db.active .. "/" .. w.get("graphicsShadowQuality"), "light/performance/0")
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("saved setup applied: tier, profile and values", P.Tier() .. "/" .. db.active .. "/" .. w.get("graphicsShadowQuality")
		.. "/" .. w.get("graphicsViewDistance"), "high/sharp/3/7")
	-- A capture from before tiers existed (no tier stored) leaves the tier alone.
	local old = State.Capture("old")
	old.state.tier, old.state.raidPreset, old.state.fpsTarget, old.state.scaleRelief = nil, nil, nil, nil
	old.cvars.Gamma = "1.3"
	db.undo[#db.undo + 1] = old
	H.run(w, "undo")
	eq("capture without a tier: the tier stays", P.Tier(), "high")
	check("and it was applied", H.near(w.get("Gamma"), 1.3), w.get("Gamma"))

	-- Restore gives everything back and pauses; the tier choice survives for the next profile.
	H.run(w, "restore")
	eq("restore: original textures", w.get("componentTextureLevel"), "0")
	eq("restore: paused", tostring(db.active), "nil")
	H.run(w, "balanced")
	eq("after restore: the tier is still the chosen one", P.Tier() .. "/" .. w.get("graphicsShadowQuality"), "high/3")

	-- Not while measuring.
	w.slash("compare")
	w.slash("tier light")
	eq("no tier change during a measurement", P.Tier(), "high")
	w.slash("stop")
	w.advance(3)
	-- In combat the choice is saved and written afterwards.
	w.enterCombat()
	w.slash("tier light")
	w.advance(1)
	eq("combat: saved at once", P.Tier(), "light")
	eq("combat: not written yet", w.get("graphicsShadowQuality"), "3")
	w.leaveCombat()
	eq("combat: written afterwards", w.get("graphicsShadowQuality"), "0")
	w.finalChecks()

	-- The tier survives a reload and is not applied again.
	H.run(w, "tier medium")
	local again = H.Reload(w)
	again.login()
	again.advance(10)
	eq("next session: tier kept", again.ns.Profiles.Tier(), "medium")
	eq("next session: 0 writes", again.totalWrites(), 0)
	again.finalChecks()
end)

scenario("tiers: leaving the light tier gives the hidden shadow settings back", function()
	local w = H.Installed({ cvars = { shadowMode = "3", shadowSoft = "1", RAIDshadowMode = "2", RAIDshadowSoft = "1" },
		extra = { RAIDshadowMode = { "2", "2" }, RAIDshadowSoft = { "1", "1" } } })
	local ns = w.ns
	local P = ns.Profiles
	local db = ns.db
	eq("light: flat shadows", w.get("shadowMode") .. w.get("shadowSoft") .. w.get("RAIDshadowMode") .. w.get("RAIDshadowSoft"), "0000")
	H.run(w, "tier medium")
	eq("medium: the player's own hidden shadow settings", w.get("shadowMode") .. w.get("shadowSoft") .. w.get("RAIDshadowMode")
		.. w.get("RAIDshadowSoft"), "3121")
	-- They were written before the quality controls, so anything the game derives from the
	-- shadow quality control afterwards is what stays.
	local order = {}
	for index, line in ipairs(w.writeLog) do
		local name = line:match("^(.-):")
		order[name] = order[name] or index
	end
	check("hidden shadow settings first, shadow quality after", order.shadowMode and order.graphicsShadowQuality
		and order.shadowMode < order.graphicsShadowQuality and order.shadowSoft < order.graphicsShadowQuality)
	w.resetWrites()
	H.cycle(w)
	H.run(w, "tier high")
	eq("from then on they are never written", w.count("shadowMode") + w.count("shadowSoft") + w.count("RAIDshadowMode")
		+ w.count("RAIDshadowSoft"), 0)
	H.run(w, "tier light")
	eq("light again: flat", w.get("shadowMode") .. w.get("shadowSoft"), "00")
	H.run(w, "undo")
	eq("undo: as on high", w.get("shadowMode") .. w.get("shadowSoft"), "31")

	-- A Lab saving on one of them keeps ruling; only what lies underneath changes.
	H.run(w, "tier light")
	P.SetOverrides({ shadowSoft = 0 }, { "shadowSoft" })
	w.advance(3)
	H.run(w, "tier medium")
	eq("with a Lab saving: it still rules", w.get("shadowSoft"), "0")
	eq("what lies underneath is the player's own value", tostring(db.overrideBase.shadowSoft), "1")
	eq("the other one is given back", w.get("shadowMode"), "3")
	P.ClearOverrides()
	w.advance(3)
	eq("saving removed: the player's own value", w.get("shadowSoft"), "1")
	w.finalChecks()

	-- The game derives them again one frame after the control is written: its values stay.
	local w2 = H.Installed({ cvars = { shadowMode = "3", shadowSoft = "0" }, derive = "delayed" })
	H.run(w2, "tier high")
	eq("the game's derived values win", w2.get("shadowMode") .. w2.get("shadowSoft"), "21")
	w2.advance(10)
	eq("and the addon does not fight them", w2.get("shadowMode") .. w2.get("shadowSoft"), "21")
	H.run(w2, "tier light")
	w2.advance(3)
	eq("light re-asserts its flat shadows over the game's", w2.get("shadowMode") .. w2.get("shadowSoft"), "00")
	w2.finalChecks()

	-- In combat everything waits, in the same order.
	local w3 = H.Installed({ cvars = { shadowMode = "3", shadowSoft = "1" } })
	w3.enterCombat()
	w3.slash("tier medium")
	w3.advance(2)
	eq("combat: nothing written yet", w3.get("shadowMode") .. w3.get("graphicsShadowQuality"), "00")
	w3.leaveCombat()
	eq("combat over: given back and applied", w3.get("shadowMode") .. w3.get("shadowSoft") .. w3.get("graphicsShadowQuality"), "312")
	w3.finalChecks()

	-- The first setup on a computer where no profile was ever applied: the hidden shadow
	-- settings are still the player's own, so there is nothing to give back.
	local w4 = World.New({ cvars = { shadowMode = "1", shadowSoft = "0" } })
	w4.login()
	local Setup = w4.ns.Setup
	Setup.SetHz(144)
	Setup.Measure()
	H.play(w4, 21, 60)
	w4.advance(1)
	Setup.Accept()
	eq("first setup on medium: hidden shadow settings untouched", w4.get("shadowMode") .. w4.get("shadowSoft")
		.. w4.count("shadowMode") .. w4.count("shadowSoft"), "1000")
	Setup.Keep()
	w4.finalChecks()
end)

scenario("tiers: raid and battleground values are forced on light and optional above", function()
	local w = H.Installed({ cvars = { raidGraphicsViewDistance = "8", raidGraphicsShadowQuality = "3",
		raidGraphicsSSAO = "2", RAIDsettingsEnabled = "0", RAIDcomponentTextureLevel = "2", componentTextureLevel = "2" } })
	local ns = w.ns
	local P = ns.Profiles
	local db = ns.db
	check("light: forced", P.RaidPreset() and P.RaidPresetForced())
	eq("light: City values in raids", w.get("raidGraphicsViewDistance") .. w.get("raidGraphicsShadowQuality")
		.. w.get("RAIDsettingsEnabled"), "201")
	local from = #w.log + 1
	local undo = H.undoCount(w)
	w.slash("raid off")
	check("light: cannot be switched off, and says why", P.RaidPreset() and w.logHas("always uses the City values", from))
	eq("light: no undo step for that", H.undoCount(w), undo)

	-- Leaving light gives the raid settings back to the player.
	H.run(w, "tier medium")
	check("medium: optional and off", not P.RaidPreset() and not P.RaidPresetForced())
	eq("medium: raid settings back to the player's", w.get("raidGraphicsViewDistance") .. w.get("raidGraphicsShadowQuality")
		.. w.get("raidGraphicsSSAO") .. w.get("RAIDsettingsEnabled"), "8320")
	eq("medium: raid character textures pinned like the rest", w.get("RAIDcomponentTextureLevel"), "2")
	w.resetWrites()
	H.cycle(w)
	local raidWrites = 0
	for key, count in pairs(w.writes) do
		if key:find("^raid") then
			raidWrites = raidWrites + count
		end
	end
	eq("medium, option off: profiles never write a raid setting", raidWrites, 0)

	-- Switched on: the City values of this tier.
	undo = H.undoCount(w)
	H.run(w, "raid on")
	check("medium: on", P.RaidPreset() and db.raidPreset == true)
	eq("medium: City values of the medium tier", w.get("raidGraphicsViewDistance") .. w.get("raidGraphicsEnvironmentDetail")
		.. w.get("raidGraphicsShadowQuality") .. w.get("raidGraphicsSSAO") .. w.get("RAIDsettingsEnabled"), "33211")
	eq("one undo step", H.undoCount(w), undo + 1)
	H.run(w, "tier high")
	eq("high keeps the option and uses its own City values", w.get("raidGraphicsViewDistance") .. w.get("raidGraphicsShadowQuality"),
		"43")
	H.run(w, "raid")
	check("toggle: off", not P.RaidPreset())
	eq("off: given back", w.get("raidGraphicsViewDistance") .. w.get("raidGraphicsShadowQuality"), "83")
	H.run(w, "undo")
	check("undo: on again", P.RaidPreset())
	eq("undo: values", w.get("raidGraphicsViewDistance"), "4")
	H.run(w, "raid off")
	check("off by word", not P.RaidPreset())

	-- Inside an instance neither the tier nor the option may change: the raid settings are
	-- what the game is drawing with.
	w.instance = true
	from = #w.log + 1
	w.resetWrites()
	H.run(w, "tier light")
	eq("inside an instance: tier unchanged", P.Tier(), "high")
	H.run(w, "raid on")
	check("inside an instance: option unchanged", not P.RaidPreset())
	check("inside an instance: says why", w.logCount("outside dungeons, raids and battlegrounds", from) == 2)
	eq("inside an instance: 0 writes", w.totalWrites(), 0)
	-- A profile change inside an instance leaves every raid setting alone, on any tier.
	H.run(w, "performance")
	raidWrites = 0
	for key, count in pairs(w.writes) do
		if key:find("^raid") then
			raidWrites = raidWrites + count
		end
	end
	eq("inside an instance: a profile change writes no raid setting", raidWrites, 0)
	w.instance = false
	H.run(w, "tier light")
	eq("outside: light again forces them", w.get("raidGraphicsViewDistance") .. w.get("RAIDsettingsEnabled"), "21")
	w.finalChecks()
end)

scenario("tiers: values step down to what the game supports here", function()
	local function supports(limits)
		return function(name, value)
			local limit = limits[name:gsub("^raid", ""):lower()]
			return not (limit and tonumber(value) > limit)
		end
	end
	-- A card without the top shadow levels, with light ambient occlusion only and 8x filtering.
	local w = H.Installed({ supports = supports({ graphicsshadowquality = 2, graphicsssao = 1, texturefilteringmode = 4,
		graphicsviewdistance = 5, graphicsdeptheffects = 0 }) })
	local ns = w.ns
	H.run(w, "tier high")
	H.run(w, "sharp")
	eq("high, limited card: shadows step down to 2", w.get("graphicsShadowQuality"), "2")
	eq("ambient occlusion steps down to 1", w.get("graphicsSSAO"), "1")
	eq("filtering steps down to 8x", w.get("textureFilteringMode"), "4")
	eq("view distance steps down to 5", w.get("graphicsViewDistance"), "5")
	eq("depth effects step down to off", w.get("graphicsDepthEffects"), "0")
	eq("what is supported stays as designed", w.get("graphicsEnvironmentDetail") .. w.get("graphicsGroundClutter"), "76")
	check("nothing was reported as unsupported", next(ns.diag.unsupported) == nil)
	w.finalChecks()

	-- Only "off" and the broken level are supported for shadows: it goes to 0, never to 1.
	local w2 = H.Installed({ supports = supports({ graphicsshadowquality = 1 }) })
	H.run(w2, "tier high")
	eq("shadows never stop at 1", w2.get("graphicsShadowQuality"), "0")
	H.run(w2, "raid on")
	eq("nor in raids", w2.get("raidGraphicsShadowQuality"), "0")
	w2.finalChecks()

	-- A client without those checks: the designed values.
	local w3 = H.Installed({ tier = "high", profile = "sharp" })
	eq("no checks available: designed values", w3.get("graphicsShadowQuality") .. w3.get("graphicsSSAO")
		.. w3.get("textureFilteringMode"), "335")
	w3.finalChecks()
end)

scenario("tiers: render scale and caps", function()
	-- Light follows the pixel count of the screen; medium and high never do.
	local expected = {
		["1920x1080"] = { light = "1/1/1/1", other = "1/1/1/1" },
		["2560x1440"] = { light = "1/1/0.85/1", other = "1/1/1/1" },
		["3840x2160"] = { light = "1/0.75/0.75/0.75", other = "1/1/1/1" },
	}
	for size, want in pairs(expected) do
		local x, y = size:match("(%d+)x(%d+)")
		local w = H.Installed({ window = { x = tonumber(x), y = tonumber(y) }, hz = 60 })
		local P = w.ns.Profiles
		local function scales()
			local out = {}
			for index, id in ipairs(H.ORDER) do
				H.run(w, id)
				out[index] = tostring(tonumber(w.get("RenderScale")))
				eq(("%s %s %s: P.Scale agrees"):format(size, P.Tier(), id), P.Scale(id), tonumber(w.get("RenderScale")))
			end
			return table.concat(out, "/")
		end
		eq(size .. " light: scale per profile", scales(), want.light)
		H.run(w, "tier medium")
		eq(size .. " medium: scale per profile", scales(), want.other)
		H.run(w, "tier high")
		eq(size .. " high: scale per profile", scales(), want.other)
		w.finalChecks()
	end

	-- Caps. Light: fixed targets (50 and 35). Medium and high without a measurement: 60 and 120,
	-- never above the refresh rate; City at 70% of it.
	local w = H.Installed({ hz = 144 })
	local P = w.ns.Profiles
	local db = w.ns.db
	eq("light at 144 Hz", P.CapsText(), "Sharp 48, Balanced 48, Performance 36, City 36")
	H.run(w, "tier medium")
	eq("medium at 144 Hz, no measurement", P.CapsText(), "Sharp 72, Balanced 72, Performance 72, City 48")
	H.run(w, "tier high")
	eq("high at 144 Hz, no measurement", P.CapsText(), "Sharp 144, Balanced 144, Performance 144, City 72")
	H.run(w, "hz 60")
	eq("high at 60 Hz: never above the refresh rate", P.CapsText(), "Sharp 60, Balanced 60, Performance 60, City 60")
	eq("the cap is written", w.get("maxFPS") .. w.get("useMaxFPS"), "601")
	db.fpsTarget = 45
	H.run(w, "hz 144")
	eq("a measured 45 fps at 144 Hz", P.CapsText(), "Sharp 48, Balanced 48, Performance 48, City 28")
	db.fpsTarget = 12
	eq("the target never goes under 30", P.CapsText(), "Sharp 28, Balanced 28, Performance 28, City 28")
	db.fpsTarget = 500
	eq("nor over the refresh rate", P.CapsText(), "Sharp 144, Balanced 144, Performance 144, City 144")
	db.fpsTarget = nil
	-- A cap typed by the player still wins, on any tier.
	H.run(w, "performance")
	H.run(w, "cap 40")
	eq("custom cap", P.Cap("performance") .. "/" .. w.get("maxFPS"), "40/40")
	H.run(w, "tier light")
	eq("custom cap survives a tier change", P.Cap("performance"), 40)
	H.run(w, "cap auto")
	eq("automatic again", P.Cap("performance"), 36)
	-- Every cap is the refresh rate divided by a whole number.
	for _, hz in ipairs({ 48, 60, 75, 100, 120, 144, 165, 240, 360 }) do
		for target = 20, 200, 7 do
			local cap = P.CapForHz(hz, target)
			local frames = math.floor(hz / cap)
			check(("cap %d at %d Hz is hz/n"):format(cap, hz), cap == math.floor(hz / frames) and cap <= hz and cap >= 1)
		end
	end

	-- Scale relief: only Performance, only when a measurement asked for it.
	local small = H.Installed({ window = { x = 1920, y = 1080 }, profile = "performance" })
	local SP = small.ns.Profiles
	eq("1080p, light, no measurement: Performance at 100%", small.get("RenderScale"), "1")
	eq("no relief saved", tostring(SP.ScaleRelief()), "nil")
	small.ns.db.scaleRelief = 0.85
	H.run(small, "sharp")
	eq("relief: Sharp stays at 100%", small.get("RenderScale"), "1")
	H.run(small, "balanced")
	eq("relief: Balanced stays at 100%", small.get("RenderScale"), "1")
	H.run(small, "performance")
	eq("relief: Performance at 85%", small.get("RenderScale"), "0.85")
	eq("relief: with the upscaler", small.get("ResampleQuality"), "3")
	H.run(small, "city")
	eq("relief: City unaffected", small.get("RenderScale"), "1")
	H.run(small, "tier medium")
	H.run(small, "performance")
	eq("relief also applies on medium", small.get("RenderScale"), "0.85")
	small.ns.db.scaleRelief = 3
	eq("a nonsense relief is ignored", tostring(SP.ScaleRelief()), "nil")
	small.finalChecks()
	-- On a screen where light already goes lower, the lower scale wins.
	local big = H.Installed({ window = { x = 3840, y = 2160 }, profile = "performance" })
	big.ns.db.scaleRelief = 0.85
	H.run(big, "sharp")
	H.run(big, "performance")
	eq("4K, light: the pixel rule already goes lower", big.get("RenderScale"), "0.75")
	big.finalChecks()
	w.finalChecks()
end)

scenario("tiers: the panel", function()
	local w = H.Installed({ tooltips = true })
	local ns = w.ns
	local P, Panel = ns.Profiles, ns.Panel
	Panel.Show("profiles")
	local ui = Panel.Ui("profiles")
	eq("three tiers offered, by id", #ui.tier.buttons .. ":" .. ui.tier.buttons[1].value .. " " .. ui.tier.buttons[2].value
		.. " " .. ui.tier.buttons[3].value, "3:light medium high")
	check("light selected", ui.tier.buttons[1].selected and not ui.tier.buttons[2].selected)
	check("raid checkbox: ticked and locked on light", ui.raid:GetChecked() and not ui.raid:IsEnabled())
	w.click(ui.tier.buttons[2])
	w.advance(3)
	eq("click: medium", P.Tier() .. "/" .. w.get("graphicsShadowQuality"), "medium/2")
	check("medium selected", ui.tier.buttons[2].selected and not ui.tier.buttons[1].selected)
	check("description of the tier shown", tostring(ui.tierText:GetText()):find("good shadows", 1, true) ~= nil, ui.tierText:GetText())
	check("raid checkbox: free and unticked on medium", not ui.raid:GetChecked() and ui.raid:IsEnabled())
	w.click(ui.raid, true)
	w.advance(3)
	check("raid option on from the checkbox", P.RaidPreset() and ui.raid:GetChecked())
	w.click(ui.raid, false)
	w.advance(3)
	check("and off", not P.RaidPreset())
	check("status line names the tier", tostring(ui.status:GetText()):find("Medium", 1, true) ~= nil, ui.status:GetText())
	check("tooltips render", w.hoverAll() > 20)
	w.finalChecks()
end)
