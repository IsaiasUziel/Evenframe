local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
local ROOT = HERE .. "/../"
local LUA = arg[-1] or "luajit"

local MUTATIONS = {
	{ "stable fog uses a level that still shows the seam", "Profiles.lua", { "fog" },
		"local FOG_LEVEL_STABLE, FOG_LEVEL_MINIMAL = 2, 0", "local FOG_LEVEL_STABLE, FOG_LEVEL_MINIMAL = 1, 0" },
	{ "leaving stable fog for minimal keeps its cost", "Profiles.lua", { "fog" },
		"elseif fog == \"minimal\" and ns.db and ns.db.fogLevelHeld then", "elseif false then" },
	{ "minimal fog keeps overwriting the level", "Profiles.lua", { "fog" },
		"elseif not P.InInstance() then\n\t\tns.db.fogLevelHeld = nil", "elseif false then\n\t\tns.db.fogLevelHeld = nil" },
	{ "stable fog is not checked at login", "Auto.lua", { "fog" },
		"ns.Profiles.HoldFogLevel()\n", "\n" },
	{ "the /ef of another addon is taken over", "UI.lua", { "command" },
		"\tif not sharedTaken then\n\t\tSLASH_EVENFRAMESHARED1", "\tif true then\n\t\tSLASH_EVENFRAMESHARED1" },
	{ "the notice about /ef comes back at every login", "UI.lua", { "command" },
		"\t\tdb.sharedCommandWarned = true\n", "" },
	{ "the measurements table runs into the next title", "Panel/Measure.lua", { "panel" },
		"ROW_HEIGHT = 8, 15", "ROW_HEIGHT = 8, 16" },
	{ "the comparison tolerance is a hundred times wider", "Core.lua", { "cvar" },
		"local TOLERANCE = 0.0001", "local TOLERANCE = 0.01" },
	{ "vsync is no longer a protected setting", "Core.lua", { "cvar" },
		"vsync = true, notcheddisplaymode", "notcheddisplaymode" },
	{ "Medium uses the shadow level that must never be written", "Profiles.lua", { "tiers" },
		"textures = 2, shadows = 2, ssao = 1", "textures = 2, shadows = 1, ssao = 1" },
	{ "Light stops pinning character textures", "Profiles.lua", { "profiles", "tiers" },
		"backgroundFps = 15, characterTexture = 1,", "backgroundFps = 15, characterTexture = 0," },
	{ "Light Balanced draws one step further", "Profiles.lua", { "profiles", "tiers" },
		"balanced = { view = 4, environment = 4, clutter = 3, particles = 1,",
		"balanced = { view = 5, environment = 4, clutter = 3, particles = 1," },
	{ "a cap that is not a whole share of the refresh rate", "Profiles.lua", { "tiers", "machines" },
		"return math.floor(hz / refreshes)", "return math.floor(hz / refreshes) - 1" },
	{ "the City target share is lower", "Profiles.lua", { "tiers", "machines" },
		"local TARGET_MIN, CITY_SHARE = 30, 0.7", "local TARGET_MIN, CITY_SHARE = 30, 0.5" },
	{ "leaving Light keeps its flat shadows", "Profiles.lua", { "tiers" },
		"if wasFlat and not FlatShadows(id) then", "if false then" },
	{ "crowds are fully animated in capitals", "Profiles.lua", { "profiles" },
		"local CROWD_VALUES = { animFrameSkipLOD = 1 }", "local CROWD_VALUES = { animFrameSkipLOD = 0 }" },
	{ "the fog preference is adopted again on every login", "Profiles.lua", { "fog" },
		"db.fogAdopted = true\n\tif db.fog ~= nil", "if db.fog ~= nil" },
	{ "the first setup recommends High too easily", "Setup.lua", { "setup", "machines" },
		"local HIGH_FPS, MEDIUM_FPS = 80, 40", "local HIGH_FPS, MEDIUM_FPS = 60, 40" },
	{ "declining the first setup does not put everything back", "Setup.lua", { "setup" },
		"exact = true,", "exact = false," },
	{ "the default language is not English", "Locale.lua", { "language" },
		'local DEFAULT_CODE = "en"', 'local DEFAULT_CODE = "es"' },
	{ "a Spanish text changes a placeholder", "Locales/esES.lua", { "locale" },
		"(\nL%.UNDO_DONE = [^\n]*)%%d", "%1%%s", pattern = true },
	{ "a Spanish text is missing", "Locales/esES.lua", { "locale" },
		"\nL%.HELP_HEADER = [^\n]*", "", pattern = true },
	{ "an English text is not English", "Locales/enUS.lua", { "locale" },
		'L.IMG_FOG = "Fog"', 'L.IMG_FOG = "' .. "Nie" .. 'bla"' },
	{ "the code uses a text that does not exist", "UI.lua", { "locale" },
		"ns.Print(L.HELP_HEADER)", "ns.Print(L.HELP_HEADERS)" },
	{ "a look trial lasts twice as long", "Image.lua", { "image" },
		"local TRIAL_SECONDS = 15", "local TRIAL_SECONDS = 30" },
	{ "the Vivid look has less contrast", "Image.lua", { "image" },
		"Contrast = 65", "Contrast = 60" },
	{ "night starts an hour late", "Auto.lua", { "night" },
		"local NIGHT_FROM, NIGHT_TO = 20, 6", "local NIGHT_FROM, NIGHT_TO = 21, 6" },
	{ "half the refresh rate counts as reaching it", "Bench.lua", { "bench", "machines" },
		"local PINNED = 0.97", "local PINNED = 0.5" },
	{ "profiles within 10% count as the same", "Bench.lua", { "bench" },
		"local SPREAD_SHARE = 0.05", "local SPREAD_SHARE = 0.1" },
	{ "the comparison's relative thresholds start at 80 ms", "Bench.lua", { "bench" },
		"local REFERENCE_MS = 40", "local REFERENCE_MS = 80" },
	{ "the Lab's relative threshold starts at 20 ms", "Lab.lua", { "bench" },
		"local REFERENCE_MS = 40", "local REFERENCE_MS = 20" },
	{ "an information line is wider than the page", "Panel/Options.lua", { "panel" },
		"INNER - 210", "300" },
	{ "particles can be switched off where that hides combat warnings", "Profiles.lua", { "tiers" },
		"local PARTICLES_LOW_WITHOUT_SECONDARY_LIGHTING = 1", "local PARTICLES_LOW_WITHOUT_SECONDARY_LIGHTING = 0" },
	{ "automatic low sun is on unless switched off", "Auto.lua", { "lowsun" },
		"return db.lowSunAuto == true or forced", "return db.lowSunAuto ~= false or forced" },
	{ "the dusk window starts an hour late", "Auto.lua", { "lowsun" },
		"dusk = { from = 17 * 60, to = 20 * 60 }", "dusk = { from = 18 * 60, to = 20 * 60 }" },
	{ "the end of a window belongs to it", "Auto.lua", { "lowsun" },
		"return now >= from and now < to", "return now >= from and now <= to" },
	{ "low sun also applies inside instances", "Auto.lua", { "lowsun" },
		"elseif ns.Profiles and ns.Profiles.InInstance() then", "elseif false then" },
	{ "the night wins over low sun", "Auto.lua", { "lowsun" },
		'if period.id ~= except and period.enabled(db) and period.active() then',
		'if period.id ~= except and period.enabled(db) and period.active() and not (period.id == "lowsun" and Auto.IsNight()) then' },
	{ "the period switch does not wait for the first setup", "Auto.lua", { "lowsun" },
		'if (applied == "lowsun" or period == "lowsun") and ns.Setup and ns.Setup.IsRunning() then', "if false then" },
	{ "the low-sun bloom is not reduced", "Image.lua", { "lowsun" },
		"local LOWSUN_BLOOM = 0.5", "local LOWSUN_BLOOM = 1" },
	{ "low sun raises the bloom above the normal one", "Image.lua", { "lowsun" },
		"return normal and math.min(value, normal) or value", "return value" },
	{ "low sun starts with sun shadows", "Image.lua", { "lowsun" },
		'local SUN_SHADOWS_DEFAULT = "off"', 'local SUN_SHADOWS_DEFAULT = "basic"' },
	{ "basic sun shadows write the full mode", "Image.lua", { "lowsun" },
		"local SUN_SHADOW_MODE = { off = false, basic = 1, full = 2 }", "local SUN_SHADOW_MODE = { off = false, basic = 2, full = 2 }" },
	{ "the City profile gets sun shadows", "Image.lua", { "lowsun" },
		'if id == "city" then\n\t\treturn "city", wanted', 'if false then\n\t\treturn "city", wanted' },
	{ "leaving a window keeps the low-sun bloom", "Image.lua", { "lowsun" },
		"bloom = NormalBloom()\n\t\tend", "bloom = nil\n\t\tend" },
	{ "saved setups and undo steps hold the low-sun image", "Image.lua", { "lowsun" },
		"local sun = P.LowSunInForce()\n\tif not trial and not sun then", "local sun = false\n\tif not trial and not sun then" },
	{ "a crash inside a window is not noticed at login", "Image.lua", { "lowsun" },
		'db.appliedPeriod = "lowsun"\n\t\treturn true', "return true" },
	{ "an unanswered low-sun trial keeps itself", "Image.lua", { "lowsun" },
		"return RevertLowSun(timeout)", "return KeepLowSun()" },
	{ "a Lab saving on shadowMode wins over the sun shadows", "Profiles.lua", { "lowsun" },
		'if sun and name:lower() == "shadowmode" then', "if false then" },
	{ "a Lab saving set under low sun remembers the sun's value", "Profiles.lua", { "lowsun" },
		'if name:lower() == "shadowmode" and P.SunShadowMode(db.active) ~= nil then', "if false then" },
	{ "the Lab tests shadowMode while low sun holds it", "Lab.lua", { "lowsun" },
		'elseif def.cvar == "shadowMode" and ns.db and ns.Profiles.SunShadowMode(ns.db.active) ~= nil then', "elseif false then" },
	{ "a sun-shadow hint loses its gold colour", "Panel/Image.lua", { "lowsun" },
		"(note.overLab and GOLD or GREY)", "GREY" },
}

