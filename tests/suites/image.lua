-- The Image tab: looks (brightness, contrast and gamma as a set), the keep-or-revert trial,
-- and the effect preferences, each of which writes only its own setting and holds through
-- profile changes, capitals and the game re-deriving hidden settings.

local H = ...
local World, check, eq, near, scenario = H.World, H.check, H.eq, H.near, H.scenario
local look, lookOf, undoCount, cycle = H.look, H.lookOf, H.undoCount, H.cycle

local EXTRAS, ORDER = H.EXTRAS, H.ORDER
local BLOOM, CAM, AA, RQ, RAS = "bloomUserMult", "cameraDistanceMaxZoomFactor", "ffxAntiAliasingMode", "ResampleQuality",
	"ResampleAlwaysSharpen"
local WD, RAIDWD = "weatherDensity", "RAIDweatherDensity"
local OWN = { Brightness = "47", Contrast = "58", Gamma = "1.1" }

-- Someone who used the addon before looks and effects existed, with an old saved setup whose
-- gamma is 1.2.
local function veteran(opts)
	opts = opts or {}
	-- A window with many pixels, so that Balanced and Performance lower the render scale and
	-- the resampling choice has something to act on.
	opts.window = opts.window or { x = 3840, y = 2160 }
	opts.mutate = function(saved)
		saved.snapshots[1].cvars.Gamma = "1.2"
	end
	return H.Veteran(opts)
end

local function custom(db)
	return ("%s/%s/%s"):format(tostring(db.customDay.Brightness), tostring(db.customDay.Contrast), tostring(db.customDay.Gamma))
end

scenario("image: your own brightness, contrast and gamma become the day Custom look", function()
	local w = veteran({ manual = OWN })
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	eq("day look", db.lookDay, "custom")
	eq("custom values", custom(db), "47/58/1.1")
	eq("no night look stored", tostring(db.lookNight), "nil")
	eq("default night look", P.Style("night"), "night")
	eq("automatic night off", db.nightAuto, false)
	eq("0 writes of brightness, contrast and gamma", H.pictureWrites(w), 0)
	eq("the image does not change", look(w), "47/58/1.1")
	eq("period", P.Period(), "day")
	eq("0 effects written", H.extraWrites(w), 0)
	for _, id in ipairs(ORDER) do
		H.run(w, id)
	end
	eq("profiles do not write the look", H.pictureWrites(w), 0)
	eq("the image is the same after 4 profiles", look(w), "47/58/1.1")
	-- The next session with another gamma set by hand: not adopted a second time.
	w.raw("Gamma", "1.6")
	local w2 = H.Reload(w)
	w2.login()
	eq("not adopted twice", w2.ns.db.customDay.Gamma, 1.1)
	eq("and nothing is written at login", H.pictureWrites(w2), 0)
	eq("the gamma set by hand is respected", w2.get("Gamma"), "1.6")
	w.finalChecks()
	w2.finalChecks()
end)

scenario("image: a new install, and a client without gamma", function()
	local w = World.New({ cvars = { Brightness = "52", Contrast = "49", Gamma = "0.9" } })
	w.login()
	local db = w.ns.db
	eq("new install: Custom", db.lookDay, "custom")
	eq("new install: values", custom(db), "52/49/0.9")
	for _, name in ipairs(EXTRAS) do
		check("a new backup holds " .. name, db.backup[name] ~= nil)
	end
	eq("nothing managed yet", tostring(db.previous), "nil")
	w.finalChecks()

	local w3 = veteran({ missing = { "Gamma" } })
	w3.login()
	eq("no gamma: nothing adopted", tostring(w3.ns.db.customDay), "nil")
	H.run(w3, "look vivid")
	eq("no gamma: the look writes what exists", w3.get("Contrast"), "65")
	H.run(w3, "diag")
	w3.finalChecks()
end)

