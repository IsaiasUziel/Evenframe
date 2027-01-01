-- Automatic night: another image look when night falls in the game. The client says whether
-- it is day or night in up to three ways (a function, an event, the server clock); every
-- combination a client may offer is tried here.

local H = ...
local check, eq, scenario = H.check, H.eq, H.scenario
local look, lookOf, undoCount, setNight = H.look, H.lookOf, H.undoCount, H.setNight

local OWN = { Brightness = "47", Contrast = "58", Gamma = "1.1" }
local CLOCK = "server time (GetGameTime)"

local DETECTION = {
	{ name = "IsDayTime and the event", opts = { dayTime = "ok", clock = true }, source = "C_DateAndTime.IsDayTime", event = true },
	{ name = "IsDayTime without the event", opts = { dayTime = "ok", clock = true, noDiel = true },
		source = "C_DateAndTime.IsDayTime", event = false },
	{ name = "no IsDayTime: server time and the event", opts = { clock = true }, source = CLOCK, event = true },
	{ name = "IsDayTime raises an error: server time", opts = { dayTime = "error", clock = true, noDiel = true }, source = CLOCK,
		event = false },
	{ name = "IsDayTime does not return a boolean: server time", opts = { dayTime = "odd", clock = true }, source = CLOCK,
		event = true },
}

local function player(more)
	local opts = { manual = OWN }
	for key, value in pairs(more or {}) do
		opts[key] = value
	end
	return H.Veteran(opts)
end

for _, mode in ipairs(DETECTION) do
	scenario("night: " .. mode.name, function()
		local w = player(mode.opts)
		local ns = w.ns
		local P, Auto = ns.Profiles, ns.Auto
		setNight(w, false)
		w.login()
		local db = ns.db
		local night, source = Auto.NightInfo()
		eq("source", source, mode.source)
		eq("by day", night, false)
		eq("event registered", Auto.NightStatus().event, mode.event)
		check("without automatic night nothing checks every minute", not Auto.NightStatus().watching)

		-- Off: nothing happens even when night falls.
		setNight(w, true)
		w.fire("DIEL_CYCLE_CHANGED")
		w.advance(130)
		eq("off: the image does not change at night", look(w) .. " " .. H.pictureWrites(w), "47/58/1.1 0")
		eq("off: period", P.Period(), "day")
		setNight(w, false)

		-- Turning it on by day: nothing changes, one undo step.
		local undo = undoCount(w)
		H.run(w, "night")
		eq("on", db.nightAuto, true)
		eq("on by day: same image", look(w) .. " " .. H.pictureWrites(w), "47/58/1.1 0")
		eq("on: one undo step", undoCount(w), undo + 1)
		check("on: the check every minute runs", Auto.NightStatus().watching)
		undo = undoCount(w)

		-- Day -> night
		setNight(w, true)
		if mode.event then
			w.fire("DIEL_CYCLE_CHANGED", true)
			w.advance(1)
		else
			w.advance(5)
			eq("no event: not looked at yet", look(w), "47/58/1.1")
			w.advance(61)
		end
		eq("night: the Night look", look(w), lookOf(P, "night"))
		eq("night: period", P.Period() .. "/" .. tostring(db.appliedPeriod), "night/night")
		eq("night: no undo step", undoCount(w), undo)
		w.advance(200)
		eq("night: a single line in the chat", w.logCount("It is night now"), 1)
		eq("night: the day slot is not touched", db.lookDay, "custom")
		check("night: not rewritten every minute", H.pictureWrites(w) == 3, H.pictureWrites(w))

		-- The period you are in is the one you edit.
		H.run(w, "look vivid")
		eq("at night: the look goes to the night slot", tostring(db.lookNight) .. "/" .. db.lookDay, "vivid/custom")
		P.SetPicture("Gamma", 1.4)
		w.advance(3)
		eq("at night: the slider edits the night Custom", tostring(db.lookNight) .. "/" .. db.customNight.Gamma .. "/"
			.. db.customDay.Gamma, "custom/1.4/1.1")
		eq("at night: image", look(w), "50/65/1.4")
		undo = undoCount(w)

		-- Night -> day
		setNight(w, false)
		if mode.event then
			w.fire("DIEL_CYCLE_CHANGED", false)
			w.advance(1)
		else
			w.advance(61)
		end
		eq("day: the day look is back", look(w), "47/58/1.1")
		eq("day: period", P.Period() .. "/" .. tostring(db.appliedPeriod), "day/day")
		eq("day: no undo step", undoCount(w), undo)
		eq("day: a single line", w.logCount("It is day now"), 1)
		P.SetPicture("Brightness", 49)
		w.advance(3)
		eq("by day: the slider edits the day Custom", db.customDay.Brightness .. "/" .. db.customNight.Brightness, "49/50")

		-- The second night: the night Custom is back.
		setNight(w, true)
		w.fire("DIEL_CYCLE_CHANGED")
		w.advance(62)
		eq("second night: night Custom", look(w), "50/65/1.4")

		-- /ef diag says where the answer comes from.
		local from = #w.log + 1
		H.run(w, "diag")
		check("diagnosis: source", w.logHas("according to " .. mode.source, from))
		check("diagnosis: event", w.logHas(mode.event and "DIEL_CYCLE_CHANGED event: registered"
			or "DIEL_CYCLE_CHANGED event: this client does not have it", from))
		check("diagnosis: IsDayTime", w.logHas("C_DateAndTime.IsDayTime: " .. (({ ok = "night", error = "raises an error",
			odd = "does not return yes or no" })[mode.opts.dayTime or ""] or "does not exist"), from))

		-- Turning it off at night: the day look is back, with one undo step.
		undo = undoCount(w)
		H.run(w, "night")
		eq("off at night: day look", look(w), "49/58/1.1")
		eq("off: one undo step", undoCount(w), undo + 1)
		check("off: the check stops", not Auto.NightStatus().watching)
		H.run(w, "undo")
		eq("undo turning it off: on again", db.nightAuto, true)
		eq("undo turning it off: night image", look(w), "50/65/1.4")
		w.finalChecks()
	end)
