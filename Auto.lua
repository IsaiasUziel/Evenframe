-- Evenframe: automatic city mode and the period scheduler (automatic night).
-- In a capital it applies City; on leaving it goes back to the default profile. It waits
-- about 2 s after each zone change (debounce), never acts in combat (it waits until after)
-- and does not re-apply when the right profile is already active.
-- Periods: works out which period of game time is in force (day, or night with automatic
-- night on) and, when that changes, sets the image look of the new period (see the end of
-- this file and Image.lua).

local _, ns = ...
local L = ns.L

local Auto = {}
ns.Auto = Auto

-- Capital names come from the locale files (ns.CityNames), in every language the addon
-- ships, so a capital is recognised whatever language the game client runs in. Names are
-- compared in lower case and without the prefixes and suffixes each language lists
-- ("the ", " city"...).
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
	-- Upper-case letters outside ASCII that string.lower leaves alone.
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

-- Returns true and the name when the player is in a capital.
-- 1) The name of the real zone (GetRealZoneText): enough by itself.
-- 2) Otherwise the player's map (and its parent): this also requires a resting area
--    (IsResting), so maps with similar names are not mistaken for a capital.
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

-- Manual pick: respected while the player stays where it was made (inside or outside a
-- capital). On crossing the boundary, the automatic mode rules again. Not kept between
-- sessions: on login the default profile rules.
local override = false
local overrideInCapital = false
local autoApplied = nil -- profile set by the automatic mode (nil when the player picked it)
local pendingCombat = false
local loginPending = false -- first evaluation of the session (login or reload)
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

-- On the first evaluation of the session, with the automatic mode off, the default profile
-- is applied all the same.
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
	-- Automatic change: not stacked for undo, but no longer "the saved setup".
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
		-- If the automatic mode left it on City, go back to the default profile.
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

---------------------------------------------------------------------------
-- Periods
--
-- "day" is the period in force unless a scheduled period takes over. A scheduled period has
-- a switch the player controls (enabled) and a test on game time (active); the list is in
-- order of precedence and the first one that is switched on and active wins. Automatic night
-- is the only scheduled period today. The scheduler itself (Auto.Period, Auto.CheckPeriod,
-- Auto.PeriodWatch) knows nothing about night: a new period is one more entry in SCHEDULE
-- plus its row in Image.lua.
--
-- Is it day or night in the game? Sources, in this order, all protected (type check and pcall):
--   1) C_DateAndTime.IsDayTime(), when it exists and returns a boolean: the same fact the
--      day/night indicator of the minimap uses.
--   2) The DIEL_CYCLE_CHANGED event, when the client lets it be registered: it does not say
--      what it changed to, so it only serves as a nudge to look again at once instead of
--      waiting for the minute.
--   3) The server time (GetGameTime): night from 20:00 to 05:59.
-- Plus a cheap check every 60 s as a safety net, which only runs while a scheduled period is
-- switched on.
--
-- When the period changes, the look of the new period is written: no undo step, one chat
-- line at most, after combat if need be. It does not act while the addon is paused, during a
-- measurement or while a look is on trial (the 15 s countdown).
---------------------------------------------------------------------------

local NIGHT_FROM, NIGHT_TO = 20, 6
local PERIOD_TICK = 60
Auto.NIGHT_FROM, Auto.NIGHT_TO, Auto.PERIOD_TICK = NIGHT_FROM, NIGHT_TO, PERIOD_TICK
local diel = { registered = false, count = 0, last = nil }
local watchToken, watching = 0, false

-- "day", "night", "error", "other" (it did not return a boolean) or nil when the function
-- does not exist.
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

-- Server hour and minute (nil when they cannot be read).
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

-- Is it night? true / false (nil when there is no way to know) and where the fact comes from.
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

-- Scheduled periods, in order of precedence.
--   enabled(db)  the player switched it on
--   active()     game time is inside it now
local SCHEDULE = {
	{
		id = "night",
		enabled = function(db)
			return db.nightAuto == true
		end,
		active = Auto.IsNight,
	},
}

-- Is any scheduled period switched on?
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

-- The period in force now: the first scheduled one that is switched on and active, or "day".
function Auto.Period()
	local db = ns.db
	if db then
		for _, period in ipairs(SCHEDULE) do
			if period.enabled(db) and period.active() then
				return period.id
			end
		end
	end
	return "day"
end

-- When the period changed, applies its look. Returns true when it asked for the change.
function Auto.CheckPeriod()
	local db, P = ns.db, ns.Profiles
	if not db or not P or not Auto.Scheduled() or not db.active then
		return false
	end
	if P.TrialActive() or ns.IsPending("look") then
		return false -- the countdown rules; when it ends the look of the current period is set
	end
	if ns.Bench and ns.Bench.IsRunning() then
		return false
	end
	if (db.appliedPeriod or "day") == P.Period() then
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

-- Starts or stops the 60 s check according to whether a scheduled period is switched on.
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

-- For /ef diag and the panel.
function Auto.NightStatus()
	local night, source = Auto.NightInfo()
	local hour, minute = GameClock()
	return {
		night = night, source = source, dayTime = DayTimeState(),
		hour = hour, minute = minute,
		event = diel.registered, eventCount = diel.count, eventLast = diel.last,
		watching = watching, period = Auto.Period(),
	}
end

-- (2) The game announces the change: look at once, and again a little later in case the
-- IsDayTime fact takes a moment to update.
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
		-- On login: a look left on trial goes back, and with a scheduled period switched on
		-- the look of the period in force is set and the 60 s check starts.
		ns.After(3.5, function()
			if ns.Profiles and ns.Profiles.FinishStaleTrial then
				ns.Profiles.FinishStaleTrial()
			end
			Auto.CheckPeriod()
			Auto.PeriodWatch()
		end)
	end
	Auto.Schedule(3)
end)
ns.Listen("PLAYER_REGEN_ENABLED", function()
	if pendingCombat then
		pendingCombat = false
		Auto.Schedule(1)
	end
end)
