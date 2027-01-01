local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario

local function loadLocales()
	local ns = {}
	for _, file in ipairs({ "Locales/enUS.lua", "Locales/esES.lua" }) do
		assert(loadfile(World.ADDON.dir .. file))("Evenframe", ns)
	end
	return ns.Locales.enUS, ns.Locales.esES, ns
end

local function addonFiles()
	local list = {}
	for _, file in ipairs(H.sources()) do
		list[#list + 1] = file
	end
	return list
end

local OTHER_FILES = { "Evenframe.toc", "README.md", "CHANGELOG.md", ".pkgmeta", ".gitignore", "tools/make_logo.py",
	"tests/world.lua", "tests/helpers.lua", "tests/run.lua", "tests/mutations.lua" }
local SUITES = { "cvar", "locale", "language", "profiles", "fog", "image", "night", "lowsun", "tiers", "setup", "machines",
	"bench", "panel" }

local SPEC = "%%([%-%+#0]*%d*%.?%d*[dsfgiqx])"
local function placeholders(text)
	local list = {}
	for spec in text:gsub("%%%%", ""):gmatch(SPEC) do
		list[#list + 1] = spec
	end
	return list
end

local function lonePercent(text)
	return text:gsub("%%%%", ""):gsub(SPEC, ""):find("%", 1, true) ~= nil
end

local DATE_PATTERNS = { DATE_SHORT = true, DATE_LONG = true, SNAPSHOT_DATE_NAME = true }

scenario("locale: keys", function()
	local en, es = loadLocales()
	local count = 0
	for key, text in pairs(en) do
		count = count + 1
		check("English key is upper snake case: " .. key, key:find("^[A-Z][A-Z0-9_]*$") ~= nil)
		check("English text is a non-empty string: " .. key, type(text) == "string" and text ~= "")
	end
	check("a sensible number of texts", count > 700, count)

	local ENGLISH_ONLY = {}
	local missing, extra = {}, {}
	for key in pairs(en) do
		if es[key] == nil and not ENGLISH_ONLY[key] then
			missing[#missing + 1] = key
		end
	end
	for key in pairs(es) do
		if en[key] == nil then
			extra[#extra + 1] = key
		end
	end
	table.sort(missing)
	table.sort(extra)
	eq("English keys missing in Spanish", table.concat(missing, " "), "")
	eq("Spanish keys unknown to English", table.concat(extra, " "), "")
	for key in pairs(ENGLISH_ONLY) do
		check("listed as English-only but translated: " .. key, es[key] == nil)
	end

	local used, direct, formatted = {}, {}, {}
	local sources = {}
	for _, file in ipairs(addonFiles()) do
		if not file:find("^Locales/") then
			sources[file] = H.readAddon(file)
		end
	end
	for file, text in pairs(sources) do
		for key in text:gmatch("%f[%w_]L%.([A-Z][A-Z0-9_]*)") do
			used[key], direct[key] = true, file
		end
		for key in text:gmatch("%f[%w_]L%.([A-Z][A-Z0-9_]*):format") do
			formatted[key] = true
		end
		for key in text:gmatch('L%["([A-Z][A-Z0-9_]*)"%]') do
			used[key], direct[key] = true, file
		end
		for key in text:gmatch('"([A-Z][A-Z0-9]*_[A-Z0-9_]*)"') do
			if en[key] ~= nil then
				used[key] = true
			end
		end
		for field, key in text:gmatch('([%a]+Key)%s*=%s*"([^"]*)"') do
			check(("%s: %s = %q exists in English"):format(file, field, key), en[key] ~= nil)
		end
	end
	local undefined = {}
	for key, file in pairs(direct) do
		if en[key] == nil then
			undefined[#undefined + 1] = key .. " (" .. file .. ")"
		end
	end
	table.sort(undefined)
	eq("keys used by the code that English does not define", table.concat(undefined, ", "), "")
	used.LANGUAGE_NAME = true
	local unused = {}
	for key in pairs(en) do
		if not used[key] then
			unused[#unused + 1] = key
		end
	end
	table.sort(unused)
	eq("English keys nothing uses", table.concat(unused, " "), "")

	local args = { d = 7, i = 7, s = "x", f = 1.5, g = 1.5, q = "x", x = 7 }
	for key, text in pairs(en) do
		local other = es[key]
		if other and not DATE_PATTERNS[key] then
			local a, b = placeholders(text), placeholders(other)
			eq("same placeholders in both languages: " .. key, table.concat(b, " "), table.concat(a, " "))
			for language, value in pairs({ en = text, es = other }) do
				if #a > 0 or formatted[key] then
					check(("%s %s: no lone percent sign in a formatted text"):format(language, key), not lonePercent(value), value)
					local values = {}
					for index, spec in ipairs(placeholders(value)) do
						values[index] = args[spec:sub(-1)]
					end
					local ok, err = pcall(string.format, value, unpack(values))
					check(("%s %s: formats without error"):format(language, key), ok, err)
				else
					check(("%s %s: a plain text has no doubled percent sign"):format(language, key), not value:find("%%%%"), value)
				end
			end
			local function colours(value)
				local _, open = value:gsub("|c%x%x%x%x%x%x%x%x", "")
				local _, close = value:gsub("|r", "")
				return open .. "/" .. close
			end
			eq("same colour codes in both languages: " .. key, colours(other), colours(text))
			local _, breaksA = text:gsub("\n", "")
			local _, breaksB = other:gsub("\n", "")
			eq("same line breaks in both languages: " .. key, breaksB, breaksA)
		end
	end
	for key in pairs(DATE_PATTERNS) do
		check("date pattern defined in both languages: " .. key, en[key] ~= nil and es[key] ~= nil)
		check("date pattern works: " .. key, pcall(os.date, en[key], 0) and pcall(os.date, es[key], 0))
	end
end)

scenario("locale: language names, aliases and capitals", function()
	local en, es, ns = loadLocales()
	eq("English names itself", en.LANGUAGE_NAME, "English")
	check("Spanish names itself", es.LANGUAGE_NAME ~= nil and es.LANGUAGE_NAME ~= "English")
	local w = World.New({})
	local P = w.ns.Profiles
	local groups = w.ns.Aliases
	for alias, id in pairs(groups.profiles) do
		check("profile alias " .. alias, P.IsProfile(id))
	end
	for alias, id in pairs(groups.tiers) do
		check("tier alias " .. alias, P.IsTier(id))
	end
	for alias, id in pairs(groups.looks) do
		check("look alias " .. alias, P.IsLook(id))
	end
	for alias, code in pairs(groups.languages) do
		check("language alias " .. alias, w.ns.IsLanguage(code))
	end
	for group, words in pairs(groups) do
		for alias in pairs(words) do
			if group ~= "languages" then
				check(("alias %s/%s is lower case ASCII, as typed text is compared"):format(group, alias),
					alias:find("^[a-z0-9]+$") ~= nil)
			end
		end
	end
	for alias in pairs(groups.profiles) do
		check("profile alias does not shadow an English name: " .. alias, not P.IsProfile(alias))
	end
	local Auto = w.ns.Auto
	for _, zone in ipairs({ "Stormwind City", "Orgrimmar", "Ironforge", "Thunder Bluff", "Undercity", "Darnassus" }) do
		w.zone = zone
		check("capital: " .. zone, Auto.InCapital())
	end
	for _, zone in ipairs(ns.CityNames.esES.names) do
		w.zone = zone:sub(1, 1):upper() .. zone:sub(2)
		check("capital, Spanish client: " .. w.zone, Auto.InCapital())
	end
	for _, zone in ipairs({ "Quiet Meadow", "Stormwind Keep Road", "" }) do
		w.zone = zone
		check("not a capital: '" .. zone .. "'", not Auto.InCapital())
	end
end)

local SPANISH_WORDS = { "nitido", "equilibrado", "rendimiento", "ciudad", "niebla", "estilo", "estilos", "noche", "ajustes",
	"perfil", "perfiles", "deshacer", "guardar", "restaurar", "sombras", "brillo", "contraste", "resplandor", "camara",
	"tope", "escala", "medir", "comparar", "laboratorio", "ayuda", "imagen", "efectos", "minima", "completa", "neutro",
	"solbajo", "suavizado", "reescalado", "clima", "banda", "bandas", "respaldo", "pantalla", "juego", "para", "una",
	"los", "las", "que", "esta", "cuando", "ahora", "antes", "despues", "siempre", "nunca", "valores", "cambios",
	"configuracion", "usuario", "parar", "activar", "desactivar", "quitar", "idioma", "ingles", "espanol", "castellano",
	"nivel", "ligero", "historial", "memoria", "dinamico", "minimapa", "configurar", "apagar", "luz", "vivo", "dia",
	"con", "del", "medio", "alto", "bajo", "personal", "por", "pero", "muy", "mas", "aqui", "tus", "todo", "nada", "otra", "otro", "desde", "hasta" }
local SPANISH_LETTERS = "\195[\129\137\141\145\147\154\156\161\169\173\177\179\186\188]"
local SPANISH_MARKS = "\194[\161\191]"
local SPANISH_ALLOWED = { ["Locales/esES.lua"] = true, ["tests/suites/language.lua"] = true, ["tests/suites/locale.lua"] = true }

scenario("locale: no Spanish outside the Spanish locale, and no trace of earlier names", function()
	local files = addonFiles()
	local addon = { ["Evenframe.toc"] = true }
	for _, file in ipairs(files) do
		addon[file] = true
	end
	for _, file in ipairs(OTHER_FILES) do
		files[#files + 1] = file
	end
	for _, name in ipairs(SUITES) do
		files[#files + 1] = "tests/suites/" .. name .. ".lua"
	end
	local words = {}
	for _, word in ipairs(SPANISH_WORDS) do
		words[word] = true
	end
	local scanned = 0
	for _, file in ipairs(files) do
		local handle = io.open((addon[file] and World.ADDON.dir or H.ROOT) .. file, "rb")
		check("file exists: " .. file, handle ~= nil)
		if handle then
			local text = handle:read("*a")
			handle:close()
			scanned = scanned + 1
			if not SPANISH_ALLOWED[file] then
				local number = 0
				for line in (text .. "\n"):gmatch("(.-)\r?\n") do
					number = number + 1
					local spanishField = file:find("%.toc$") and line:find("^## %a+%-es%u%u:")
					if not spanishField then
						check(("%s:%d no Spanish letters"):format(file, number), not line:find(SPANISH_LETTERS) and not line:find(SPANISH_MARKS), line)
						for word in line:lower():gmatch("%a+") do
							if words[word] then
								check(("%s:%d no Spanish word '%s'"):format(file, number, word), false, line)
							end
						end
					end
				end
			end
			local lower = text:lower()
			for _, old in ipairs({ "flu" .. "idon", "flu" .. "ido n", "/f" .. "n%f[^%w]", "ni" .. "tidodb" }) do
				check(("%s: no trace of an earlier name (%s...)"):format(file, old:sub(1, 3)), not lower:find(old))
			end
		end
	end
	check("files scanned", scanned >= 40, scanned)
	local en, es = loadLocales()
	local same, total = 0, 0
	for key, text in pairs(en) do
		total = total + 1
		if es[key] == text then
			same = same + 1
		end
	end
	check("Spanish texts differ from English ones", same < total * 0.1, same .. " of " .. total)
end)

scenario("locale: the .toc", function()
	local files, fields = World.tocFiles()
	eq("title", fields.Title, "Evenframe")
	eq("saved data", fields.SavedVariables, "EvenframeDB")
	check("version", tostring(fields.Version):find("^%d+%.%d+%.%d+$") ~= nil, fields.Version)
	check("interface number", tonumber(fields.Interface) ~= nil)
	check("English notes", type(fields.Notes) == "string" and #fields.Notes > 20)
	check("Spanish notes for both Spanish clients", fields["Notes-esES"] ~= nil and fields["Notes-esMX"] == fields["Notes-esES"])
	check("the Spanish notes are not the English ones", fields["Notes-esES"] ~= fields.Notes)
	check("category", fields.Category ~= nil)
	eq("icon", fields.IconTexture, "Interface\\AddOns\\Evenframe\\media\\icon")
	eq("author and licence", tostring(fields.Author) .. "/" .. tostring(fields["X-License"]), "IsaiasUziel/MIT")
	for _, file in ipairs(files) do
		local handle = io.open(World.ADDON.dir .. file, "rb")
		check("listed file exists: " .. file, handle ~= nil)
		if handle then
			handle:close()
		end
	end
	eq("English first, then Spanish, then the language selection", files[1] .. " " .. files[2] .. " " .. files[3],
		"Locales/enUS.lua Locales/esES.lua Locale.lua")
	local w = World.New({})
	eq("version reported by the addon", w.ns.VERSION, fields.Version)
	local changelog = H.read("CHANGELOG.md")
	check("the changelog has that version", changelog:find("## " .. fields.Version:gsub("%.", "%%."), 1) ~= nil)
	local icon = io.open(H.ROOT .. "media/icon.tga", "rb")
	check("media/icon.tga exists", icon ~= nil)
	if icon then
		local header = icon:read(18)
		icon:close()
		local width = header:byte(13) + header:byte(14) * 256
		local height = header:byte(15) + header:byte(16) * 256
		eq("icon: uncompressed true colour", header:byte(3), 2)
		eq("icon: square, power of two", width .. "x" .. height, "64x64")
		eq("icon: 32 bits per pixel", header:byte(17), 32)
	end
end)
