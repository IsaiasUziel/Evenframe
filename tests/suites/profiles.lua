-- Profiles on the light tier: the character texture setting is written once and never
-- again, crowd detail follows the City profile, and restore gives back what the backup has.
-- (A character texture setting that changes between profiles makes the game rebuild every
-- character on screen: they vanish for a moment. So it is the same in all four.)

local H = ...
local World, check, eq, near, scenario = H.World, H.check, H.eq, H.near, H.scenario

local CTL, RAIDCTL, CROWD = "componentTextureLevel", "RAIDcomponentTextureLevel", "animFrameSkipLOD"
local PIN = "1"
local ORDER = H.ORDER

-- Someone who has used the addon for a while. opts.backup: the character texture value in the
-- backup ("1", "0", or false: the backup never had it). Their saved captures carry 0.
local function veteran(opts)
	local more = {}
	for key, value in pairs(opts) do
		more[key] = value
	end
	more.backup, more.active = nil, nil
	more.mutate = function(saved)
		if opts.backup == false then
			saved.backup[CTL], saved.backup[RAIDCTL] = nil, nil
		else
			saved.backup[CTL], saved.backup[RAIDCTL] = opts.backup, opts.backup
		end
		for _, entry in ipairs(saved.snapshots) do
			entry.cvars[CTL], entry.cvars[RAIDCTL], entry.cvars.Gamma = "0", "0", "1.2"
		end
		for _, entry in ipairs(saved.undo) do
			entry.cvars[CTL], entry.cvars[RAIDCTL] = "0", "0"
		end
		saved.undo[1].cvars.Gamma = "0.9"
		if opts.active then
			saved.active = opts.active
		end
	end
	return H.Veteran(more)
end

