-- Measuring: the plain measurement, Compare with its diagnosis, and the Lab. The limits that
-- decide a verdict are shares of the frame time; on slow frames (40 ms and more) they give
-- exactly what fixed limits in milliseconds used to give, which is checked against those
-- fixed rules written out here.

local H = ...
local World, check, eq, near, scenario = H.World, H.check, H.eq, H.near, H.scenario

local BIG = { x = 3840, y = 2160 }
local BIG_MP = BIG.x * BIG.y / 1000000

-- Frames drawn for some seconds, each one as long as cost() says (milliseconds): how a
-- computer slows down or speeds up with the settings in force.
local function playCost(w, seconds, cost)
	local elapsed = 0
	while elapsed < seconds do
		local dt = cost() / 1000
		w.frames_for(dt, dt)
		elapsed = elapsed + dt
	end
end

local function finish(w, running, cost, limit)
	local guard = 0
	while running() and guard < (limit or 400) do
		playCost(w, 1, cost)
		guard = guard + 1
	end
	w.advance(3)
	return guard
end

---------------------------------------------------------------------------
-- The fixed rules the relative ones replace (in milliseconds, as they were)
---------------------------------------------------------------------------

local function fixedLabRule(a1, b, a2, mild)
	local saving = (a1 + a2) / 2 - b
	local noise = math.abs(a1 - a2)
	return (mild and saving > 0 and saving >= math.max(1.0, 2 * noise)) and true or false
end

local function fixedDiagnosis(fit, drift)
	local drifted = drift ~= nil and math.abs(drift) > 0.08
	if not drifted and fit.spread <= math.max(2, fit.mean * 0.05) and math.abs(fit.slope) < 1 then
		return "cpu"
	elseif drifted or fit.slope <= 0 or fit.r2 < 0.7 then
		return "inconsistent"
	elseif fit.r2 >= 0.85 and fit.slope > 2 then
		return "pixel"
	end
	return "mixed"
end

-- Four measurements (megapixels drawn, milliseconds per frame) around a mean frame time.
local MEGAPIXELS = { 1.5, 2.2, 3.0, 3.7 }
local JITTERS = { { 0, 0, 0, 0 }, { 0.4, -0.4, 0.4, -0.4 }, { 1.2, -1.2, -1.2, 1.2 }, { 3, -3, -3, 3 }, { -5, 6, -6, 5 } }
local function points(mean, slope, jitter, factor)
	local list, average = {}, 0
	for _, mp in ipairs(MEGAPIXELS) do
		average = average + mp / #MEGAPIXELS
	end
	for index, mp in ipairs(MEGAPIXELS) do
		list[index] = { mp = mp, ms = (mean + slope * (mp - average) + jitter[index]) * (factor or 1) }
	end
	return list
end

