local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario
local look, lookOf, undoCount = H.look, H.lookOf, H.undoCount

local OWN = { Brightness = "47", Contrast = "58", Gamma = "1.1" }
local OWN_LOOK = "47/58/1.1"
local BLOOM, SHADOW = "bloomUserMult", "shadowMode"
local INVOLVED = { "Brightness", "Contrast", "Gamma", BLOOM, SHADOW }
local MINUTE_CHECK = 61

local function clock(w, hour, minute)
	w.hour, w.minute = hour, minute or 0
	w.isDay = hour >= 6 and hour < 20
end

local function player(more)
	local opts = { manual = OWN, dayTime = "ok", clock = true }
	for key, value in pairs(more or {}) do
		opts[key] = value
	end
	local w = H.Veteran(opts)
	clock(w, 12)
	return w
end

local function everyCvar(w)
	local values = {}
	for _, entry in pairs(w.cvars) do
		values[entry.name] = entry.value
	end
	return values
end

local function involved(w)
	local parts = {}
	for _, name in ipairs(INVOLVED) do
		parts[#parts + 1] = tostring(tonumber(w.get(name)))
	end
	return table.concat(parts, "/")
end

local function involvedWrites(w)
	local total = 0
	for _, name in ipairs(INVOLVED) do
		total = total + w.count(name)
	end
	return total
end

local function at(w, hour, minute)
	clock(w, hour, minute)
	w.advance(MINUTE_CHECK)
end

local function enterInstance(w)
	w.instance = true
	w.fire("PLAYER_ENTERING_WORLD", false, false)
	w.advance(6)
end

local function leaveInstance(w)
	w.instance = false
	w.fire("PLAYER_ENTERING_WORLD", false, false)
	w.advance(6)
end

local function typedAlias(ns, group, target)
	local words = {}
	for word, id in pairs(ns.Aliases[group]) do
		if id == target then
			words[#words + 1] = word
		end
	end
	table.sort(words)
	return assert(words[1], "no alias for " .. target)
end

local LOWSUN_KEYS = { "lowSunAuto", "lookLowSun", "customLowSun", "lowSunBloom", "lowSunShadows", "lowSunWindows" }

local function lowSunKeys(db)
	local present = {}
	for _, key in ipairs(LOWSUN_KEYS) do
		if db[key] ~= nil then
			present[#present + 1] = key
		end
	end
	return table.concat(present, " ")
end

scenario("lowsun: off by default, nothing is written at any hour", function()
	local w = player()
	local ns = w.ns
	local P, Auto = ns.Profiles, ns.Auto
	clock(w, 18)
	w.login()
	local db = ns.db
	eq("no low-sun key in the saved data", lowSunKeys(db), "")
	local before = everyCvar(w)
	w.resetWrites()
	for _, hour in ipairs({ 4, 5, 6, 8, 12, 17, 18, 19, 20, 23, 0 }) do
		at(w, hour, 30)
		eq(("%02d:30 period"):format(hour), P.Period() .. "/" .. tostring(db.appliedPeriod or "day"), "day/day")
	end
	eq("no write at all", w.totalWrites(), 0)
	check("every CVar as it was", World.deepequal(everyCvar(w), before))
	check("nothing checks every minute", not Auto.NightStatus().watching)
	eq("reason", Auto.LowSunInfo().reason .. "/" .. tostring(Auto.LowSunInfo().active), "off/false")
	eq("still no low-sun key", lowSunKeys(db), "")
	local from = #w.log + 1
	H.run(w, "diag")
	check("diag: low-sun line", w.logHas("Automatic low sun: |cffff7777no|r. Game time: 00:30; C_DateAndTime.IsDayTime: night."
		.. " Windows: dawn 05:00-08:00, dusk 17:00-20:00. Active period: day, because automatic low sun is off.", from))
	eq("diag writes nothing", w.totalWrites(), 0)
	w.finalChecks()
end)

scenario("lowsun: window edges, midnight and the clock texts", function()
	local w = player()
	local ns = w.ns
	local P, Auto = ns.Profiles, ns.Auto
	w.login()
	H.run(w, "lowsun on")
	local function inside(hour, minute)
		clock(w, hour, minute)
		local info = Auto.LowSunInfo()
		return tostring(info.active) .. "/" .. info.reason .. "/" .. tostring(info.window)
	end
	eq("04:59", inside(4, 59), "false/outside/nil")
	eq("05:00 the start belongs to the window", inside(5, 0), "true/window/dawn")
	eq("07:59", inside(7, 59), "true/window/dawn")
	eq("08:00 the end does not", inside(8, 0), "false/outside/nil")
	eq("16:59", inside(16, 59), "false/outside/nil")
	eq("17:00", inside(17, 0), "true/window/dusk")
	eq("19:59", inside(19, 59), "true/window/dusk")
	eq("20:00", inside(20, 0), "false/outside/nil")
	eq("00:00", inside(0, 0), "false/outside/nil")

	H.run(w, "lowsun dusk 23:00 01:00")
	eq("stored in minutes", ns.db.lowSunWindows.dusk.from .. "-" .. ns.db.lowSunWindows.dusk.to, "1380-60")
	check("the untouched window is not stored", ns.db.lowSunWindows.dawn == nil)
	eq("across midnight 22:59", inside(22, 59), "false/outside/nil")
	eq("across midnight 23:00", inside(23, 0), "true/window/dusk")
	eq("across midnight 23:59", inside(23, 59), "true/window/dusk")
	eq("across midnight 00:00", inside(0, 0), "true/window/dusk")
	eq("across midnight 00:59", inside(0, 59), "true/window/dusk")
	eq("across midnight 01:00", inside(1, 0), "false/outside/nil")

	H.run(w, "lowsun dusk 22:00 24:00")
	eq("until midnight 23:59", inside(23, 59), "true/window/dusk")
	eq("until midnight 00:00", inside(0, 0), "false/outside/nil")

	H.run(w, "lowsun dusk 18:00 18:00")
	check("same start and end: says the window is off", w.logHas("that window is switched off"))
	eq("same start and end 18:00", inside(18, 0), "false/outside/nil")
	eq("dawn still works", inside(6, 0), "true/window/dawn")

	H.run(w, "lowsun dusk 17:00 20:00")
	eq("back to the defaults: nothing stored", tostring(ns.db.lowSunWindows), "nil")
	local log = #w.log
	H.run(w, "lowsun dusk 25:00 26:00")
	check("not a time of day", w.logHas("That is not a time of day", log + 1))
	H.run(w, "lowsun dawn 5")
	check("one time only: refused", w.logHas("That is not a time of day", #w.log - 1))
	eq("refused: windows unchanged", P.SunWindowsText(), "dawn 05:00-08:00, dusk 17:00-20:00")

	eq("clock text", Auto.ClockText(0) .. " " .. Auto.ClockText(330) .. " " .. Auto.ClockText(1440), "00:00 05:30 24:00")
	eq("parsed times", table.concat({ tostring(Auto.ParseClock("5")), tostring(Auto.ParseClock("05:30")),
		tostring(Auto.ParseClock("17.45")), tostring(Auto.ParseClock("17h05")), tostring(Auto.ParseClock("24:00")),
		tostring(Auto.ParseClock("24:00", true)), tostring(Auto.ParseClock("12:60")), tostring(Auto.ParseClock("noon")),
		tostring(Auto.ParseClock("")) }, " "), "300 330 1065 1025 nil 1440 nil nil nil")
	check("in-window arithmetic", Auto.InWindow(300, 300, 480) and not Auto.InWindow(480, 300, 480)
		and Auto.InWindow(10, 1380, 60) and not Auto.InWindow(60, 1380, 60) and not Auto.InWindow(600, 600, 600))

	local w2 = player({ clock = false, dayTime = "ok" })
	w2.login()
	H.run(w2, "lowsun on")
	eq("a client without the game clock", w2.ns.Auto.LowSunInfo().reason, "noclock")
	check("it says so", w2.logHas("this client does not tell the game time"))
	w2.advance(200)
	eq("and nothing changes", look(w2) .. " " .. involvedWrites(w2), OWN_LOOK .. " 0")
	w2.finalChecks()
	w.finalChecks()
end)

scenario("lowsun: into a window and out of it, the exact previous values come back", function()
	local w = player()
	local ns = w.ns
	local P, Auto = ns.Profiles, ns.Auto
	w.login()
	local db = ns.db
	local undo = undoCount(w)
	local before = everyCvar(w)
	eq("before: image, bloom and shadowMode", involved(w), "47/58/1.1/1/0")
	w.resetWrites()

	db.lowSunShadows = "basic"
	H.run(w, "lowsun")
	eq("on", db.lowSunAuto, true)
	eq("on outside a window: nothing written", w.totalWrites(), 0)
	eq("on: one undo step", undoCount(w), undo + 1)
	check("on: the check every minute runs", Auto.NightStatus().watching)
	check("on: says the windows", w.logHas("inside its windows (dawn 05:00-08:00, dusk 17:00-20:00, game time)"))
	check("on: says where it stands", w.logHas("Right now game time is 12:00, outside its windows"))
	check("on: says the shadows and their cost", w.logHas("Sun shadows while the sun is low: |cffffd200Basic|r")
		and w.logHas("They cost frame rate: check it with /evf measure"))
	eq("the value bloom had is remembered", db.previous[BLOOM], "1")
	undo = undoCount(w)

	at(w, 17, 0)
	eq("dusk: the Low sun look, its bloom and basic sun shadows", involved(w), "48/45/0.95/0.5/1")
	eq("dusk: period", P.Period() .. "/" .. tostring(db.appliedPeriod), "lowsun/lowsun")
	eq("dusk: five writes, nothing else", w.totalWrites() .. "/" .. involvedWrites(w), "5/5")
	eq("dusk: no undo step", undoCount(w), undo)
	w.advance(600)
	eq("dusk: one line in the chat", w.logCount("The sun is low (dusk): look |cffffd200Low sun|r."), 1)
	eq("dusk: not rewritten every minute", w.totalWrites(), 5)
	eq("dusk: the day slot is not touched", db.lookDay .. "/" .. db.customDay.Brightness .. "/" .. db.customDay.Contrast .. "/"
		.. db.customDay.Gamma, "custom/47/58/1.1")
	eq("dusk: the bloom preference is not touched", tostring(db.bloom), "nil")

	H.run(w, "look vivid")
	eq("inside: the look goes to the low-sun slot", tostring(db.lookLowSun) .. "/" .. db.lookDay, "vivid/custom")
	P.SetPicture("Gamma", 0.9)
	w.advance(3)
	eq("inside: a slider edits the low-sun Custom", tostring(db.lookLowSun) .. "/" .. db.customLowSun.Gamma .. "/"
		.. db.customDay.Gamma, "custom/0.9/1.1")
	P.SetLive("bloom", 0.3)
	w.advance(3)
	eq("inside: the bloom slider edits the low-sun bloom", tostring(db.lowSunBloom) .. "/" .. tostring(db.bloom) .. "/"
		.. w.get(BLOOM), "0.3/nil/0.3")
	eq("inside: the bloom slider shows the low-sun bloom", P.LiveValue("bloom"), 0.3)
	eq("inside: image", involved(w), "50/65/0.9/0.3/1")

	at(w, 20, 0)
	eq("out: everything as before", involved(w), "47/58/1.1/1/0")
	check("out: every CVar exactly as before the window", World.deepequal(everyCvar(w), before))
	eq("out: period", P.Period() .. "/" .. tostring(db.appliedPeriod), "day/day")
	eq("out: one line", w.logCount("It is day now: look |cffffd200Custom|r."), 1)
	eq("out: the bloom slider shows the normal bloom again", P.LiveValue("bloom"), 1)
	P.SetPicture("Brightness", 49)
	w.advance(3)
	eq("outside: a slider edits the day Custom", db.customDay.Brightness .. "/" .. db.customLowSun.Brightness, "49/50")

	at(w, 5, 0)
	eq("dawn: what was adjusted for low sun is back", involved(w), "50/65/0.9/0.3/1")
	at(w, 8, 0)
	eq("after dawn: the day image", involved(w), "49/58/1.1/1/0")

	at(w, 18, 0)
	undo = undoCount(w)
	H.run(w, "lowsun off")
	eq("off inside a window: the normal image at once", involved(w), "49/58/1.1/1/0")
	eq("off: one undo step", undoCount(w), undo + 1)
	check("off: the check stops", not Auto.NightStatus().watching)
	eq("off: the key is gone, what was adjusted stays", tostring(db.lowSunAuto) .. "/" .. tostring(db.lookLowSun), "nil/custom")
	H.run(w, "undo")
	eq("undo turning it off: on, and the low-sun image", tostring(db.lowSunAuto) .. " " .. involved(w), "true 50/65/0.9/0.3/1")
	w.finalChecks()
end)

scenario("lowsun: a bloom the player chose comes back exactly", function()
	local w = player()
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	P.SetLive("bloom", 0.7)
	w.advance(3)
	eq("the player's bloom", db.bloom .. "/" .. w.get(BLOOM), "0.7/0.7")
	H.run(w, "lowsun on")
	w.ns.db.lowSunShadows = "basic"
	at(w, 17, 0)
	eq("inside: the low-sun bloom", involved(w), "48/45/0.95/0.5/1")
	for _, id in ipairs({ "performance", "balanced" }) do
		H.run(w, id)
		eq(id .. " inside: still the low-sun bloom", w.get(BLOOM), "0.5")
	end
	at(w, 20, 0)
	eq("outside: the player's bloom", involved(w) .. " " .. db.bloom, "47/58/1.1/0.7/0 0.7")
	H.run(w, "sharp")
	eq("a profile outside: the player's bloom", w.get(BLOOM), "0.7")
	P.SetLive("bloom", 0.9)
	w.advance(3)
	at(w, 5, 0)
	eq("next window: the low-sun bloom did not move", w.get(BLOOM) .. "/" .. tostring(db.lowSunBloom), "0.5/nil")
	at(w, 8, 0)
	eq("and the new preference is back after it", w.get(BLOOM), "0.9")
	w.finalChecks()
end)

scenario("lowsun: it never raises the bloom above the normal one", function()
	local w = player()
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	P.SetLive("bloom", 0)
	w.advance(3)
	H.run(w, "lowsun on")
	w.resetWrites()
	at(w, 17, 0)
	eq("normal bloom at 0: it stays at 0", involved(w), "48/45/0.95/0/0")
	eq("normal bloom at 0: not written", w.count(BLOOM), 0)
	eq("the slider tells the truth", P.LiveValue("bloom"), 0)
	P.SetLive("bloom", 0.8)
	w.advance(3)
	eq("the slider inside a window cannot pass the normal one", w.get(BLOOM) .. "/" .. tostring(db.lowSunBloom) .. "/"
		.. P.LiveValue("bloom") .. "/" .. db.bloom, "0/0/0/0")
	for _, id in ipairs({ "performance", "city", "balanced" }) do
		H.run(w, id)
		eq(id .. ": still at 0", w.get(BLOOM), "0")
	end
	at(w, 20, 0)
	eq("out of the window: 0", w.get(BLOOM), "0")

	db.lowSunBloom = nil
	P.SetLive("bloom", 0.3)
	w.advance(3)
	at(w, 5, 0)
	eq("normal bloom under the low-sun default: the normal one", w.get(BLOOM), "0.3")
	P.SetLive("bloom", 0.1)
	w.advance(3)
	eq("lower is allowed", w.get(BLOOM) .. "/" .. db.lowSunBloom, "0.1/0.1")
	at(w, 8, 0)
	eq("and the normal one comes back", w.get(BLOOM) .. "/" .. db.bloom, "0.3/0.3")

	db.lowSunBloom = 0.4
	P.SetLive("bloom", 0)
	w.advance(3)
	at(w, 17, 0)
	eq("a low-sun bloom chosen earlier is capped too", w.get(BLOOM) .. "/" .. db.lowSunBloom, "0/0.4")
	at(w, 20, 0)
	P.SetLive("bloom", 1)
	w.advance(3)
	at(w, 5, 0)
	eq("and counts again when the normal one goes up", w.get(BLOOM), "0.4")
	at(w, 8, 0)
	H.run(w, "lowsun off")
	P.SetLive("bloom", 0)
	w.advance(3)
	H.run(w, "lowsun try")
	w.advance(2)
	eq("Try now is capped as well", w.get(BLOOM), "0")
	H.run(w, "lowsun back")
	w.finalChecks()

	local low = player({ cvars = { bloomUserMult = "0.2" } })
	low.login()
	eq("a bloom lowered outside the addon", low.get(BLOOM) .. "/" .. tostring(low.ns.db.bloom), "0.2/nil")
	H.run(low, "lowsun on")
	at(low, 17, 0)
	eq("is respected as well", low.get(BLOOM), "0.2")
	low.finalChecks()
end)

scenario("lowsun: it wins over the night inside its windows", function()
	local w = player()
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	H.run(w, "night")
	H.run(w, "lowsun on")
	w.ns.db.lowSunShadows = "basic"
	eq("noon", P.Period() .. " " .. look(w), "day " .. OWN_LOOK)

	clock(w, 19, 30)
	w.isDay = false
	w.advance(MINUTE_CHECK)
	eq("19:30, already night for the game: low sun wins", P.Period() .. " " .. look(w), "lowsun " .. lookOf(P, "lowsun"))
	eq("what it goes back to is the night", P.NormalPeriod(), "night")
	clock(w, 20, 0)
	w.advance(MINUTE_CHECK)
	eq("20:00: the night look", P.Period() .. " " .. involved(w), "night 55/55/1.25/1/0")
	eq("night: line", w.logCount("It is night now"), 1)
	clock(w, 5, 0)
	w.advance(MINUTE_CHECK)
	eq("05:00, still night for the game: low sun", P.Period() .. " " .. involved(w), "lowsun 48/45/0.95/0.5/1")
	H.run(w, "look neutral")
	eq("picked inside the window: low-sun slot only", tostring(db.lookLowSun) .. "/" .. tostring(db.lookNight) .. "/" .. db.lookDay,
		"neutral/nil/custom")
	clock(w, 8, 0)
	w.advance(MINUTE_CHECK)
	eq("08:00: the day look", P.Period() .. " " .. involved(w), "day 47/58/1.1/1/0")

	clock(w, 19, 59)
	w.isDay = false
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(2)
	eq("nightfall announced inside the window: low sun stays", P.Period() .. " " .. look(w), "lowsun 50/50/1")
	local from = #w.log + 1
	H.run(w, "diag")
	check("diag: the period and why", w.logHas("Active period: low sun, because game time is 19:59, inside the dusk window: low sun applies."
		.. " Last image set: the one for low sun.", from))
	check("diag: the low-sun image", w.logHas("Low-sun image: Neutral (brightness 50, contrast 50, gamma 1), bloom 0.5.", from))
	check("diag: sun shadows", w.logHas("Sun shadows: Basic (shadowMode 1 while low sun is in force, 0 otherwise).", from))
	H.run(w, "lowsun status")
	check("status", w.logHas("Automatic low sun: |cff33ff99yes|r. Windows (game time): dawn 05:00-08:00, dusk 17:00-20:00."
		.. " Sun shadows: Basic. Right now game time is 19:59, inside the dusk window: low sun applies."))
	H.run(w, "look")
	check("/evf look tells the low-sun look", w.logHas("Look with the sun low: |cffffd200Neutral|r"))
	w.finalChecks()
end)

scenario("lowsun: combat, instances, the City profile and pause", function()
	local w = player()
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	local db = ns.db
	H.run(w, "lowsun on")
	w.ns.db.lowSunShadows = "basic"
	local undo = undoCount(w)

	w.enterCombat()
	at(w, 17, 30)
	w.advance(130)
	eq("combat: the window opens and nothing is written", involved(w) .. " " .. involvedWrites(w), "47/58/1.1/1/0 0")
	w.leaveCombat()
	eq("combat over: low sun", involved(w), "48/45/0.95/0.5/1")
	w.enterCombat()
	at(w, 20, 30)
	w.advance(130)
	eq("combat: the window closes and nothing is written", involved(w), "48/45/0.95/0.5/1")
	P.SetPicture("Brightness", 40)
	w.advance(3)
	eq("combat: a slider moved after the window closed edits the day look", db.customDay.Brightness .. "/"
		.. tostring(db.customLowSun), "40/nil")
	w.leaveCombat()
	eq("combat over: the day image, with the edit", involved(w), "40/58/1.1/1/0")
	P.SetPicture("Brightness", 47)
	w.advance(3)
	eq("no undo step from the period changes", undoCount(w) <= undo + 2, true)

	at(w, 17, 30)
	eq("outdoors in the window", involved(w), "48/45/0.95/0.5/1")
	enterInstance(w)
	eq("into an instance: the normal image at once", P.Period() .. " " .. involved(w), "day 47/58/1.1/1/0")
	eq("instance: reason", ns.Auto.LowSunInfo().reason, "instance")
	w.advance(300)
	eq("instance: it stays", involved(w), "47/58/1.1/1/0")
	leaveInstance(w)
	eq("out of the instance: low sun at once", P.Period() .. " " .. involved(w), "lowsun 48/45/0.95/0.5/1")

	H.run(w, "city")
	eq("City: the image and the bloom, not the shadows", db.active .. " " .. involved(w), "city 48/45/0.95/0.5/0")
	eq("City: status", (P.SunShadowStatus("city")), "city")
	H.run(w, "balanced")
	eq("back on Balanced: the sun shadows again", involved(w), "48/45/0.95/0.5/1")
	eq("automatic City is on", db.auto, true)
	w.enterZone(H.CAPITAL)
	eq("a capital, automatic City: no sun shadows", db.active .. " " .. involved(w), "city 48/45/0.95/0.5/0")
	w.enterZone(H.OUTSIDE)
	eq("leaving the capital: the sun shadows", db.active .. " " .. involved(w), "balanced 48/45/0.95/0.5/1")
	for _, id in ipairs({ "sharp", "performance", "balanced" }) do
		H.run(w, id)
		eq(id .. ": low sun stays on top of the profile", involved(w), "48/45/0.95/0.5/1")
	end
	at(w, 20, 0)
	eq("the window closes on Balanced", involved(w), "47/58/1.1/1/0")
	H.run(w, "city")
	at(w, 5, 30)
	eq("a window opening on City: image only", involved(w), "48/45/0.95/0.5/0")
	at(w, 9, 0)
	H.run(w, "balanced")

	at(w, 17, 30)
	local original = ("%s/%s/%s"):format(tostring(tonumber(db.backup.Brightness)), tostring(tonumber(db.backup.Contrast)),
		tostring(tonumber(db.backup.Gamma)))
	H.run(w, "restore")
	eq("restore inside a window: the original values, paused", tostring(db.active) .. " " .. look(w) .. " " .. w.get(BLOOM),
		"nil " .. original .. " 1")
	eq("restore: shadowMode from the backup", w.get(SHADOW), tostring(db.backup[SHADOW]))
	eq("restore: the Custom look is the restored one, not the low-sun one", db.customDay.Brightness .. "/"
		.. db.customDay.Contrast .. "/" .. db.customDay.Gamma, original)
	eq("paused: reason", ns.Auto.LowSunInfo().reason .. "/" .. tostring(db.appliedPeriod), "paused/day")
	local paused, writes = involved(w), w.totalWrites()
	at(w, 18, 30)
	at(w, 21, 0)
	at(w, 6, 0)
	eq("paused: windows come and go and nothing is written", involved(w) .. " " .. w.totalWrites(), paused .. " " .. writes)
	H.run(w, "balanced")
	w.advance(MINUTE_CHECK)
	eq("a profile again inside a window: low sun at the next check", involved(w), "48/45/0.95/0.5/1")
	w.finalChecks()
end)

scenario("lowsun: it waits for a look trial, a measurement, the Lab and the first setup", function()
	local w = player()
	local ns = w.ns
	local P = ns.Profiles
	w.login()
	H.run(w, "lowsun on")
	w.ns.db.lowSunShadows = "basic"

	P.TryLook("vivid")
	w.advance(4)
	clock(w, 17, 0)
	eq("a look on trial: the period switch waits", ns.Auto.CheckPeriod(), false)
	w.advance(5)
	check("a look on trial goes on when the window opens", P.TrialActive())
	eq("look trial: its image", look(w) .. " " .. w.get(BLOOM), lookOf(P, "vivid") .. " 1")
	w.advance(10)
	check("the trial is over", not P.TrialActive())
	eq("after the trial: low sun", involved(w), "48/45/0.95/0.5/1")
	eq("the look on trial was not kept anywhere", ns.db.lookDay .. "/" .. tostring(ns.db.lookLowSun), "custom/nil")

	at(w, 12, 0)
	eq("noon", involved(w), "47/58/1.1/1/0")
	w.slash("compare")
	w.frames_for(5)
	clock(w, 17, 30)
	w.frames_for(20)
	check("measuring", ns.Bench.IsRunning())
	eq("measuring: the window opens and the image is not touched", look(w) .. " " .. w.get(BLOOM), OWN_LOOK .. " 1")
	w.slash("stop")
	w.advance(MINUTE_CHECK + 5)
	eq("measurement over: low sun", involved(w), "48/45/0.95/0.5/1")

	local list, skipped = ns.Lab.Plan()
	local planned, reason = false, nil
	for _, entry in ipairs(list) do
		planned = planned or entry.def.cvar == SHADOW
	end
	for _, entry in ipairs(skipped) do
		if entry.cvar == SHADOW then
			reason = entry.reasonKey
		end
	end
	eq("the Lab does not test shadowMode while low sun rules it", tostring(planned) .. "/" .. tostring(reason), "false/LAB_SKIP_LOWSUN")
	eq("and says why", ns.Lab.SkipReason({ cvar = SHADOW, reasonKey = reason }), "low sun rules it right now")

	at(w, 12, 0)
	eq("noon again", involved(w), "47/58/1.1/1/0")
	w.slash("lab")
	w.frames_for(5)
	check("the Lab runs", ns.Lab.IsRunning() and ns.Bench.IsRunning())
	clock(w, 17, 30)
	w.frames_for(70)
	check("the Lab still runs", ns.Lab.IsRunning())
	eq("Lab running: the window opens and the image is not touched", look(w) .. " " .. w.get(BLOOM), OWN_LOOK .. " 1")
	w.slash("lab stop")
	w.advance(MINUTE_CHECK + 5)
	eq("Lab stopped: low sun", involved(w), "48/45/0.95/0.5/1")

	at(w, 12, 0)
	check("the first setup opens", ns.Setup.Start() and ns.Setup.IsRunning())
	at(w, 17, 30)
	eq("first setup open: the window opens and nothing moves", involved(w), "47/58/1.1/1/0")
	ns.Setup.Cancel()
	w.advance(MINUTE_CHECK)
	eq("first setup closed: low sun", involved(w), "48/45/0.95/0.5/1")
	w.finalChecks()
end)

scenario("lowsun: sun shadows, the tiers and a Lab saving on shadowMode", function()
	local w = player({ tooltips = true })
	local ns = w.ns
	local P, Panel = ns.Profiles, ns.Panel
	w.login()
	local db = ns.db
	H.run(w, "lowsun on")
	eq("default", P.SunShadows() .. "/" .. tostring(db.lowSunShadows), "off/nil")
	at(w, 17, 30)
	eq("light tier, off until the player asks", w.get(SHADOW) .. "/" .. w.count(SHADOW), "0/0")
	H.run(w, "lowsun shadows basic")
	eq("light tier, basic", w.get(SHADOW) .. "/" .. tostring(db.lowSunShadows), "1/basic")
	local undo = undoCount(w)
	H.run(w, "lowsun shadows full")
	eq("full", w.get(SHADOW) .. "/" .. db.lowSunShadows, "2/full")
	eq("full: one undo step", undoCount(w), undo + 1)
	H.run(w, "lowsun shadows off")
	eq("off: shadowMode as the tier has it, stored as the default", w.get(SHADOW) .. "/" .. tostring(db.lowSunShadows), "0/nil")
	check("off: the image stays", look(w) == lookOf(P, "lowsun") and w.get(BLOOM) == "0.5")
	H.run(w, "undo")
	eq("undo: full again", w.get(SHADOW) .. "/" .. db.lowSunShadows, "2/full")
	H.run(w, "lowsun shadows basic")
	eq("basic again", w.get(SHADOW) .. "/" .. tostring(db.lowSunShadows), "1/basic")
	H.run(w, "lowsun shadows ultra")
	check("an unknown value: usage", w.logHas("Use /evf lowsun (toggles)"))
	eq("shadow quality is never written by it", w.count("graphicsShadowQuality"), 0)
	at(w, 20, 0)
	eq("outside: shadowMode as the tier has it", w.get(SHADOW), "0")
	H.run(w, "lowsun shadows full")
	eq("changed outside a window: stored, not written", db.lowSunShadows .. "/" .. w.get(SHADOW), "full/0")
	H.run(w, "lowsun shadows basic")

	H.run(w, "tier medium")
	local own = w.get(SHADOW)
	check("medium draws its own shadows", tonumber(own) >= 1, own)
	eq("medium: nothing to add", (P.SunShadowStatus("balanced")), "own")
	w.resetWrites()
	at(w, 17, 30)
	eq("medium inside a window: image and bloom, shadowMode untouched", involved(w) .. " " .. w.count(SHADOW),
		"48/45/0.95/0.5/" .. tonumber(own) .. " 0")
	Panel.Show("image")
	Panel.SelectImageSub("lowsun")
	local ui = Panel.Ui("image")
	check("medium: the panel says there is nothing to add", tostring(ui.sunHint.__text):find("already draws these shadows", 1, true),
		ui.sunHint.__text)
	check("medium: no gold hint", not tostring(ui.sunHint.__text):find(ns.W.HEX_GOLD, 1, true))

	P.SetOverrides({ [SHADOW] = 0 }, { SHADOW })
	w.advance(3)
	eq("a Lab saving set inside a window: the sun shadows win", w.get(SHADOW) .. "/" .. tostring(db.overrides[SHADOW]), "1/0")
	eq("the saving remembers the tier's value underneath", db.overrideBase[SHADOW], own)
	local status, wanted, base, saving = P.SunShadowStatus("balanced")
	eq("status", status .. "/" .. wanted .. "/" .. base .. "/" .. tostring(saving), "rules/1/0/true")
	Panel.Refresh()
	check("gold hint: low sun wins over the Lab", tostring(ui.sunHint.__text):find(ns.W.HEX_GOLD
		.. "The Lab has a saving on shadowMode (0). While low sun is in force the sun shadows win", 1, true), ui.sunHint.__text)
	for _, id in ipairs({ "sharp", "balanced" }) do
		H.run(w, id)
		eq(id .. ": still the sun shadows over the saving", w.get(SHADOW), "1")
	end
	local _, skipped = ns.Lab.Plan()
	for _, entry in ipairs(skipped) do
		if entry.cvar == SHADOW then
			eq("the Lab: already saved", entry.reasonKey, "LAB_SKIP_ALREADY")
		end
	end
	H.run(w, "lowsun shadows off")
	eq("sun shadows off: the saving rules", w.get(SHADOW), "0")
	H.run(w, "lowsun shadows full")
	eq("full over the saving", w.get(SHADOW), "2")
	at(w, 20, 0)
	eq("outside the window the saving rules again", w.get(SHADOW) .. "/" .. tostring(db.overrides[SHADOW]), "0/0")
	at(w, 5, 0)
	eq("next window: the sun shadows again", w.get(SHADOW), "2")
	P.ClearOverrides()
	w.advance(3)
	eq("saving removed inside a window: the tier's own shadows", w.get(SHADOW) .. "/" .. (P.SunShadowStatus("balanced")),
		own .. "/own")
	at(w, 9, 0)
	eq("outside: the tier's own shadows", w.get(SHADOW), own)

	H.run(w, "tier light")
	eq("light again: flat shadows", w.get(SHADOW), "0")
	at(w, 17, 30)
	eq("light inside a window: basic would be 1, full is 2", w.get(SHADOW), "2")
	P.SetOverrides({ [SHADOW] = 0 }, { SHADOW })
	w.advance(3)
	eq("a saving set while low sun holds shadowMode: its base is the tier's value, not the sun's", db.overrideBase[SHADOW], "0")
	P.ClearOverrides()
	w.advance(3)
	at(w, 21, 0)
	eq("saving removed and window closed: flat shadows", w.get(SHADOW), "0")

	local w2 = player({ missing = { SHADOW } })
	w2.login()
	H.run(w2, "lowsun on")
	w2.ns.db.lowSunShadows = "basic"
	at(w2, 17, 30)
	eq("a client without shadowMode: the image and the bloom", look(w2) .. " " .. w2.get(BLOOM), lookOf(w2.ns.Profiles, "lowsun") .. " 0.5")
	eq("a client without shadowMode: status", (w2.ns.Profiles.SunShadowStatus("balanced")), "missing")
	w2.finalChecks()
	w.finalChecks()
end)

scenario("lowsun: Try now, then go back, keep, or no answer", function()
	local w = player({ tooltips = true })
	local ns = w.ns
	local P, Panel = ns.Profiles, ns.Panel
	w.login()
	local db = ns.db
	Panel.Show("image")
	Panel.SelectImageSub("lowsun")
	local ui = Panel.Ui("image")
	local before = everyCvar(w)
	local undo = undoCount(w)
	check("before: Try now usable, no keep bar", ui.sunTry:IsEnabled() and not ui.sunKeep:IsShown() and not ui.sunRevert:IsShown())

	w.click(ui.sunTry)
	eq("try at noon with the mode off: the whole mode at once", involved(w), "48/45/0.95/0.5/0")
	eq("try: period and kind", P.Period() .. "/" .. tostring(P.TrialKind()) .. "/" .. tostring(db.lowSunAuto), "lowsun/lowsun/nil")
	check("try: the button waits for the answer", not ui.sunTry:IsEnabled())
	check("try: keep bar on the Low sun page", ui.sunKeep:IsShown() and ui.sunRevert:IsShown()
		and tostring(ui.sunKeepText.__text):find("Keep automatic low sun? (15)", 1, true), ui.sunKeepText.__text)
	check("try: says how to keep it", w.logHas("Low sun on trial for 15 s"))
	w.advance(3)
	check("try: the count goes down", tostring(ui.sunKeepText.__text):find("(12)", 1, true), ui.sunKeepText.__text)
	Panel.SelectImageSub("light")
	check("try: keep bar on the Light page too", ui.keep:IsShown() and tostring(ui.keepText.__text):find("Keep automatic low sun?", 1, true),
		ui.keepText.__text)
	check("try: the Low sun look is marked", ui.looks.buttons[5].selected)
	w.click(ui.revert)
	w.advance(2)
	check("go back: every CVar as before", World.deepequal(everyCvar(w), before))
	eq("go back: mode off, no trial, no undo step", tostring(db.lowSunAuto) .. "/" .. tostring(P.TrialActive()) .. "/" .. undoCount(w),
		"nil/false/" .. undo)
	eq("go back: nothing of it stored", lowSunKeys(db), "")
	check("go back: says so", w.logHas("Low sun discarded: everything is back as it was."))
	eq("go back: period", P.Period() .. "/" .. tostring(db.appliedPeriod), "day/day")

	H.run(w, "lowsun try")
	w.advance(2)
	H.run(w, "look vivid")
	P.SetLive("bloom", 0.2)
	H.run(w, "lowsun shadows full")
	w.advance(3)
	eq("adjusted during the trial", involved(w), "50/65/1/0.2/2")
	check("adjusting restarts the countdown", P.TrialActive() and select(2, P.TrialInfo()) >= 8, select(2, P.TrialInfo()))
	eq("adjusting during the trial leaves no undo step", undoCount(w), undo)
	w.advance(20)
	check("no answer: every CVar as before", World.deepequal(everyCvar(w), before))
	eq("no answer: what was adjusted is dropped", lowSunKeys(db) .. "/" .. db.lookDay, "/custom")
	check("no answer: says so", w.logHas("Low sun not confirmed: everything is back as it was."))

	H.run(w, "lowsun try")
	P.SetPicture("Contrast", 40)
	w.advance(3)
	eq("a slider during the trial edits the low-sun look", db.customLowSun.Contrast .. "/" .. db.customDay.Contrast, "40/58")
	H.run(w, "lowsun keep")
	eq("keep at noon: the mode is on and the normal image is back at once", tostring(db.lowSunAuto) .. " " .. involved(w),
		"true " .. "47/58/1.1/1/0")
	eq("keep: one undo step", undoCount(w), undo + 1)
	eq("keep: what was adjusted stays for low sun", db.lookLowSun .. "/" .. db.customLowSun.Contrast, "custom/40")
	check("keep: the check every minute runs", ns.Auto.NightStatus().watching)
	at(w, 17, 30)
	eq("the next window uses what was kept", involved(w), "48/40/0.95/0.5/0")
	H.run(w, "lowsun try")
	check("try inside a window: already in force", w.logHas("Low sun is already in force") and not P.TrialActive())
	at(w, 12, 0)
	H.run(w, "undo")
	w.advance(3)
	eq("undo keeping it: off again", tostring(db.lowSunAuto) .. " " .. involved(w), "nil 47/58/1.1/1/0")

	H.run(w, "lowsun keep")
	check("keep with no trial", w.logHas("Low sun is not on trial"))
	w.enterCombat()
	H.run(w, "lowsun try")
	check("try in combat: refused", w.logHas("You are in combat: try low sun when it ends.") and not P.TrialActive())
	w.leaveCombat()
	enterInstance(w)
	H.run(w, "lowsun try")
	check("try in an instance: refused", w.logHas("Low sun is for the open air only") and not P.TrialActive())
	leaveInstance(w)
	P.TryLook("vivid")
	w.advance(2)
	H.run(w, "lowsun try")
	eq("try with a look on trial: the look is dropped, low sun on trial", tostring(P.TrialKind()) .. "/" .. db.lookDay .. " "
		.. involved(w), "lowsun/custom 48/45/0.95/0.5/0")
	w.click(ui.undo)
	w.advance(2)
	eq("Undo during the trial goes back", tostring(P.TrialActive()) .. " " .. involved(w), "false 47/58/1.1/1/0")
	H.run(w, "restore")
	H.run(w, "lowsun try")
	check("try while paused: refused", w.logHas("Evenframe is paused: choose a profile first") and not P.TrialActive())
	H.run(w, "balanced")

	local normal, contrast = involved(w), db.customDay.Contrast
	H.run(w, "lowsun try")
	w.advance(5)
	check("on trial before the reload", involved(w) ~= normal and P.TrialKind() == "lowsun")
	local w2 = H.Reload(w, { dayTime = "ok", clock = true })
	clock(w2, 12)
	w2.login()
	eq("a reload in the middle of the trial: the normal image, mode off", tostring(w2.ns.db.lowSunAuto) .. " " .. involved(w2),
		"nil " .. normal)
	eq("reload: the Custom look is not the low-sun one", w2.ns.db.customDay.Contrast, contrast)
	w2.finalChecks()
	w.finalChecks()
end)

scenario("lowsun: logging out or crashing inside a window never makes its values the normal ones", function()
	local w = player()
	local ns = w.ns
	w.login()
	H.run(w, "lowsun on")
	w.ns.db.lowSunShadows = "basic"
	local cleanExit = World.deepcopy(ns.db)
	at(w, 18, 0)
	eq("inside the window", involved(w), "48/45/0.95/0.5/1")

	local again = H.Reload(w, { dayTime = "ok", clock = true })
	clock(again, 18, 30)
	again.login()
	eq("reload inside the window: low sun, nothing rewritten", involved(again) .. " " .. involvedWrites(again), "48/45/0.95/0.5/1 0")
	eq("reload: the Custom look is still the player's own", again.ns.db.customDay.Brightness .. "/" .. again.ns.db.customDay.Contrast
		.. "/" .. again.ns.db.customDay.Gamma, "47/58/1.1")
	at(again, 20, 0)
	eq("and it leaves the window as usual", involved(again), "47/58/1.1/1/0")

	local later = H.Reload(w, { dayTime = "ok", clock = true })
	clock(later, 23, 0)
	later.login()
	eq("logout inside, login outside: the normal values are written back", involved(later), "47/58/1.1/1/0")
	eq("login outside: the Custom look is the player's own", later.ns.db.customDay.Brightness .. "/" .. later.ns.db.customDay.Contrast
		.. "/" .. later.ns.db.customDay.Gamma, "47/58/1.1")
	eq("login outside: period", tostring(later.ns.db.appliedPeriod), "day")
	eq("login outside: no undo step", #later.ns.db.undo, #w.ns.db.undo)
	later.finalChecks()

	local crashed = World.New({ dayTime = "ok", clock = true, inherit = w, zone = w.zone, db = function()
		return World.deepcopy(cleanExit)
	end })
	crashed.backup0 = World.deepcopy(cleanExit.backup)
	clock(crashed, 23, 0)
	eq("crash: the game kept the low-sun values", involved(crashed), "48/45/0.95/0.5/1")
	eq("crash: the saved data is from before the window", tostring(cleanExit.appliedPeriod or "day"), "day")
	crashed.login()
	eq("crash inside, login outside: the normal values are written back", involved(crashed), "47/58/1.1/1/0")
	eq("crash: the Custom look is the player's own", crashed.ns.db.customDay.Brightness .. "/" .. crashed.ns.db.customDay.Contrast
		.. "/" .. crashed.ns.db.customDay.Gamma, "47/58/1.1")
	eq("crash: the bloom preference stays untouched", tostring(crashed.ns.db.bloom), "nil")
	crashed.finalChecks()

	local inside = World.New({ dayTime = "ok", clock = true, inherit = w, zone = w.zone, db = function()
		return World.deepcopy(cleanExit)
	end })
	inside.backup0 = World.deepcopy(cleanExit.backup)
	clock(inside, 18, 30)
	inside.login()
	eq("crash inside, login inside: low sun, and it is not adopted as the player's", involved(inside) .. " "
		.. inside.ns.db.customDay.Contrast, "48/45/0.95/0.5/1 58")
	at(inside, 20, 0)
	eq("and then out", involved(inside), "47/58/1.1/1/0")
	inside.finalChecks()

	local fresh = H.Installed({ manual = OWN, dayTime = "ok", clock = true })
	clock(fresh, 12)
	local backup = fresh.ns.db.backup
	for _, name in ipairs(INVOLVED) do
		check("a new backup holds " .. name, backup[name] ~= nil)
	end
	local original = {}
	for _, name in ipairs(INVOLVED) do
		original[name] = backup[name]
	end
	H.run(fresh, "lowsun on")
	fresh.ns.db.lowSunShadows = "basic"
	at(fresh, 18, 0)
	eq("new install inside the window", involved(fresh), "48/45/0.95/0.5/1")
	H.run(fresh, "restore")
	for _, name in ipairs(INVOLVED) do
		eq("restore inside a window puts " .. name .. " back", fresh.get(name), original[name])
	end
	H.run(fresh, "undo")
	eq("undo the restore inside the window: low sun again", involved(fresh), "48/45/0.95/0.5/1")
	fresh.finalChecks()
	w.finalChecks()
end)

scenario("lowsun: saved setups and undo steps never hold the low-sun image", function()
	local w = player()
	local ns = w.ns
	local P, State = ns.Profiles, ns.State
	w.login()
	local db = ns.db
	H.run(w, "lowsun on")
	w.ns.db.lowSunShadows = "basic"
	at(w, 18, 0)
	H.run(w, "save at dusk")
	local saved = db.snapshots[1]
	eq("saved inside a window: the normal image", ("%s/%s/%s"):format(tostring(tonumber(saved.cvars.Brightness)),
		tostring(tonumber(saved.cvars.Contrast)), tostring(tonumber(saved.cvars.Gamma))), OWN_LOOK)
	eq("saved inside a window: the normal bloom and shadowMode", tostring(tonumber(saved.cvars[BLOOM])) .. "/"
		.. tostring(tonumber(saved.cvars[SHADOW])), "1/0")
	eq("saved inside a window: the period is never low sun", saved.state.image.period, "day")
	eq("saved: the low-sun settings travel with it", tostring(saved.state.image.lowSun and saved.state.image.lowSun.auto), "true")
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("applied inside the window: low sun stays on top", involved(w), "48/45/0.95/0.5/1")
	at(w, 21, 0)
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("applied outside: the normal image", involved(w), "47/58/1.1/1/0")

	at(w, 18, 0)
	H.run(w, "performance")
	H.run(w, "undo")
	eq("undo a profile inside the window: low sun stays", db.active .. " " .. involved(w), "balanced 48/45/0.95/0.5/1")
	for _, step in ipairs(db.undo) do
		check("no undo step holds the low-sun look", not (tonumber(step.cvars.Brightness) == 48 and tonumber(step.cvars.Contrast) == 45),
			step.label)
	end
	H.run(w, "lowsun off")
	at(w, 12, 0)
	State.ApplySnapshot(saved.id)
	w.advance(3)
	eq("a setup saved with the mode on switches it on again", tostring(db.lowSunAuto) .. " " .. involved(w), "true 47/58/1.1/1/0")
	w.finalChecks()
end)

scenario("lowsun: saved data from 2.0.0 and broken values", function()
	local w = player()
	w.login()
	eq("2.0.0 data: nothing added", lowSunKeys(w.ns.db), "")
	w.finalChecks()

	local broken = player({ mutate = function(saved)
		saved.lowSunAuto = "yes"
		saved.lookLowSun = "sunset"
		saved.customLowSun = { Brightness = "a lot" }
		saved.lowSunBloom = 7
		saved.lowSunShadows = "ultra"
		saved.lowSunWindows = { dawn = { from = -5, to = 90000 }, dusk = "evening", noon = { from = 1, to = 2 } }
		saved.appliedPeriod = "lowsun"
	end })
	broken.login()
	eq("broken values are dropped", lowSunKeys(broken.ns.db), "")
	eq("broken: windows are the defaults", broken.ns.Profiles.SunWindowsText(), "dawn 05:00-08:00, dusk 17:00-20:00")
	eq("low sun marked as on screen with the mode off: settled at login", tostring(broken.ns.db.appliedPeriod) .. "/"
		.. tostring(broken.ns.Profiles.LowSunInForce()), "day/false")
	at(broken, 18, 0)
	eq("broken: the mode is off", look(broken), OWN_LOOK)
	H.run(broken, "sharp")
	eq("broken: profiles write nothing of low sun", broken.get(BLOOM) .. "/" .. broken.count(BLOOM) .. "/" .. broken.get(SHADOW),
		"1/0/0")
	broken.finalChecks()
end)

for _, language in ipairs({ "en", "es" }) do
	scenario("lowsun: the commands and the panel in " .. language, function()
		local w = player({ tooltips = true })
		local ns = w.ns
		local P, Panel = ns.Profiles, ns.Panel
		w.login()
		local db = ns.db
		H.run(w, "lang " .. language)
		local spanish = language == "es"
		local T = ns.Locales[spanish and "esES" or "enUS"]
		local command = typedAlias(ns, "commands", "lowsun")
		local function word(target)
			return typedAlias(ns, "words", target)
		end
		H.run(w, command)
		eq("the translated command word works", db.lowSunAuto, true)
		check("switched on, in this language", w.logHas(T.LOWSUN_ON:format(P.SunWindowsText())))
		check("the period names are in this language", P.PeriodName("lowsun") == T.PERIOD_LOWSUN
			and P.SunWindowName("dusk") == T.LOWSUN_DUSK)
		H.run(w, ("lowsun %s %s"):format(word("shadows"), word("full")))
		eq("translated words for the shadows", db.lowSunShadows, "full")
		H.run(w, "lowsun shadows basic")
		eq("English words for the shadows", tostring(db.lowSunShadows), "basic")
		H.run(w, ("%s %s 18:00 21:00"):format(command, word("dusk")))
		eq("translated word for a window", db.lowSunWindows.dusk.from .. "-" .. db.lowSunWindows.dusk.to, "1080-1260")
		check("window set, in this language", w.logHas(T.LOWSUN_WINDOW_SET:format(T.LOWSUN_DUSK, "18:00", "21:00")))
		H.run(w, "lowsun dusk 17:00 20:00")
		H.run(w, "lowsun off")
		check("switched off, in this language", w.logHas(T.LOWSUN_OFF))
		H.run(w, command .. " " .. word("try"))
		eq("translated word for the trial", tostring(P.TrialKind()), "lowsun")
		H.run(w, command .. " " .. word("back"))
		eq("translated word for going back", tostring(P.TrialActive()) .. " " .. involved(w), "false 47/58/1.1/1/0")
		H.run(w, "lowsun try")
		H.run(w, "lowsun " .. word("keep"))
		eq("translated word for keeping", tostring(db.lowSunAuto), "true")
		H.run(w, command .. " " .. word("status"))
		check("status, in this language", w.logHas(T.CMD_LOWSUN_USAGE))
		H.run(w, "help")
		check("help lists the command", w.logHas(T.HELP_LOWSUN))

		Panel.Show("image")
		local ui = Panel.Ui("image")
		eq("Light page: the checkbox follows the mode", ui.lowSun:GetChecked(), true)
		w.click(ui.lowSun, false)
		eq("Light page: unchecking switches it off", tostring(db.lowSunAuto), "nil")
		w.click(ui.lowSun, true)
		eq("Light page: checking switches it on", db.lowSunAuto, true)
		Panel.SelectImageSub("lowsun")
		eq("third selector button, in this language", ui.subChoice.buttons[3].value .. "/" .. tostring(ui.subChoice.buttons[3].label.__text),
			"lowsun/" .. T.IMG_SUB_LOWSUN)
		eq("Low sun page: its checkbox", ui.sun:GetChecked(), true)
		check("Low sun page: where it stands", tostring(ui.sunStatus.__text):find(T.LOWSUN_ON_NOW:format(P.SunNowText()), 1, true),
			ui.sunStatus.__text)
		eq("four window sliders", #ui.windowSliders, 4)
		local byEdge = {}
		for _, holder in ipairs(ui.windowSliders) do
			byEdge[holder.window .. holder.edge] = holder
		end
		eq("the sliders show the windows", byEdge.dawnfrom.value.__text .. " " .. byEdge.dawnto.value.__text .. " "
			.. byEdge.duskfrom.value.__text .. " " .. byEdge.duskto.value.__text, "05:00 08:00 17:00 20:00")
		byEdge.duskfrom.slider:SetValue(16)
		byEdge.duskfrom.slider:SetValue(15.5)
		w.advance(2)
		eq("moving a slider stores the window", db.lowSunWindows.dusk.from .. "-" .. db.lowSunWindows.dusk.to, "930-1200")
		eq("one undo step for the whole movement", db.undo[#db.undo].label .. "/"
			.. tostring(db.undo[#db.undo - 1].label ~= T.UNDO_SUN_WINDOW), T.UNDO_SUN_WINDOW .. "/true")
		clock(w, 15, 45)
		byEdge.duskto.slider:SetValue(19)
		w.advance(2)
		eq("a window moved over the present hour applies at once", P.Period() .. " " .. involved(w), "lowsun 48/45/0.95/0.5/1")
		check("Low sun page: in force, in gold", tostring(ui.sunStatus.__text):find(ns.W.HEX_GOLD, 1, true), ui.sunStatus.__text)
		byEdge.duskfrom.slider:SetValue(17)
		w.advance(2)
		eq("and moved away from it, the normal image is back", P.Period() .. " " .. involved(w), "day 47/58/1.1/1/0")

		eq("three choices for the shadows", #ui.sunShadows.buttons .. ui.sunShadows.buttons[1].value .. ui.sunShadows.buttons[2].value
			.. ui.sunShadows.buttons[3].value, "3offbasicfull")
		check("basic is marked", ui.sunShadows.buttons[2].selected)
		check("the hint tells the cost", tostring(ui.sunHint.__text):find(T.SUN_SHADOWS_COST, 1, true), ui.sunHint.__text)
		w.click(ui.sunShadows.buttons[3])
		eq("click on Full", db.lowSunShadows, "full")
		w.click(ui.sunShadows.buttons[1])
		check("Off: the hint says image only", tostring(ui.sunHint.__text):find(T.SUN_SHADOWS_OFF_NOTE, 1, true), ui.sunHint.__text)
		w.click(ui.sunShadows.buttons[2])
		check("the note names the low-sun image", tostring(ui.noteSun.__text):find(T.SUN_NOTE:format(P.LookName(P.Style("lowsun")),
			P.LookText(P.LookValues("lowsun")), "0.5"), 1, true), ui.noteSun.__text)

		clock(w, 18, 0)
		w.advance(MINUTE_CHECK)
		Panel.SelectImageSub("light")
		Panel.Refresh()
		check("Light page inside a window: the status names the period", tostring(ui.status.__text):find(T.PERIOD_LOWSUN, 1, true),
			ui.status.__text)
		check("Light page inside a window: the note says what the sliders edit", tostring(ui.noteLight.__text):find(
			T.IMG_LOWSUN_NOTE:format(P.LookName(P.Style("day"))), 1, true), ui.noteLight.__text)
		check("Light page inside a window: the Low sun look is marked", ui.looks.buttons[5].selected)
		local sliders = {}
		for _, holder in ipairs(ui.sliders) do
			sliders[holder.cvar or holder.live] = holder
		end
		sliders.bloom.slider:SetValue(0.3)
		sliders.Contrast.slider:SetValue(42)
		w.advance(2)
		eq("Light sliders inside a window edit low sun", db.lowSunBloom .. "/" .. db.customLowSun.Contrast .. "/" .. tostring(db.bloom)
			.. "/" .. db.customDay.Contrast, "0.3/42/nil/58")
		clock(w, 21, 0)
		w.advance(MINUTE_CHECK)
		eq("and the normal image is untouched by them", involved(w), "47/58/1.1/1/0")
		check("tooltips render", w.hoverAll() > 60)
		w.finalChecks()
	end)
end