end

scenario("night: server hours, and a client with no data", function()
	local w = H.Veteran({ clock = true })
	local Auto = w.ns.Auto
	w.login()
	for hour, night in pairs({ [0] = true, [5] = true, [6] = false, [12] = false, [19] = false, [20] = true, [23] = true }) do
		w.hour = hour
		eq(("%d h"):format(hour), Auto.IsNight(), night)
	end
	w.finalChecks()

	-- Neither IsDayTime nor GetGameTime: it cannot be known, so nothing ever changes.
	local w2 = player()
	w2.login()
	local night, source = w2.ns.Auto.NightInfo()
	eq("no data: unknown", tostring(night) .. "/" .. source, "nil/no data")
	w2.slash("night")
	w2.advance(200)
	eq("no data: on, but no changes", tostring(w2.ns.db.nightAuto) .. " " .. look(w2) .. " " .. H.pictureWrites(w2),
		"true 47/58/1.1 0")
	check("no data: says so", w2.logHas("does not say whether it is day or night"))
	H.run(w2, "diag")
	check("no data: diagnosis", w2.logHas("Now: unknown, according to no data"))
	w2.finalChecks()
end)

scenario("night: look trials, combat, pause, measuring and logging in", function()
	local w = player({ dayTime = "ok", clock = true })
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	setNight(w, false)
	w.login()
	local db = ns.db
	H.run(w, "night")
	local undo = undoCount(w)

	-- It does not fight the countdown: night falls in the middle of a trial.
	P.TryLook("vivid")
	w.advance(5)
	setNight(w, true)
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(6)
	check("nightfall mid-trial: the trial goes on", P.TrialActive())
	eq("nightfall mid-trial: trial image", look(w), lookOf(P, "vivid"))
	eq("nightfall mid-trial: the night is not applied yet", tostring(db.appliedPeriod or "day"), "day")
	w.advance(5)
	check("the trial is over", not P.TrialActive())
	eq("unconfirmed at night: the night look is left", look(w), lookOf(P, "night"))
	eq("unconfirmed: the day look did not change", db.lookDay, "custom")
	eq("no undo steps", undoCount(w), undo)

	-- Keeping in the middle of a transition: the look stays for the period it was chosen in.
	setNight(w, false)
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(2)
	eq("day again", look(w), "47/58/1.1")
	P.TryLook("lowsun")
	setNight(w, true)
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(2)
	P.KeepLook()
	w.advance(3)
	eq("kept for the day", db.lookDay .. "/" .. tostring(db.lookNight), "lowsun/nil")
	eq("but it is night now: night image", look(w), lookOf(P, "night"))
	undo = undoCount(w)

	-- Combat: the change waits.
	w.enterCombat()
	setNight(w, false)
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(130)
	eq("combat: day breaks but nothing is written", look(w), lookOf(P, "night"))
	w.leaveCombat()
	eq("combat: afterwards, the day look", look(w), lookOf(P, "lowsun"))
	eq("combat: no undo steps", undoCount(w), undo)

	-- A setup saved by day, applied at night, uses the night look.
	H.run(w, "save by day")
	local saved = db.snapshots[1]
	eq("capture: period", saved.state.image.period, "day")
	setNight(w, true)
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(2)
	eq("night", look(w), lookOf(P, "night"))
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("a day setup applied at night: the night look", look(w), lookOf(P, "night"))
	setNight(w, false)
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(2)
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("and by day: the day one", look(w), lookOf(P, "lowsun"))

	-- It does not change while a measurement runs; when it ends, it does.
	undo = undoCount(w)
	w.slash("compare")
	w.frames_for(5)
	setNight(w, true)
	w.fire("DIEL_CYCLE_CHANGED")
	w.frames_for(20)
	eq("measuring: night falls but the image is not touched", look(w), lookOf(P, "lowsun"))
	w.slash("stop")
	w.advance(62)
	eq("measurement over: the night look", look(w), lookOf(P, "night"))
	eq("measuring: no undo steps", undoCount(w), undo)

	-- Logging in during another period: the right one is set, with no undo step.
	local w2 = H.Reload(w, { dayTime = "ok", clock = true })
	setNight(w2, false)
	w2.login()
	eq("logging in by day after leaving at night: day look", look(w2), lookOf(P, "lowsun"))
	eq("logging in: no new undo steps", #w2.ns.db.undo, undo)
	check("logging in: the check runs", w2.ns.Auto.NightStatus().watching)
	w2.advance(300)
	eq("logging in: not rewritten every minute", H.pictureWrites(w2), 3)

	-- Paused (after a restore) nothing changes by itself.
	H.run(w2, "restore")
	local paused = look(w2)
	local writes = H.pictureWrites(w2)
	setNight(w2, true)
	w2.fire("DIEL_CYCLE_CHANGED")
	w2.advance(130)
	eq("paused: night falls and nothing is written", look(w2) .. " " .. H.pictureWrites(w2), paused .. " " .. writes)
	w2.finalChecks()
	w.finalChecks()
end)

scenario("night: with it off only the day slot exists", function()
	local w = H.Veteran({ dayTime = "ok", clock = true })
	local ns = w.ns
	local P = ns.Profiles
	setNight(w, true)
	w.login()
	local db = ns.db
	H.run(w, "look vivid")
	P.SetPicture("Gamma", 1.3)
	w.advance(3)
	eq("off and at night: the day slot is edited", db.lookDay .. "/" .. tostring(db.lookNight) .. "/" .. tostring(db.customNight),
		"custom/nil/nil")
	eq("off: day Custom", db.customDay.Gamma, 1.3)
	-- Undoing the switch even though no setting changes (by day).
	setNight(w, false)
	local undo = undoCount(w)
	H.run(w, "night")
	eq("on by day: step stacked", undoCount(w), undo + 1)
	H.run(w, "undo")
	eq("undo the switch: off", db.nightAuto, false)
	check("undo the switch: the step was not skipped", w.logHas("Undone: Automatic night on"))
	w.finalChecks()
end)

scenario("night: the period scheduler is the same one for every period", function()
	-- The scheduler knows periods, not "night": day and night are the two it has today.
	local w = player({ dayTime = "ok", clock = true })
	local ns = w.ns
	local P, Auto = ns.Profiles, ns.Auto
	setNight(w, false)
	w.login()
	check("periods by id", P.IsPeriod("day") and P.IsPeriod("night") and not P.IsPeriod("noon") and not P.IsPeriod(nil))
	eq("their names", P.PeriodName("day") .. "/" .. P.PeriodName("night"), "day/night")
	eq("off: the scheduler answers day whatever the hour", Auto.Period(), "day")
	setNight(w, true)
	eq("off at night: still day", Auto.Period() .. "/" .. tostring(Auto.Scheduled()), "day/false")
	H.run(w, "night")
	eq("on at night: night", Auto.Period() .. "/" .. tostring(Auto.Scheduled()), "night/true")
	eq("and the look follows", look(w), lookOf(P, "night"))
	setNight(w, false)
	Auto.CheckPeriod()
	w.advance(3)
	eq("a check by hand applies the period", P.Period() .. " " .. look(w), "day 47/58/1.1")
	w.finalChecks()
end)