scenario("image: effects, their values, profiles, capitals and undo", function()
	local w = veteran({ cvars = { [WD] = "2", [RAIDWD] = "1" } })
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	eq("active profile", db.active, "balanced")
	eq("start: high edge smoothing", w.get(AA), "2")
	eq("start: FSR", w.get(RQ), "3")
	eq("start: sharpening only when resampling", w.get(RAS), "0")
	local undo0 = undoCount(w)

	-- Edge smoothing
	for _, value in ipairs({ 0, 1, 2, 1 }) do
		P.SetAntiAlias(value)
		w.advance(3)
		eq("smoothing " .. value .. ": setting", w.get(AA), tostring(value))
		eq("smoothing " .. value .. ": preference", tostring(db.antialias), value == 2 and "nil" or tostring(value))
	end
	eq("smoothing: one undo step per change", undoCount(w), undo0 + 4)
	for _, value in ipairs({ 3, 4, -1, 1.5, "x" }) do
		P.SetAntiAlias(value)
		w.advance(3)
		eq("smoothing " .. tostring(value) .. " is not offered: setting untouched", w.get(AA), "1")
	end
	eq("invalid smoothing: no undo steps", undoCount(w), undo0 + 4)
	w.resetWrites()
	cycle(w)
	eq("smoothing: holds through profiles and capitals", w.get(AA), "1")
	eq("smoothing: not rewritten on a profile change", w.count(AA), 0)

	-- Resampling
	P.SetResample(1)
	w.advance(3)
	eq("bilinear: setting", w.get(RQ), "1")
	eq("bilinear: preference", db.resample, 1)
	P.SetResample(2)
	w.advance(3)
	eq("bicubic: setting", w.get(RQ), "2")
	w.resetWrites()
	H.run(w, "sharp")
	eq("Sharp (100%): does not write the resampling", w.count(RQ), 0)
	P.SetResample(1)
	w.advance(3)
	eq("Sharp (100%): changing it does not write it either", w.count(RQ), 0)
	check("Sharp: says there is no resampling", w.logHas("there is no resampling"))
	H.run(w, "performance")
	eq("Performance: uses the choice", w.get(RQ), "1")
	P.SetResample(3)
	w.advance(3)
	eq("FSR: setting", w.get(RQ), "3")
	eq("FSR: stored as untouched", tostring(db.resample), "nil")
	P.SetResample(0)
	P.SetResample(4)
	w.advance(3)
	eq("invalid resampling: untouched", w.get(RQ), "3")

	-- Sharpen at 100% too
	P.SetAlwaysSharpen(true)
	w.advance(3)
	eq("sharpen at 100%: setting", w.get(RAS), "1")
	cycle(w)
	eq("sharpen at 100%: holds through profiles", w.get(RAS), "1")
	P.SetAlwaysSharpen(false)
	w.advance(3)
	eq("sharpen at 100% unticked: setting", w.get(RAS), "0")
	eq("sharpen at 100% unticked: untouched", tostring(db.alwaysSharpen), "nil")

	-- Rain and snow
	eq("weather untouched: as the game left it", w.get(WD) .. "/" .. w.get(RAIDWD), "2/1")
	w.resetWrites()
	cycle(w)
	eq("weather untouched: never written", w.count(WD) + w.count(RAIDWD), 0)
	for _, value in ipairs({ 3, 0, 1 }) do
		P.SetWeather(value)
		w.advance(3)
		eq("weather " .. value .. ": setting", w.get(WD), tostring(value))
		eq("weather " .. value .. ": raid", w.get(RAIDWD), tostring(value))
	end
	eq("weather: remembers what the game had decided", db.weatherBase[WD] .. "/" .. db.weatherBase[RAIDWD], "2/1")
	cycle(w)
	eq("weather: holds through profiles and capitals", w.get(WD) .. "/" .. w.get(RAIDWD), "1/1")
	P.SetWeather(7)
	eq("invalid weather: untouched", db.weather, 1)
	P.SetWeather("auto")
	w.advance(3)
	eq("automatic weather: what the game had is back", w.get(WD) .. "/" .. w.get(RAIDWD), "2/1")
	eq("automatic weather: untouched", tostring(db.weather) .. tostring(db.weatherBase), "nilnil")
	w.resetWrites()
	cycle(w)
	eq("automatic weather: no longer written", w.count(WD) + w.count(RAIDWD), 0)

	-- Grey filter on death
	eq("grey untouched", w.get("ffxDeath") .. w.get("ffxNether"), "11")
	P.SetNoGrey(true)
	w.advance(3)
	eq("no grey: both at 0", w.get("ffxDeath") .. w.get("ffxNether"), "00")
	eq("no grey: notes how they were", db.previous.ffxDeath .. db.previous.ffxNether, "11")
	cycle(w)
	eq("no grey: holds through profiles", w.get("ffxDeath") .. w.get("ffxNether"), "00")
	P.SetNoGrey(false)
	w.advance(3)
	eq("grey back: default values", w.get("ffxDeath") .. w.get("ffxNether"), "11")
	eq("grey back: untouched", tostring(db.noGrey), "nil")
	w.raw("ffxDeath", "0") -- the player changes it by hand
	w.resetWrites()
	cycle(w)
	eq("grey back: the addon no longer touches it", w.get("ffxDeath") .. "/" .. w.count("ffxDeath"), "0/0")

	-- Bloom and camera (live sliders)
	P.SetLive("bloom", 0.4)
	w.advance(3)
	eq("bloom: setting", w.get(BLOOM), "0.4")
	eq("bloom: notes how it was", db.previous[BLOOM], "1")
	P.SetLive("bloom", 7)
	w.advance(3)
	eq("bloom: never outside 0-1", w.get(BLOOM), "1")
	P.SetLive("bloom", 0.3)
	P.SetLive("camera", 2.0)
	w.advance(3)
	eq("camera: setting", w.get(CAM), "2")
	eq("camera: notes how it was", db.previous[CAM], "2.6")
	P.SetLive("camera", 9)
	w.advance(3)
	eq("camera: never above 2.6", w.get(CAM), "2.6")
	P.SetLive("camera", 0.2)
	w.advance(3)
	eq("camera: never below 1", w.get(CAM), "1")
	P.SetLive("camera", 1.8)
	w.advance(3)
	w.resetWrites()
	cycle(w)
	eq("bloom and camera: hold through profiles and capitals", w.get(BLOOM) .. "/" .. w.get(CAM), "0.3/1.8")
	eq("bloom and camera: not rewritten", w.count(BLOOM) + w.count(CAM), 0)
	w.raw(BLOOM, "1") -- another addon or /console moves it
	H.run(w, "performance")
	eq("bloom: the profile puts it back", w.get(BLOOM), "0.3")
	P.SetLive("nothing", 1)
	eq("an unknown slider does nothing", w.get(BLOOM), "0.3")

	-- Undoing the discrete changes
	P.SetAntiAlias(0)
	w.advance(3)
	H.run(w, "undo")
	eq("undo smoothing: setting", w.get(AA), "1")
	eq("undo smoothing: preference", db.antialias, 1)
	P.SetNoGrey(true)
	w.advance(3)
	H.run(w, "undo")
	eq("undo no grey: preference", tostring(db.noGrey), "nil")
	P.SetWeather(3)
	w.advance(3)
	H.run(w, "undo")
	eq("undo weather: preference", tostring(db.weather), "nil")
	eq("undo weather: setting", w.get(WD), "2")
	H.run(w, "diag")
	check("diagnosis: lists the effects", w.logHas("Effects: bloom 0.3") and w.logHas("edge smoothing low")
		and w.logHas("Effects now: bloomUserMult=0.3"))
	w.finalChecks()
end)

