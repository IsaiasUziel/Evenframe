local addonName, ns = ...
local L = ns.L

ns.name = addonName
ns.VERSION = "2.2.0"
ns.SCHEMA = 1

local PREFIX = "|cff66ccffEvenframe|r: "

function ns.Print(message)
	print(PREFIX .. tostring(message))
end

function ns.Detail(message)
	print("   " .. tostring(message))
end

function ns.Changes(count)
	count = tonumber(count) or 0
	return (count == 1 and L.CHANGES_ONE or L.CHANGES_MANY):format(count)
end

ns.errorCount = 0
function ns.Guard(fn, ...)
	local ok, problem = pcall(fn, ...)
	if not ok then
		local text = tostring(problem)
		ns.errorCount = ns.errorCount + 1
		if ns.db then
			ns.db.lastError = text
		end
		ns.Print(L.CORE_ERROR:format(text:match("^[^\n]*") or text))
	end
	return ok
end

function ns.InCombat()
	return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

function ns.After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, function()
			ns.Guard(fn)
		end)
	else
		ns.Guard(fn)
	end
end

local UNACCENT = {
	["\195\161"] = "a", ["\195\169"] = "e", ["\195\173"] = "i", ["\195\179"] = "o", ["\195\186"] = "u",
	["\195\129"] = "a", ["\195\137"] = "e", ["\195\141"] = "i", ["\195\147"] = "o", ["\195\154"] = "u",
}
function ns.Plain(text)
	if type(text) ~= "string" then
		return ""
	end
	local out = text:lower()
	for accented, plain in pairs(UNACCENT) do
		out = out:gsub(accented, plain)
	end
	return out
end

function ns.Alias(group, word)
	local words = ns.Aliases and ns.Aliases[group]
	return words and words[word] or nil
end

function ns.IsMac()
	return type(IsMacClient) == "function" and IsMacClient() and true or false
end

local hub = CreateFrame("Frame")
local subscribers = {}