scenario("profiles: a long-time player, backup with character textures at 1", function()
	local w = veteran({ backup = "1" })
	local ns = w.ns
	local P, State, Bench = ns.Profiles, ns.State, ns.Bench
	w.raw(CTL, "0")
	w.raw(RAIDCTL, "0")
	w.login()
	local db = ns.db

	check("saved data loads", type(db) == "table")
	eq("data layout", db.schema, 1)
	eq("active profile kept", db.active, "balanced")
	check("undo steps kept", #db.undo >= 3, #db.undo)
	eq("saved setups kept", #db.snapshots, 1)
	check("no error at login", not w.logHas("Something failed"))
	eq("light tier", P.Tier(), "light")
	eq("value pinned on light", P.PinnedTexture(), 1)
	eq("logging in writes nothing: the value stays as it was left", w.get(CTL) .. "/" .. w.totalWrites(), "0/0")

	-- The first profile applied: a single write, to the pinned value.
	H.run(w, "balanced")
	eq("first profile: the pinned value, written once", w.get(CTL) .. "/" .. w.count(CTL), PIN .. "/1")
	eq("first profile: the raid variant too", w.get(RAIDCTL), PIN)

	-- Going round the four profiles: not one more write.
	w.resetWrites()
	for round = 1, 4 do
		for _, id in ipairs(ORDER) do
			if round % 2 == 0 then
				w.slash(id)
			else
				P.Apply(id, { quiet = true })
			end
			w.advance(2.5)
			eq(("value after %s (round %d)"):format(id, round), w.get(CTL), PIN)
			eq(("crowd detail after %s (round %d)"):format(id, round), w.get(CROWD), id == "city" and "1" or "0")
			eq("active profile after " .. id, db.active, id)
		end
	end
	eq("0 character texture writes in 16 profile changes", w.count(CTL), 0)
	eq("0 raid character texture writes in 16 profile changes", w.count(RAIDCTL), 0)
	check("the counter does see the other changes (view distance)", w.count("graphicsViewDistance") >= 12,
		w.count("graphicsViewDistance"))
	check("crowd detail written on every way into and out of City", w.count(CROWD) >= 7, w.count(CROWD))

	-- What Compare takes as right: the pinned value in all four.
	for _, id in ipairs(ORDER) do
		eq("expected value, " .. id, P.ExpectedValues(id)[CTL], PIN)
		eq("expected raid value, " .. id, P.ExpectedValues(id)[RAIDCTL], PIN)
		eq("expected crowd detail, " .. id, P.ExpectedValues(id)[CROWD], id == "city" and "1" or "0")
	end

	-- Automatic City: into and out of capitals.
	H.run(w, "balanced")
	w.resetWrites()
	for round = 1, 5 do
		w.enterZone(round % 2 == 0 and H.OTHER_CAPITAL or H.CAPITAL)
		eq("automatic: City on the way in (round " .. round .. ")", db.active, "city")
		eq("automatic: value in the capital", w.get(CTL), PIN)
		eq("crowd detail in the capital", w.get(CROWD), "1")
		w.enterZone(H.OUTSIDE)
		eq("automatic: default profile on the way out (round " .. round .. ")", db.active, "balanced")
		eq("automatic: value outside", w.get(CTL), PIN)
		eq("crowd detail outside", w.get(CROWD), "0")
	end
	eq("0 writes in 10 automatic changes", w.count(CTL), 0)
	eq("0 raid writes in 10 automatic changes", w.count(RAIDCTL), 0)
	eq("crowd detail written on each automatic change", w.count(CROWD), 10)

	-- Inside an instance (the raid settings are not written) and in combat (it waits).
	w.instance = true
	P.Apply("performance", { quiet = true })
	w.advance(3)
	w.instance = false
	w.enterCombat()
	w.slash("sharp")
	w.advance(1)
	eq("combat: not applied yet", db.active, "performance")
	w.leaveCombat()
	eq("combat: applied on leaving it", db.active, "sharp")
	eq("0 writes after the instance and the fight", w.count(CTL) + w.count(RAIDCTL), 0)

	-- Undo: the old captures (character textures 0) and the ones made above.
	w.resetWrites()
	local steps = 0
	while State.UndoCount() > 0 and steps < 30 do
		H.run(w, "undo")
		steps = steps + 1
		eq("value after undo " .. steps, w.get(CTL), PIN)
		eq("raid value after undo " .. steps, w.get(RAIDCTL), PIN)
	end
	check("steps were undone", steps >= 3, steps)
	eq("0 writes while undoing the whole stack", w.count(CTL) + w.count(RAIDCTL), 0)
	eq("crowd detail follows the profile of the capture", w.get(CROWD), db.active == "city" and "1" or "0")

	-- A capture made by hand with 0 in both, plus another difference.
	local capture = State.Capture("test")
	capture.cvars[CTL], capture.cvars[RAIDCTL], capture.cvars.Gamma = "0", "0", "1.3"
	db.undo[#db.undo + 1] = capture
	w.resetWrites()
	H.run(w, "undo")
	check("hand-made capture applied (gamma 1.3)", near(w.get("Gamma"), 1.3), w.get("Gamma"))
	eq("value after the hand-made capture", w.get(CTL), PIN)
	eq("raid value after the hand-made capture", w.get(RAIDCTL), PIN)
	eq("0 writes with the hand-made capture", w.count(CTL) + w.count(RAIDCTL), 0)

	-- The same name in another case (CVar names are not case sensitive).
	capture = State.Capture("test 2")
	capture.cvars[CTL], capture.cvars[RAIDCTL] = nil, nil
	capture.cvars.ComponentTextureLevel, capture.cvars.raidcomponenttexturelevel = "0", "2"
	capture.cvars.Gamma = "1.1"
	db.undo[#db.undo + 1] = capture
	w.resetWrites()
	H.run(w, "undo")
	check("capture with other capitals applied (gamma 1.1)", near(w.get("Gamma"), 1.1), w.get("Gamma"))
	eq("value with other capitals", w.get(CTL), PIN)
	eq("raid value with other capitals", w.get(RAIDCTL), PIN)
	eq("0 writes with other capitals", w.count(CTL) + w.count(RAIDCTL), 0)

	-- A capture that differs only in the pinned setting is "the same": nothing to undo.
	capture = State.Capture("only the pinned one")
	capture.cvars[CTL] = "0"
	db.undo = { capture }
	local from = #w.log + 1
	H.run(w, "undo")
	check("nothing to undo", w.logHas("There are no changes to undo.", from))
	eq("value unchanged", w.get(CTL), PIN)
	local source = { [CTL] = "0", Gamma = "1" }
	local out = P.CaptureValues(source)
	eq("CaptureValues leaves its argument alone", source[CTL], "0")
	eq("CaptureValues pins the value", out[CTL], PIN)
	eq("CaptureValues pins the raid value", out[RAIDCTL], PIN)
	eq("CaptureValues keeps the rest", out.Gamma, "1")
	check("CaptureValues fills in crowd detail", out[CROWD] ~= nil)

	-- A setup saved long ago (character textures 0, gamma 1.2).
	H.run(w, "performance")
	w.resetWrites()
	State.ApplySnapshot(db.snapshots[1].id)
	w.advance(3)
	check("saved setup applied (gamma 1.2)", near(w.get("Gamma"), 1.2), w.get("Gamma"))
	eq("saved setup: profile", db.active, "balanced")
	eq("saved setup: value", w.get(CTL), PIN)
	eq("saved setup: 0 writes", w.count(CTL) + w.count(RAIDCTL), 0)
	eq("the stored capture is not rewritten", db.snapshots[#db.snapshots].cvars[CTL], "0")
	local saved = State.Save("new one")
	eq("a new setup stores the pinned value", saved and saved.cvars[CTL], PIN)

	-- Compare, and the values it notes down.
	H.run(w, "balanced")
	local beforeCompare = P.Snapshot()
	w.resetWrites()
	from = #w.log + 1
	w.slash("compare")
	check("compare: running", Bench.IsRunning())
	w.frames_for(5 * 15 + 3)
	w.advance(3)
	check("compare: finished", not Bench.IsRunning())
	local compare = db.lastCompare
	check("compare: result stored", type(compare) == "table" and type(compare.rows) == "table")
	eq("compare: 4 profiles measured", compare and #compare.rows or 0, 4)
	for _, row in ipairs(compare and compare.rows or {}) do
		eq("compare: value in effect for " .. tostring(row.profile), row.effective and row.effective[CTL], PIN)
		eq("compare: crowd detail in effect for " .. tostring(row.profile), row.effective and row.effective[CROWD],
			row.profile == "city" and "1" or "0")
		eq("compare: no warnings for " .. tostring(row.profile), row.warnings and #row.warnings, 0)
	end
	check("compare: the first profile measured again", compare and type(compare.again) == "table")
	check("compare: no warning in the chat", not w.logHas("was measured with", from))
	eq("compare: 0 character texture writes", w.count(CTL) + w.count(RAIDCTL), 0)
	check("compare: settings put back", H.deepequal(P.Snapshot(), beforeCompare))

	-- Measure, diagnosis and help.
	w.slash("measure 5")
	w.frames_for(6)
	check("measure: result in the history", #db.history >= 1)
	from = #w.log + 1
	H.run(w, "diag")
	check("the diagnosis shows the value", w.logHas(CTL .. "=1", from))
	check("the diagnosis shows the version", w.logHas("v" .. ns.VERSION, from))
	H.run(w, "help")

	-- The Lab tries settings and puts everything back.
	local beforeLab = P.Snapshot()
	w.resetWrites()
	w.slash("lab")
	check("lab: running", ns.Lab.IsRunning())
	local guard = 0
	while ns.Lab.IsRunning() and guard < 60 do
		w.frames_for(10)
		guard = guard + 1
	end
	w.advance(3)
	check("lab: finished", not ns.Lab.IsRunning())
	check("lab: result stored", type(db.lab) == "table" and #db.lab.results > 0)
	eq("lab: 0 character texture writes", w.count(CTL) + w.count(RAIDCTL), 0)
	check("lab: settings put back", H.deepequal(P.Snapshot(), beforeLab))

	-- Restore gives back the backup (here 1, the same as the pinned value).
	w.resetWrites()
	H.run(w, "restore")
	eq("restore: value = backup", w.get(CTL), db.backup[CTL])
	eq("restore: raid value = backup", w.get(RAIDCTL), db.backup[RAIDCTL])
	eq("restore: a backup of 1 writes nothing", w.count(CTL), 0)
	eq("restore: paused", db.active, nil)
	local restored = true
	for name, value in pairs(db.backup) do
		if not name:find("^GxCompat") and w.get(name) ~= nil and not near(w.get(name), value) and w.get(name) ~= value then
			restored = false
		end
	end
	check("restore: the whole backup is back", restored)
	eq("restore: crowd detail, not in the backup, goes to the game default", w.get(CROWD), "0")
	H.run(w, "undo")
	eq("undo restore: profile back", db.active, "balanced")
	eq("undo restore: value", w.get(CTL), PIN)
	check("the backup keeps its 1", db.backup[CTL] == "1")
	w.finalChecks()
end)

scenario("profiles: undoing captures made before the value was pinned", function()
	local w = veteran({ backup = "1" })
	w.login()
	local ns = w.ns
	local db = ns.db
	local stored = #db.undo
	check("stored steps", stored >= 4, stored)
	H.run(w, "sharp")
	w.resetWrites()
	for step = 1, stored + 1 do
		H.run(w, "undo")
		eq("value after undo " .. step, w.get(CTL) .. "/" .. w.get(RAIDCTL), PIN .. "/" .. PIN)
	end
	eq("the stack is empty", ns.State.UndoCount(), 0)
	eq("0 writes: a capture that says 0 does not unpin it", w.count(CTL) + w.count(RAIDCTL), 0)
	check("the oldest capture really was applied (gamma 0.9)", near(w.get("Gamma"), 0.9), w.get("Gamma"))
	eq("and it was the state before any profile: paused", db.active, nil)
	local from = #w.log + 1
	H.run(w, "undo")
	check("nothing left to undo", w.logHas("There are no changes to undo.", from))
	w.finalChecks()
end)

scenario("profiles: backup with character textures at 0, restore writes it", function()
	local w = veteran({ backup = "0" })
	w.login()
	local db = w.ns.db
	H.run(w, "balanced")
	eq("pinned while a profile is active", w.get(CTL), PIN)
	w.resetWrites()
	H.run(w, "restore")
	eq("restore leaves the backup value (0)", w.get(CTL), "0")
	eq("restore leaves the raid backup value (0)", w.get(RAIDCTL), "0")
	eq("one write", w.count(CTL), 1)
	eq("paused", db.active, nil)
	w.resetWrites()
	H.run(w, "undo")
	eq("undo restore: pinned value", w.get(CTL), PIN)
	eq("undo restore: profile", db.active, "balanced")
	H.run(w, "restore")
	eq("restore again (0)", w.get(CTL), "0")
	w.resetWrites()
	H.run(w, "city")
	H.run(w, "sharp")
	H.run(w, "city")
	eq("after a restore, the first profile pins it", w.get(CTL), PIN)
	eq("a single write in three changes", w.count(CTL), 1)
	w.finalChecks()
	eq("the backup keeps its 0", db.backup[CTL], "0")
end)

scenario("profiles: backup without the setting, restore uses the game default", function()
	local w = veteran({ backup = false, defaults = { [CTL] = "2", [RAIDCTL] = "2" } })
	w.login()
	local db = w.ns.db
	H.run(w, "performance")
	eq("pinned while a profile is active", w.get(CTL), PIN)
	H.run(w, "restore")
	eq("the game default (2)", w.get(CTL), "2")
	eq("the raid game default (2)", w.get(RAIDCTL), "2")
	check("nothing is appended to the backup", db.backup[CTL] == nil and db.backup[RAIDCTL] == nil and db.backup[CROWD] == nil)
	w.finalChecks()
end)

scenario("profiles: logging in inside a capital with City active, then out and in", function()
	local w = veteran({ backup = "1", active = "city", zone = H.CAPITAL })
	w.login()
	local db = w.ns.db
	eq("starts in City", db.active, "city")
	eq("starts with 1", w.get(CTL), "1")
	w.resetWrites()
	for round = 1, 7 do
		w.enterZone(H.OUTSIDE)
		eq("outside: default profile (round " .. round .. ")", db.active, "balanced")
		eq("outside: still the pinned value (round " .. round .. ")", w.get(CTL), PIN)
		eq("outside: crowd detail at its default", w.get(CROWD), "0")
		w.enterZone(H.CAPITAL)
		eq("inside: City (round " .. round .. ")", db.active, "city")
		eq("inside: crowd detail 1", w.get(CROWD), "1")
	end
	eq("0 writes in 14 automatic changes", w.count(CTL), 0)
	eq("0 raid writes", w.count(RAIDCTL), 0)
	w.finalChecks()
end)

scenario("profiles: a new install", function()
	local w = World.New({ cvars = { [CTL] = "0" } })
	w.login()
	local ns = w.ns
	local db = ns.db
	check("backup taken", type(db.backup) == "table" and next(db.backup) ~= nil)
	eq("the backup holds the value from before the addon", db.backup[CTL], "0")
	check("the date of the backup is noted", type(db.backupTime) == "number")
	eq("nothing written and no profile until the player chooses", w.totalWrites() .. "/" .. tostring(db.active), "0/nil")
	ns.Setup.Skip()
	w.resetWrites()
	H.run(w, "balanced")
	eq("first profile: pinned value", w.get(CTL), PIN)
	eq("first profile: one write", w.count(CTL), 1)
	w.resetWrites()
	for _ = 1, 3 do
		for _, id in ipairs(ORDER) do
			w.slash(id)
			w.advance(2.5)
		end
	end
	eq("0 writes in 12 changes", w.count(CTL) + w.count(RAIDCTL), 0)
	H.run(w, "restore")
	eq("restore goes back to the value from before the addon (0)", w.get(CTL), "0")
	w.finalChecks()
end)

scenario("profiles: a client without the character texture settings", function()
	local w = veteran({ backup = false, missing = { CTL, RAIDCTL } })
	w.login()
	local db = w.ns.db
	for _, id in ipairs(ORDER) do
		w.slash(id)
		w.advance(2.5)
		eq("profile applied: " .. id, db.active, id)
	end
	check("a setting that does not exist is not invented", w.get(CTL) == nil)
	check("no notice about settings that could not be applied", not w.logHas("could not be applied"))
	H.run(w, "undo")
	H.run(w, "restore")
	w.finalChecks()
end)

scenario("profiles: names, default profile and pause", function()
	local w = H.Installed({})
	local ns = w.ns
	local P, db = ns.Profiles, ns.db
	eq("the four profiles, by id", table.concat(ORDER, " "), "sharp balanced performance city")
	eq("their names", P.Name("sharp") .. " " .. P.Name("balanced") .. " " .. P.Name("performance") .. " " .. P.Name("city"),
		"Sharp Balanced Performance City")
	check("ids only", P.IsProfile("city") and not P.IsProfile("City") and not P.IsProfile(w.ns.Locales.esES.PROFILE_CITY:lower()) and not P.IsProfile(nil))
	check("base profiles exclude City", P.IsBase("sharp") and P.IsBase("balanced") and P.IsBase("performance") and not P.IsBase("city"))
	eq("first profile offered", P.FIRST_PROFILE, "balanced")
	-- The default profile is the one automatic City goes back to.
	H.run(w, "sharp")
	P.SetDefault("performance")
	w.advance(3)
	eq("default profile", db.base, "performance")
	w.enterZone(H.CAPITAL)
	eq("City in the capital", db.active, "city")
	w.enterZone(H.OUTSIDE)
	eq("back to the default profile", db.active, "performance")
	P.SetDefault("city")
	eq("City cannot be the default", db.base, "performance")
	-- A profile picked by hand inside a capital stays until the player leaves, and becomes
	-- the default.
	w.enterZone(H.CAPITAL)
	H.run(w, "sharp")
	w.advance(10)
	eq("hand pick respected in the capital", db.active .. "/" .. db.base, "sharp/sharp")
	w.enterZone(H.OUTSIDE)
	eq("outside: the default", db.active, "sharp")
	w.enterZone(H.CAPITAL)
	eq("automatic again on the next visit", db.active, "city")
	-- Automatic City off: it goes back to the default profile and stays there.
	H.run(w, "auto")
	check("automatic City off", db.auto == false)
	eq("off inside a capital: the default profile", db.active, "sharp")
	w.enterZone(H.OUTSIDE)
	w.enterZone(H.CAPITAL)
	eq("off: capitals change nothing", db.active, "sharp")
	H.run(w, "auto")
	w.advance(5)
	eq("on again inside a capital: City", db.active, "city")
	-- Paused (after a restore) nothing is automatic.
	H.run(w, "restore")
	eq("paused", db.active, nil)
	w.resetWrites()
	w.enterZone(H.OUTSIDE)
	w.enterZone(H.CAPITAL)
	eq("paused: capitals change nothing", db.active, nil)
	eq("paused: nothing written by moving around", w.totalWrites(), 0)
	w.finalChecks()
end)