scenario("image: effects are re-asserted after the game re-derives", function()
	-- A frame after a control is written, the game overwrites the hidden ones (the chosen too).
	local w = veteran({ cvars = { [WD] = "2", [RAIDWD] = "1" },
		stomp = { [WD] = "2", [RAIDWD] = "2", [BLOOM] = "1", [AA] = "2", [RQ] = "3", [RAS] = "0", ffxDeath = "1",
			ffxNether = "1", [CAM] = "2.6" } })
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	H.run(w, "balanced")
	P.SetAntiAlias(1)
	P.SetResample(1)
	P.SetAlwaysSharpen(true)
	P.SetWeather(3)
	P.SetNoGrey(true)
	P.SetLive("bloom", 0.5)
	P.SetLive("camera", 2.2)
	w.advance(3)
	local function all()
		return table.concat({ w.get(AA), w.get(RQ), w.get(RAS), w.get(WD), w.get(RAIDWD), w.get("ffxDeath"),
			w.get("ffxNether"), w.get(BLOOM), w.get(CAM) }, " ")
	end
	local want = "1 1 1 3 3 0 0 0.5 2.2"
	eq("all set", all(), want)
	for _, id in ipairs({ "performance", "sharp", "balanced", "city", "balanced" }) do
		local stomped, fixed = w.stomped or 0, ns.reassertCount
		w.slash(id)
		w.advance(0.2)
		check(id .. ": the game overwrote the hidden ones", (w.stomped or 0) > stomped)
		if id ~= "sharp" then
			check(id .. ": overwritten before re-asserting", all() ~= want, all())
		end
		w.advance(3)
		if id == "sharp" then
			-- At 100% scale the profile does not write the resampling: it stays as the game left it.
			eq(id .. ": re-asserted (but for the resampling)", all(), "1 3 1 3 3 0 0 0.5 2.2")
		else
			eq(id .. ": re-asserted", all(), want)
		end
		check(id .. ": noted down", ns.reassertCount > fixed, ns.reassertCount)
	end
	local seen = {}
	for _, entry in ipairs(db.reasserted or {}) do
		seen[entry.cvar] = true
	end
	check("log of re-asserted settings: weather", seen[WD] or seen[RAIDWD])
	w.enterZone(H.CAPITAL)
	eq("capital: re-asserted", all(), want)
	w.enterZone(H.OUTSIDE)
	eq("outside: re-asserted", all(), want)
	w.finalChecks()
end)