function ns.Listen(event, handler)
	local list = subscribers[event]
	if list == nil then
		if not pcall(hub.RegisterEvent, hub, event) then
			return false
		end
		list = {}
		subscribers[event] = list
	end
	list[#list + 1] = handler
	return true
end

hub:SetScript("OnEvent", function(_, event, ...)
	local list = subscribers[event]
	local count = list and #list or 0
	for index = 1, count do
		ns.Guard(list[index], ...)
	end
end)

local queueOrder, queued = {}, {}

function ns.WhenSafe(key, fn, notice)
	if not ns.InCombat() then
		return fn()
	end
	if not queued[key] then
		queueOrder[#queueOrder + 1] = key
	end
	queued[key] = fn
	if notice then
		ns.Print(notice)
	end
	return "combat"
end

function ns.CancelPending(key)
	queued[key] = nil
end

function ns.IsPending(key)
	return queued[key] ~= nil
end

ns.Listen("PLAYER_REGEN_ENABLED", function()
	local order, tasks = queueOrder, queued
	queueOrder, queued = {}, {}
	for _, key in ipairs(order) do
		local task = tasks[key]
		if task then
			ns.Guard(task)
		end
	end
end)

local Cvar = {}
ns.Cvar = Cvar

ns.diag = {
	missing = {},
	readonly = {},
	refused = {},
	unsupported = {},
	failed = {},
	clamped = {},
}

local function Record(bucket, name, detail)
	local entries = ns.diag[bucket]
	if entries then
		entries[name] = detail ~= nil and tostring(detail) or true
	end
end

local NEVER_WRITE = {
	renderformat = true, raidrenderformat = true, gxapi = true,
	graphicsquality = true, raidgraphicsquality = true,
	giquality = true, raidgiquality = true, linear = true, ssaotype = true,
	useshadowmapping = true, volumefoguse16bittexture = true, physicslevel = true,
	vsync = true, notcheddisplaymode = true, hdroutput = true, lowlatencymode = true,
	graphicslightmode = true, raidgraphicslightmode = true,
	msaaquality = true, msaaalphatest = true,
}

local RENDERER_OPTIONS = {
	gxcompatoptionalgpufeatures = true,
	gxcompatworksubmitoptimizations = true,
	gxcompatasyncshadercompilation = true,
	gxcompatcommandlistmultithreading = true,
}

function Cvar.Forbidden(name, allowRenderer)
	local key = name:lower()
	if NEVER_WRITE[key] or key:find("^clientsettings_") then
		return true
	end
	if key:find("^gx") then
		return not (allowRenderer and RENDERER_OPTIONS[key])
	end
	return false
end

local function Try(fn, ...)
	if type(fn) ~= "function" then
		return false
	end
	return pcall(fn, ...)
end

function Cvar.Read(name)
	local ok, value = Try(C_CVar and C_CVar.GetCVar, name)
	if ok and value ~= nil then
		return value
	end
	ok, value = Try(GetCVar, name)
	if ok then
		return value
	end
	return nil
end

local function Inspect(name)
	local info = C_CVar and C_CVar.GetCVarInfo
	if type(info) == "function" then
		local answer = { pcall(info, name) }
		if answer[1] then
			if answer[2] == nil then
				return false, false
			end
			return true, (answer[6] or answer[7] or answer[8]) and true or false
		end
	end
	local ok, default = Try(C_CVar and C_CVar.GetCVarDefault, name)
	if ok and default ~= nil then
		return true, false
	end
	return Cvar.Read(name) ~= nil, false
end

function Cvar.Has(name)
	local exists = Inspect(name)
	return exists
end

function Cvar.Locked(name)
	local exists, locked = Inspect(name)
	return exists and locked
end

function Cvar.Writable(name)
	local exists, locked = Inspect(name)
	return exists and not locked
end

local TOLERANCE = 0.0001
Cvar.TOLERANCE = TOLERANCE

local function Numeric(value)
	return tonumber(tostring(value))
end

function Cvar.Equal(left, right)
	if left == nil or right == nil then
		return left == nil and right == nil
	end
	local a, b = Numeric(left), Numeric(right)
	if a and b and (a == b or math.abs(a - b) < TOLERANCE) then
		return true
	end
	return tostring(left) == tostring(right)
end

function Cvar.Text(value)
	if type(value) ~= "number" then
		return tostring(value)
	end
	if value % 1 == 0 then
		return ("%d"):format(value)
	end
	local text = ("%.3f"):format(value)
	text = text:gsub("0+$", "")
	text = text:gsub("%.$", "")
	return text
end

function ns.GameFunction(name)
	if C_VideoOptions and type(C_VideoOptions[name]) == "function" then
		return C_VideoOptions[name]
	end
	local fn = _G[name]
	if type(fn) == "function" then
		return fn
	end
	return nil
end

local CHECKED_AS_CVAR = { texturefilteringmode = true }

function Cvar.Allowed(name, value)
	local key = name:lower()
	local number = tonumber(value) or value
	local ran, code = false, nil
	if key:find("^graphics") or key:find("^raidgraphics") then
		ran, code = Try(ns.GameFunction("IsGraphicsSettingValueSupported"), name, number, key:find("^raid") ~= nil)
	elseif CHECKED_AS_CVAR[key] then
		ran, code = Try(ns.GameFunction("IsGraphicsCVarValueSupported"), name, number)
	end
	if not ran then
		return true
	end
	return code == nil or code == 0 or code == false
end

local watched, watchOrder = {}, {}

local function Rewatch(name, value)
	local entry = watched[name:lower()]
	if entry then
		entry.value = tostring(value)
	end
end

function Cvar.Write(name, value, allowRenderer)
	if type(name) ~= "string" or value == nil then
		return "failed"
	end
	if Cvar.Forbidden(name, allowRenderer) then
		Record("refused", name)
		return "refused"
	end
	local exists, locked = Inspect(name)
	if not exists then
		Record("missing", name)
		return "missing"
	end
	if locked then
		Record("readonly", name)
		return "readonly"
	end
	local wanted = Cvar.Text(value)
	local before = Cvar.Read(name)
	if Cvar.Equal(before, wanted) then
		Rewatch(name, wanted)
		return "kept"
	end
	if not Cvar.Allowed(name, wanted) then
		Record("unsupported", name, wanted)
		return "unsupported"
	end
	if not Try(C_CVar and C_CVar.SetCVar, name, wanted) then
		Try(SetCVar, name, wanted)
	end
	local after = Cvar.Read(name)
	if Cvar.Equal(after, wanted) then
		Rewatch(name, wanted)
		return "written"
	end
	if after ~= nil and not Cvar.Equal(after, before) then
		Record("clamped", name, after)
		Rewatch(name, after)
		return "clamped"
	end
	Record("failed", name, wanted)
	return "failed"
end

local function IsQualityControl(name)
	local key = type(name) == "string" and name:lower() or ""
	return key:find("^graphics") ~= nil or key:find("^raidgraphics") ~= nil
end
ns.IsQualityControl = IsQualityControl

function ns.ApplyChanges(changes, allowRenderer, action)
	local summary = { changed = 0, same = 0, failed = 0 }
	local written, controlChanged = {}, false
	for _, change in ipairs(changes or {}) do
		local name = change[1]
		local outcome = Cvar.Write(name, change[2], allowRenderer)
		if outcome == "written" or outcome == "clamped" then
			summary.changed = summary.changed + 1
			if IsQualityControl(name) then
				controlChanged = true
			end
		elseif outcome == "kept" then
			summary.same = summary.same + 1
		elseif outcome ~= "missing" then
			summary.failed = summary.failed + 1
		end
		if outcome == "written" or outcome == "kept" then
			written[#written + 1] = { name, Cvar.Text(change[2]) }
		elseif outcome == "clamped" then
			written[#written + 1] = { name, tostring(Cvar.Read(name)) }
		end
	end
	if summary.changed > 0 and ns.db then
		ns.db.lastChange = time and time() or nil
	end
	ns.Expect(written, action, controlChanged)
	return summary
end

local REASSERT_DELAYS = { 0.3, 1.5 }
local REASSERT_LOG_MAX = 20
local reassertRound = 0
ns.reassertCount = 0

function ns.LogDrift(name, wanted, found, action)
	ns.reassertCount = ns.reassertCount + 1
	local db = ns.db
	if not db then
		return
	end
	if type(db.reasserted) ~= "table" then
		db.reasserted = {}
	end
	local log = db.reasserted
	log[#log + 1] = {
		t = time and time() or 0, cvar = tostring(name), wanted = tostring(wanted), found = tostring(found),
		after = tostring(action or L.REASSERT_SOME_CHANGE),
	}
	while #log > REASSERT_LOG_MAX do
		table.remove(log, 1)
	end
end

local function ForgetWatched()
	watched, watchOrder = {}, {}
end

local function Reassert(final)
	local dynamic = Cvar.Equal(Cvar.Read("DynamicRenderScale"), "1")
	local fixed = 0
	for pass = 1, 2 do
		for _, key in ipairs(watchOrder) do
			local entry = watched[key]
			if entry and (pass == 1) == IsQualityControl(entry.name) and not Cvar.Forbidden(entry.name)
				and not (dynamic and key == "renderscale") then
				local current = Cvar.Read(entry.name)
				if current ~= nil and not Cvar.Equal(current, entry.value) then
					local outcome = Cvar.Write(entry.name, entry.value)
					if outcome == "written" or outcome == "clamped" then
						fixed = fixed + 1
						ns.LogDrift(entry.name, entry.value, current, entry.action)
					end
				end
			end
		end
	end
	if final then
		ForgetWatched()
	end
	if fixed > 0 and ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
	return fixed
end

local function ScheduleReassert()
	reassertRound = reassertRound + 1
	local round = reassertRound
	for index, delay in ipairs(REASSERT_DELAYS) do
		local final = index == #REASSERT_DELAYS
		ns.After(delay, function()
			if round ~= reassertRound then
				return
			end
			ns.WhenSafe("reassert", function()
				if round == reassertRound then
					ns.Guard(Reassert, final)
				end
			end)
		end)
	end
end

function ns.Expect(written, action, reset)
	if reset then
		ForgetWatched()
	end
	if not written or #written == 0 then
		return
	end
	for _, item in ipairs(written) do
		local name = item[1]
		if type(name) == "string" then
			local key = name:lower()
			if not watched[key] then
				watchOrder[#watchOrder + 1] = key
			end
			watched[key] = { name = name, value = tostring(item[2]), action = action or L.REASSERT_SOME_CHANGE }
		end
	end
	ScheduleReassert()
end

function ns.CancelReassert()
	reassertRound = reassertRound + 1
	ForgetWatched()
	ns.CancelPending("reassert")
end

function ns.ExpectedCount()
	return #watchOrder
end
ns.Reassert = Reassert

function ns.TakeBackup(names)
	local db = ns.db
	if not db then
		return false
	end
	local fresh = false
	if type(db.backup) ~= "table" then
		db.backup = {}
		db.backupTime = time and time() or nil
		fresh = true
	end
	local noAppend = not fresh and ns.Profiles and ns.Profiles.NO_APPEND_BACKUP or {}
	for _, name in ipairs(names or {}) do
		if db.backup[name] == nil and not noAppend[name:lower()] and Cvar.Has(name) then
			local value = Cvar.Read(name)
			if value ~= nil then
				db.backup[name] = tostring(value)
			end
		end
	end
	return fresh
end

function ns.IsAddOnLoaded(name)
	local ok, loaded = Try(C_AddOns and C_AddOns.IsAddOnLoaded, name)
	if ok then
		return loaded and true or false
	end
	ok, loaded = Try(IsAddOnLoaded, name)
	if ok then
		return loaded and true or false
	end
	return false
end

local GRAPHICS_ADDONS = { "Mac-ever" }

function ns.OtherGraphicsAddon()
	for _, name in ipairs(GRAPHICS_ADDONS) do
		if ns.IsAddOnLoaded(name) then
			return name
		end
	end
	return nil
end

local otherWarned = false
function ns.WarnOtherAddon()
	local other = ns.OtherGraphicsAddon()
	if otherWarned or not other then
		return
	end
	otherWarned = true
	ns.Print(L.OTHER_ADDON_NOTICE:format(other))
end

local SNAPSHOT_MAX, UNDO_MAX = 10, 10
ns.SNAPSHOT_MAX, ns.UNDO_MAX = SNAPSHOT_MAX, UNDO_MAX

local function ValidCapture(entry)
	return type(entry) == "table" and type(entry.cvars) == "table" and type(entry.state) == "table"
end
ns.ValidCapture = ValidCapture

local function OneOf(value, ...)
	for index = 1, select("#", ...) do
		if value == (select(index, ...)) then
			return true
		end
	end
	return false
end

local function TextMap(map)
	local clean = {}
	for name, value in pairs(type(map) == "table" and map or {}) do
		if type(name) == "string" and (type(value) == "string" or type(value) == "number") then
			clean[name] = tostring(value)
		end
	end
	return next(clean) ~= nil and clean or nil
end

local function Sanitize(db)
	if type(db.sharpness) ~= "number" or db.sharpness < 0 or db.sharpness > 2 then
		db.sharpness = 0.4
	end

	local snapshots, seenIds, maxId = {}, {}, 0
	for _, entry in ipairs(type(db.snapshots) == "table" and db.snapshots or {}) do
		if ValidCapture(entry) and type(entry.id) == "number" and not seenIds[entry.id] and #snapshots < SNAPSHOT_MAX then
			if type(entry.name) ~= "string" or entry.name == "" then
				entry.name = L.SNAPSHOT_FALLBACK_NAME:format(entry.id)
			end
			if type(entry.exp) ~= "table" then
				entry.exp = {}
			end
			seenIds[entry.id] = true
			maxId = math.max(maxId, entry.id)
			snapshots[#snapshots + 1] = entry
		end
	end
	db.snapshots = snapshots
	if type(db.snapSeq) ~= "number" or db.snapSeq < maxId then
		db.snapSeq = maxId
	end
	if db.currentSnapshot ~= nil and not seenIds[db.currentSnapshot] then
		db.currentSnapshot = nil
	end

	local undo = {}
	for _, entry in ipairs(type(db.undo) == "table" and db.undo or {}) do
		if ValidCapture(entry) then
			if type(entry.exp) ~= "table" then
				entry.exp = {}
			end
			undo[#undo + 1] = entry
		end
	end
	while #undo > UNDO_MAX do
		table.remove(undo, 1)
	end
	db.undo = undo

	if type(db.minimap) ~= "table" then
		db.minimap = {}
	end
	if type(db.minimap.hide) ~= "boolean" then
		db.minimap.hide = false
	end
	if type(db.minimap.angle) ~= "number" then
		db.minimap.angle = 200
	end
	if db.lastChange ~= nil and type(db.lastChange) ~= "number" then
		db.lastChange = nil
	end
	if db.lastCompare ~= nil and type(db.lastCompare) ~= "table" then
		db.lastCompare = nil
	end

	local isCandidate = ns.Lab and ns.Lab.IsCandidate or function()
		return false
	end
	local overrides, overrideBase = {}, {}
	for name, value in pairs(type(db.overrides) == "table" and db.overrides or {}) do
		if type(name) == "string" and isCandidate(name) and not Cvar.Forbidden(name)
			and (type(value) == "string" or type(value) == "number") then
			overrides[name] = value
		end
	end
	for name, value in pairs(type(db.overrideBase) == "table" and db.overrideBase or {}) do
		if overrides[name] ~= nil and (type(value) == "string" or type(value) == "number") then
			overrideBase[name] = value
		end
	end
	db.overrides, db.overrideBase = overrides, overrideBase
	if db.lab ~= nil and (type(db.lab) ~= "table" or type(db.lab.results) ~= "table") then
		db.lab = nil
	end
	for _, key in ipairs(db.lab and { "results", "skipped" } or {}) do
		local rows = {}
		for _, row in ipairs(type(db.lab[key]) == "table" and db.lab[key] or {}) do
			if type(row) == "table" and isCandidate(row.cvar) then
				rows[#rows + 1] = row
			end
		end
		db.lab[key] = rows
	end
	if db.fit ~= nil and (type(db.fit) ~= "table" or type(db.fit.slope) ~= "number") then
		db.fit = nil
	end

	if db.reasserted ~= nil then
		local log = {}
		for _, entry in ipairs(type(db.reasserted) == "table" and db.reasserted or {}) do
			if type(entry) == "table" and type(entry.cvar) == "string" then
				log[#log + 1] = entry
			end
		end
		while #log > REASSERT_LOG_MAX do
			table.remove(log, 1)
		end
		db.reasserted = log
	end
	if db.memory ~= nil and (type(db.memory) ~= "table" or type(db.memory.top) ~= "table") then
		db.memory = nil
	end

	if db.fog ~= nil and not OneOf(db.fog, "full", "minimal", "stable") then
		db.fog = nil
	end
	if db.fogLevelHeld ~= true then
		db.fogLevelHeld = nil
	end

	local P = ns.Profiles
	local isLook = P and P.IsLook or function()
		return false
	end
	local cleanLook = P and P.CleanLook or function()
		return nil
	end
	for _, key in ipairs({ "lookDay", "lookNight", "lookLowSun" }) do
		if db[key] ~= nil and not isLook(db[key]) then
			db[key] = nil
		end
	end
	for _, key in ipairs({ "customDay", "customNight", "customLowSun" }) do
		if db[key] ~= nil then
			db[key] = cleanLook(db[key])
		end
	end
	if type(db.nightAuto) ~= "boolean" then
		db.nightAuto = false
	end
	if db.lowSunAuto ~= true then
		db.lowSunAuto = nil
	end
	if db.lowSunBloom ~= nil and (type(db.lowSunBloom) ~= "number" or db.lowSunBloom < 0 or db.lowSunBloom > 1) then
		db.lowSunBloom = nil
	end
	if db.lowSunShadows ~= nil and not (P and P.IsSunShadows and P.IsSunShadows(db.lowSunShadows)) then
		db.lowSunShadows = nil
	end
	if db.lowSunWindows ~= nil then
		db.lowSunWindows = ns.Auto and ns.Auto.CleanWindows and ns.Auto.CleanWindows(db.lowSunWindows) or nil
	end
	if not OneOf(db.appliedPeriod, "day", "night", "lowsun") then
		db.appliedPeriod = nil
	end
	if db.lookTrial ~= true then
		db.lookTrial = nil
	end
	for _, key in ipairs({ "alwaysSharpen", "noGrey" }) do
		if db[key] ~= true then
			db[key] = nil
		end
	end
	if not OneOf(db.antialias, 0, 1) then
		db.antialias = nil
	end
	if not OneOf(db.resample, 1, 2) then
		db.resample = nil
	end
	if not OneOf(db.weather, 0, 1, 2, 3) then
		db.weather = nil
	end
	for key, range in pairs({ bloom = { 0, 1 }, camera = { 1, 2.6 } }) do
		local value = db[key]
		if value ~= nil and (type(value) ~= "number" or value < range[1] or value > range[2]) then
			db[key] = nil
		end
	end
	for _, key in ipairs({ "weatherBase", "previous" }) do
		if db[key] ~= nil then
			db[key] = TextMap(db[key])
		end
	end
	if db.weather == nil then
		db.weatherBase = nil
	end

	if not ns.IsLanguage(db.lang) then
		db.lang = ns.DEFAULT_LANGUAGE
	end
	local isTier = P and P.IsTier or function()
		return false
	end
	if not isTier(db.tier) then
		db.tier = P and P.TIER_DEFAULT or "light"
	end
	if db.setupDone ~= true then
		db.setupDone = nil
	end
	if db.raidPreset ~= nil and type(db.raidPreset) ~= "boolean" then
		db.raidPreset = nil
	end
	if db.fpsTarget ~= nil and (type(db.fpsTarget) ~= "number" or db.fpsTarget < 10 or db.fpsTarget > 1000) then
		db.fpsTarget = nil
	end
	if db.scaleRelief ~= nil and (type(db.scaleRelief) ~= "number" or db.scaleRelief < 0.5 or db.scaleRelief >= 1) then
		db.scaleRelief = nil
	end
	db.schema = ns.SCHEMA
end

local function InitDB()
	if type(EvenframeDB) ~= "table" then
		EvenframeDB = {}
	end
	local db = EvenframeDB
	if type(db.auto) ~= "boolean" then
		db.auto = true
	end
	if type(db.dynamic) ~= "boolean" then
		db.dynamic = false
	end
	local P = ns.Profiles
	local hzMin, hzMax, hzDefault = P and P.HZ_MIN or 48, P and P.HZ_MAX or 360, P and P.HZ_DEFAULT or 60
	if type(db.hz) ~= "number" or db.hz < hzMin or db.hz > hzMax then
		db.hz = hzDefault
	end
	for _, key in ipairs({ "caps", "history", "overlay", "panel" }) do
		if type(db[key]) ~= "table" then
			db[key] = {}
		end
	end
	if db.backup ~= nil and type(db.backup) ~= "table" then
		db.backupInvalid = db.backup
		db.backup = nil
	end
	local isProfile = ns.IsProfile or function()
		return false
	end
	if db.base ~= nil and not isProfile(db.base) then
		db.base = nil
	end
	if db.active ~= nil and not isProfile(db.active) then
		db.active = nil
	end
	for id, cap in pairs(db.caps) do
		if not isProfile(id) or type(cap) ~= "number" then
			db.caps[id] = nil
		end
	end
	local history = {}
	for _, entry in ipairs(db.history) do
		if type(entry) == "table" and type(entry.fps) == "number" then
			history[#history + 1] = entry
		end
	end
	db.history = history
	if db.last ~= nil and type(db.last) ~= "table" then
		db.last = nil
	end
	Sanitize(db)
	ns.db = db
	ns.SetLanguage(db.lang)
end

ns.Listen("ADDON_LOADED", function(loadedName)
	if loadedName == addonName then
		InitDB()
	end
end)

ns.Listen("PLAYER_LOGIN", function()
	if not ns.db then
		InitDB()
	end
	local names = ns.Profiles and ns.Profiles.ManagedNames(true) or {}
	ns.firstRun = ns.TakeBackup(names)
	if ns.Profiles and ns.Profiles.AdoptFog then
		ns.Profiles.AdoptFog(4)
	end
	if ns.Profiles and ns.Profiles.AdoptLook then
		ns.Profiles.AdoptLook()
	end
	ns.sessionStart = {}
	for _, name in ipairs(ns.Profiles and ns.Profiles.EXPERIMENTAL or {}) do
		local value = Cvar.Read(name)
		if value ~= nil then
			ns.sessionStart[name] = tostring(value)
		end
	end
end)
