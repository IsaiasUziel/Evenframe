-- First run and the setup window: nothing changes until the player accepts, and going back
-- leaves everything exactly as it was.

local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

local function values(w)
	local out = {}
	for key, entry in pairs(w.cvars) do
		out[key] = entry.value
	end
	return out
end

-- The whole setup up to the recommendation. Returns the advice.
local function measure(w, hz, fps)
	local Setup = w.ns.Setup
	if not Setup.IsRunning() then
		Setup.Start()
	end
	Setup.SetHz(hz)
	check("the measurement starts", Setup.Measure() == true)
	H.play(w, Setup.MEASURE_SECONDS + 1, fps)
	w.advance(1)
	return Setup.State() and Setup.State().advice
end

scenario("first run: nothing is written until the player accepts", function()
	local w = World.New({ popups = true, tooltips = true, minimap = true, dayTime = "ok", clock = true,
		cvars = { componentTextureLevel = "0", graphicsViewDistance = "7", Brightness = "52" } })
	local ns = w.ns
	local P, Setup = ns.Profiles, ns.Setup
	local before = values(w)
	w.login()
	local db = ns.db
	check("the backup exists", type(db.backup) == "table" and db.backup.graphicsViewDistance == "7")
	eq("the backup has every managed CVar of this client", (function()
		local count = 0
		for _ in pairs(db.backup) do
			count = count + 1
		end
		return count
	end)(), #w.names - 1) -- all but the one this client lacks
	eq("login: 0 writes", w.totalWrites(), 0)
	check("login: every CVar as it was", H.deepequal(values(w), before))
	eq("no profile yet", tostring(db.active) .. tostring(db.base), "nilnil")
	eq("tier by default", P.Tier(), "light")
	eq("setup not done", tostring(db.setupDone), "nil")
	check("the window opened by itself", Setup.IsRunning())
	eq("first step", (Setup.Step()), "hz")
	check("the welcome line", w.logHas("nothing has been changed"))
	eq("the welcome appears once", w.logCount("Welcome."), 1)

	-- Waiting, moving between zones and capitals, opening every tab: still nothing.
	w.advance(120)
	w.enterZone(H.CAPITAL)
	w.enterZone(H.OUTSIDE)
	ns.Panel.Show()
	for _, id in ipairs({ "profiles", "image", "saved", "measure", "lab", "options" }) do
		ns.Panel.SelectTab(id)
	end
	w.hoverAll()
	ns.Panel.Hide()
	w.slash("help")
	w.slash("diag")
	eq("idle, zones, panel, help and diag: 0 writes", w.totalWrites(), 0)
	check("still as it was", H.deepequal(values(w), before))

	-- Step 1: the refresh rate is only noted.
	local frame, ui = Setup.Debug()
	check("window shown", frame:IsShown())
	eq("seven refresh rates offered", #ui.hz.buttons, 7)
	w.click(ui.hz.buttons[4])
	eq("144 Hz picked in the window", Setup.State().hz, 144)
	eq("but not saved yet", db.hz, 60)
	Setup.SetHz("100")
	eq("a typed refresh rate", Setup.State().hz, 100)
	Setup.SetHz("20")
	eq("an impossible refresh rate is refused", Setup.State().hz, 100)
	check("and says why", tostring(ui.detail:GetText()):find("48", 1, true) ~= nil, ui.detail:GetText())
	Setup.SetHz("144 Hz")
	eq("with the unit typed too", Setup.State().hz, 144)

	-- Step 2: the measurement changes nothing.
	w.click(ui.primary)
	eq("second step", (Setup.Step()), "measure")
	check("the benchmark runs", ns.Bench.IsRunning())
	H.play(w, 10, 50)
	local left = tonumber(tostring(ui.body:GetText()):match("(%d+) s left"))
	check("the countdown moves", left == 10 or left == 11, ui.body:GetText())
	eq("measuring: 0 writes", w.totalWrites(), 0)
	H.play(w, 11, 50)
	w.advance(1)
	eq("third step", (Setup.Step()), "recommend")
	local advice = Setup.State().advice
	eq("recommended tier", advice.tier, "medium")
	eq("reason", advice.reason, "medium")
	eq("target", advice.target, 50)
	check("the reason in plain words", tostring(ui.body:GetText()):find("50 fps with your current settings is enough", 1, true) ~= nil,
		ui.body:GetText())
	eq("recommending: 0 writes", w.totalWrites(), 0)
	check("still as it was", H.deepequal(values(w), before))
	eq("still not saved", db.hz .. "/" .. P.Tier() .. "/" .. tostring(db.fpsTarget), "60/light/nil")
	eq("the measurement is in the history", #db.history, 1)

	-- The player may pick another tier; the window says what was recommended.
	w.click(ui.tier.buttons[3])
	eq("another tier picked", Setup.State().tier, "high")
	check("the recommendation stays visible", tostring(ui.detail:GetText()):find("recommends Medium", 1, true) ~= nil,
		ui.detail:GetText())
	w.click(ui.tier.buttons[2])
	eq("choosing: 0 writes", w.totalWrites(), 0)

	-- Step 4: accepted. Now it writes.
	local undo = H.undoCount(w)
	w.click(ui.primary)
	eq("fourth step", (Setup.Step()), "keep")
	check("accepting writes", w.totalWrites() > 10, w.totalWrites())
	eq("saved", db.hz .. "/" .. P.Tier() .. "/" .. tostring(db.fpsTarget) .. "/" .. tostring(db.setupDone), "144/medium/50/true")
	eq("the first profile", db.active .. "/" .. db.base, "balanced/balanced")
	eq("one undo step", H.undoCount(w), undo + 1)
	eq("medium: shadows", w.get("graphicsShadowQuality"), "2")
	eq("medium: full render scale", w.get("RenderScale"), "1")
	eq("cap: a whole number of refreshes of 144 Hz near 50 fps", w.get("maxFPS"), "48")
	eq("character textures: the player's own value", w.get("componentTextureLevel"), "0")
	eq("and no write for it", w.count("componentTextureLevel"), 0)
	check("the countdown is shown", tostring(ui.body:GetText()):find("Keep these settings? (15)", 1, true) ~= nil, ui.body:GetText())
	w.advance(5)
	check("and moves", tostring(ui.body:GetText()):find("(10)", 1, true) ~= nil, ui.body:GetText())
	w.click(ui.primary)
	check("kept: the window closes", not Setup.IsRunning() and not frame:IsShown())
	w.advance(30)
	eq("kept: it stays", P.Tier() .. "/" .. w.get("graphicsShadowQuality"), "medium/2")
	check("kept: the summary line", w.logHas("Setup finished"))
	-- The welcome never comes back.
	local again = H.Reload(w)
	again.login()
	check("next session: no window", not again.ns.Setup.IsRunning())
	eq("next session: no welcome", again.logCount("Welcome."), 0)
	eq("next session: 0 writes", again.totalWrites(), 0)
	again.finalChecks()
	w.finalChecks()
end)

scenario("first run: go back and timeout restore everything exactly", function()
	for _, how in ipairs({ "back", "timeout", "close", "undo" }) do
		local w = World.New({ cvars = { componentTextureLevel = "0", RAIDcomponentTextureLevel = "0",
			graphicsViewDistance = "9", graphicsShadowQuality = "3", RenderScale = "0.8", maxFPS = "77", useMaxFPS = "1",
			Gamma = "1.1", shadowSoft = "1" } })
		local ns = w.ns
		local Setup = ns.Setup
		local before = values(w)
		w.login()
		local db = ns.db
		local advice = measure(w, 120, 24)
		eq(how .. ": a slow computer gets the light tier", advice.tier .. "/" .. tostring(advice.relief), "light/0.85")
		check(how .. ": accepted", Setup.Accept())
		eq(how .. ": light pins the character textures", w.get("componentTextureLevel"), "1")
		check(how .. ": settings changed", not H.deepequal(values(w), before))
		eq(how .. ": relief saved", tostring(db.scaleRelief), "0.85")
		w.advance(4)
		if how == "back" then
			check("back: the button works", Setup.Revert())
			w.advance(3)
			eq("back: the window returns to the recommendation", (Setup.Step()), "recommend")
			check("back: said so", w.logHas("Back to how it was before the setup"))
		elseif how == "timeout" then
			w.advance(12)
			eq("timeout: the window returns to the recommendation", (Setup.Step()), "recommend")
			check("timeout: said so", w.logHas("No answer: back to how it was before the setup"))
			w.advance(3)
		elseif how == "close" then
			check("close: the window closes", Setup.Cancel() and not Setup.IsRunning())
			w.advance(3)
			check("close: says it stays pending", w.logHas("stays pending"))
		else
			-- Kept, and then undone from the panel or /ef undo.
			Setup.Keep()
			H.run(w, "undo")
		end
		local after = values(w)
		local different = {}
		for key, value in pairs(before) do
			if after[key] ~= value then
				different[#different + 1] = ("%s %s -> %s"):format(key, value, tostring(after[key]))
			end
		end
		if how == "undo" then
			-- An ordinary undo keeps the pinned character textures (a tier switch must never
			-- flip them); everything else is back.
			table.sort(different)
			eq("undo: only the pinned textures differ", table.concat(different, ", "),
				"componenttexturelevel 0 -> 1, raidcomponenttexturelevel 0 -> 1")
			eq("undo: tier and target back", ns.Profiles.Tier() .. "/" .. tostring(db.fpsTarget) .. "/" .. tostring(db.scaleRelief),
				"light/nil/nil")
		else
			eq(how .. ": every CVar exactly as before", table.concat(different, ", "), "")
			eq(how .. ": character textures back", w.get("componentTextureLevel") .. w.get("RAIDcomponentTextureLevel"), "00")
			eq(how .. ": saved answers back", db.hz .. "/" .. ns.Profiles.Tier() .. "/" .. tostring(db.fpsTarget) .. "/"
				.. tostring(db.scaleRelief) .. "/" .. tostring(db.setupDone), "60/light/nil/nil/nil")
			eq(how .. ": no profile", tostring(db.active) .. tostring(db.base), "nilnil")
			eq(how .. ": no undo step left behind", H.undoCount(w), 0)
			-- Nothing applies itself afterwards.
			w.resetWrites()
			w.advance(200)
			w.enterZone(H.CAPITAL)
			w.enterZone(H.OUTSIDE)
			eq(how .. ": nothing applies itself later", w.totalWrites(), 0)
		end
		if how == "back" then
			-- From the recommendation it can be accepted again, or skipped.
			check("back: accept again", Setup.Accept())
			Setup.Keep()
			eq("back: second time kept", ns.Profiles.Tier() .. "/" .. tostring(db.setupDone), "light/true")
		end
		w.finalChecks()
	end
end)

scenario("first run: skip and choose by hand", function()
	local w = World.New({})
	local ns = w.ns
	local Setup = ns.Setup
	w.login()
	local db = ns.db
	local _, ui = Setup.Debug()
	eq("the second button is Skip", ui.secondary:GetText(), "Skip and choose by hand")
	w.click(ui.secondary)
	check("skipped: closed", not Setup.IsRunning())
	eq("skipped: not offered again", db.setupDone, true)
	eq("skipped: 0 writes", w.totalWrites(), 0)
	eq("skipped: no profile, light tier", tostring(db.active) .. "/" .. ns.Profiles.Tier(), "nil/light")
	check("skipped: the panel opens on Profiles", ns.Panel.IsShown() and ns.Panel.CurrentTab() == "profiles")
	w.advance(300)
	eq("skipped: nothing applies itself", w.totalWrites(), 0)
	H.run(w, "sharp")
	eq("a profile by hand", db.active, "sharp")
	check("and it writes", w.totalWrites() > 5)
	w.finalChecks()

	-- Picking a profile by hand while the setup is pending also counts as done.
	local w2 = World.New({})
	w2.login()
	w2.ns.Setup.Cancel()
	eq("closed: still pending", tostring(w2.ns.db.setupDone), "nil")
	check("closed: said so", w2.logHas("stays pending"))
	H.run(w2, "balanced")
	eq("a profile by hand ends the first run", w2.ns.db.setupDone, true)
	local w3 = H.Reload(w2)
	w3.login()
	check("next session: not offered", not w3.ns.Setup.IsRunning() and w3.logCount("Welcome.") == 0)
	w3.finalChecks()

	-- Closed and never done: offered again next session, still without writing.
	local w4 = World.New({})
	w4.login()
	w4.ns.Setup.Cancel()
	local w5 = H.Reload(w4)
	w5.login()
	check("pending: offered again next session", w5.ns.Setup.IsRunning())
	eq("pending: 0 writes", w4.totalWrites() + w5.totalWrites(), 0)
	w5.finalChecks()
end)

scenario("first run: combat, instances and interruptions", function()
	-- Logging in during combat or inside an instance: only a hint.
	local w = World.New({})
	w.combat = true
	w.login()
	check("combat at login: no window", not w.ns.Setup.IsRunning())
	check("combat at login: a hint", w.logHas("run the first setup with /ef setup"))
	w.slash("setup")
	check("/ef setup in combat: refused", not w.ns.Setup.IsRunning() and w.logHas("waits until you are out of combat"))
	w.leaveCombat()
	w.slash("setup")
	check("/ef setup out of combat: opens", w.ns.Setup.IsRunning())
	eq("0 writes", w.totalWrites(), 0)
	w.finalChecks()

	local w2 = World.New({})
	w2.instance = true
	w2.login()
	check("instance at login: no window", not w2.ns.Setup.IsRunning())
	w2.slash("setup")
	check("/ef setup inside an instance: refused", not w2.ns.Setup.IsRunning() and w2.logHas("outside dungeons"))
	w2.instance = false
	w2.slash("setup")
	check("outside: opens", w2.ns.Setup.IsRunning())
	w2.finalChecks()

	-- A loading screen cancels the measurement: back to the first step, nothing written.
	local w3 = World.New({})
	local Setup = w3.ns.Setup
	w3.login()
	Setup.SetHz(144)
	Setup.Measure()
	H.play(w3, 5, 60)
	w3.fire("LOADING_SCREEN_ENABLED")
	w3.advance(1)
	eq("loading screen during the measurement: back to the first step", (Setup.Step()), "hz")
	check("the benchmark stopped", not w3.ns.Bench.IsRunning())
	local _, ui = Setup.Debug()
	check("the window says it did not finish", tostring(ui.detail:GetText()):find("did not finish", 1, true) ~= nil, ui.detail:GetText())
	eq("the refresh rate picked is remembered", Setup.State().hz, 144)
	-- A measurement is only a reading, so a fight that starts meanwhile does not stop it;
	-- starting one in combat is refused.
	w3.enterCombat()
	check("measuring in combat is refused", Setup.Measure() == false)
	w3.leaveCombat()
	Setup.Measure()
	H.play(w3, 5, 60)
	w3.enterCombat()
	H.play(w3, 17, 60)
	w3.advance(1)
	eq("a fight during the measurement does not cancel it", (Setup.Step()), "recommend")
	check("but accepting waits for the end of combat", Setup.Accept() == false)
	w3.leaveCombat()
	Setup.Cancel()
	Setup.Start()
	-- Cancel while measuring.
	Setup.Measure()
	H.play(w3, 5, 60)
	check("cancel while measuring", Setup.StopMeasure())
	eq("back to the first step", (Setup.Step()), "hz")
	check("benchmark stopped", not w3.ns.Bench.IsRunning())
	-- Accepting in combat or inside an instance is refused.
	measure(w3, 144, 60)
	w3.enterCombat()
	check("accept in combat: refused", Setup.Accept() == false)
	w3.leaveCombat()
	w3.instance = true
	check("accept inside an instance: refused", Setup.Accept() == false)
	w3.instance = false
	eq("nothing written through all of it", w3.totalWrites(), 0)
	-- The countdown ends in combat: the settings go back when combat ends.
	local before = values(w3)
	check("accepted", Setup.Accept())
	w3.enterCombat()
	w3.advance(16)
	check("timeout in combat: still the new settings", not H.deepequal(values(w3), before))
	w3.leaveCombat()
	check("timeout in combat: back after combat", H.deepequal(values(w3), before))
	-- While the window is open a profile cannot be picked behind its back.
	local from = #w3.log + 1
	w3.slash("sharp")
	check("profile refused while the setup is open", w3.ns.db.active == nil and w3.logHas("first setup is open", from))
	-- No setup while a benchmark or the Lab runs.
	Setup.Cancel()
	H.run(w3, "balanced")
	w3.slash("measure 20")
	w3.slash("setup")
	check("no setup during a measurement", not Setup.IsRunning())
	w3.slash("stop")
	w3.advance(3)
	w3.finalChecks()
end)

scenario("setup again: an existing player adapts to another computer", function()
	local w = H.Installed({ profile = "sharp", hz = 144, window = { x = 3840, y = 2160 } })
	local ns = w.ns
	local P, Setup = ns.Profiles, ns.Setup
	local db = ns.db
	H.run(w, "fog minimal")
	H.run(w, "look vivid")
	eq("starting point", db.active .. "/" .. P.Tier() .. "/" .. db.hz, "sharp/light/144")
	local before = values(w)
	w.slash("setup")
	check("/ef setup opens the window", Setup.IsRunning())
	eq("it starts from the saved refresh rate", Setup.State().hz, 144)
	local advice = measure(w, 240, 230)
	eq("a fast computer at 240 Hz", advice.tier .. "/" .. advice.reason .. "/" .. advice.target, "high/fast/230")
	check("accepted", Setup.Accept())
	eq("the profile in use stays", db.active, "sharp")
	eq("high tier", P.Tier() .. "/" .. w.get("graphicsShadowQuality") .. "/" .. w.get("graphicsSSAO"), "high/3/3")
	eq("preferences stay: fog and look", w.get("graphicsComputeEffects") .. "/" .. H.look(w), "0/" .. H.lookOf(P, "vivid"))
	eq("caps: 240 Hz", P.Cap("sharp") .. "/" .. P.Cap("performance") .. "/" .. P.Cap("city"), "240/240/240")
	Setup.Keep()
	-- The raid settings are the player's own again on this tier.
	eq("raid settings released", w.get("raidGraphicsViewDistance"), db.backup.raidGraphicsViewDistance)
	H.run(w, "undo")
	check("undo: every setting as before the setup", H.deepequal(values(w), before))
	eq("undo: tier and refresh rate", P.Tier() .. "/" .. db.hz .. "/" .. tostring(db.fpsTarget), "light/144/nil")
	eq("undo: setup still counts as done", db.setupDone, true)
	-- From the Options tab.
	ns.Panel.Show("options")
	local ui = ns.Panel.Ui("options")
	w.click(ui.setup)
	check("the Options button opens it", Setup.IsRunning())
	check("the tab says it is in progress", tostring(ui.setupInfo:GetText()):find("In progress", 1, true) ~= nil,
		ui.setupInfo:GetText())
	Setup.Cancel()
	check("closing an already done setup says nothing about pending", not w.logHas("stays pending"))
	w.finalChecks()
end)

scenario("setup: the recommendation", function()
	local w = World.New({})
	local Setup = w.ns.Setup
	w.login()
	local function advise(fps, ceiling, ceilingFps, hz)
		local a = Setup.Advise(fps, ceiling, ceilingFps, hz)
		return ("%s/%s/%s/%s/%s"):format(a.tier, a.reason, tostring(a.target), tostring(a.relief), tostring(a.limited))
	end
	eq("15 fps", advise(15, nil, nil, 60), "light/slow/30/0.75/nil")
	eq("19.9 fps", advise(19.9, nil, nil, 60), "light/slow/30/0.75/nil")
	eq("20 fps", advise(20, nil, nil, 60), "light/slow/30/0.85/nil")
	eq("29 fps", advise(29, nil, nil, 60), "light/slow/30/0.85/nil")
	eq("30 fps: no relief", advise(30, nil, nil, 60), "light/slow/30/nil/nil")
	eq("39 fps", advise(39, nil, nil, 144), "light/slow/39/nil/nil")
	eq("40 fps", advise(40, nil, nil, 144), "medium/medium/40/nil/nil")
	eq("79 fps", advise(79, nil, nil, 144), "medium/medium/79/nil/nil")
	eq("80 fps", advise(80, nil, nil, 144), "high/fast/80/nil/nil")
	eq("the target never exceeds the refresh rate", advise(130, nil, nil, 120), "high/fast/120/nil/nil")
	eq("at the refresh rate", advise(59, "refresh", 60, 60), "high/refresh/60/nil/nil")
	eq("held by the player's cap: judged by what was measured, and said so", advise(60, "cap", 60, 144),
		"medium/medium/60/nil/cap")
	eq("held by vertical sync", advise(72, "vsync", 72, 144), "medium/medium/72/nil/vsync")
	eq("a slow cap is not a slow computer: no relief", advise(25, "cap", 25, 60), "light/slow/30/nil/cap")
	eq("no measurement", tostring(Setup.Advise(nil)), "nil")
	eq("zero fps", tostring(Setup.Advise(0)), "nil")
	-- The words.
	local text = Setup.AdviceText(Setup.Advise(60, "cap", 60, 144))
	check("cap: says the real limit is unknown", text:find("your own FPS cap (60)", 1, true) and text:find("unknown", 1, true), text)
	text = Setup.AdviceText(Setup.Advise(72, "vsync", 72, 144))
	check("vsync: says so", text:find("Vertical sync was holding it at 72 fps", 1, true), text)
	text = Setup.AdviceText(Setup.Advise(59, "refresh", 60, 60))
	check("refresh: says it reaches the refresh rate", text:find("already reaches the 60 Hz of your screen", 1, true), text)
	text = Setup.AdviceText(Setup.Advise(22, nil, nil, 60))
	check("slow: names the relief", text:find("85% scale", 1, true), text)
	check("nothing about processors in any of them", not text:lower():find("cpu", 1, true))
	w.finalChecks()
end)
