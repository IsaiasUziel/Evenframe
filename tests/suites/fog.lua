-- The fog preference: full (compute effects on) or minimal (compute effects at 0), the same
-- in every profile and in raids. A player who had set compute effects to 0 by hand before
-- the preference existed keeps that once, as "minimal", and is never switched back.

local H = ...
local World, check, eq, near, scenario = H.World, H.check, H.eq, H.near, H.scenario

local GCE, RAIDGCE = "graphicsComputeEffects", "raidGraphicsComputeEffects"
local ORDER = H.ORDER
local ADOPT_TEXT = "Minimal fog: I kept your setting"

-- Someone whose saved data comes from before the fog preference existed (no preference, no
-- adoption mark, captures without it). opts: fog, adopted, active, auto, plus World.New's.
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
	-- A value that means nothing counts as full.
	db.fog = "whatever"
	eq("invalid value = full", P.Fog(), "full")
	P.Apply("performance", { quiet = true })
	w.advance(2.5)
	eq("invalid value: writes 1", w.get(GCE), "1")
	db.fog = nil
	-- From 2 (what the game came with) it also goes to 1.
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

	-- The four profiles and automatic City: it stays at 0 and is not rewritten.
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

	-- Back to full.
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

	-- /ef fog toggles; capitals are fine; an odd argument changes nothing.
	H.run(w, "fog")
	eq("toggle -> minimal", db.fog .. "/" .. w.get(GCE), "minimal/0")
	H.run(w, "fog")
	eq("toggle -> full", db.fog .. "/" .. w.get(GCE), "full/1")
	H.run(w, "fog Minimal")
	eq("with a capital letter", db.fog, "minimal")
	from = #w.log + 1
	H.run(w, "fog thick")
	eq("odd argument: no change", db.fog, "minimal")
	check("odd argument: explains the usage", w.logHas("Use /ef fog", from))

	-- Choosing what is already chosen adds no step, and puts the setting back if something
	-- else moved it.
	local steps = State.UndoCount()
	w.raw(GCE, "1")
	H.run(w, "fog minimal")
	eq("same preference: no new undo step", State.UndoCount(), steps)
	eq("same preference: the moved setting is put back", w.get(GCE), "0")

	-- Undoing the fog change gives back the preference and the setting.
	H.run(w, "fog full")
	eq("before undoing", w.get(GCE), "1")
	H.run(w, "undo")
	eq("undo: preference back", db.fog, "minimal")
	eq("undo: setting back", w.get(GCE), "0")
	eq("a capture stores the fog", State.Capture().state.fog, "minimal")

	-- Help and diagnosis.
	from = #w.log + 1
	H.run(w, "help")
	check("help: /ef fog", w.logHas("/ef fog", from))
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
	-- 1: nothing changes profile at login (the right profile is already active).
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

	-- The next session: no second adoption, no notice, still minimal.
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

	-- 2: ORDER. Logging in inside a capital with another profile active: automatic City
	-- applies a profile a few seconds later. The setting must have been read before that.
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

	-- 3: ORDER. Automatic City off and an active profile that is not the default one: the
	-- default profile is applied at login.
	w = beforeFog({ active = "city", auto = false, manual = { [GCE] = "0" } })
	w.resetWrites()
	w.login()
	db = w.ns.db
	eq("3: default profile applied at login", db.active, "balanced")
	eq("3: adopted", db.fog, "minimal")
	eq("3: still 0", w.get(GCE), "0")
	eq("3: never written", w.count(GCE), 0)
	w.finalChecks()

	-- 4: ORDER by construction. Even if nobody ran the adoption at login (no login event
	-- here), the first profile built does it before deciding the value.
	w = beforeFog({ manual = { [GCE] = "0" } })
	w.fire("ADDON_LOADED", "Evenframe")
	w.resetWrites()
	eq("4: not adopted yet", w.ns.db.fogAdopted, nil)
	w.ns.Profiles.Apply("performance", { quiet = true })
	w.advance(3)
	eq("4: adopted by the first profile", w.ns.db.fog, "minimal")
	eq("4: still 0", w.get(GCE), "0")
	eq("4: never written", w.count(GCE), 0)
	-- And a capture applied before any adoption does not trample it either.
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
	-- First load with the setting at 1: full, and marked.
	local w = beforeFog()
	w.login()
	eq("setting at 1: mark", w.ns.db.fogAdopted, true)
	eq("setting at 1: full", w.ns.Profiles.Fog(), "full")
	eq("setting at 1: no notice", w.logCount(ADOPT_TEXT), 0)
	-- Later the player sets 0 by hand and reloads: NOT adopted (the Fog control is for that).
	local w2 = H.Reload(w, { manual = { [GCE] = "0" } })
	w2.login()
	local db = w2.ns.db
	eq("reload with 0: not adopted", db.fog, nil)
	eq("reload with 0: full", w2.ns.Profiles.Fog(), "full")
	eq("reload with 0: no notice", w2.logCount(ADOPT_TEXT), 0)
	H.run(w2, "performance")
	eq("reload with 0: the profile writes 1 (full preference)", w2.get(GCE), "1")
	w2.finalChecks()

	-- Minimal already chosen and the setting at 1 on load: still minimal, the profile writes 0.
	w = beforeFog({ fog = "minimal", adopted = true })
	w.login()
	eq("stored minimal: kept", w.ns.db.fog, "minimal")
	H.run(w, "sharp")
	eq("stored minimal: the profile writes 0", w.get(GCE), "0")
	eq("stored minimal: raid 0", w.get(RAIDGCE), "0")
	w.finalChecks()

	-- An explicit full preference without the mark, and the setting at 0: the preference rules.
	w = beforeFog({ fog = "full", manual = { [GCE] = "0" } })
	w.login()
	eq("explicit preference: not overridden", w.ns.db.fog, "full")
	eq("explicit preference: mark set", w.ns.db.fogAdopted, true)
	eq("explicit preference: no notice", w.logCount(ADOPT_TEXT), 0)

	-- A broken value in the saved data is cleaned on load.
	w = beforeFog({ fog = "thick", adopted = true })
	w.login()
	eq("broken value: cleaned", w.ns.db.fog, nil)
	eq("broken value: full", w.ns.Profiles.Fog(), "full")
	w.finalChecks()

	-- Choosing by hand sets the mark too (even with no adoption before).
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
		local w = beforeFog({ derive = mode })
		local ns = w.ns
		local P = ns.Profiles
		w.login()
		local db = ns.db
		H.run(w, "balanced")
		-- A Lab saving: no volumetric fog, on top of any profile.
		P.SetOverrides({ volumeFog = 0 }, { "volumeFog" })
		w.advance(3)
		eq("saving active", w.get("volumeFog"), "0")
		eq("shadows of the profile", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")

		w.derived = 0
		ns.reassertCount = 0
		H.run(w, "fog minimal")
		check("the game re-derived when the control was written", w.derived >= 1, w.derived)
		eq("minimal: control at 0", w.get(GCE), "0")
		eq("minimal: what the game derived is respected (volumeFogLevel)", w.get("volumeFogLevel"), "0")
		eq("minimal: what the game derived is respected (clusteredShading)", w.get("clusteredShading"), "0")
		eq("minimal: the Lab saving stays", w.get("volumeFog"), "0")
		eq("minimal: the shadows of the profile stay", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")

		w.derived = 0
		H.run(w, "fog full")
		check("full: the game re-derived", w.derived >= 1, w.derived)
		eq("full: control at 1", w.get(GCE), "1")
		eq("full: derived values respected (volumeFogLevel)", w.get("volumeFogLevel"), "1")
		eq("full: derived values respected (clusteredShading)", w.get("clusteredShading"), "1")
		eq("full: derived values respected (particulatesEnabled)", w.get("particulatesEnabled"), "1")
		-- The game set volumeFog to 1; the Lab saving has to win.
		eq("full: the Lab saving beats the re-derivation", w.get("volumeFog"), "0")
		eq("full: the shadows of the profile win", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")
		eq("under the saving lies what the game derived", db.overrideBase.volumeFog, "1")
		if mode == "delayed" then
			check("re-asserting fixed what the game overwrote a frame later", ns.reassertCount >= 3, ns.reassertCount)
			local logged = {}
			for _, entry in ipairs(db.reasserted or {}) do
				logged[entry.cvar] = true
			end
			check("re-asserted: volumeFog, shadowSoft and shadowMode", logged.volumeFog and logged.shadowSoft and logged.shadowMode)
		end
		eq("nothing left to re-assert", ns.ExpectedCount(), 0)

		-- Without the saving, volumetric fog follows what the game derives.
		P.ClearOverrides()
		w.advance(3)
		eq("no saving: the derived value is back", w.get("volumeFog"), "1")
		H.run(w, "fog minimal")
		eq("no saving, minimal: the game turns it off", w.get("volumeFog"), "0")
		H.run(w, "fog full")
		eq("no saving, full: the game turns it on", w.get("volumeFog"), "1")
		eq("shadows of the profile to the end", w.get("shadowMode") .. "/" .. w.get("shadowSoft"), "0/0")
		-- Changing profile with the same preference does not rewrite the control (so nothing
		-- is re-derived).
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
	H.run(w, "fog minimal") -- stacks a new capture (full fog)

	-- The old saved setup (compute effects 1, gamma 1.2): the fog does not change.
	w.resetWrites()
	State.ApplySnapshot(old.id)
	w.advance(3)
	check("old setup: applied (gamma 1.2)", near(w.get("Gamma"), 1.2), w.get("Gamma"))
	eq("old setup: preference untouched", db.fog, "minimal")
	eq("old setup: still 0", w.get(GCE), "0")
	eq("old setup: raid at 0", w.get(RAIDGCE), "0")
	eq("old setup: the control is not rewritten", w.count(GCE), 0)
	eq("old setup: what is stored is not touched", old.cvars[GCE], "1")
	H.run(w, "undo") -- undoes applying the setup (new capture, minimal)
	eq("undo the setup: minimal", db.fog .. "/" .. w.get(GCE), "minimal/0")
	H.run(w, "undo") -- undoes "Minimal fog" (new capture, full)
	eq("undo the fog: full", tostring(db.fog) .. "/" .. w.get(GCE), "full/1")
	eq("the old steps are left", #db.undo, stored)

	-- Old undo steps (no fog, compute effects 1) with the minimal preference.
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

	-- An old capture that differs only in compute effects is "the same": nothing to undo.
	local capture = State.Capture("old")
	capture.state.fog = nil
	capture.cvars[GCE], capture.cvars[RAIDGCE] = "1", "1"
	db.undo = { capture }
	local from = #w.log + 1
	H.run(w, "undo")
	check("old capture equal but for the fog: nothing to undo", w.logHas("There are no changes to undo.", from))
	eq("old capture equal: fog untouched", w.get(GCE), "0")

	-- A new setup stores the fog and gives it back when applied.
	local saved = State.Save("with minimal fog")
	eq("new setup: stores the preference", saved.state.fog, "minimal")
	eq("new setup: stores the value", saved.cvars[GCE], "0")
	H.run(w, "fog full")
	eq("before applying the new one", db.fog .. "/" .. w.get(GCE), "full/1")
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("new setup: gives back preference and value", db.fog .. "/" .. w.get(GCE), "minimal/0")

	-- Restore: exactly the backup (2), and the preference is kept.
	H.run(w, "restore")
	eq("restore: value of the backup", w.get(GCE), db.backup[GCE])
	eq("restore: value of the backup (2)", w.get(GCE), "2")
	eq("restore: paused", db.active, nil)
	eq("restore: the preference is kept", db.fog, "minimal")
	-- While paused, changing the fog only stores the preference.
	w.resetWrites()
	from = #w.log + 1
	H.run(w, "fog full")
	eq("paused: preference stored", db.fog, "full")
	eq("paused: no write", w.totalWrites(), 0)
	check("paused: says so", w.logHas("is paused", from))
	H.run(w, "fog minimal")
	-- Picking a profile stacks the paused state; undoing it gives the pause back as it was (2).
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
	-- The fog is not changed in the middle of a measurement.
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
	check("fog control", type(ui.fog) == "table" and #ui.fog.buttons == 2)
	local full, minimal = ui.fog.buttons[1], ui.fog.buttons[2]
	eq("choices by id", full.value .. " " .. minimal.value, "full minimal")
	ns.Panel.Refresh()
	eq("on opening: Full marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "true/false")
	w.click(minimal)
	w.advance(3)
	eq("click on Minimal: preference", db.fog, "minimal")
	eq("click on Minimal: setting", w.get(GCE), "0")
	eq("click on Minimal: marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "false/true")
	-- The Undo button of the tab undoes it.
	w.click(ui.undo)
	w.advance(3)
	eq("Undo: preference", tostring(db.fog), "full")
	eq("Undo: setting", w.get(GCE), "1")
	eq("Undo: marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "true/false")
	-- By command with the panel open it shows too.
	H.run(w, "fog minimal")
	eq("command: marked", tostring(full.selected) .. "/" .. tostring(minimal.selected), "false/true")
	for _, id in ipairs({ "profiles", "image", "saved", "measure", "lab", "options" }) do
		ns.Panel.SelectTab(id)
	end
	check("tooltips render", w.hoverAll() > 20)
	w.finalChecks()
end)