scenario("image: effects in combat, paused, while measuring, and under a Lab saving", function()
	local w = veteran()
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	H.run(w, "balanced")

	-- Combat: stored now, written on leaving it.
	w.enterCombat()
	P.SetAntiAlias(0)
	P.SetLive("bloom", 0.6)
	P.SetNoGrey(true)
	w.advance(2)
	eq("combat: preferences stored", tostring(db.antialias) .. "/" .. tostring(db.bloom), "0/0.6")
	eq("combat: nothing written yet", w.get(AA) .. "/" .. w.get(BLOOM) .. "/" .. w.get("ffxDeath"), "2/1/1")
	w.leaveCombat()
	eq("combat: written afterwards", w.get(AA) .. "/" .. w.get(BLOOM) .. "/" .. w.get("ffxDeath"), "0/0.6/0")

	-- Not changed while a measurement runs.
	w.slash("compare")
	P.SetAntiAlias(2)
	P.SetWeather(3)
	P.SetNoGrey(false)
	P.SetAlwaysSharpen(true)
	P.SetResample(1)
	eq("measuring: preferences untouched", tostring(db.antialias) .. tostring(db.weather) .. tostring(db.noGrey)
		.. tostring(db.alwaysSharpen) .. tostring(db.resample), "0niltruenilnil")
	H.run(w, "stop")

	-- Paused: stored, but not written until a profile is chosen.
	H.run(w, "restore")
	eq("paused: no profile", tostring(db.active), "nil")
	w.resetWrites()
	P.SetAntiAlias(1)
	P.SetWeather(2)
	w.advance(3)
	eq("paused: stored", tostring(db.antialias) .. tostring(db.weather), "12")
	eq("paused: no writes", w.totalWrites(), 0)
	check("paused: says so", w.logHas("is paused"))
	H.run(w, "balanced")
	eq("paused: applied when a profile is chosen", w.get(AA) .. "/" .. w.get(WD), "1/2")

	-- A Lab saving rules over smoothing and resampling; the choice stays underneath.
	P.SetAntiAlias(2)
	P.SetWeather("auto")
	w.advance(3)
	P.SetOverrides({ [AA] = 1, [RQ] = 1 }, { AA, RQ })
	w.advance(3)
	eq("lab: its values", w.get(AA) .. "/" .. w.get(RQ), "1/1")
	local from = #w.log + 1
	P.SetAntiAlias(0)
	P.SetResample(2)
	w.advance(3)
	eq("the Lab rules: the setting does not change", w.get(AA) .. "/" .. w.get(RQ), "1/1")
	eq("the Lab rules: the choice is stored", tostring(db.antialias) .. "/" .. tostring(db.resample), "0/2")
	eq("the Lab rules: MaskedBy", tostring(P.MaskedBy(AA)) .. "/" .. tostring(P.MaskedBy(RQ)), "1/1")
	eq("the Lab rules: the choice is what lies underneath", tostring(db.overrideBase[AA]) .. "/" .. tostring(db.overrideBase[RQ]),
		"0/2")
	check("the Lab rules: said in the chat", w.logHas("The Lab has a saving on", from))
	cycle(w)
	eq("the Lab rules: after profiles and capitals too", w.get(AA) .. "/" .. w.get(RQ), "1/1")
	from = #w.log + 1
	H.run(w, "diag")
	check("the Lab rules: the diagnosis says it", w.logHas("The Lab has a saving on edge smoothing", from))
	P.ClearOverrides()
	w.advance(3)
	eq("saving removed: the choice counts", w.get(AA) .. "/" .. w.get(RQ), "0/2")
	eq("nothing on top", tostring(P.MaskedBy(AA)), "nil")
	w.finalChecks()
end)

