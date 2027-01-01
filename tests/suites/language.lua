-- Language: English by default on every client, Spanish by choice, and the Spanish words
-- for commands. This is the one suite (with the locale one) that holds Spanish text.

local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

local function tabTexts(w)
	local _, tabs = w.ns.Panel.Debug()
	local texts = {}
	for index, tab in ipairs(tabs) do
		texts[index] = tab.button.label:GetText()
	end
	return table.concat(texts, " ")
end

local ENGLISH_TABS = "Profiles Image Saved Measure Lab Options"

scenario("language: English by default, whatever the language of the game", function()
	for _, client in ipairs({ "enUS", "enGB", "esES", "esMX", "deDE", "frFR", "koKR", "zhCN", "none" }) do
		local w = World.New({ tooltips = true })
		if client ~= "none" then
			GetLocale = function()
				return client
			end
		end
		w.login()
		local ns = w.ns
		eq(client .. ": language", ns.Language() .. "/" .. tostring(ns.db.lang), "en/en")
		check(client .. ": the first setup opens in English", ns.Setup.IsRunning())
		local _, setup = ns.Setup.Debug()
		check(client .. ": setup text is the English one", setup.body:GetText() ~= nil
			and not tostring(setup.body:GetText()):find("\195", 1, true), setup.body:GetText())
		ns.Setup.Skip()
		local from = #w.log + 1
		H.run(w, "help")
		check(client .. ": help in English", w.logHas("commands (also /evenframe)", from) and not w.logHas("comandos", from))
		ns.Panel.Show("options")
		eq(client .. ": tabs in English", tabTexts(w), ENGLISH_TABS)
		local ui = ns.Panel.Ui("options")
		check(client .. ": English selected in the panel", ui.language.buttons[1].selected and not ui.language.buttons[2].selected)
		w.finalChecks()
	end
end)

scenario("language: /ef lang", function()
	local w = H.Installed({})
	local ns = w.ns
	local db = ns.db
	local undo = H.undoCount(w)

	local from = #w.log + 1
	H.run(w, "lang")
	check("no argument: says the language and the choices", w.logHas("Language: English. Choose: /ef lang en | es", from))
	from = #w.log + 1
	H.run(w, "lang klingon")
	check("unknown language: the same usage line", w.logHas("Language: English. Choose: /ef lang en | es", from))
	eq("and nothing changed", ns.Language() .. "/" .. db.lang, "en/en")
	from = #w.log + 1
	H.run(w, "lang en")
	check("already English", w.logHas("The language is already English.", from))

	from = #w.log + 1
	H.run(w, "lang es")
	eq("Spanish", ns.Language() .. "/" .. db.lang, "es/es")
	check("the confirmation is already in Spanish", w.logHas("Idioma: |cffffd200Español|r. Los mensajes del chat cambian ya", from))
	eq("a language change writes no setting and adds no undo step", w.totalWrites() .. "/" .. H.undoCount(w), "0/" .. undo)
	from = #w.log + 1
	H.run(w, "help")
	check("chat messages in Spanish from now on", w.logHas("comandos (también /evenframe)", from)
		and not w.logHas("commands (also", from))
	from = #w.log + 1
	H.run(w, "lang es")
	check("already Spanish, said in Spanish", w.logHas("El idioma ya es Español.", from))
	from = #w.log + 1
	H.run(w, "lang")
	check("usage in Spanish", w.logHas("Idioma: Español. Elegir: /ef lang en | es", from))
	from = #w.log + 1
	H.run(w, "nothing-like-this")
	check("unknown command, in Spanish", w.logHas('No conozco "nothing-like-this"', from))

	-- Every way of naming a language.
	for _, case in ipairs({ { "en", "en" }, { "es", "es" }, { "EN", "en" }, { "spanish", "es" }, { "English", "en" },
		{ "español", "es" }, { "ingles", "en" }, { "espanol", "es" }, { "inglés", "en" }, { "castellano", "es" },
		{ "  en  ", "en" } }) do
		H.run(w, "lang " .. case[1])
		eq("lang " .. case[1], ns.Language(), case[2])
	end
	H.run(w, "idioma es")
	eq("the Spanish word for the command", ns.Language(), "es")
	H.run(w, "language en")
	eq("the long English word", ns.Language(), "en")
	eq("still nothing written", w.totalWrites() .. "/" .. H.undoCount(w), "0/" .. undo)
	w.finalChecks()
end)

