-- The CVar layer: what counts as the same value, what may be written, and what a write reports.

local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

scenario("cvar: comparing values", function()
	local w = World.New({})
	local Cvar = w.ns.Cvar
	local function same(a, b, text)
		check(("equal: %s (%s, %s)"):format(text, tostring(a), tostring(b)), Cvar.Equal(a, b) and Cvar.Equal(b, a))
	end
	local function different(a, b, text)
		check(("different: %s (%s, %s)"):format(text, tostring(a), tostring(b)), not Cvar.Equal(a, b) and not Cvar.Equal(b, a))
	end
	-- Numbers the client gives back with other digits than it was given.
	same("0.9", "0.89999997615814", "float formatting noise")
	same(0.9, "0.89999997615814", "number against noisy text")
	same("0.4", "0.40000000596046", "float formatting noise, 0.4")
	same("1.25", "1.250000", "trailing zeros")
	same("0.61", 0.61, "text against number")
	same("2.6", "2.5999999046326", "float formatting noise, 2.6")
	-- Whole numbers.
	same("1", "1.0", "1 and 1.0")
	same("1", "1.000000", "1 and 1.000000")
	same(1, "1", "number 1 and text 1")
	same("0", "-0", "zero and minus zero")
	same("144", 144, "a frame cap")
	same("2048", "2048.0", "a large whole number")
	different("1", "2", "neighbouring whole numbers")
	different("0", "1", "off and on")
	different(3, "4", "neighbouring quality levels")
	-- Just around the tolerance.
	eq("tolerance", Cvar.TOLERANCE, 0.0001)
	same("0.5", "0.50009", "just under the tolerance")
	same("0.5", "0.49991", "just under the tolerance, below")
	different("0.5", "0.50011", "just above the tolerance")
	different("0.5", "0.49989", "just above the tolerance, below")
	different("0.5", "0.5002", "twice the tolerance")
	different("0.61", "0.62", "one step of render scale")
	different("1.2", "1.25", "one step of gamma")
	-- Text.
	same("d3d12", "d3d12", "the same text")
	different("d3d12", "metal", "different text")
	different("High", "high", "text is compared exactly")
	different("1", "one", "a number against a word")
	different("", "0", "empty text is not zero")
	different("", "1", "empty text is not one")
	same("", "", "empty against empty")
	-- Missing values.
	check("nil equals nil", Cvar.Equal(nil, nil))
	different(nil, "0", "missing against zero")
	different(nil, "", "missing against empty")
	different(nil, 0, "missing against the number zero")
	different(nil, false, "missing against false")
	-- Booleans are compared as text.
	same(true, "true", "true as text")
	different(true, "1", "true is not 1")
	-- The text every write uses.
	eq("text of 1", Cvar.Text(1), "1")
	eq("text of 0.9", Cvar.Text(0.9), "0.9")
	eq("text of 0.61", Cvar.Text(0.61), "0.61")
	eq("text of 1.25", Cvar.Text(1.25), "1.25")
	eq("text of 0.3333", Cvar.Text(1 / 3), "0.333")
	eq("text of 2.0", Cvar.Text(2.0), "2")
	eq("text of 48", Cvar.Text(48), "48")
	eq("text of text", Cvar.Text("0.40"), "0.40")
	eq("text of 0.999999", Cvar.Text(0.9996), "1")
	w.login()
	w.finalChecks()
end)

scenario("cvar: what a write reports", function()
	local w = World.New({
		locked = { "shadowSoft" }, missing = { "volumeFog" },
		cvars = { Gamma = "0.89999997615814", RenderScale = "1" },
		extra = { gxApi = { "auto" }, RenderFormat = { "0" }, ClientSettings_Test = { "0" } },
		vsync = "0",
		supports = function(name, value)
			return not (name == "graphicsShadowQuality" and tonumber(value) >= 4)
		end,
		clamp = function(name, value)
			if name == "graphicsViewDistance" and tonumber(value) > 6 then
				return "6"
			end
			return nil
		end,
	})
	local ns = w.ns
	local Cvar = ns.Cvar
	w.login()
	w.resetWrites()

	eq("same value: kept", Cvar.Write("RenderScale", 1), "kept")
	eq("same value with float noise: kept", Cvar.Write("Gamma", 0.9), "kept")
	eq("nothing written so far", w.totalWrites(), 0)
	eq("a new value: written", Cvar.Write("RenderScale", 0.75), "written")
	eq("the value arrived", w.get("RenderScale"), "0.75")
	eq("one write", w.count("RenderScale"), 1)
	eq("again: kept", Cvar.Write("RenderScale", "0.750"), "kept")
	eq("still one write", w.count("RenderScale"), 1)

	eq("a CVar the client lacks: missing", Cvar.Write("volumeFog", 0), "missing")
	eq("a locked CVar: readonly", Cvar.Write("shadowSoft", 0), "readonly")
	eq("the locked CVar keeps its value", w.get("shadowSoft"), "1")
	eq("vsync: refused", Cvar.Write("vsync", 1), "refused")
	eq("vsync untouched", w.get("vsync"), "0")
	eq("the image format: refused", Cvar.Write("RenderFormat", 1), "refused")
	eq("the graphics API: refused", Cvar.Write("gxApi", "metal"), "refused")
	eq("a ClientSettings_ CVar: refused", Cvar.Write("ClientSettings_Test", 1), "refused")
	eq("a value the game does not support: unsupported", Cvar.Write("graphicsShadowQuality", 4), "unsupported")
	eq("and it is not written", w.count("graphicsShadowQuality"), 0)
	eq("a value the game clamps: clamped", Cvar.Write("graphicsViewDistance", 9), "clamped")
	eq("the clamped value is what the game kept", w.get("graphicsViewDistance"), "6")
	eq("bad arguments: failed", Cvar.Write("RenderScale", nil), "failed")
	eq("bad name: failed", Cvar.Write(nil, 1), "failed")

	-- Renderer options: only with the explicit switch, and only those four.
	eq("a renderer option without the switch: refused", Cvar.Write("GxCompatOptionalGpuFeatures", 0), "refused")
	eq("a renderer option with the switch: written", Cvar.Write("GxCompatOptionalGpuFeatures", 0, true), "written")
	eq("the graphics API even with the switch: refused", Cvar.Write("gxApi", "metal", true), "refused")

	-- What /ef diag can list afterwards.
	check("diag: missing", ns.diag.missing.volumeFog ~= nil)
	check("diag: readonly", ns.diag.readonly.shadowSoft ~= nil)
	check("diag: refused", ns.diag.refused.vsync ~= nil and ns.diag.refused.gxApi ~= nil)
	eq("diag: unsupported", ns.diag.unsupported.graphicsShadowQuality, "4")
	eq("diag: clamped", ns.diag.clamped.graphicsViewDistance, "6")

	check("exists", Cvar.Has("RenderScale") and not Cvar.Has("volumeFog") and not Cvar.Has("noSuchCVar"))
	check("locked", Cvar.Locked("shadowSoft") and not Cvar.Locked("RenderScale") and not Cvar.Locked("volumeFog"))
	check("writable", Cvar.Writable("RenderScale") and not Cvar.Writable("shadowSoft") and not Cvar.Writable("volumeFog"))
	w.finalChecks()
end)