scenario("image: effects in captures, the first touch, and restore", function()
	local w = veteran({ cvars = { [WD] = "2", [RAIDWD] = "1" } })
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	w.login()
	local db = ns.db
	local old = db.snapshots[1]
	H.run(w, "balanced")

	-- The first touch of a slider, undone: back to how it was, and no longer managed.
	State.Touch("Image settings")
	P.SetLive("bloom", 0.5)
	w.advance(3)
	eq("first touch: setting", w.get(BLOOM), "0.5")
	H.run(w, "undo")
	eq("undo the first touch: setting", w.get(BLOOM), "1")
	eq("undo the first touch: preference", tostring(db.bloom), "nil")
	w.resetWrites()
	cycle(w)
	eq("after the undo: profiles do not write it", w.count(BLOOM), 0)

	-- A saved setup with effects, changes, and back.
	P.SetLive("bloom", 0.7)
	P.SetAntiAlias(1)
	P.SetWeather(3)
	P.SetNoGrey(true)
	w.advance(3)
	H.run(w, "save with effects")
	local saved = db.snapshots[1]
	eq("the newest setup comes first", saved.name, "with effects")
	eq("capture: stores the preferences", ("%s/%s/%s/%s"):format(tostring(saved.state.image.bloom),
		tostring(saved.state.image.antialias), tostring(saved.state.image.weather), tostring(saved.state.image.noGrey)),
		"0.7/1/3/true")
	eq("capture: stores the bloom", saved.cvars[BLOOM], "0.7")
	eq("capture: does not store the camera (not managed)", tostring(saved.cvars[CAM]), "nil")
	P.SetLive("bloom", 0.2)
	P.SetAntiAlias(0)
	P.SetWeather("auto")
	P.SetNoGrey(false)
	P.SetLive("camera", 1.5)
	w.advance(3)
	eq("changed", ("%s %s %s %s %s"):format(w.get(BLOOM), w.get(AA), w.get(WD), w.get("ffxDeath"), w.get(CAM)), "0.2 0 2 1 1.5")
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("setup applied: settings", ("%s %s %s %s"):format(w.get(BLOOM), w.get(AA), w.get(WD), w.get("ffxDeath")), "0.7 1 3 0")
	eq("setup applied: preferences", ("%s/%s/%s/%s/%s"):format(tostring(db.bloom), tostring(db.antialias),
		tostring(db.weather), tostring(db.noGrey), tostring(db.camera)), "0.7/1/3/true/nil")
	eq("setup applied: the camera goes back to how it was before being touched", w.get(CAM), "2.6")
	cycle(w)
	eq("and it holds through profiles", ("%s %s %s %s"):format(w.get(BLOOM), w.get(AA), w.get(WD), w.get("ffxDeath")), "0.7 1 3 0")

	-- An old setup does not quietly undo what was chosen.
	State.ApplySnapshot(old.id)
	w.advance(3)
	eq("old capture: preferences untouched", ("%s/%s/%s/%s"):format(tostring(db.bloom), tostring(db.antialias),
		tostring(db.weather), tostring(db.noGrey)), "0.7/1/3/true")
	eq("old capture: chosen settings untouched", ("%s %s %s %s"):format(w.get(BLOOM), w.get(AA), w.get(WD), w.get("ffxDeath")),
		"0.7 1 3 0")
	check("old capture: its own part is applied (gamma 1.2)", near(w.get("Gamma"), 1.2), w.get("Gamma"))

	-- Restore: what is managed goes back to how it was before the first change; what was
	-- never touched is not even written.
	w.raw(CAM, "3.4") -- another addon moves the camera; the backup does not know it
	P.SetLive("camera", 2.0)
	w.advance(3)
	eq("the camera's earlier value: the one at its first touch", db.previous[CAM], "2.6")
	H.run(w, "restore")
	eq("restore: bloom", w.get(BLOOM), "1")
	eq("restore: grey filter", w.get("ffxDeath") .. w.get("ffxNether"), "11")
	eq("restore: camera", w.get(CAM), "2.6")
	eq("restore: weather of the backup", w.get(WD) .. "/" .. w.get(RAIDWD), db.backup[WD] .. "/" .. db.backup[RAIDWD])
	eq("restore: smoothing of the backup", w.get(AA), db.backup[AA])
	eq("restore: paused", tostring(db.active), "nil")
	H.run(w, "undo")
	eq("undo restore: the choices are back", ("%s %s %s %s"):format(w.get(BLOOM), w.get(AA), w.get(WD), w.get("ffxDeath")),
		"0.7 1 3 0")
	w.finalChecks()

	-- With nothing new touched, restore writes no effect even if something moved them.
	local w2 = veteran()
	w2.login()
	H.run(w2, "balanced")
	w2.raw(CAM, "3.4")
	w2.raw(BLOOM, "0.5")
	w2.raw("ffxDeath", "0")
	H.run(w2, "restore")
	eq("not managed: restore does not write them", H.extraWrites(w2), 0)
	eq("not managed: they stay as they were", w2.get(CAM) .. "/" .. w2.get(BLOOM) .. "/" .. w2.get("ffxDeath"), "3.4/0.5/0")
	H.run(w2, "undo")
	eq("not managed: nor does undo", H.extraWrites(w2), 0)
	w2.finalChecks()

	-- A new install: the backup does hold the effects, and it rules on restore.
	local w3 = H.Installed({})
	w3.raw(CAM, "3.0")
	w3.ns.Profiles.SetLive("camera", 1.4)
	w3.advance(3)
	eq("new install: earlier value", w3.ns.db.previous[CAM], "3.0")
	H.run(w3, "restore")
	eq("new install: restore uses the backup", w3.get(CAM), "2.6")
	w3.finalChecks()
end)