scenario("language: kept between sessions, and the panel follows after a reload", function()
	local w = H.Installed({ tooltips = true })
	H.run(w, "lang es")
	w.ns.Panel.Show("options")
	eq("the open panel keeps the language it was built in", tabTexts(w), ENGLISH_TABS)
	local ui = w.ns.Panel.Ui("options")
	check("Spanish marked as chosen", ui.language.buttons[2].selected and not ui.language.buttons[1].selected)
	check("the note asks for a reload, in the new language",
		tostring(ui.languageNote:GetText()):find("Idioma cambiado: recarga la interfaz", 1, true) ~= nil, ui.languageNote:GetText())
	w.click(ui.reload)
	eq("the reload button reloads the interface", w.reloads, 1)

	local again = H.Reload(w, { tooltips = true })
	again.login()
	local ns = again.ns
	eq("next session: Spanish", ns.Language() .. "/" .. ns.db.lang, "es/es")
	eq("no setup window for someone who already answered", ns.Setup.IsRunning(), false)
	eq("no setting written by logging in with another language", again.totalWrites(), 0)
	ns.Panel.Show("options")
	eq("the whole panel in Spanish", tabTexts(again), "Perfiles Imagen Guardados Medición Laboratorio Opciones")
	ui = ns.Panel.Ui("options")
	check("the note is the plain one", tostring(ui.languageNote:GetText()):find("Los mensajes del chat cambian al momento", 1, true) ~= nil,
		ui.languageNote:GetText())
	eq("each language is listed under its own name", ui.language.buttons[1].label:GetText() .. " " .. ui.language.buttons[2].label:GetText(),
		"English Español")
	eq("choices by id", ui.language.buttons[1].value .. " " .. ui.language.buttons[2].value, "en es")
	-- Every page builds and refreshes in Spanish, tooltips included.
	for _, id in ipairs({ "profiles", "image", "saved", "measure", "lab", "options" }) do
		ns.Panel.Show(id)
		eq("tab by id in Spanish: " .. id, ns.Panel.CurrentTab(), id)
	end
	check("tooltips render in Spanish", again.hoverAll() > 40)
	local from = #again.log + 1
	H.run(again, "diag")
	check("the diagnosis names the language", again.logHas("Español", from))

	-- Back to English from the panel.
	ns.Panel.Show("options")
	from = #again.log + 1
	again.click(ui.language.buttons[1])
	eq("click on English", ns.Language() .. "/" .. ns.db.lang, "en/en")
	check("confirmation in English", again.logHas("Language: |cffffd200English|r. Chat messages change now", from))
	check("English marked, note in English", ui.language.buttons[1].selected
		and tostring(ui.languageNote:GetText()):find("Language changed: reload the interface", 1, true) ~= nil, ui.languageNote:GetText())
	from = #again.log + 1
	again.click(ui.language.buttons[1])
	check("clicking the chosen language only says so", again.logHas("The language is already English.", from))
	again.click(ui.language.buttons[2])
	again.click(ui.language.buttons[1])
	eq("going back and forth", ns.Language(), "en")
	eq("no setting written by any of this", again.totalWrites(), 0)
	again.finalChecks()

	local third = H.Reload(again, {})
	third.login()
	third.ns.Panel.Show("profiles")
	eq("and English again after the reload", third.ns.Language() .. ": " .. tabTexts(third), "en: " .. ENGLISH_TABS)
	third.finalChecks()
end)

