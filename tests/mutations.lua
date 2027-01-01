-- Mutation check: proof that the suites notice when the addon is broken on purpose.
--
--   luajit tests/mutations.lua [--dir <work folder>] [--only <text>] [--list]
--
-- Every mutation is one exact text replacement made in a COPY of the addon (never in the
-- repository). The suites named next to it then run against that copy and must fail. The
-- untouched copy runs first and must pass, so a failure can only come from the mutation.
-- The exit code is 0 when the untouched copy passes and every mutation is caught.

local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
local ROOT = HERE .. "/../"
local LUA = arg[-1] or "luajit"

local MUTATIONS = {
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
}

local options = { dir = os.getenv("TMPDIR") or "/tmp" }
do
	local index = 1
	while index <= #arg do
		local word = arg[index]
		if word == "--dir" or word == "--only" then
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

-- os.execute answers with a number in Lua 5.1 and with (true, "exit", code) later on.
local function succeeded(first, _, code)
	if type(first) == "number" then
		return first == 0
	end
	return first == true and (code == nil or code == 0)
end

-- What the game would load: the .toc and the files it lists.
local function addonFiles()
	local list = { "Evenframe.toc" }
	for line in (read(ROOT .. "Evenframe.toc") .. "\n"):gmatch("(.-)\r?\n") do
		if line ~= "" and line:sub(1, 1) ~= "#" then
			list[#list + 1] = (line:gsub("\\", "/"))
		end
	end
	return list
end

local FILES = addonFiles()
local WORK = options.dir:gsub("/*$", "") .. "/evenframe-mutant"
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

-- Runs suites against the copy. Returns whether they passed and the closing line.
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

-- One replacement, which must match exactly once: a mutation that silently changes nothing
-- (or more than it says) would prove nothing.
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

if options.list then
	for index, mutation in ipairs(MUTATIONS) do
		print(("%2d. %s  [%s -> %s]"):format(index, mutation[1], mutation[2], table.concat(mutation[3], " ")))
	end
	os.exit(0)
end

freshCopy()
local clean, closing = runSuites({})
print(("untouched copy: %s (%s)"):format(clean and "passes" or "FAILS", closing))
if not clean then
	print("the suites must pass before a mutation means anything")
	os.exit(1)
end

local caught, missed, broken, ran = 0, 0, 0, 0
for _, mutation in ipairs(MUTATIONS) do
	if not options.only or mutation[1]:find(options.only, 1, true) then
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
freshCopy() -- leave an untouched copy behind, not a broken one

print(("mutations: %d run, %d caught, %d missed, %d not applied"):format(ran, caught, missed, broken))
os.exit((missed == 0 and broken == 0 and ran > 0) and 0 or 1)