scenario("image: /ef look applies at once, with one undo step", function()
	local w = veteran({ manual = OWN })
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	for _, id in ipairs({ "neutral", "vivid", "night", "lowsun" }) do
		local undo = undoCount(w)
		H.run(w, "look " .. id)
		eq("look " .. id .. ": values of the table", look(w), lookOf(P, id))
		eq("look " .. id .. ": chosen", db.lookDay, id)
		eq("look " .. id .. ": one undo step", undoCount(w), undo + 1)
		check("look " .. id .. ": no countdown", not P.TrialActive())
	end
	eq("table: Neutral", lookOf(P, "neutral"), "50/50/1")
	eq("table: Vivid", lookOf(P, "vivid"), "50/65/1")
	eq("table: Night", lookOf(P, "night"), "55/55/1.25")
	eq("table: Low sun", lookOf(P, "lowsun"), "48/45/0.95")
	eq("names", P.LookName("custom") .. " " .. P.LookName("neutral") .. " " .. P.LookName("vivid") .. " " .. P.LookName("night")
		.. " " .. P.LookName("lowsun"), "Custom Neutral Vivid Night Low sun")
	H.run(w, "look custom")
	eq("Custom: your values from before", look(w), "47/58/1.1")
	H.run(w, "look Low Sun")
	eq("\"Low Sun\" with a space and capitals", db.lookDay, "lowsun")
	H.run(w, "undo")
	eq("undo: look", db.lookDay, "custom")
	eq("undo: image", look(w), "47/58/1.1")
	local undo = undoCount(w)
	local from = #w.log + 1
	w.slash("look garish")
	eq("unknown name: no change", look(w) .. " " .. undoCount(w), "47/58/1.1 " .. undo)
	check("unknown name: lists the looks", w.logHas("Looks: custom, neutral, vivid, night, lowsun", from))
	w.slash("look")
	check("/ef look alone: says which one is set", w.logHas("Image look: |cffffd200Custom|r", from))
	-- Moving a slider with a preset look chosen: it becomes Custom.
	H.run(w, "look vivid")
	P.SetPicture("Brightness", 60)
	w.advance(3)
	eq("slider: Custom chosen", db.lookDay, "custom")
	eq("slider: Custom starts from what was on screen", custom(db), "60/65/1")
	eq("slider: image", look(w), "60/65/1")
	-- Profiles never touch the look.
	w.resetWrites()
	for _, id in ipairs(ORDER) do
		H.run(w, id)
	end
	eq("profiles: 0 writes of brightness, contrast and gamma", H.pictureWrites(w), 0)
	-- /ef image still works and leaves Neutral chosen.
	H.run(w, "image")
	eq("/ef image: neutral", look(w) .. " " .. w.get("ResampleSharpness"), "50/50/1 0.4")
	eq("/ef image: Neutral look", db.lookDay, "neutral")
	w.finalChecks()
end)