scenario("cvar: the never-write list", function()
	local w = World.New({})
	local Cvar = w.ns.Cvar
	for _, name in ipairs({ "vsync", "gxMaximize", "NotchedDisplayMode", "gxMaxFrameLatency", "RenderFormat",
		"RAIDRenderFormat", "linear", "giQuality", "RAIDgiQuality", "HDROutput", "ClientSettings_Anything",
		"graphicsLightMode", "RAIDgraphicsLightMode", "gxDebug", "gxDebugLayer", "gxApi", "gxWindow", "gxMonitor",
		"graphicsQuality", "RAIDgraphicsQuality", "LowLatencyMode", "MSAAQuality" }) do
		check("never written: " .. name, Cvar.Forbidden(name))
		check("never written, even with the renderer switch: " .. name, Cvar.Forbidden(name, true))
		check("never written, in lower case: " .. name, Cvar.Forbidden(name:lower()))
	end
	for _, name in ipairs({ "GxCompatOptionalGpuFeatures", "GxCompatWorkSubmitOptimizations",
		"GxCompatAsyncShaderCompilation", "GxCompatCommandListMultiThreading" }) do
		check("renderer option closed by default: " .. name, Cvar.Forbidden(name))
		check("renderer option open with the switch: " .. name, not Cvar.Forbidden(name, true))
	end
	-- Nothing the addon manages is on the list, and the list is never among the managed names.
	local P = w.ns.Profiles
	local experimental = {}
	for _, name in ipairs(P.EXPERIMENTAL) do
		experimental[name] = true
	end
	for _, name in ipairs(P.ManagedNames(true)) do
		check("managed and writable: " .. name, not Cvar.Forbidden(name, experimental[name]))
	end
	w.login()
	w.finalChecks()
end)

scenario("cvar: events and the combat queue", function()
	local w = World.New({ noDiel = true })
	local ns = w.ns
	local seen = {}
	check("a known event subscribes", ns.Listen("TEST_EVENT", function(a, b)
		seen[#seen + 1] = "first:" .. tostring(a) .. tostring(b)
	end) == true)
	ns.Listen("TEST_EVENT", function()
		seen[#seen + 1] = "second"
		-- A handler added while the event is delivered starts with the next one.
		if #seen == 2 then
			ns.Listen("TEST_EVENT", function()
				seen[#seen + 1] = "third"
			end)
		end
	end)
	w.fire("TEST_EVENT", 1, 2)
	eq("handlers run in subscription order", table.concat(seen, " "), "first:12 second")
	w.fire("TEST_EVENT", 3, 4)
	eq("a handler added during delivery waits for the next event", seen[#seen], "third")
	check("an event the client does not know: false, no error", ns.Listen("DIEL_CYCLE_CHANGED", function() end) == false)
	-- A handler that fails does not stop the others.
	local after = false
	ns.Listen("BROKEN_EVENT", function()
		error("boom")
	end)
	ns.Listen("BROKEN_EVENT", function()
		after = true
	end)
	w.login()
	w.fire("BROKEN_EVENT")
	check("a failing handler does not stop the next one", after)
	check("the failure is reported once", w.logHas("boom") or ns.db.lastError ~= nil)
	ns.db.lastError = nil

	-- Combat queue.
	local ran = {}
	eq("out of combat: runs now", ns.WhenSafe("a", function()
		ran[#ran + 1] = "a"
		return "done"
	end), "done")
	w.enterCombat()
	eq("in combat: queued", ns.WhenSafe("b", function()
		ran[#ran + 1] = "b1"
	end), "combat")
	ns.WhenSafe("c", function()
		ran[#ran + 1] = "c"
	end)
	ns.WhenSafe("b", function()
		ran[#ran + 1] = "b2"
	end)
	check("pending", ns.IsPending("b") and ns.IsPending("c"))
	eq("nothing runs in combat", table.concat(ran, " "), "a")
	w.leaveCombat()
	eq("after combat: the latest request per key, in order", table.concat(ran, " "), "a b2 c")
	check("queue empty", not ns.IsPending("b"))
end)