local options = {}
do
	local index = 1
	while index <= #arg do
		local word = arg[index]
		if word == "--dir" or word == "--only" or word == "--work" or word == "--part" then
			options[word:sub(3)] = arg[index + 1]
			index = index + 2
		elseif word == "--list" then
			options.list = true
			index = index + 1
		else
			io.stderr:write("unknown option: " .. tostring(word) .. "\n")
			os.exit(2)
		end
	end
end

local part, parts = 1, 1
if options.part then
	part, parts = options.part:match("^(%d+)/(%d+)$")
	part, parts = tonumber(part), tonumber(parts)
	if not part or part < 1 or part > parts then
		io.stderr:write("--part takes a share such as 1/4\n")
		os.exit(2)
	end
end

local function quoted(text)
	return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

local function succeeded(first, _, code)
	if type(first) == "number" then
		return first == 0
	end
	return first == true and (code == nil or code == 0)
end

local function addonFiles()
	local list = { "Evenframe.toc" }
	for line in (read(ROOT .. "Evenframe.toc") .. "\n"):gmatch("(.-)\r?\n") do
		if line ~= "" and line:sub(1, 1) ~= "#" then
			list[#list + 1] = (line:gsub("\\", "/"))
		end
	end
	return list
end

if options.list then
	for index, mutation in ipairs(MUTATIONS) do
		print(("%2d. %s  [%s -> %s]"):format(index, mutation[1], mutation[2], table.concat(mutation[3], " ")))
	end
	os.exit(0)
end

if not options.work then
	local base = (options.dir or os.getenv("TMPDIR") or "/tmp"):gsub("/*$", "")
	local pipe = assert(io.popen("mktemp -d " .. quoted(base .. "/evenframe-mutant.XXXXXX")))
	local work = pipe:read("*a"):gsub("%s+$", "")
	pipe:close()
	assert(work ~= "", "cannot create a temporary folder under " .. base)
	local inner = { quoted(LUA), quoted(HERE .. "/mutations.lua"), "--work", '"$WORK"' }
	if options.only then
		inner[#inner + 1] = "--only"
		inner[#inner + 1] = quoted(options.only)
	end
	if options.part then
		inner[#inner + 1] = "--part"
		inner[#inner + 1] = quoted(options.part)
	end
	local script = "trap 'rm -rf -- \"$WORK\"' EXIT; trap 'exit 130' INT TERM HUP; " .. table.concat(inner, " ")
	os.exit(succeeded(os.execute(("WORK=%s sh -c %s"):format(quoted(work), quoted(script)))) and 0 or 1)
end

local FILES = addonFiles()
local WORK = options.work
local COPY, OUTPUT = WORK .. "/addon/", WORK .. "/output.txt"

local function freshCopy()
	local folders = { [COPY] = true }
	for _, file in ipairs(FILES) do
		local folder = file:match("^(.*)/[^/]*$")
		if folder then
			folders[COPY .. folder] = true
		end
	end
	for folder in pairs(folders) do
		assert(succeeded(os.execute("mkdir -p " .. quoted(folder))), "cannot create " .. folder)
	end
	for _, file in ipairs(FILES) do
		write(COPY .. file, read(ROOT .. file))
	end
end

local function runSuites(suites)
	local command = ("EVENFRAME_ADDON_DIR=%s %s %s %s > %s 2>&1"):format(quoted(COPY), quoted(LUA),
		quoted(HERE .. "/run.lua"), table.concat(suites, " "), quoted(OUTPUT))
	local passed = succeeded(os.execute(command))
	local last = ""
	for line in (read(OUTPUT) .. "\n"):gmatch("(.-)\r?\n") do
		if line ~= "" then
			last = line
		end
	end
	return passed, last
end

local function mutate(mutation)
	local _, file, _, find, replace = unpack(mutation)
	local text = read(COPY .. file)
	local changed, count
	if mutation.pattern then
		changed, count = text:gsub(find, replace)
	else
		count = 0
		local from = 1
		while true do
			local first, last = text:find(find, from, true)
			if not first then
				break
			end
			count = count + 1
			from = last + 1
		end
		if count == 1 then
			local first, last = text:find(find, 1, true)
			changed = text:sub(1, first - 1) .. replace .. text:sub(last + 1)
		end
	end
	if count ~= 1 or changed == text then
		return false, count
	end
	write(COPY .. file, changed)
	return true
end

freshCopy()
local clean, closing = runSuites({})
print(("untouched copy: %s (%s)"):format(clean and "passes" or "FAILS", closing))
if not clean then
	print("the suites must pass before a mutation means anything")
	os.exit(1)
end

local caught, missed, broken, ran = 0, 0, 0, 0
for index, mutation in ipairs(MUTATIONS) do
	local mine = (index - 1) % parts == part - 1
	if mine and (not options.only or mutation[1]:find(options.only, 1, true)) then
		ran = ran + 1
		freshCopy()
		local applied, count = mutate(mutation)
		if not applied then
			broken = broken + 1
			print(("NOT APPLIED  %s: the text to replace matched %s times in %s"):format(mutation[1], tostring(count), mutation[2]))
		else
			local passed, last = runSuites(mutation[3])
			if passed then
				missed = missed + 1
				print(("MISSED       %s (%s)"):format(mutation[1], last))
			else
				caught = caught + 1
				print(("caught       %s (%s)"):format(mutation[1], last))
			end
		end
	end
end
freshCopy()

print(("mutations: %d run, %d caught, %d missed, %d not applied"):format(ran, caught, missed, broken))
os.exit((missed == 0 and broken == 0 and ran > 0) and 0 or 1)