scenario("image: the look trial of the panel (keep, go back, 15 s)", function()
	local w = veteran({ manual = OWN })
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	eq("active profile", db.active, "balanced")
	local undo = undoCount(w)

	-- Keep
	P.TryLook("night")
	eq("trial: seen at once", look(w), lookOf(P, "night"))
	check("trial: running", P.TrialActive())
	eq("trial: the chosen look does not change yet", db.lookDay, "custom")
	eq("trial: no undo step yet", undoCount(w), undo)
	eq("trial: marked in the saved data", db.lookTrial, true)
	w.advance(5)
	local style, left = P.TrialInfo()
	eq("trial: countdown", style .. " " .. left, "night 10")
	check("keep", P.KeepLook())
	w.advance(3)
	eq("kept: look", db.lookDay, "night")
	eq("kept: image", look(w), lookOf(P, "night"))
	eq("kept: ONE undo step", undoCount(w), undo + 1)
	check("kept: the trial is over", not P.TrialActive() and db.lookTrial == nil)
	w.advance(30)
	eq("kept: it does not go back by itself", look(w), lookOf(P, "night"))
	H.run(w, "undo")
	eq("undo what was kept: image from before", look(w), "47/58/1.1")
	eq("undo what was kept: look from before", db.lookDay, "custom")

	-- Go back by hand
	undo = undoCount(w)
	P.TryLook("vivid")
	eq("trial 2: seen", look(w), lookOf(P, "vivid"))
	w.advance(4)
	check("go back", P.RevertLook())
	w.advance(3)
	eq("go back: image from before", look(w), "47/58/1.1")
	eq("go back: look from before", db.lookDay, "custom")
	eq("go back: no undo step", undoCount(w), undo)
	check("go back: the trial is over", not P.TrialActive() and db.lookTrial == nil)

	-- No answer: it goes back by itself after 15 s.
	local from = #w.log + 1
	P.TryLook("lowsun")
	w.advance(14.5)
	check("14 s: still on trial", P.TrialActive())
	eq("14 s: trial image", look(w), lookOf(P, "lowsun"))
	w.advance(1)
	check("15 s: the trial is over", not P.TrialActive())
	eq("15 s: the image from before is back", look(w), "47/58/1.1")
	eq("15 s: look from before", db.lookDay, "custom")
	eq("15 s: no undo step", undoCount(w), undo)
	check("15 s: one line in the chat", w.logCount("not confirmed") == 1 and w.logHas("not confirmed", from))

	-- Changing look in the middle of a trial: the count starts again and "before" is still the first.
	P.TryLook("vivid")
	w.advance(10)
	P.TryLook("night")
	style, left = P.TrialInfo()
	eq("second trial: counts again", style .. " " .. left, "night 15")
	w.advance(10)
	check("second trial: the first countdown does not cut it short", P.TrialActive())
	w.advance(6)
	eq("second trial unanswered: back to the original", look(w), "47/58/1.1")
	P.TryLook("vivid")
	P.TryLook("night")
	P.KeepLook()
	w.advance(3)
	eq("keep after two trials: a single step", undoCount(w), undo + 1)
	H.run(w, "undo")
	eq("and it undoes to before the first", look(w) .. " " .. db.lookDay, "47/58/1.1 custom")

	-- Undo during a trial = go back (it does not spend a step of the stack).
	undo = undoCount(w)
	P.TryLook("vivid")
	H.run(w, "undo")
	eq("undo on trial: goes back", look(w), "47/58/1.1")
	eq("undo on trial: the stack is not touched", undoCount(w), undo)
	check("undo on trial: over", not P.TrialActive())

	-- Moving a slider during a trial = keep it and edit Custom.
	P.TryLook("vivid")
	w.advance(2)
	P.SetPicture("Brightness", 60)
	w.advance(3)
	check("slider on trial: keeps it", not P.TrialActive())
	eq("slider on trial: Custom", db.lookDay, "custom")
	eq("slider on trial: values", look(w), "60/65/1")
	eq("slider on trial: undo step of the look", undoCount(w), undo + 1)
	w.advance(20)
	eq("slider on trial: it does not go back by itself", look(w), "60/65/1")

	-- The look already chosen, and Custom, open no countdown.
	H.run(w, "look vivid")
	P.TryLook("vivid")
	check("look already chosen: no countdown", not P.TrialActive())
	P.TryLook("custom")
	w.advance(3)
	check("Custom: no countdown", not P.TrialActive())
	eq("Custom: at once", db.lookDay .. " " .. look(w), "custom 60/65/1")

	-- Choosing, during a trial, the look from before = go back.
	H.run(w, "look vivid")
	P.TryLook("night")
	P.TryLook("vivid")
	check("choosing the one from before: the trial is over", not P.TrialActive())
	eq("choosing the one from before: image", look(w), lookOf(P, "vivid"))

	-- A profile change in the middle of a trial touches neither the image nor the trial, and
	-- its capture stores the image from before.
	P.TryLook("night")
	H.run(w, "performance")
	check("profile mid-trial: it goes on", P.TrialActive())
	eq("profile mid-trial: trial image", look(w), lookOf(P, "night"))
	local top = db.undo[#db.undo]
	eq("capture mid-trial: stores the image from before", ("%s/%s/%s"):format(tonumber(top.cvars.Brightness),
		tonumber(top.cvars.Contrast), tonumber(top.cvars.Gamma)), lookOf(P, "vivid"))
	eq("capture mid-trial: look from before", top.state.image.lookDay, "vivid")
	w.advance(16)
	eq("and when the time is up it goes back", look(w), lookOf(P, "vivid"))

	-- Saving a setup in the middle of a trial counts as keeping it.
	P.TryLook("lowsun")
	w.slash("save mid-trial")
	check("save on trial: keeps it", not P.TrialActive())
	eq("save on trial: look", db.lookDay, "lowsun")
	eq("save on trial: the capture has it", db.snapshots[1].state.image.lookDay, "lowsun")

	-- No look trials while a measurement runs.
	w.slash("compare")
	P.TryLook("vivid")
	check("measuring: no trial opens", not P.TrialActive())
	w.slash("look vivid")
	eq("measuring: nor does /ef look", db.lookDay, "lowsun")
	H.run(w, "stop")
	w.finalChecks()
end)

scenario("image: combat and a reload in the middle of a look trial", function()
	local w = veteran({ manual = OWN })
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	eq("active profile", db.active, "balanced")
	local undo = undoCount(w)

	-- In combat a look is applied directly (afterwards), with no countdown.
	w.enterCombat()
	P.TryLook("vivid")
	w.advance(2)
	check("combat: no countdown", not P.TrialActive())
	eq("combat: chosen already", db.lookDay, "vivid")
	eq("combat: not written yet", look(w), "47/58/1.1")
	eq("combat: one undo step", undoCount(w), undo + 1)
	-- And a slider moved afterwards rules over the queued look.
	P.SetPicture("Gamma", 1.3)
	w.leaveCombat()
	eq("combat: afterwards, Custom on top of the look", look(w), "50/65/1.3")
	eq("combat: look", db.lookDay, "custom")

	-- The countdown ends during a fight: it goes back afterwards.
	P.TryLook("night")
	w.enterCombat()
	w.advance(16)
	check("end in combat: the trial ends", not P.TrialActive())
	eq("end in combat: it cannot be written yet", look(w), lookOf(P, "night"))
	w.leaveCombat()
	eq("end in combat: back afterwards", look(w), "50/65/1.3")

	-- A reload in the middle of a trial: nobody confirmed, the chosen look is back.
	P.TryLook("lowsun")
	w.advance(3)
	eq("before the reload: trial image", look(w), lookOf(P, "lowsun"))
	local w2 = H.Reload(w)
	w2.login()
	eq("after the reload: the chosen image is back", look(w2), "50/65/1.3")
	eq("after the reload: look", w2.ns.db.lookDay, "custom")
	eq("after the reload: mark removed", tostring(w2.ns.db.lookTrial), "nil")
	check("after the reload: says so", w2.logHas("unconfirmed"))
	w2.finalChecks()
	w.finalChecks()
end)

scenario("image: restore and old captures with the looks", function()
	local w = veteran({ manual = OWN })
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	w.login()
	local db = ns.db
	local old = db.snapshots[1]
	H.run(w, "balanced")
	H.run(w, "look vivid")
	-- An old setup (gamma 1.2) is applied as it is and becomes your Custom look.
	State.ApplySnapshot(old.id)
	w.advance(3)
	eq("old capture: image", look(w), old.cvars.Brightness + 0 .. "/" .. old.cvars.Contrast + 0 .. "/1.2")
	eq("old capture: Custom", db.lookDay .. "/" .. db.customDay.Gamma, "custom/1.2")
	H.run(w, "undo")
	eq("undo: Vivid is back", db.lookDay .. " " .. look(w), "vivid " .. lookOf(P, "vivid"))
	-- Restore: the brightness, contrast and gamma of the backup become Custom.
	H.run(w, "restore")
	local backupLook = ("%s/%s/%s"):format(tonumber(db.backup.Brightness), tonumber(db.backup.Contrast), tonumber(db.backup.Gamma))
	eq("restore: image of the backup", look(w), backupLook)
	eq("restore: Custom", db.lookDay .. "/" .. custom(db), "custom/" .. backupLook)
	H.run(w, "undo")
	eq("undo restore: Vivid is back", db.lookDay .. " " .. look(w), "vivid " .. lookOf(P, "vivid"))
	-- Restore in the middle of a trial: it drops it, and its undo goes back to before the trial.
	P.TryLook("night")
	H.run(w, "restore")
	check("restore on trial: the trial is over", not P.TrialActive())
	eq("restore on trial: image of the backup", look(w), backupLook)
	w.advance(20)
	eq("restore on trial: nothing goes back by itself later", look(w), backupLook)
	H.run(w, "undo")
	eq("undo: before the trial", db.lookDay .. " " .. look(w), "vivid " .. lookOf(P, "vivid"))
	w.finalChecks()
end)