scenario("language: a missing text falls back to English, a broken choice to the default", function()
	local w = H.Installed({})
	local ns = w.ns
	H.run(w, "lang es")
	local english, spanish = ns.Locales.enUS, ns.Locales.esES
	check("a translated text comes from Spanish", ns.L.HELP_HEADER == spanish.HELP_HEADER and spanish.HELP_HEADER ~= english.HELP_HEADER)
	local kept = spanish.HELP_HEADER
	spanish.HELP_HEADER = nil
	eq("a key missing in Spanish shows the English text", ns.L.HELP_HEADER, english.HELP_HEADER)
	eq("and that is not an error", #w.missingTexts, 0)
	local from = #w.log + 1
	H.run(w, "help")
	check("the rest stays in Spanish", w.logHas("commands (also /evenframe)", from) and w.logHas("idioma del addon", from))
	spanish.HELP_HEADER = kept

	eq("a key no language has shows its own name", ns.L.NO_SUCH_TEXT_ANYWHERE, "NO_SUCH_TEXT_ANYWHERE")
	eq("and the tests are told", table.concat(w.missingTexts, " "), "NO_SUCH_TEXT_ANYWHERE")
	w.missingTexts[1] = nil
	check("the text table cannot be written to", not pcall(function()
		ns.L.HELP_HEADER = "x"
	end))

	eq("an unknown code falls back to English", ns.SetLanguage("zz"), "en")
	eq("the default", ns.DEFAULT_LANGUAGE, "en")
	check("known codes", ns.IsLanguage("en") and ns.IsLanguage("es") and not ns.IsLanguage("EN") and not ns.IsLanguage(nil)
		and not ns.IsLanguage(""))
	local names = {}
	for index, language in ipairs(ns.Languages()) do
		names[index] = language.code .. "=" .. language.name
	end
	eq("the languages offered", table.concat(names, " "), "en=English es=Español")
	w.finalChecks()

	-- Saved data with a language that does not exist (hand-edited, or from a later version).
	for _, broken in ipairs({ "fr", "ES", "", 5, true }) do
		local saved = World.deepcopy(w.ns.db)
		saved.lang = broken
		local again = World.New({ db = function()
			return saved
		end, inherit = w })
		again.login()
		eq("saved language " .. tostring(broken) .. ": English", again.ns.Language() .. "/" .. tostring(again.ns.db.lang), "en/en")
		eq("nothing written", again.totalWrites(), 0)
	end
end)

local DECLARED = {
	profiles = "ciudad e eq equilibrado n nitido r rend rendimiento",
	tiers = "alto bajo ligero medio",
	looks = "neutro noche personal sol solbajo vivo",
	commands = "ayuda banda bandas comparar configurar deshacer dinamico estilo estilos guardar historial idioma imagen "
		.. "laboratorio medir memoria minimapa niebla nivel noche parar perfil restaurar tope",
	words = "activar apagar completa desactivar minima parar quitar si",
	languages = "castellano espanol español ingles",
}

scenario("language: the Spanish words work in both languages, and so do the English ones", function()
	for _, language in ipairs({ "en", "es" }) do
		local w = H.Installed({ popups = true })
		local ns = w.ns
		local P, db = ns.Profiles, ns.db
		H.run(w, "lang " .. language)
		local tag = language .. ": "

		for _, case in ipairs({ { "nitido", "sharp" }, { "n", "sharp" }, { "equilibrado", "balanced" }, { "e", "balanced" },
			{ "eq", "balanced" }, { "rendimiento", "performance" }, { "r", "performance" }, { "rend", "performance" },
			{ "ciudad", "city" }, { "NÍTIDO", "sharp" }, { "Nítido", "sharp" }, { "perfil equilibrado", "balanced" },
			{ "sharp", "sharp" }, { "s", "sharp" }, { "balanced", "balanced" }, { "b", "balanced" }, { "bal", "balanced" },
			{ "performance", "performance" }, { "p", "performance" }, { "perf", "performance" }, { "city", "city" },
			{ "c", "city" }, { "profile sharp", "sharp" }, { "perfil r", "performance" }, { "profile ciudad", "city" } }) do
			H.run(w, case[1])
			eq(tag .. "/ef " .. case[1], db.active, case[2])
		end
		H.run(w, "balanced")

		for _, case in ipairs({ { "nivel alto", "high" }, { "nivel medio", "medium" }, { "nivel ligero", "light" },
			{ "tier alto", "high" }, { "nivel bajo", "light" }, { "tier medium", "medium" }, { "nivel light", "light" } }) do
			H.run(w, case[1])
			eq(tag .. "/ef " .. case[1], P.Tier(), case[2])
		end
		H.run(w, "tier medium")
		H.run(w, "banda on")
		check(tag .. "banda on", P.RaidPreset())
		H.run(w, "bandas apagar")
		check(tag .. "bandas apagar", not P.RaidPreset())
		H.run(w, "raid activar")
		check(tag .. "raid activar", P.RaidPreset())
		H.run(w, "raid no")
		check(tag .. "raid no", not P.RaidPreset())
		H.run(w, "tier light")

		for _, case in ipairs({ { "niebla minima", "minimal" }, { "niebla completa", "full" }, { "fog mínima", "minimal" },
			{ "niebla full", "full" }, { "fog minimal", "minimal" }, { "fog completa", "full" } }) do
			H.run(w, case[1])
			eq(tag .. "/ef " .. case[1], P.Fog(), case[2])
		end

		for _, case in ipairs({ { "estilo vivo", "vivid" }, { "estilos neutro", "neutral" }, { "look noche", "night" },
			{ "estilo solbajo", "lowsun" }, { "estilo sol", "lowsun" }, { "look vivid", "vivid" }, { "looks neutral", "neutral" },
			{ "estilo night", "night" }, { "look lowsun", "lowsun" } }) do
			H.run(w, case[1])
			eq(tag .. "/ef " .. case[1], db.lookDay, case[2])
		end

		local undo = H.undoCount(w)
		H.run(w, "deshacer")
		eq(tag .. "deshacer", H.undoCount(w), undo - 1)
		H.run(w, "undo")
		eq(tag .. "undo", H.undoCount(w), undo - 2)
		local saved = #db.snapshots
		H.run(w, "guardar Prueba")
		H.run(w, "save Test")
		eq(tag .. "guardar / save", #db.snapshots, saved + 2)
		eq(tag .. "the name typed is kept as typed", db.snapshots[1].name .. " " .. db.snapshots[2].name, "Test Prueba")
		H.run(w, "tope 40")
		eq(tag .. "tope 40", w.get("maxFPS"), "40")
		H.run(w, "cap off")
		H.run(w, "dinamico")
		H.run(w, "dynamic")
		local hidden = db.minimap.hide and true or false
		H.run(w, "minimapa")
		eq(tag .. "minimapa", db.minimap.hide and true or false, not hidden)
		H.run(w, "minimap")

		-- The rest of the Spanish command words: each one is understood (what the command does
		-- belongs to the other suites).
		for _, word in ipairs({ "ayuda", "historial", "memoria", "imagen", "noche", "medir", "parar", "comparar", "parar",
			"laboratorio", "laboratorio parar", "configurar", "restaurar", "estilo", "nivel", "idioma" }) do
			local from = #w.log + 1
			H.run(w, word)
			local unknown = language == "en" and "I do not know" or "No conozco"
			check(tag .. "/ef " .. word .. " is understood", not w.logHas(unknown, from))
			if ns.Setup.IsRunning() then
				ns.Setup.Skip()
			end
			if w.popup then
				w.cancelPopup()
			end
			w.advance(3)
		end
		for _, case in ipairs({ { "raid si", true }, { "raid quitar", false }, { "raid activar", true },
			{ "raid desactivar", false }, { "raid on", true }, { "raid apagar", false } }) do
			H.run(w, "tier medium")
			H.run(w, case[1])
			eq(tag .. "/ef " .. case[1], P.RaidPreset(), case[2])
		end
		H.run(w, "estilo personal")
		eq(tag .. "/ef estilo personal", db.lookDay, "custom")
		-- Every Spanish word the locale declares is one of those used above: none is added
		-- without a test, and none tested here has gone missing.
		for group, expected in pairs(DECLARED) do
			local got = {}
			for word in pairs(ns.Aliases[group] or {}) do
				got[#got + 1] = word
			end
			table.sort(got)
			eq(tag .. "Spanish words declared: " .. group, table.concat(got, " "), expected)
		end
		for group in pairs(ns.Aliases) do
			check(tag .. "group of words known to this test: " .. group, DECLARED[group] ~= nil)
		end
		w.finalChecks()
	end
end)
