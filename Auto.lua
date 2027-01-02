local _, ns = ...
local L = ns.L

local Auto = {}
ns.Auto = Auto

local CAPITALS, PREFIXES, SUFFIXES, LOWER = {}, {}, {}, {}
for _, locale in ipairs({ "enUS", "esES" }) do
	local cities = ns.CityNames and ns.CityNames[locale] or {}
	for _, name in ipairs(cities.names or {}) do
		CAPITALS[name] = true
	end
	for _, prefix in ipairs(cities.prefixes or {}) do
		PREFIXES[#PREFIXES + 1] = prefix
	end
	for _, suffix in ipairs(cities.suffixes or {}) do
		SUFFIXES[#SUFFIXES + 1] = suffix
	end
	for upper, lower in pairs(cities.lower or {}) do
		LOWER[upper] = lower
	end
end

local function Normalize(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	local text = name:lower()
	for upper, lower in pairs(LOWER) do
		text = text:gsub(upper, lower)
	end
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	for _, prefix in ipairs(PREFIXES) do
		if text:sub(1, #prefix) == prefix then
			text = text:sub(#prefix + 1)
		end
	end
	for _, suffix in ipairs(SUFFIXES) do
		if #text > #suffix and text:sub(-#suffix) == suffix then
			text = text:sub(1, -#suffix - 1)
		end
	end
	return text
end

local function IsCapitalName(name)
	local key = Normalize(name)
	return key ~= nil and CAPITALS[key] == true
end
Auto.IsCapitalName = IsCapitalName

local function Resting()
	if IsResting then
		local ok, resting = pcall(IsResting)
		return ok and resting and true or false
	end
	return false
end

function Auto.InCapital()
	if ns.Profiles and ns.Profiles.InInstance() then
		return false
	end
	local zone = GetRealZoneText and GetRealZoneText() or nil
	if IsCapitalName(zone) then
		return true, zone
	end
	if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
		local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
		local depth = 0
		while ok and mapID and depth < 2 do
			local okInfo, info = pcall(C_Map.GetMapInfo, mapID)
			if not okInfo or type(info) ~= "table" then
				break
			end
			if IsCapitalName(info.name) then
				if Resting() then
					return true, info.name
				end
				return false
			end
			mapID = info.parentMapID
			depth = depth + 1
		end
	end
	return false
end

local override = false
local overrideInCapital = false
local autoApplied = nil
local pendingCombat = false
local loginPending = false
local token = 0

function Auto.ClearOverride()
	override = false
	autoApplied = nil
end

function Auto.NoteManualPick()
	autoApplied = nil
	local db = ns.db
	if db and db.auto then
		override = true
		overrideInCapital = Auto.InCapital() and true or false
		return true
	end
	override = false
	return false
end

function Auto.Evaluate()
	local db = ns.db
	if not db or not db.base then
		return
	end
	if ns.Bench and ns.Bench.IsRunning() then
		return
	end
	if ns.InCombat() then
		pendingCombat = true
		return
	end
	local login = loginPending
	loginPending = false
	if not db.auto then
		if login and db.active ~= db.base and db.active ~= nil then
			db.currentSnapshot = nil
			ns.Profiles.Apply(db.base, { quiet = true })
			ns.Print(L.AUTO_DEFAULT_ACTIVATED:format(ns.Profiles.Name(db.base)))
		end
		return
	end
	local inCapital, where = Auto.InCapital()
	inCapital = inCapital and true or false
	if override then
		if inCapital == overrideInCapital then
			return
		end
		override = false
	end
	local want = inCapital and "city" or db.base
	if db.active == want then
		return
	end
	db.currentSnapshot = nil
	autoApplied = want
	ns.Profiles.Apply(want, { quiet = true })
	if inCapital then
		ns.Print(L.AUTO_CAPITAL:format(tostring(where or "?"), ns.Profiles.Name("city")))
	else
		ns.Print(L.AUTO_OUTSIDE:format(ns.Profiles.Name(want)))
	end
end

function Auto.Schedule(delay)
	token = token + 1
	local mine = token
	ns.After(delay or 2, function()
		if mine == token then
			Auto.Evaluate()
		end
	end)
end

function Auto.Toggle(state)
	local db = ns.db
	if not db then
		return
	end
	if state == nil then
		state = not db.auto
	end
	state = state and true or false
	if state == db.auto then
		if ns.UI and ns.UI.Refresh then
			ns.UI.Refresh()
		end
		return
	end
	if ns.State then
		ns.State.Push(state and L.UNDO_AUTO_ON or L.UNDO_AUTO_OFF)
	end
	db.auto = state
	override = false
	if db.auto then
		ns.Print(L.AUTO_ON)
		Auto.Schedule(0.5)
	else
		ns.Print(L.AUTO_OFF)
		if db.base and db.active == "city" and autoApplied == "city" and db.base ~= "city" then
			ns.Profiles.Apply(db.base)
		end
		autoApplied = nil
	end
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
end

ns.Listen("ZONE_CHANGED_NEW_AREA", function()
	Auto.Schedule(2)
end)
ns.Listen("PLAYER_UPDATE_RESTING", function()
	Auto.Schedule(2)
end)

local NIGHT_FROM, NIGHT_TO = 20, 6
local PERIOD_TICK = 60
Auto.NIGHT_FROM, Auto.NIGHT_TO, Auto.PERIOD_TICK = NIGHT_FROM, NIGHT_TO, PERIOD_TICK
local diel = { registered = false, count = 0, last = nil }
local watchToken, watching = 0, false

local function DayTimeState()
	if type(C_DateAndTime) ~= "table" or type(C_DateAndTime.IsDayTime) ~= "function" then
		return nil
	end
	local ok, isDay = pcall(C_DateAndTime.IsDayTime)
	if not ok then
		return "error"
	end
	if type(isDay) ~= "boolean" then
		return "other"
	end
	return isDay and "day" or "night"
end

local function GameClock()
	if type(GetGameTime) ~= "function" then
		return nil
	end
	local ok, hour, minute = pcall(GetGameTime)
	hour = ok and tonumber(hour) or nil
	if not hour then
		return nil
	end
	return hour, tonumber(minute) or 0
end

function Auto.NightInfo()
	local state = DayTimeState()
	if state == "day" or state == "night" then
		return state == "night", "C_DateAndTime.IsDayTime"
	end
	local hour = GameClock()
	if hour then
		return hour >= NIGHT_FROM or hour < NIGHT_TO, L.NIGHT_SOURCE_CLOCK
	end
	return nil, L.NIGHT_SOURCE_NONE
end

function Auto.IsNight()
	return (Auto.NightInfo()) == true
end

local DAY_MINUTES = 24 * 60
local WINDOWS = { "dawn", "dusk" }
local WINDOW_DEFAULTS = { dawn = { from = 5 * 60, to = 8 * 60 }, dusk = { from = 17 * 60, to = 20 * 60 } }
Auto.WINDOWS, Auto.WINDOW_DEFAULTS, Auto.DAY_MINUTES = WINDOWS, WINDOW_DEFAULTS, DAY_MINUTES
local forced = false

local function Minute(value, isEnd)
	value = tonumber(value)
	if not value then
		return nil
	end
	value = math.floor(value + 0.5)
	if value < 0 or value > (isEnd and DAY_MINUTES or DAY_MINUTES - 1) then
		return nil
	end
	return value
end

function Auto.CleanWindows(saved)
	if type(saved) ~= "table" then
		return nil
	end
	local out
	for _, id in ipairs(WINDOWS) do
		local window = saved[id]
		local from = type(window) == "table" and Minute(window.from) or nil
		local to = type(window) == "table" and Minute(window.to, true) or nil
		if from and to and (from ~= WINDOW_DEFAULTS[id].from or to ~= WINDOW_DEFAULTS[id].to) then
			out = out or {}
			out[id] = { from = from, to = to }
		end
	end
	return out
end

function Auto.IsWindow(id)
	return type(id) == "string" and WINDOW_DEFAULTS[id] ~= nil
end

function Auto.Window(id)
	local default = WINDOW_DEFAULTS[id]
	if not default then
		return nil
	end
	local saved = ns.db and type(ns.db.lowSunWindows) == "table" and ns.db.lowSunWindows[id] or nil
	local from = type(saved) == "table" and Minute(saved.from) or nil
	local to = type(saved) == "table" and Minute(saved.to, true) or nil
	if from and to then
		return from, to
	end
	return default.from, default.to
end

function Auto.SetWindow(id, from, to)
	local db = ns.db
	from, to = Minute(from), Minute(to, true)
	if not db or not WINDOW_DEFAULTS[id] or not from or not to then
		return false
	end
	local windows = type(db.lowSunWindows) == "table" and db.lowSunWindows or {}
	windows[id] = { from = from, to = to }
	db.lowSunWindows = Auto.CleanWindows(windows)
	return true
end

function Auto.ValidWindow(from, to)
	return Minute(from) ~= nil and Minute(to, true) ~= nil
end

function Auto.InWindow(now, from, to)
	if from == to then
		return false
	end
	if from < to then
		return now >= from and now < to
	end
	return now >= from or now < to
end

function Auto.ClockText(minutes)
	minutes = tonumber(minutes) or 0
	return ("%02d:%02d"):format(math.floor(minutes / 60), minutes % 60)
end

function Auto.ParseClock(text, isEnd)
	text = tostring(text or ""):gsub("%s+", "")
	local hour, minute = text:match("^(%d%d?)[:.h](%d%d)$")
	if not hour then
		hour, minute = text:match("^(%d%d?)h?$"), "0"
	end
	hour, minute = tonumber(hour), tonumber(minute)
	if not hour or not minute or minute > 59 then
		return nil
	end
	return Minute(hour * 60 + minute, isEnd)
end

function Auto.LowSunInfo()
	local db = ns.db
	local hour, minute = GameClock()
	local info = { hour = hour, minute = minute, active = false, reason = "off" }
	if forced then
		info.active, info.reason = true, "trial"
	elseif not db or db.lowSunAuto ~= true then
		info.reason = "off"
	elseif not db.active then
		info.reason = "paused"
	elseif ns.Profiles and ns.Profiles.InInstance() then
		info.reason = "instance"
	elseif not hour then
		info.reason = "noclock"
	else
		info.reason = "outside"
		local now = hour * 60 + minute
		for _, id in ipairs(WINDOWS) do
			local from, to = Auto.Window(id)
			if Auto.InWindow(now, from, to) then
				info.active, info.reason, info.window = true, "window", id
				break
			end
		end
	end
	return info
end

function Auto.ForceLowSun(state)
	forced = state and true or false
end

function Auto.LowSunForced()
	return forced
end

local SCHEDULE = {
	{
		id = "lowsun",
		enabled = function(db)
			return db.lowSunAuto == true or forced
		end,
		active = function()
			return Auto.LowSunInfo().active
		end,
	},
	{
		id = "night",
		enabled = function(db)
			return db.nightAuto == true
		end,
		active = Auto.IsNight,
	},
}

function Auto.Scheduled()
	local db = ns.db
	if not db then
		return false
	end
	for _, period in ipairs(SCHEDULE) do
		if period.enabled(db) then
			return true
		end
	end
	return false
end

function Auto.Period(except)
	local db = ns.db
	if db then
		for _, period in ipairs(SCHEDULE) do
			if period.id ~= except and period.enabled(db) and period.active() then
				return period.id
			end
		end
	end
	return "day"
end

function Auto.CheckPeriod()
	local db, P = ns.db, ns.Profiles
	if not db or not P or not db.active then
		return false
	end
	if not Auto.Scheduled() and db.appliedPeriod ~= "lowsun" then
		return false
	end
	if P.TrialActive() or ns.IsPending("look") then
		return false
	end
	if ns.Bench and ns.Bench.IsRunning() then
		return false
	end
	local applied, period = db.appliedPeriod or "day", P.Period()
	if applied == period then
		return false
	end
	if (applied == "lowsun" or period == "lowsun") and ns.Setup and ns.Setup.IsRunning() then
		return false
	end
	P.ApplyPeriod()
	return true
end

local function PeriodTick(mine)
	if mine ~= watchToken or not Auto.Scheduled() then
		if mine == watchToken then
			watching = false
		end
		return
	end
	Auto.CheckPeriod()
	ns.After(PERIOD_TICK, function()
		PeriodTick(mine)
	end)
end

function Auto.PeriodWatch()
	local want = Auto.Scheduled()
	if want == watching then
		return
	end
	watchToken = watchToken + 1
	watching = want
	if want then
		local mine = watchToken
		ns.After(PERIOD_TICK, function()
			PeriodTick(mine)
		end)
	end
end

function Auto.NightStatus()
	local night, source = Auto.NightInfo()
	local hour, minute = GameClock()
	return {
		night = night, source = source, dayTime = DayTimeState(),
		hour = hour, minute = minute,
		event = diel.registered, eventCount = diel.count, eventLast = diel.last,
		watching = watching, period = Auto.Period(), lowSun = Auto.LowSunInfo(),
	}
end

diel.registered = ns.Listen("DIEL_CYCLE_CHANGED", function(...)
	diel.count = diel.count + 1
	local parts = {}
	for index = 1, select("#", ...) do
		parts[#parts + 1] = tostring((select(index, ...)))
	end
	diel.last = #parts > 0 and table.concat(parts, ", ") or L.NIGHT_SOURCE_NONE
	ns.After(0.5, Auto.CheckPeriod)
	ns.After(5, Auto.CheckPeriod)
end) and true or false

local entered = false
ns.Listen("PLAYER_ENTERING_WORLD", function()
	if not entered then
		entered = true
		loginPending = true
		ns.After(3.5, function()
			if ns.Profiles and ns.Profiles.FinishStaleTrial then
				ns.Profiles.FinishStaleTrial()
			end
			if ns.Profiles and ns.Profiles.RecoverLowSun then
				ns.Profiles.RecoverLowSun()
			end
			if ns.Profiles and ns.Profiles.HoldFogLevel then
				ns.Profiles.HoldFogLevel()
			end
			Auto.CheckPeriod()
			Auto.PeriodWatch()
		end)
	elseif ns.db and ns.db.lowSunAuto == true then
		ns.After(3.5, Auto.CheckPeriod)
	end
	Auto.Schedule(3)
end)
ns.Listen("PLAYER_REGEN_ENABLED", function()
	if pendingCombat then
		pendingCombat = false
		Auto.Schedule(1)
	end
end)