scenario("bench: the diagnosis gives the verdicts of the fixed limits from 40 ms per frame up", function()
	local w = H.Installed({})
	local Bench = w.ns.Bench
	local seen, compared = {}, 0
	for _, mean in ipairs({ 40, 42, 45, 50, 55, 60, 66, 75 }) do
		for _, slope in ipairs({ -2, -0.5, 0, 0.3, 0.9, 0.99, 1.01, 1.5, 1.99, 2.01, 3, 6 }) do
			for _, jitter in ipairs(JITTERS) do
				for _, drift in ipairs({ "none", 0, 0.02, 0.079, 0.081, 0.2, -0.1 }) do
					local value = drift ~= "none" and drift or nil
					local list = points(mean, slope, jitter)
					local want = fixedDiagnosis(Bench.Fit(list), value)
					local got = Bench.Diagnose(list, 3.7, 50, value)
					compared = compared + 1
					seen[want] = (seen[want] or 0) + 1
					if got.kind ~= want then
						check(("mean %s ms, slope %s, drift %s: same verdict"):format(mean, slope, tostring(drift)), false,
							got.kind .. " instead of " .. want)
					end
				end
			end
		end
	end
	check("cases compared", compared == 8 * 12 * #JITTERS * 7, compared)
	for _, kind in ipairs({ "cpu", "inconsistent", "pixel", "mixed" }) do
		check("the cases include the verdict '" .. kind .. "'", (seen[kind] or 0) >= 40, seen[kind])
	end
	check("every case agreed", true)

	-- Below 40 ms the limits shrink with the frame: the same measurements, all of them faster
	-- by the same factor, get the same verdict.
	local scaled = 0
	for _, slope in ipairs({ -0.5, 0, 0.9, 1.01, 1.99, 2.01, 6 }) do
		for _, jitter in ipairs(JITTERS) do
			local want = Bench.Diagnose(points(40, slope, jitter), 3.7, 50).kind
			for _, factor in ipairs({ 0.75, 0.5, 0.2, 0.1 }) do
				scaled = scaled + 1
				eq(("slope %s at %s ms: the verdict of 40 ms"):format(slope, 40 * factor),
					Bench.Diagnose(points(40, slope, jitter, factor), 3.7, 50).kind, want)
			end
		end
	end
	check("scaled cases", scaled == 7 * #JITTERS * 4, scaled)
	-- What that buys: on a fast computer a cost per pixel is seen, where a limit fixed in
	-- milliseconds saw nothing.
	local fast = points(8, 0.6, JITTERS[1])
	eq("8 ms frames, 0.6 ms per megapixel: the fixed limits call it the processor", fixedDiagnosis(Bench.Fit(fast)), "cpu")
	eq("the relative ones see the resolution", Bench.Diagnose(fast, 3.7, 120).kind, "pixel")

	-- The words of each verdict.
	local function line(list, drift, ceiling)
		return Bench.Diagnose(list, 3.7, 50, drift, ceiling).lines[1]
	end
	check("processor", line(points(50, 0.2, JITTERS[1])):find("the limit here is the processor or the scene", 1, true) ~= nil)
	check("resolution", line(points(50, 6, JITTERS[1])):find("depends almost entirely on the resolution", 1, true) ~= nil)
	check("in part", line(points(50, 1.5, JITTERS[1])):find("explains the cost only in part", 1, true) ~= nil)
	check("inconsistent", line(points(50, 6, JITTERS[1]), 0.3):find("inconsistent measurements", 1, true) ~= nil)
	local atRefresh = Bench.Diagnose(points(16.7, 0, JITTERS[1]), 3.7, nil, nil, { kind = "refresh", value = 60 })
	eq("at the refresh rate: its own verdict", atRefresh.kind, "refresh")
	check("at the refresh rate: the screen, not the computer", atRefresh.lines[1]:find(
		"every profile reaches your refresh rate (60 Hz): the screen sets the limit here, not your computer", 1, true) ~= nil,
		atRefresh.lines[1])
	eq("a drift rules over the refresh verdict", Bench.Diagnose(points(16.7, 0, JITTERS[1]), 3.7, nil, 0.3,
		{ kind = "refresh", value = 60 }).kind, "inconsistent")
	eq("fewer than three measurements: no diagnosis", tostring(Bench.Diagnose({ { mp = 1, ms = 40 }, { mp = 2, ms = 50 } }, 3.7)),
		"nil")
	for _, text in ipairs(Bench.Diagnose(points(50, 6, JITTERS[1]), 3.7, 50).lines) do
		check("no hardware is named in a verdict", not text:lower():find("mac", 1, true) and not text:find("CPU", 1, true), text)
	end
	w.finalChecks()
end)

scenario("bench: the Lab ticks the savings the fixed limit ticked from 40 ms per frame up", function()
	local w = H.Installed({})
	local Lab = w.ns.Lab
	local compared, ticked = 0, 0
	for _, base in ipairs({ 40, 41, 45, 50, 60, 66.7, 75, 100 }) do
		for _, saving in ipairs({ -2, -0.1, 0, 0.5, 0.99, 1, 1.01, 1.5, 2, 5 }) do
			for _, noise in ipairs({ 0, 0.2, 0.49, 0.5, 0.51, 1, 3 }) do
				for _, mild in ipairs({ true, false }) do
					local a1, a2 = base + noise / 2, base - noise / 2
					local b = base - saving
					local gotSaving, gotNoise, auto = Lab.Evaluate(a1, b, a2, mild)
					compared = compared + 1
					ticked = ticked + (auto and 1 or 0)
					if auto ~= fixedLabRule(a1, b, a2, mild) then
						check(("base %s, saving %s, noise %s: same tick"):format(base, saving, noise), false, tostring(auto))
					end
					if not near(gotSaving, saving) or not near(gotNoise, noise) then
						check(("base %s, saving %s, noise %s: the numbers"):format(base, saving, noise), false,
							gotSaving .. " / " .. gotNoise)
					end
				end
			end
		end
	end
	check("cases compared", compared == 8 * 10 * 7 * 2, compared)
	check("a good share of them ticked, and a good share not", ticked > 100 and ticked < compared - 100, ticked)
	check("every case agreed", true)

	-- The limit itself.
	for _, case in ipairs({ { 40, 1 }, { 50, 1 }, { 75, 1 }, { 200, 1 }, { 20, 0.5 }, { 10, 0.25 }, { 8, 0.2 }, { 4, 0.1 } }) do
		check(("a saving is worth it from %s ms on %s ms frames"):format(case[2], case[1]), near(Lab.Worth(case[1]), case[2]),
			Lab.Worth(case[1]))
	end
	eq("no frame time known: the fixed millisecond", Lab.Worth(nil) .. "/" .. Lab.Worth(0) .. "/" .. Lab.Worth("x"), "1/1/1")
	-- Below 40 ms the same run, faster by the same factor, gets the same tick.
	for _, factor in ipairs({ 0.5, 0.2, 0.1 }) do
		for _, saving in ipairs({ 0.5, 0.99, 1.01, 2 }) do
			for _, noise in ipairs({ 0, 0.49, 0.51 }) do
				local _, _, at40 = Lab.Evaluate(40 + noise / 2, 40 - saving, 40 - noise / 2, true)
				local _, _, faster = Lab.Evaluate((40 + noise / 2) * factor, (40 - saving) * factor, (40 - noise / 2) * factor, true)
				eq(("saving %s, noise %s at %s ms"):format(saving, noise, 40 * factor), faster, at40)
			end
		end
	end
	-- What that buys: 0.3 ms out of an 8 ms frame is ticked; a fixed millisecond never would.
	local _, _, fast = Lab.Evaluate(8, 7.7, 8, true)
	eq("0.3 ms saved on 8 ms frames", tostring(fast) .. "/" .. tostring(fixedLabRule(8, 7.7, 8, true)), "true/false")
	eq("never ticked when it is not a mild change", select(3, Lab.Evaluate(50, 40, 50, false)), false)
	eq("never ticked with a negative saving", select(3, Lab.Evaluate(50, 52, 50, true)), false)
	eq("nothing without the three measurements", tostring(select(3, Lab.Evaluate(50, nil, 50, true))), "false")
	check("reliable: over twice the noise", Lab.Reliable(1, 0.5) and not Lab.Reliable(1, 0.51) and not Lab.Reliable(0, 0)
		and not Lab.Reliable(-1, 0))
	check("fps gained", near(Lab.FpsGain(50, 10), 5) and Lab.FpsGain(50, 50) == nil and Lab.FpsGain(nil, 1) == nil)
	w.finalChecks()
end)

---------------------------------------------------------------------------
-- The plain measurement
---------------------------------------------------------------------------

scenario("bench: /ef measure", function()
	local w = H.Installed({})
	local ns = w.ns
	local Bench, db = ns.Bench, ns.db
	eq("no history at first", #db.history, 0)
	local from = #w.log + 1
	H.run(w, "history")
	check("empty history says how to measure", w.logHas("No measurements yet. Use /ef measure.", from))

	w.resetWrites()
	from = #w.log + 1
	w.slash("measure")
	check("running", Bench.IsRunning())
	check("20 s by default", w.logHas("Measuring for 20 s", from))
	from = #w.log + 1
	w.slash("measure")
	check("a second one is refused", w.logHas("A measurement is already running", from))
	w.slash("compare")
	check("and so is a comparison", w.logCount("A measurement is already running", from) == 2)
	H.play(w, 21, 40)
	check("finished", not Bench.IsRunning())
	eq("a plain measurement writes no setting", w.totalWrites(), 0)
	eq("one entry", #db.history, 1)
	local entry = db.history[1]
	check("fps", near(entry.fps, 40, 0.5), entry.fps)
	check("1% low", near(entry.low, 40, 0.5), entry.low)
	check("median frame", near(entry.median, 25, 0.5), entry.median)
	eq("no hitches at a steady pace", entry.stutter, 0)
	eq("what it was measured with", ("%s/%s/%s/%s"):format(entry.seconds, entry.profile, entry.zone, entry.scale),
		"20/balanced/Quiet Meadow/1")
	eq("also kept as the last one", db.last, entry)
	check("result in the chat", w.logHas("Result (20 s, Quiet Meadow, Balanced, scale 100%):", from)
		and w.logHas("40.0 fps on average, 1% low 40 fps, median 25.0 ms, hitches 0.0%.", from))

	-- Seconds: within 5 and 120, and a number.
	for _, case in ipairs({ { "5", 5 }, { "2", 5 }, { "500", 120 }, { "7.6", 8 } }) do
		from = #w.log + 1
		w.slash("measure " .. case[1])
		check(("measure %s: %d s"):format(case[1], case[2]), w.logHas(("Measuring for %d s"):format(case[2]), from))
		w.slash("stop")
		w.advance(3)
	end
	check("stopping says so", w.logHas("Measurement cancelled (you stopped it).", from))
	eq("a stopped measurement leaves no entry", #db.history, 1)
	from = #w.log + 1
	w.slash("measure soon")
	check("not a number: usage", w.logHas("Usage: /ef measure [seconds] (5 to 120).", from) and not Bench.IsRunning())
	from = #w.log + 1
	H.run(w, "stop")
	check("nothing to stop", w.logHas("No measurement is running.", from))

	-- A loading screen cancels it; a fight does not.
	w.slash("measure 10")
	H.play(w, 3, 40)
	from = #w.log + 1
	w.fire("LOADING_SCREEN_ENABLED")
	check("loading screen: cancelled", not Bench.IsRunning() and w.logHas("Measurement cancelled (loading screen).", from))
	w.advance(5)
	w.slash("measure 10")
	H.play(w, 3, 40)
	w.enterCombat()
	H.play(w, 3, 40)
	check("a fight does not cancel a plain measurement", Bench.IsRunning())
	w.leaveCombat()
	H.play(w, 5, 40)
	check("and it finishes", not Bench.IsRunning())
	eq("two entries", #db.history, 2)

	-- Too few frames.
	from = #w.log + 1
	w.slash("measure 5")
	w.frames_for(12, 3)
	check("too few frames: said, and no entry", w.logHas("Measurement too short or without enough frames", from)
		and #db.history == 2 and not Bench.IsRunning())

	-- Hitches are counted.
	w.slash("measure 10")
	for _ = 1, 10 do
		H.play(w, 0.9, 50)
		w.frames_for(0.1, 0.1)
	end
	H.play(w, 1, 50)
	entry = db.history[#db.history]
	eq("three entries", #db.history, 3)
	check("hitches noticed", entry.stutter > 0.5, entry.stutter)
	check("1% low under the average", entry.low < entry.fps - 5, entry.low .. " / " .. entry.fps)
	check("a few hitches: no advice yet (under 5% of the frames)", not w.logHas("Quite a few hitches"))
	w.slash("measure 10")
	for _ = 1, 40 do
		H.play(w, 0.2, 50)
		w.frames_for(0.1, 0.1)
	end
	H.play(w, 1, 50)
	check("many hitches: advice", db.history[#db.history].stutter > 5 and w.logHas("Quite a few hitches"),
		db.history[#db.history].stutter)

	-- The history keeps the latest ones.
	from = #w.log + 1
	H.run(w, "history")
	check("history lists them", w.logHas("Latest measurements (most recent last):", from)
		and w.logCount("Balanced", from) == 4)
	for _ = 1, 24 do
		w.slash("measure 5")
		H.play(w, 6, 40)
	end
	eq("never more than 20 entries", #db.history, 20)

	-- At the refresh rate of the screen, and at the cap: said in plain words.
	H.run(w, "cap off")
	from = #w.log + 1
	w.slash("measure 5")
	H.play(w, 6, 60)
	check("60 fps on a 60 Hz screen: it reaches the refresh rate", w.logHas(
		"It reaches your refresh rate (60 Hz): the screen sets the limit here, not your computer.", from))
	eq("noted in the entry", db.last.ceiling .. "/" .. db.last.ceilingFps, "refresh/60")
	H.run(w, "cap 30")
	from = #w.log + 1
	w.slash("measure 5")
	H.play(w, 6, 30)
	check("30 fps with a cap of 30: it sits at the cap", w.logHas("It sits at the cap (30 fps): there is headroom.", from))
	eq("noted in the entry too", db.last.ceiling .. "/" .. db.last.cap, "cap/30")
	from = #w.log + 1
	w.slash("measure 5")
	H.play(w, 6, 22)
	check("22 fps with a cap of 30: below the cap", w.logHas("It does not reach the cap (30 fps)", from))
	eq("no ceiling noted", tostring(db.last.ceiling), "nil")
	w.finalChecks()
end)

---------------------------------------------------------------------------
-- Compare
---------------------------------------------------------------------------

local function scaleOf(w)
	return tonumber(w.get("RenderScale")) or 1
end

scenario("bench: compare, its diagnosis and what it leaves behind", function()
	for _, case in ipairs({
		{ name = "cost per pixel", kind = "pixel", words = "depends almost entirely on the resolution",
			cost = function(w)
				return 20 + 5 * BIG_MP * scaleOf(w) ^ 2
			end },
		{ name = "the same whatever the settings", kind = "cpu", words = "the limit here is the processor or the scene",
			cost = function()
				return 50
			end },
		{ name = "a fast computer on a 60 Hz screen", kind = "refresh", words = "every profile reaches your refresh rate (60 Hz)",
			cost = function()
				return 1000 / 60
			end },
		{ name = "a computer that heats up", kind = "inconsistent", words = "inconsistent measurements",
			cost = function(w)
				return 20 + 5 * BIG_MP * scaleOf(w) ^ 2 + (w.now - w.started) * 0.25
			end },
	}) do
		local w = H.Installed({ window = BIG })
		local ns = w.ns
		local P, Bench, db = ns.Profiles, ns.Bench, ns.db
		H.run(w, "cap off")
		local before = P.Snapshot()
		local undo = H.undoCount(w)
		local from = #w.log + 1
		w.started = w.now
		w.slash("compare")
		check(case.name .. ": running", Bench.IsRunning())
		check(case.name .. ": says how long", w.logHas("75 s", from) or w.logHas("(5 x 15 s)", from) or w.logCount("Compar", from) > 0)
		local guard = finish(w, Bench.IsRunning, function()
			return case.cost(w)
		end)
		check(case.name .. ": finished in 5 x 15 s", guard >= 70 and guard <= 80, guard)
		local compare = db.lastCompare
		eq(case.name .. ": four profiles, the default one first", #compare.rows .. "/" .. compare.rows[1].profile, "4/balanced")
		eq(case.name .. ": the first one measured again", compare.again and compare.again.profile, "balanced")
		for _, row in ipairs(compare.rows) do
			eq(case.name .. ": no warnings for " .. row.profile, #row.warnings, 0)
			check(case.name .. ": scale noted for " .. row.profile, near(row.scale, P.Scale(row.profile)), row.scale)
		end
		check(case.name .. ": settings put back", H.deepequal(P.Snapshot(), before))
		eq(case.name .. ": the profile is the one from before", db.active, "balanced")
		eq(case.name .. ": no undo step", H.undoCount(w), undo)
		eq(case.name .. ": verdict", db.fit and db.fit.kind, case.kind)
		check(case.name .. ": the words", w.logHas(case.words, from), db.fit and db.fit.lines and db.fit.lines[1])
		eq(case.name .. ": the diagnosis is kept with its place", db.fit.zone, "Quiet Meadow")
		if case.kind == "pixel" then
			check("the fit recovers the model: 20 ms fixed", near(db.fit.fixed, 20, 0.5), db.fit.fixed)
			check("and 5 ms per megapixel", near(db.fit.slope, 5, 0.2), db.fit.slope)
			check("an estimated scale for 30 fps is given", w.logHas("Estimated scale for", from))
		end
		w.finalChecks()
	end
end)

scenario("bench: compare interrupted", function()
	local w = H.Installed({ window = BIG })
	local ns = w.ns
	local P, Bench, db = ns.Profiles, ns.Bench, ns.db
	local before = P.Snapshot()
	-- By the player.
	w.slash("compare")
	H.play(w, 25, 30)
	check("another profile is on while it measures", db.active ~= "balanced" or not H.deepequal(P.Snapshot(), before))
	local from = #w.log + 1
	H.run(w, "stop")
	check("stopped", not Bench.IsRunning() and w.logHas("Measurement cancelled (you stopped it).", from))
	check("stopped: settings put back", H.deepequal(P.Snapshot(), before))
	check("stopped: says so", w.logHas("Your settings are already back.", from))
	eq("stopped: no result kept", tostring(db.lastCompare), "nil")
	-- By a fight: the settings go back when it ends.
	w.slash("compare")
	H.play(w, 25, 30)
	from = #w.log + 1
	w.enterCombat()
	w.advance(1)
	check("combat: cancelled", not Bench.IsRunning() and w.logHas("Measurement cancelled (you entered combat).", from))
	check("combat: says the settings come back later", w.logHas("Your settings will be put back when combat ends.", from))
	w.leaveCombat()
	check("combat: settings put back afterwards", H.deepequal(P.Snapshot(), before))
	-- Not started in combat.
	w.enterCombat()
	from = #w.log + 1
	w.slash("compare")
	check("not started in combat", not Bench.IsRunning())
	w.leaveCombat()
	-- By a loading screen.
	w.slash("compare")
	H.play(w, 25, 30)
	w.fire("LOADING_SCREEN_ENABLED")
	w.advance(5)
	check("loading screen: cancelled and put back", not Bench.IsRunning() and H.deepequal(P.Snapshot(), before))
	-- By a restore.
	w.slash("compare")
	H.play(w, 25, 30)
	H.run(w, "restore")
	check("restore: the comparison stops", not Bench.IsRunning())
	eq("restore: and the restore rules", db.active, nil)
	w.finalChecks()
end)

---------------------------------------------------------------------------
-- The Lab
---------------------------------------------------------------------------

-- A computer where FSR costs 3 ms, volumetric fog 2 ms and far lights 0.4 ms.
local function labCost(w)
	local scale = scaleOf(w)
	local ms = 30 + 2.5 * BIG_MP * scale * scale
	if w.get("ResampleQuality") == "3" and scale < 1 then
		ms = ms + 3
	end
	if w.get("volumeFog") == "1" then
		ms = ms + 2
	end
	if tonumber(w.get("maxLightDist")) > 1024 then
		ms = ms + 0.4
	end
	return ms
end

local function runLab(w, cost)
	w.slash("lab")
	return finish(w, w.ns.Lab.IsRunning, function()
		return (cost or labCost)(w)
	end)
end

scenario("bench: a full Lab run, its results and applying them", function()
	local w = H.Installed({ window = BIG, tooltips = true })
	local ns = w.ns
	local P, Lab, db = ns.Profiles, ns.Lab, ns.db
	local before = P.Snapshot()
	local undo = H.undoCount(w)
	local from = #w.log + 1
	runLab(w)
	check("finished", not Lab.IsRunning())
	check("settings put back", H.deepequal(P.Snapshot(), before))
	eq("no undo step for the run itself", H.undoCount(w), undo)
	check("skipped settings are listed with the reason", w.logHas(
		"Skipped: Soft shadows (already at the cheap value), Shadow mode (already at the cheap value), Bloom (missing on this client).",
		from))
	local by = {}
	for _, row in ipairs(db.lab.results) do
		by[row.cvar] = row
	end
	eq("eight settings tested", #db.lab.results, 8)
	eq("sorted by saving", db.lab.results[1].cvar .. " " .. db.lab.results[2].cvar .. " " .. db.lab.results[3].cvar,
		"ResampleQuality volumeFog maxLightDist")
	check("FSR: 3 ms", near(by.ResampleQuality.saving, 3, 0.05), by.ResampleQuality.saving)
	eq("FSR: shown, never ticked by itself (a visible change)", tostring(by.ResampleQuality.auto) .. tostring(by.ResampleQuality.use),
		"falsefalse")
	check("volumetric fog: 2 ms", near(by.volumeFog.saving, 2, 0.05), by.volumeFog.saving)
	eq("volumetric fog: ticked (mild, and worth it)", tostring(by.volumeFog.auto) .. tostring(by.volumeFog.use), "truetrue")
	check("far lights: 0.4 ms", near(by.maxLightDist.saving, 0.4, 0.05), by.maxLightDist.saving)
	eq("far lights: mild but under the limit on 47 ms frames", tostring(by.maxLightDist.auto), "false")
	eq("what was tried", by.maxLightDist.a .. " -> " .. by.maxLightDist.b, "2048 -> 1024")
	check("the frame time of the run is kept", near(db.lab.baseMs, 47.06, 0.2), db.lab.baseMs)
	eq("and where it ran", db.lab.profile .. "/" .. db.lab.zone .. "/" .. db.lab.scale, "balanced/Quiet Meadow/0.75")
	local reasons = {}
	for _, entry in ipairs(db.lab.skipped) do
		reasons[#reasons + 1] = entry.cvar .. "=" .. tostring(entry.reasonKey)
		check("a skipped entry stores the key of its reason, not a text", entry.reason == nil and entry.label == nil)
	end
	eq("skipped, with the key of the reason", table.concat(reasons, " "),
		"shadowSoft=LAB_SKIP_CHEAP shadowMode=LAB_SKIP_CHEAP bloomEnable=LAB_SKIP_MISSING")
	eq("a reason reads in the language in use", Lab.SkipReason(db.lab.skipped[1]), "already at the cheap value")
	eq("with its argument", Lab.SkipReason({ reasonKey = "LAB_SKIP_REFUSED", reasonArg = 3 }), "the game did not accept 3")
	eq("a result from an older version only has the text", Lab.SkipReason({ reason = "ya guardado" }), "ya guardado")
	eq("nothing usable", Lab.SkipReason(nil) .. Lab.SkipReason({}), "??")
	check("report in the chat", w.logHas("Lab in Quiet Meadow (Balanced, scale 75%, 47 ms per frame):", from)
		and w.logHas("Volumetric fog (1 -> 0): saves 2.0 ms (~+0.9 fps), noise 0.0 ms, |cff33ff99recommended|r", from)
		and w.logHas("Reflections (3 -> 0): saves 0.0 ms (~+0.0 fps), noise 0.0 ms, |cff999999unreliable|r", from))

	-- The Lab tab shows them; ticking is by setting, not by row text.
	ns.Panel.Show("lab")
	local ui = ns.Panel.Ui("lab")
	local rows = {}
	for _, row in ipairs(ui.rows) do
		if row.cvar then
			rows[row.cvar] = row
		end
	end
	check("a row per result", rows.ResampleQuality ~= nil and rows.volumeFog ~= nil and rows.reflectionMode ~= nil)
	check("ticks as the run left them", rows.volumeFog.check:GetChecked() and not rows.ResampleQuality.check:GetChecked())
	w.click(rows.ResampleQuality.check, true)
	eq("a tick in the panel", by.ResampleQuality.use, true)
	Lab.SetUse("maxLightDist", true)
	Lab.SetUse("nothing", true)

	-- Apply: one undo step, written on top of the profile, and kept through profile changes.
	w.resetWrites()
	from = #w.log + 1
	w.click(ui.apply)
	w.advance(3)
	eq("three savings active", P.OverrideCount(), 3)
	eq("their values", w.get("ResampleQuality") .. "/" .. w.get("volumeFog") .. "/" .. w.get("maxLightDist"), "1/0/1024")
	eq("one undo step", H.undoCount(w), undo + 1)
	check("said in the chat", w.logHas("Lab savings: 3 active", from))
	eq("what lay underneath is remembered", db.overrideBase.ResampleQuality .. "/" .. db.overrideBase.volumeFog .. "/"
		.. db.overrideBase.maxLightDist, "3/1/2048")
	H.cycle(w)
	eq("they hold through profiles and capitals", w.get("ResampleQuality") .. "/" .. w.get("volumeFog") .. "/" .. w.get("maxLightDist"),
		"1/0/1024")
	-- Unticking one and applying again removes just that one.
	Lab.SetUse("maxLightDist", false)
	from = #w.log + 1
	Lab.ApplySelected()
	w.advance(3)
	eq("two left", P.OverrideCount() .. "/" .. w.get("maxLightDist"), "2/2048")
	check("said", w.logHas("1 removed because you unticked them.", from))
	-- Undo gives the savings back as they were.
	H.run(w, "undo")
	eq("undo: three again", P.OverrideCount() .. "/" .. w.get("maxLightDist"), "3/1024")
	-- A new run skips what is already saved.
	from = #w.log + 1
	runLab(w)
	check("already saved: skipped", w.logHas("FSR resampling (already saved by the Lab)", from))
	eq("the savings survive the run", P.OverrideCount() .. "/" .. w.get("volumeFog"), "3/0")
	-- Remove all of them.
	ns.Panel.Refresh()
	from = #w.log + 1
	w.click(ui.clear)
	w.advance(3)
	eq("removed", P.OverrideCount() .. "/" .. w.get("ResampleQuality") .. "/" .. w.get("volumeFog") .. "/" .. w.get("maxLightDist"),
		"0/3/1/2048")
	check("said", w.logHas("Lab savings removed", from))
	check("everything is as before the Lab", H.deepequal(P.Snapshot(), before))
	check("tooltips render", w.hoverAll() > 20)
	w.finalChecks()
end)

scenario("bench: the Lab at the refresh rate, moving, in combat and repeating", function()
	local w = H.Installed({ window = BIG })
	local ns = w.ns
	local P, Lab, db = ns.Profiles, ns.Lab, ns.db
	local before = P.Snapshot()

	-- A computer that reaches the refresh rate: no saving can show, and it says why.
	local from = #w.log + 1
	runLab(w, function()
		return 1000 / 60
	end)
	check("at 60 fps on a 60 Hz screen: the screen is the limit", w.logHas(
		"The test ran at your refresh rate (60 Hz): the screen sets the limit here, so a cheaper setting cannot show a saving.", from))
	for _, row in ipairs(db.lab.results) do
		eq("nothing ticked at the refresh rate: " .. row.cvar, row.use, false)
	end
	eq("the check", tostring(Lab.AtRefresh(1000 / 60)) .. "/" .. tostring(Lab.AtRefresh(25)) .. "/" .. tostring(Lab.AtRefresh(nil)),
		"60/nil/nil")
	check("not said on a slower run", (function()
		local mark = #w.log + 1
		runLab(w)
		return not w.logHas("The test ran at your refresh rate", mark)
	end)())

	-- Moving pauses it; standing still resumes; moving for too long cancels.
	w.slash("lab")
	playCost(w, 12, function()
		return labCost(w)
	end)
	from = #w.log + 1
	w.speed = 7
	playCost(w, 3, function()
		return labCost(w)
	end)
	check("moving: paused", Lab.IsRunning() and w.logHas("You are moving: Lab paused.", from))
	w.speed = 0
	playCost(w, 2, function()
		return labCost(w)
	end)
	check("still again: goes on", Lab.IsRunning() and w.logHas("Still again: repeating the current phase.", from))
	w.speed = 7
	from = #w.log + 1
	playCost(w, Lab.MOVE_LIMIT + 3, function()
		return labCost(w)
	end)
	w.speed = 0
	w.advance(3)
	check("moving too long: cancelled", not Lab.IsRunning() and w.logHas("Lab cancelled (you moved for more than 20 s).", from))
	check("and the settings are back", H.deepequal(P.Snapshot(), before))

	-- Combat cancels it and the settings go back afterwards; it does not start in combat.
	w.slash("lab")
	playCost(w, 12, function()
		return labCost(w)
	end)
	from = #w.log + 1
	w.enterCombat()
	w.advance(1)
	check("combat: cancelled", not Lab.IsRunning() and w.logHas("Lab cancelled (you entered combat).", from))
	w.leaveCombat()
	check("combat: settings back afterwards", H.deepequal(P.Snapshot(), before))
	w.enterCombat()
	from = #w.log + 1
	w.slash("lab")
	check("not started in combat", not Lab.IsRunning() and w.logHas("Cannot test in combat.", from))
	w.leaveCombat()

	-- /ef lab stop, a loading screen, and the words of the command.
	w.slash("lab")
	playCost(w, 5, function()
		return labCost(w)
	end)
	from = #w.log + 1
	w.slash("lab")
	check("already running", w.logHas("The Lab is already running", from))
	w.slash("measure")
	check("no measurement meanwhile", w.logHas("The Lab is measuring.", from) and w.logCount("Measuring for", from) == 0)
	H.run(w, "lab stop")
	check("/ef lab stop", not Lab.IsRunning() and w.logHas("Lab cancelled (you stopped it).", from))
	from = #w.log + 1
	H.run(w, "lab stop")
	check("nothing to stop", w.logHas("The Lab is not running.", from))
	H.run(w, "lab sideways")
	check("odd argument: usage", not Lab.IsRunning())
	w.slash("lab")
	playCost(w, 5, function()
		return labCost(w)
	end)
	w.fire("LOADING_SCREEN_ENABLED")
	w.advance(5)
	check("loading screen: cancelled and put back", not Lab.IsRunning() and H.deepequal(P.Snapshot(), before))

	-- Repeating one setting updates only its row.
	runLab(w)
	local function row(cvar)
		for _, entry in ipairs(db.lab.results) do
			if entry.cvar == cvar then
				return entry
			end
		end
	end
	local fsr = row("ResampleQuality").saving
	Lab.SetUse("maxLightDist", true)
	Lab.Repeat("maxLightDist")
	check("repeat: running", Lab.IsRunning() and Lab.Repeating() == "maxLightDist")
	finish(w, Lab.IsRunning, function()
		return labCost(w) + (w.get("maxLightDist") == "2048" and 1.6 or 0)
	end)
	check("repeat: the row has the new measurement", near(row("maxLightDist").saving, 2, 0.05), row("maxLightDist").saving)
	eq("repeat: the tick the player set is kept", row("maxLightDist").use, true)
	eq("repeat: the other rows are untouched", row("ResampleQuality").saving, fsr)
	eq("repeat: still eight rows", #db.lab.results, 8)
	check("repeat: settings back", H.deepequal(P.Snapshot(), before))
	from = #w.log + 1
	Lab.Repeat("shadowSoft")
	check("a setting that cannot be tested is not repeated", not Lab.IsRunning() and w.logHas("Cannot repeat Soft shadows", from))
	w.finalChecks()
end)

scenario("bench: the candidates of the Lab", function()
	local w = H.Installed({})
	local Lab = w.ns.Lab
	local names = {}
	for index, def in ipairs(Lab.CANDIDATES) do
		names[index] = def.cvar
		check("candidate " .. def.cvar .. " has a name and a visual note", Lab.Label(def.cvar) ~= def.cvar and Lab.Visual(def.cvar) ~= "")
		check("candidate " .. def.cvar .. " may be written", not w.ns.Cvar.Forbidden(def.cvar))
		eq("its place in the order", Lab.ORDER[def.cvar], index)
	end
	eq("the candidates, in test order", table.concat(names, " "), "ResampleSharpness ResampleQuality shadowSoft shadowBlendCascades "
		.. "shadowMode textureFilteringMode ffxAntiAliasingMode bloomEnable volumeFog maxLightDist reflectionMode")
	check("found whatever the capitals", Lab.IsCandidate("volumefog") and Lab.IsCandidate("ResampleQuality")
		and not Lab.IsCandidate("graphicsShadowQuality") and not Lab.IsCandidate(nil))
	-- The cheap values stay inside what is known to be safe.
	for _, def in ipairs(Lab.CANDIDATES) do
		local cheap = type(def.b) == "function" and def.b(2048) or def.b
		if def.cvar == "ffxAntiAliasingMode" then
			check("antialiasing: never 3 or 4", cheap ~= 3 and cheap ~= 4)
		elseif def.cvar == "reflectionMode" then
			check("reflections: never 4", cheap ~= 4)
		end
	end
	-- Paused (after a restore) it only measures: started and stopped, everything is as it was.
	H.run(w, "restore")
	local paused = w.ns.Profiles.Snapshot()
	w.slash("lab")
	H.play(w, 12, 30)
	H.run(w, "lab stop")
	check("paused: stopped", not Lab.IsRunning())
	check("paused: the restored settings are untouched", H.deepequal(w.ns.Profiles.Snapshot(), paused))
	eq("paused: still no profile", w.ns.db.active, nil)
	w.finalChecks()
end)

scenario("bench: the Measure tab", function()
	local w = H.Installed({ tooltips = true })
	local ns = w.ns
	local Bench, Panel, db = ns.Bench, ns.Panel, ns.db
	Panel.Show("measure")
	local ui = Panel.Ui("measure")
	check("nothing measured: says so", ui.empty:IsShown())
	w.click(ui.measure)
	check("the button measures", Bench.IsRunning())
	Panel.Refresh()
	check("Stop is usable while it runs, Measure is not", ui.stop:IsEnabled() and not ui.measure:IsEnabled())
	w.click(ui.stop)
	w.advance(3)
	check("the Stop button stops", not Bench.IsRunning())
	w.click(ui.measure)
	H.play(w, Bench.DEFAULT_SECONDS + 1, 45)
	eq("one measurement", #db.history, 1)
	Panel.Refresh()
	check("the table shows it", not ui.empty:IsShown() and tostring(ui.cells[1][1]:GetText()):find("Balanced", 1, true) ~= nil,
		ui.cells[1][1]:GetText())
	w.click(ui.compare)
	check("the Compare button compares", Bench.IsRunning())
	H.run(w, "stop")
	-- The FPS counter.
	w.click(ui.fps, true)
	check("counter on", Bench.OverlayShown() and db.overlay and true)
	H.play(w, 2, 50)
	w.click(ui.fps, false)
	check("counter off", not Bench.OverlayShown())
	H.run(w, "fps")
	check("/ef fps toggles it", Bench.OverlayShown())
	H.run(w, "fps")
	-- Memory.
	local from = #w.log + 1
	w.click(ui.memory)
	check("the memory button reports", #w.log > from - 1)
	H.run(w, "memory")
	check("tooltips render", w.hoverAll() > 10)
	w.finalChecks()
end)
