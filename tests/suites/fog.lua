local H = ...
local World, check, eq, near, scenario = H.World, H.check, H.eq, H.near, H.scenario

local GCE, RAIDGCE = "graphicsComputeEffects", "raidGraphicsComputeEffects"
local ORDER = H.ORDER
local ADOPT_TEXT = "Minimal fog: I kept your setting"

local function beforeFog(opts)
	opts = opts or {}
	local more = {}
	for key, value in pairs(opts) do
		more[key] = value
	end
	more.fog, more.adopted, more.active, more.auto = nil, nil, nil, nil
	more.mutate = function(saved)
		saved.fog, saved.fogAdopted = opts.fog, opts.adopted
		for _, entry in ipairs(saved.snapshots) do
			entry.state.fog = nil
			entry.cvars.Gamma = "1.2"
		end
		for _, entry in ipairs(saved.undo) do
			entry.state.fog = nil
		end
		saved.undo[#saved.undo].cvars.Contrast = "55"
		saved.undo[#saved.undo - 1].cvars.Gamma = "0.9"
		if opts.active then
			saved.active = opts.active
		end
		if opts.auto ~= nil then
			saved.auto = opts.auto
		end
	end
	return H.Veteran(more)
end

scenario("fog: full by default, the profiles write compute effects 1", function()
	local w = beforeFog()
	local ns = w.ns
	local P = ns.Profiles
	eq("compute effects were left at 1", w.get(GCE), "1")
	w.login()
	local db = ns.db
	eq("active profile", db.active, "balanced")
	eq("adoption done (mark)", db.fogAdopted, true)
	eq("compute effects at 1: nothing to adopt", db.fog, nil)
	eq("default preference", P.Fog(), "full")
	check("no adoption notice", not w.logHas(ADOPT_TEXT))
	for _, id in ipairs(ORDER) do
		w.slash(id)
		w.advance(2.5)
		eq("full: compute effects 1 with " .. id, w.get(GCE), "1")
		eq("full: raid 1 with " .. id, w.get(RAIDGCE), "1")
		eq("full: expected value, " .. id, P.ExpectedValues(id)[GCE], "1")
	end
	eq("full: what the light tier writes", P.ComputeEffects(), 1)
	eq("full: never rewritten (it was already 1)", w.count(GCE), 0)
	db.fog = "whatever"
	eq("invalid value = full", P.Fog(), "full")
	P.Apply("performance", { quiet = true })
	w.advance(2.5)
	eq("invalid value: writes 1", w.get(GCE), "1")
	db.fog = nil
	w.raw(GCE, "2")
	P.Apply("sharp", { quiet = true })
	w.advance(2.5)
	eq("full: from 2 down to 1", w.get(GCE), "1")
	w.finalChecks()
end)

scenario("fog: minimal is 0 in the four profiles and in raids, and outlives everything", function()
	local w = beforeFog()
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	w.login()
	local db = ns.db
	w.resetWrites()
	local undoBefore = State.UndoCount()
	local from = #w.log + 1
	H.run(w, "fog minimal")
	eq("preference stored", db.fog, "minimal")
	eq("applied at once", w.get(GCE), "0")
	eq("in raids too", w.get(RAIDGCE), "0")
	eq("a single write", w.count(GCE), 1)
	eq("one undo step", State.UndoCount(), undoBefore + 1)
	eq("undo label", State.UndoLabel(), "Minimal fog")
	check("chat line", w.logHas("Fog |cffffd200minimal|r", from))
	eq("the active profile does not change", db.active, "balanced")
	eq("what the profiles write now", P.ComputeEffects(), 0)

	w.resetWrites()
	for round = 1, 3 do
		for _, id in ipairs(ORDER) do
			if round % 2 == 0 then
				w.slash(id)
			else
				P.Apply(id, { quiet = true })
			end
			w.advance(2.5)
			eq(("minimal: 0 with %s (round %d)"):format(id, round), w.get(GCE), "0")
			eq(("minimal: raid 0 with %s (round %d)"):format(id, round), w.get(RAIDGCE), "0")
			eq("minimal: expected value, " .. id, P.ExpectedValues(id)[GCE], "0")
			eq("minimal: expected raid value, " .. id, P.ExpectedValues(id)[RAIDGCE], "0")
		end
	end
	H.run(w, "balanced")
	for round = 1, 4 do
		w.enterZone(H.CAPITAL)
		eq("automatic: City (round " .. round .. ")", db.active, "city")
		eq("automatic: minimal in the capital", w.get(GCE), "0")
		w.enterZone(H.OUTSIDE)
		eq("automatic: default profile (round " .. round .. ")", db.active, "balanced")
		eq("automatic: minimal outside", w.get(GCE), "0")
	end
	w.instance = true
	P.Apply("performance", { quiet = true })
	w.advance(3)
	w.instance = false
	eq("instance: 0", w.get(GCE), "0")
	eq("minimal: not one rewrite in 13 profiles + 8 automatic changes", w.count(GCE) + w.count(RAIDGCE), 0)
	check("the other settings did change", w.count("graphicsViewDistance") >= 10, w.count("graphicsViewDistance"))

	w.resetWrites()
	H.run(w, "fog full")
	eq("full: preference", db.fog, "full")
	eq("full: back to 1", w.get(GCE), "1")
	eq("full: raid back to 1", w.get(RAIDGCE), "1")
	eq("full: one write", w.count(GCE), 1)
	for _, id in ipairs(ORDER) do
		w.slash(id)
		w.advance(2.5)
		eq("full again: 1 with " .. id, w.get(GCE), "1")
	end

	H.run(w, "fog")
	eq("toggle -> minimal", db.fog .. "/" .. w.get(GCE), "minimal/0")
	H.run(w, "fog")
	eq("toggle -> full", db.fog .. "/" .. w.get(GCE), "full/1")
	H.run(w, "fog Minimal")
	eq("with a capital letter", db.fog, "minimal")
	from = #w.log + 1
	H.run(w, "fog thick")
	eq("odd argument: no change", db.fog, "minimal")
	check("odd argument: explains the usage", w.logHas("Use /evf fog", from))

	local steps = State.UndoCount()
	w.raw(GCE, "1")
	H.run(w, "fog minimal")
	eq("same preference: no new undo step", State.UndoCount(), steps)
	eq("same preference: the moved setting is put back", w.get(GCE), "0")

	H.run(w, "fog full")
	eq("before undoing", w.get(GCE), "1")
	H.run(w, "undo")
	eq("undo: preference back", db.fog, "minimal")
	eq("undo: setting back", w.get(GCE), "0")
	eq("a capture stores the fog", State.Capture().state.fog, "minimal")

	from = #w.log + 1
	H.run(w, "help")
	check("help: /evf fog", w.logHas("/evf fog", from))
	from = #w.log + 1
	H.run(w, "diag")
	check("diagnosis: the preference", w.logHas("Fog: minimal", from))
	check("diagnosis: the value now", w.logHas(GCE .. "=0", from))
	H.run(w, "fog full")
	from = #w.log + 1
	H.run(w, "diag")
	check("diagnosis: full fog", w.logHas("Fog: full", from))
	w.finalChecks()
end)

scenario("fog: on every tier minimal writes 0 and full writes what the tier asks", function()
	local want = { light = "1", medium = "1", high = "2" }
	for _, tier in ipairs(H.TIERS) do
		local w = H.Installed({ tier = tier })
		local P = w.ns.Profiles
		for _, id in ipairs(ORDER) do
			H.run(w, id)
			eq(tier .. " / full / " .. id, w.get(GCE), want[tier])
		end
		H.run(w, "fog minimal")
		for _, id in ipairs(ORDER) do
			H.run(w, id)
			eq(tier .. " / minimal / " .. id, w.get(GCE), "0")
			eq(tier .. " / minimal / expected " .. id, P.ExpectedValues(id)[GCE], "0")
		end
		H.run(w, "fog full")
		eq(tier .. " / full again", w.get(GCE), want[tier])
		w.finalChecks()
	end
end)

scenario("fog: compute effects at 0 on the first load is adopted as minimal, for good", function()
	local w = beforeFog({ manual = { [GCE] = "0" } })
	local ns = w.ns
	eq("the player had set 0 by hand", w.get(GCE), "0")
	w.resetWrites()
	w.login()
	local db = ns.db
	eq("1: adopted as minimal", db.fog, "minimal")
	eq("1: mark set", db.fogAdopted, true)
	eq("1: one notice in the chat", w.logCount(ADOPT_TEXT), 1)
	eq("1: still 0 after logging in", w.get(GCE), "0")
	for round = 1, 2 do
		for _, id in ipairs(ORDER) do
			w.slash(id)
			w.advance(2.5)
			eq(("1: 0 with %s (round %d)"):format(id, round), w.get(GCE), "0")
		end
		H.run(w, "balanced")
		w.enterZone(H.OTHER_CAPITAL)
		eq("1: 0 in the capital", w.get(GCE), "0")
		w.enterZone(H.OUTSIDE)
		eq("1: 0 on the way out", w.get(GCE), "0")
	end
	eq("1: the addon never rewrote compute effects", w.count(GCE), 0)
	eq("1: the raid value follows the preference", w.get(RAIDGCE), "0")
	eq("1: the notice is not repeated", w.logCount(ADOPT_TEXT), 1)
	check("1: backup untouched (still the original value)", db.backup[GCE] == "2", db.backup[GCE])
	w.finalChecks()

	local w2 = H.Reload(w)
	w2.resetWrites()
	w2.login()
	eq("1, next session: minimal", w2.ns.db.fog, "minimal")
	eq("1, next session: no notice", w2.logCount(ADOPT_TEXT), 0)
	w2.enterZone(H.CAPITAL)
	w2.enterZone(H.OUTSIDE)
	eq("1, next session: 0", w2.get(GCE), "0")
	eq("1, next session: no rewrites", w2.count(GCE), 0)
	w2.finalChecks()

	w = beforeFog({ manual = { [GCE] = "0" }, zone = H.CAPITAL })
	w.resetWrites()
	w.login()
	db = w.ns.db
	eq("2: City applied at login", db.active, "city")
	check("2: a real profile change happened", w.count("graphicsViewDistance") >= 1, w.count("graphicsViewDistance"))
	eq("2: adopted before the first profile", db.fog, "minimal")
	eq("2: still 0", w.get(GCE), "0")
	eq("2: never written", w.count(GCE), 0)
	eq("2: one notice", w.logCount(ADOPT_TEXT), 1)
	w.finalChecks()

	w = beforeFog({ active = "city", auto = false, manual = { [GCE] = "0" } })
	w.resetWrites()
	w.login()
	db = w.ns.db
	eq("3: default profile applied at login", db.active, "balanced")
	eq("3: adopted", db.fog, "minimal")
	eq("3: still 0", w.get(GCE), "0")
	eq("3: never written", w.count(GCE), 0)
	w.finalChecks()

	w = beforeFog({ manual = { [GCE] = "0" } })
	w.fire("ADDON_LOADED", "Evenframe")
	w.resetWrites()
	eq("4: not adopted yet", w.ns.db.fogAdopted, nil)
	w.ns.Profiles.Apply("performance", { quiet = true })
	w.advance(3)
	eq("4: adopted by the first profile", w.ns.db.fog, "minimal")
	eq("4: still 0", w.get(GCE), "0")
	eq("4: never written", w.count(GCE), 0)
	w = beforeFog({ manual = { [GCE] = "0" } })
	w.fire("ADDON_LOADED", "Evenframe")
	w.resetWrites()
	w.ns.State.ApplySnapshot(w.ns.db.snapshots[1].id)
	w.advance(3)
	eq("4: adopted when a saved setup is applied", w.ns.db.fog, "minimal")
	eq("4: the old setup does not put it back to 1", w.get(GCE), "0")
	eq("4: never written (capture)", w.count(GCE), 0)
end)

scenario("fog: the mark prevents a second adoption", function()
	local w = beforeFog()
	w.login()
	eq("setting at 1: mark", w.ns.db.fogAdopted, true)
	eq("setting at 1: full", w.ns.Profiles.Fog(), "full")
	eq("setting at 1: no notice", w.logCount(ADOPT_TEXT), 0)
	local w2 = H.Reload(w, { manual = { [GCE] = "0" } })
	w2.login()
	local db = w2.ns.db
	eq("reload with 0: not adopted", db.fog, nil)
	eq("reload with 0: full", w2.ns.Profiles.Fog(), "full")
	eq("reload with 0: no notice", w2.logCount(ADOPT_TEXT), 0)
	H.run(w2, "performance")
	eq("reload with 0: the profile writes 1 (full preference)", w2.get(GCE), "1")
	w2.finalChecks()

	w = beforeFog({ fog = "minimal", adopted = true })
	w.login()
	eq("stored minimal: kept", w.ns.db.fog, "minimal")
	H.run(w, "sharp")
	eq("stored minimal: the profile writes 0", w.get(GCE), "0")
	eq("stored minimal: raid 0", w.get(RAIDGCE), "0")
	w.finalChecks()

	w = beforeFog({ fog = "full", manual = { [GCE] = "0" } })
	w.login()
	eq("explicit preference: not overridden", w.ns.db.fog, "full")
	eq("explicit preference: mark set", w.ns.db.fogAdopted, true)
	eq("explicit preference: no notice", w.logCount(ADOPT_TEXT), 0)

	w = beforeFog({ fog = "thick", adopted = true })
	w.login()
	eq("broken value: cleaned", w.ns.db.fog, nil)
	eq("broken value: full", w.ns.Profiles.Fog(), "full")
	w.finalChecks()

	w = beforeFog()
	w.fire("ADDON_LOADED", "Evenframe")
	w.ns.Profiles.SetFog("full")
	eq("choosing by hand marks", w.ns.db.fogAdopted, true)
end)

scenario("fog: a new install adopts 0, and any other value stays full", function()
	local w = World.New({ cvars = { [GCE] = "0" } })
	w.login()
	local db = w.ns.db
	eq("new with 0: the backup keeps the original", db.backup[GCE], "0")
	eq("new with 0: minimal", db.fog, "minimal")
	eq("new with 0: notice", w.logCount(ADOPT_TEXT), 1)
	w.ns.Setup.Skip()
	w.resetWrites()
	H.run(w, "balanced")
	eq("new with 0: the first profile leaves it", w.get(GCE), "0")
	eq("new with 0: no writes", w.count(GCE), 0)
	w.finalChecks()

	w = World.New({})
	w.login()
	db = w.ns.db
	eq("new with 2: the backup keeps the original", db.backup[GCE], "2")
	eq("new with 2: full", w.ns.Profiles.Fog(), "full")
	eq("new with 2: no notice", w.logCount(ADOPT_TEXT), 0)
	w.ns.Setup.Skip()
	H.run(w, "balanced")
	eq("new with 2: the profile writes 1", w.get(GCE), "1")
	H.run(w, "restore")
	eq("restore: compute effects from the backup", w.get(GCE), "2")
	w.finalChecks()
end)

for _, mode in ipairs({ "sync", "delayed" }) do
	scenario("fog: the game re-derives hidden settings when the control is written (" .. mode .. ")", function()
		local w = beforeFog({ derive = mode, deriveAlso = { reflectionMode = { on = "3", off = "0" } } })
		local ns = w.ns
		local P = ns.Profiles
		w.login()
		local db = ns.db
		H.run(w, "balanced")
		P.SetOverrides({ reflectionMode = 0 }, { "reflectionMode" })
		w.advance(3)
		eq("saving active", w.get("reflectionMode"), "0")
		eq("shadows of the profile", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")

		w.derived = 0
		ns.reassertCount = 0
		H.run(w, "fog minimal")
		check("the game re-derived when the control was written", w.derived >= 1, w.derived)
		eq("minimal: control at 0", w.get(GCE), "0")
		eq("minimal: what the game derived is respected (volumeFogLevel)", w.get("volumeFogLevel"), "0")
		eq("minimal: what the game derived is respected (clusteredShading)", w.get("clusteredShading"), "0")
		eq("minimal: the Lab saving stays", w.get("reflectionMode"), "0")
		eq("minimal: volumetric fog is left to the game", w.get("volumeFog"), "0")
		eq("minimal: the shadows of the profile stay", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")

		w.derived = 0
		H.run(w, "fog full")
		check("full: the game re-derived", w.derived >= 1, w.derived)
		eq("full: control at 1", w.get(GCE), "1")
		eq("full: derived values respected (volumeFogLevel)", w.get("volumeFogLevel"), "1")
		eq("full: derived values respected (clusteredShading)", w.get("clusteredShading"), "1")
		eq("full: derived values respected (particulatesEnabled)", w.get("particulatesEnabled"), "1")
		eq("full: the Lab saving beats the re-derivation", w.get("reflectionMode"), "0")
		eq("full: volumetric fog is left to the game", w.get("volumeFog"), "1")
		eq("full: the shadows of the profile win", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")
		eq("under the saving lies what the game derived", db.overrideBase.reflectionMode, "3")
		if mode == "delayed" then
			check("re-asserting fixed what the game overwrote a frame later", ns.reassertCount >= 3, ns.reassertCount)
			local logged = {}
			for _, entry in ipairs(db.reasserted or {}) do
				logged[entry.cvar] = true
			end
			check("re-asserted: reflectionMode, shadowSoft and shadowMode", logged.reflectionMode and logged.shadowSoft and logged.shadowMode)
		end
		eq("nothing left to re-assert", ns.ExpectedCount(), 0)

		P.ClearOverrides()
		w.advance(3)
		eq("no saving: the derived value is back", w.get("reflectionMode"), "3")
		H.run(w, "fog minimal")
		eq("no saving, minimal: the game turns it off", w.get("volumeFog"), "0")
		H.run(w, "fog full")
		eq("no saving, full: the game turns it on", w.get("volumeFog"), "1")
		eq("shadows of the profile to the end", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")
		w.derived = 0
		w.resetWrites()
		for _, id in ipairs(ORDER) do
			w.slash(id)
			w.advance(2.5)
		end
		eq("changing profile does not rewrite the control", w.count(GCE), 0)
		eq("changing profile causes no re-derivation", w.derived, 0)
		w.finalChecks()
	end)
end

scenario("fog: in combat the preference is stored now and written afterwards", function()
	local w = beforeFog()
	local ns = w.ns
	w.login()
	local db = ns.db
	H.run(w, "balanced")
	w.resetWrites()
	w.enterCombat()
	local from = #w.log + 1
	H.run(w, "fog minimal")
	eq("combat: preference stored", db.fog, "minimal")
	eq("combat: setting untouched", w.get(GCE), "1")
	eq("combat: no write", w.totalWrites(), 0)
	check("combat: says so", w.logHas("You are in combat", from))
	w.leaveCombat()
	eq("after the fight: 0", w.get(GCE), "0")
	eq("after the fight: raid 0", w.get(RAIDGCE), "0")
	w.enterCombat()
	ns.Profiles.SetFog("full")
	w.advance(2)
	eq("combat (2): untouched", w.get(GCE), "0")
	w.leaveCombat()
	eq("after the fight (2): 1", w.get(GCE), "1")
	w.finalChecks()
end)

scenario("fog: undo and saved setups respect it", function()
	local w = beforeFog()
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	w.login()
	local db = ns.db
	local stored = #db.undo
	local old = db.snapshots[1]
	eq("the old setup holds 1 and no fog preference", tostring(old.cvars[GCE]) .. "/" .. tostring(old.state.fog), "1/nil")
	H.run(w, "fog minimal")

	w.resetWrites()
	State.ApplySnapshot(old.id)
	w.advance(3)
	check("old setup: applied (gamma 1.2)", near(w.get("Gamma"), 1.2), w.get("Gamma"))
	eq("old setup: preference untouched", db.fog, "minimal")
	eq("old setup: still 0", w.get(GCE), "0")
	eq("old setup: raid at 0", w.get(RAIDGCE), "0")
	eq("old setup: the control is not rewritten", w.count(GCE), 0)
	eq("old setup: what is stored is not touched", old.cvars[GCE], "1")
	H.run(w, "undo")
	eq("undo the setup: minimal", db.fog .. "/" .. w.get(GCE), "minimal/0")
	H.run(w, "undo")
	eq("undo the fog: full", tostring(db.fog) .. "/" .. w.get(GCE), "full/1")
	eq("the old steps are left", #db.undo, stored)

	db.fog = "minimal"
	P.Apply(db.active, { quiet = true })
	w.advance(3)
	w.resetWrites()
	H.run(w, "undo")
	eq("old step 1: profile of the capture", db.active, "performance")
	check("old step 1: applied (contrast 55)", near(w.get("Contrast"), 55), w.get("Contrast"))
	eq("old step 1: fog untouched", db.fog .. "/" .. w.get(GCE), "minimal/0")
	H.run(w, "undo")
	eq("old step 2: profile of the capture", db.active, "sharp")
	check("old step 2: applied (gamma 0.9)", near(w.get("Gamma"), 0.9), w.get("Gamma"))
	eq("old step 2: fog untouched", db.fog .. "/" .. w.get(GCE), "minimal/0")
	eq("old steps: the control was not rewritten", w.count(GCE) + w.count(RAIDGCE), 0)

	local capture = State.Capture("old")
	capture.state.fog = nil
	capture.cvars[GCE], capture.cvars[RAIDGCE] = "1", "1"
	db.undo = { capture }
	local from = #w.log + 1
	H.run(w, "undo")
	check("old capture equal but for the fog: nothing to undo", w.logHas("There are no changes to undo.", from))
	eq("old capture equal: fog untouched", w.get(GCE), "0")

	local saved = State.Save("with minimal fog")
	eq("new setup: stores the preference", saved.state.fog, "minimal")
	eq("new setup: stores the value", saved.cvars[GCE], "0")
	H.run(w, "fog full")
	eq("before applying the new one", db.fog .. "/" .. w.get(GCE), "full/1")
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("new setup: gives back preference and value", db.fog .. "/" .. w.get(GCE), "minimal/0")

	H.run(w, "restore")
	eq("restore: value of the backup", w.get(GCE), db.backup[GCE])
	eq("restore: value of the backup (2)", w.get(GCE), "2")
	eq("restore: paused", db.active, nil)
	eq("restore: the preference is kept", db.fog, "minimal")
	w.resetWrites()
	from = #w.log + 1
	H.run(w, "fog full")
	eq("paused: preference stored", db.fog, "full")
	eq("paused: no write", w.totalWrites(), 0)
	check("paused: says so", w.logHas("is paused", from))
	H.run(w, "fog minimal")
	H.run(w, "sharp")
	eq("after the pause, the profile writes the preference", w.get(GCE), "0")
	H.run(w, "undo")
	eq("undo to the pause: no profile", db.active, nil)
	eq("undo to the pause: the original values as they were", w.get(GCE), "2")
	w.finalChecks()
end)

scenario("fog: compare and the Lab respect it", function()
	local w = beforeFog()
	local ns = w.ns
	local P, Bench = ns.Profiles, ns.Bench
	w.login()
	local db = ns.db
	H.run(w, "fog minimal")
	local before = P.Snapshot()
	w.resetWrites()
	local from = #w.log + 1
	w.slash("compare")
	check("compare: running", Bench.IsRunning())
	w.frames_for(10)
	w.slash("fog full")
	eq("compare: the fog is not changed halfway", db.fog, "minimal")
	w.frames_for(5 * 15 - 10 + 3)
	w.advance(3)
	check("compare: finished", not Bench.IsRunning())
	local compare = db.lastCompare
	eq("compare: 4 profiles", compare and #compare.rows or 0, 4)
	for _, row in ipairs(compare and compare.rows or {}) do
		eq("compare: measured with 0 in " .. tostring(row.profile), row.effective and row.effective[GCE], "0")
		eq("compare: no warnings in " .. tostring(row.profile), row.warnings and #row.warnings, 0)
	end
	check("compare: no warning in the chat", not w.logHas("was measured with", from))
	eq("compare: the control was not rewritten", w.count(GCE), 0)
	check("compare: settings put back", H.deepequal(P.Snapshot(), before))

	w.slash("lab")
	check("lab: running", ns.Lab.IsRunning())
	local guard = 0
	while ns.Lab.IsRunning() and guard < 60 do
		w.frames_for(10)
		guard = guard + 1
	end
	w.advance(3)
	check("lab: finished", not ns.Lab.IsRunning())
	eq("lab: the fog is still 0", w.get(GCE), "0")
	check("lab: settings put back", H.deepequal(P.Snapshot(), before))
	w.finalChecks()
end)

scenario("fog: the control on the Image tab", function()
	local w = beforeFog({ tooltips = true })
	local ns = w.ns
	w.login()
	local db = ns.db
	H.run(w, "balanced")
	ns.Panel.Show("image")
	local frame = ns.Panel.Debug()
	check("panel built", frame ~= nil and frame:IsShown())
	local ui = ns.Panel.Ui("image")
	check("fog control", type(ui.fog) == "table" and #ui.fog.buttons == 3)
	local full, minimal = ui.fog.buttons[1], ui.fog.buttons[2]
	local stable = ui.fog.buttons[3]
	eq("choices by id", full.value .. " " .. minimal.value .. " " .. stable.value, "full minimal stable")
	ns.Panel.Refresh()
	eq("on opening: Full marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "true/false")
	w.click(minimal)
	w.advance(3)
	eq("click on Minimal: preference", db.fog, "minimal")
	eq("click on Minimal: setting", w.get(GCE), "0")
	eq("click on Minimal: marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "false/true")
	w.click(ui.undo)
	w.advance(3)
	eq("Undo: preference", tostring(db.fog), "full")
	eq("Undo: setting", w.get(GCE), "1")
	eq("Undo: marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "true/false")
	H.run(w, "fog minimal")
	eq("command: marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "false/true")
	w.click(stable)
	w.advance(3)
	eq("click on Stable: preference", db.fog, "stable")
	eq("click on Stable: marked", tostring(minimal.selected) .. "/" .. tostring(stable.selected), "false/true")
	eq("click on Stable: level", w.get("volumeFogLevel"), "2")
	for _, id in ipairs({ "profiles", "image", "saved", "measure", "lab", "options" }) do
		ns.Panel.SelectTab(id)
	end
	check("tooltips render", w.hoverAll() > 20)
	w.finalChecks()
end)

local LEVEL, RAIDLEVEL = "volumeFogLevel", "RAIDVolumeFogLevel"

for _, mode in ipairs({ "sync", "delayed" }) do
	scenario("fog: stable holds level 2 whatever the game derives (" .. mode .. ")", function()
		local w = beforeFog({ derive = mode })
		local ns = w.ns
		local P, State = ns.Profiles, ns.State
		w.login()
		local db = ns.db
		eq("active profile", db.active, "balanced")
		eq("full: no level of its own", P.FogLevel(), nil)
		eq("full: nothing expected about the level", P.ExpectedValues("balanced")[LEVEL], nil)
		local undo, from = State.UndoCount(), #w.log + 1
		H.run(w, "fog stable")
		eq("preference", db.fog, "stable")
		eq("compute effects as in minimal", w.get(GCE) .. "/" .. w.get(RAIDGCE), "0/0")
		eq("level in the world and in raids", w.get(LEVEL) .. "/" .. w.get(RAIDLEVEL), "2/2")
		eq("one undo step", State.UndoCount(), undo + 1)
		eq("undo label", State.UndoLabel(), "Stable fog")
		check("says that it costs frame rate", w.logHas("it costs frame rate", from))
		eq("nothing left to re-assert", ns.ExpectedCount(), 0)

		w.resetWrites()
		for _, id in ipairs(ORDER) do
			w.slash(id)
			w.advance(2.5)
			eq("level 2 with " .. id, w.get(LEVEL), "2")
			eq("expected value, " .. id, P.ExpectedValues(id)[LEVEL], "2")
		end
		H.run(w, "balanced")
		w.enterZone(H.CAPITAL)
		eq("level 2 in a capital", db.active .. "/" .. w.get(LEVEL), "city/2")
		w.enterZone(H.OUTSIDE)
		eq("level 2 on the way out", w.get(LEVEL), "2")
		eq("never rewritten", w.count(LEVEL) + w.count(GCE), 0)

		H.run(w, "fog minimal")
		eq("to minimal: compute effects do not change, so the level is lowered by hand",
			w.get(LEVEL) .. "/" .. w.get(RAIDLEVEL), "0/0")
		eq("to minimal: the level is the game's again", tostring(db.fogLevelHeld) .. "/" .. tostring(P.FogLevel()), "nil/nil")
		w.raw(LEVEL, "3")
		H.run(w, "performance")
		eq("minimal: a level set by hand is left alone", w.get(LEVEL), "3")

		H.run(w, "fog stable")
		eq("stable again", w.get(LEVEL), "2")
		H.run(w, "fog full")
		eq("to full: what the game derives", w.get(GCE) .. "/" .. w.get(LEVEL), "1/1")
		H.run(w, "undo")
		eq("undo: stable again", db.fog .. "/" .. w.get(LEVEL), "stable/2")
		H.run(w, "undo")
		eq("another undo: minimal with the level it had", db.fog .. "/" .. w.get(LEVEL), "minimal/3")
		H.run(w, "fog stable")
		H.run(w, "fog")
		eq("with no word: to minimal", db.fog .. "/" .. w.get(LEVEL), "minimal/0")
		w.finalChecks()
	end)
end

scenario("fog: stable comes back after a restart that lowered the level", function()
	local w = beforeFog({ derive = "sync" })
	w.login()
	H.run(w, "balanced")
	H.run(w, "fog stable")

	local lowered = H.Reload(w, { manual = { [LEVEL] = "0", [RAIDLEVEL] = "0" } })
	lowered.login()
	eq("level 2 again", lowered.get(LEVEL) .. "/" .. lowered.get(RAIDLEVEL), "2/2")
	eq("without touching compute effects", lowered.count(GCE), 0)
	lowered.finalChecks()

	local kept = H.Reload(lowered)
	kept.login()
	eq("already at 2: not written", kept.count(LEVEL), 0)

	local fighting = H.Reload(lowered, { manual = { [LEVEL] = "0" } })
	fighting.fire("ADDON_LOADED", "Evenframe")
	fighting.fire("PLAYER_LOGIN")
	fighting.enterCombat()
	fighting.fire("PLAYER_ENTERING_WORLD", true, false)
	fighting.advance(6)
	eq("login in combat: waits", fighting.get(LEVEL), "0")
	fighting.leaveCombat()
	eq("login in combat: afterwards", fighting.get(LEVEL), "2")

	H.run(fighting, "fog minimal")
	local minimal = H.Reload(fighting, { manual = { [LEVEL] = "3" } })
	minimal.login()
	eq("minimal: login does not touch the level", minimal.get(LEVEL) .. "/" .. minimal.count(LEVEL), "3/0")
end)

scenario("fog: stable and the original settings", function()
	local w = beforeFog({ derive = "sync" })
	w.login()
	local db = w.ns.db
	local original = db.backup[LEVEL]
	check("the original level is in the backup", original ~= nil)
	H.run(w, "fog stable")
	H.run(w, "restore")
	eq("restore: the original level", w.get(LEVEL), original)
	local again = H.Reload(w)
	again.login()
	eq("paused: login leaves it alone", again.get(LEVEL), original)
	w.finalChecks()

	w = beforeFog({ derive = "sync" })
	w.login()
	H.run(w, "balanced")
	H.run(w, "save Clear sky")
	H.run(w, "fog stable")
	local id
	for _, entry in ipairs(w.ns.db.snapshots) do
		if entry.name == "Clear sky" then
			id = entry.id
		end
	end
	w.ns.State.ApplySnapshot(id)
	w.advance(3)
	check("a saved setup brings its own fog", w.ns.db.fog ~= "stable" and w.get(LEVEL) ~= "2", tostring(w.ns.db.fog) .. "/" .. w.get(LEVEL))
	w.finalChecks()
end)

scenario("fog: leaving stable inside a dungeon finishes the raid value outside", function()
	local w = beforeFog({ derive = "sync" })
	w.login()
	H.run(w, "balanced")
	H.run(w, "fog stable")
	w.instance = true
	H.run(w, "fog minimal")
	eq("inside: the world level", w.get(LEVEL), "0")
	eq("inside: the raid level waits", w.get(RAIDLEVEL), "2")
	w.instance = false
	H.run(w, "performance")
	eq("outside: the raid level too", w.get(RAIDLEVEL), "0")
	eq("outside: done", tostring(w.ns.db.fogLevelHeld), "nil")
	w.finalChecks()
end)

scenario("fog: a client without the fog level still gets minimal from stable", function()
	local w = World.New({ missing = { LEVEL, RAIDLEVEL } })
	w.login()
	w.ns.Setup.Skip()
	H.run(w, "balanced")
	H.run(w, "fog stable")
	eq("preference and compute effects", w.ns.db.fog .. "/" .. w.get(GCE), "stable/0")
	w.finalChecks()
end)
