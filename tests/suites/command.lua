local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

local NOTICE = "Another addon uses /ef, so Evenframe answers to"

local function takenBy(key, ...)
	local commands = { ... }
	return function()
		for index, command in ipairs(commands) do
			_G["SLASH_" .. key .. index] = command
		end
		SlashCmdList[key] = function() end
	end
end

scenario("command: /evf, /evenframe and a free /ef all run Evenframe", function()
	local w = World.New({})
	check("before login /ef is not claimed yet", w.command("/ef") == nil)
	w.login()
	w.ns.Setup.Skip()
	for _, command in ipairs({ "/evf", "/evenframe", "/ef" }) do
		local handler = w.command(command)
		check(command .. " is registered", type(handler) == "function")
		w.ns.Panel.Hide()
		handler("")
		check(command .. " opens the panel", w.ns.Panel.IsShown())
	end
	eq("nothing to warn about", w.logCount(NOTICE), 0)
	w.finalChecks()
end)

scenario("command: /ef of another addon is left alone", function()
	for name, take in pairs({
		["same text"] = takenBy("OTHERADDON", "/ef"),
		["capital letters"] = takenBy("OTHERADDON", "/EF"),
		["second command"] = takenBy("OTHERADDON", "/other", "/ef"),
		["already in the game's own table"] = function()
			hash_SlashCmdList = { ["/EF"] = function() end }
		end,
	}) do
		local w = World.New({})
		take()
		w.login()
		w.ns.Setup.Skip()
		check(name .. ": Evenframe does not register /ef", SlashCmdList.EVENFRAMESHARED == nil)
		check(name .. ": /evf answers", type(w.command("/evf")) == "function")
		eq(name .. ": said once", w.logCount(NOTICE), 1)
		w.command("/evf")("measure")
		check(name .. ": /evf measure measures", w.ns.Bench.IsRunning())
		w.ns.Bench.Stop("user")

		local again = H.Reload(w)
		take()
		again.login()
		eq(name .. ": not said again at the next login", again.logCount(NOTICE), 0)

		local free = H.Reload(again)
		free.login()
		check(name .. ": once it is free, /ef works", type(free.command("/ef")) == "function")
		eq(name .. ": and the warning is ready for the next time", tostring(free.ns.db.sharedCommandWarned), "nil")
	end
end)

scenario("command: an addon with a similar command does not count", function()
	local w = World.New({})
	takenBy("OTHERADDON", "/eft", "/e")()
	w.login()
	check("/ef is Evenframe's", type(w.command("/ef")) == "function")
	eq("nothing to warn about", w.logCount(NOTICE), 0)
end)
