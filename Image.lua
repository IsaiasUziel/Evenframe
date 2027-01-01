local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar
local P = ns.Profiles

local Lookup, Remember, PushUndo, Busy, Refresh = P.Lookup, P.Remember, P.PushUndo, P.Busy, P.Refresh
local AA_FXAA_HIGH, FSR = P.AA_DEFAULT, P.RESAMPLE_DEFAULT
local SHARPNESS_DEFAULT = P.SHARPNESS_DEFAULT
local GREY, EFFECTS = P.GREY, P.EFFECT_NAMES

local PICTURE = {
	Brightness = { 0, 100, 1 },
	Contrast = { 0, 100, 1 },
	Gamma = { 0.3, 2.8, 0.05 },
	ResampleSharpness = { P.SHARPNESS_MIN, P.SHARPNESS_MAX, 0.1 },
}
P.PICTURE_RANGES = PICTURE

P.LOOKS = {
	neutral = { nameKey = "LOOK_NEUTRAL", tipKey = "LOOK_NEUTRAL_TIP", Brightness = 50, Contrast = 50, Gamma = 1.0 },
	vivid = { nameKey = "LOOK_VIVID", tipKey = "LOOK_VIVID_TIP", Brightness = 50, Contrast = 65, Gamma = 1.0 },
	night = { nameKey = "LOOK_NIGHT", tipKey = "LOOK_NIGHT_TIP", Brightness = 55, Contrast = 55, Gamma = 1.25 },
	lowsun = { nameKey = "LOOK_LOWSUN", tipKey = "LOOK_LOWSUN_TIP", Brightness = 48, Contrast = 45, Gamma = 0.95 },
}
P.LOOK_ORDER = { "custom", "neutral", "vivid", "night", "lowsun" }
P.NEUTRAL = { Brightness = P.LOOKS.neutral.Brightness, Contrast = P.LOOKS.neutral.Contrast,
	Gamma = P.LOOKS.neutral.Gamma, ResampleSharpness = SHARPNESS_DEFAULT }

local function Round2(value)
	return math.floor(value * 100 + 0.5) / 100
end

local function Snap(name, value)
	local range = PICTURE[name]
	value = math.max(range[1], math.min(range[2], value))
	value = range[1] + math.floor((value - range[1]) / range[3] + 0.5) * range[3]
	if range[3] < 1 then
		value = Round2(value)
	end
	return value
end

local function DropSharpnessOverride()
	local db = ns.db
	if db and type(db.overrides) == "table" and db.overrides.ResampleSharpness ~= nil then
		db.overrides.ResampleSharpness = nil
		db.overrideBase.ResampleSharpness = nil
		ns.Print(L.SHARPNESS_OVERRIDE_DROPPED)
	end
end

local LOOK_KEYS = { "Brightness", "Contrast", "Gamma" }
local PERIODS = {
	day = { slot = "Day", look = "custom", nameKey = "PERIOD_DAY", suffixKey = "PERIOD_SUFFIX_DAY" },
	night = { slot = "Night", look = "night", nameKey = "PERIOD_NIGHT", suffixKey = "PERIOD_SUFFIX_NIGHT" },
	lowsun = { slot = "LowSun", look = "lowsun", nameKey = "PERIOD_LOWSUN", suffixKey = "PERIOD_SUFFIX_LOWSUN" },
}
local SLOT = {}
for id, period in pairs(PERIODS) do
	SLOT[id] = period.slot
end
local NIGHT_LOOK_DEFAULT, LOWSUN_LOOK_DEFAULT = PERIODS.night.look, PERIODS.lowsun.look

function P.IsPeriod(id)
	return type(id) == "string" and PERIODS[id] ~= nil
end

function P.PeriodName(period)
	return L[(PERIODS[period] or PERIODS.day).nameKey]
end

function P.IsLook(id)
	return id == "custom" or (type(id) == "string" and P.LOOKS[id] ~= nil)
end

function P.LookName(id)
	if id == "custom" then
		return L.LOOK_CUSTOM
	end
	local look = type(id) == "string" and P.LOOKS[id] or nil
	return look and L[look.nameKey] or "?"
end

function P.LookTip(id)
	local look = type(id) == "string" and P.LOOKS[id] or nil
	return look and L[look.tipKey] or nil
end

local LOOK_ALIASES = {
	custom = "custom", neutral = "neutral", vivid = "vivid", night = "night", lowsun = "lowsun", sun = "lowsun",
}
function P.LookFromInput(text)
	local word = ns.Plain(text):gsub("[%s_%-]+", "")
	return LOOK_ALIASES[word] or ns.Alias("looks", word)
end

local function CleanLook(look)
	if type(look) ~= "table" then
		return nil
	end
	local out = {}
	for _, name in ipairs(LOOK_KEYS) do
		local value = tonumber(look[name])
		if not value then
			return nil
		end
		local range = PICTURE[name]
		out[name] = Round2(math.max(range[1], math.min(range[2], value)))
	end
	return out
end
P.CleanLook = CleanLook

local function CurrentPicture()
	local look = {}
	for _, name in ipairs(LOOK_KEYS) do
		look[name] = Cvar.Read(name)
	end
	return CleanLook(look)
end

function P.Period()
	local period = ns.Auto and ns.Auto.Period and ns.Auto.Period() or nil
	return P.IsPeriod(period) and period or "day"
end

function P.Style(period)
	local def = PERIODS[period] or PERIODS.day
	local chosen = (ns.db or {})["look" .. def.slot]
	return P.IsLook(chosen) and chosen or def.look
end

function P.LookValues(period, style)
	period = period or P.Period()
	style = style or P.Style(period)
	local preset = P.LOOKS[style]
	if preset then
		return { Brightness = preset.Brightness, Contrast = preset.Contrast, Gamma = preset.Gamma }
	end
	local db = ns.db or {}
	return CleanLook(db["custom" .. SLOT[period]]) or CurrentPicture()
		or { Brightness = P.NEUTRAL.Brightness, Contrast = P.NEUTRAL.Contrast, Gamma = P.NEUTRAL.Gamma }
end

local LOWSUN_BLOOM = 0.5
local SUN_SHADOW_MODE = { off = false, basic = 1, full = 2 }
local SUN_SHADOW_KEYS = { off = "SUN_SHADOWS_OFF", basic = "SUN_SHADOWS_BASIC", full = "SUN_SHADOWS_FULL" }
local SUN_SHADOWS_DEFAULT = "off"
P.LOWSUN_BLOOM, P.SUN_SHADOWS_DEFAULT = LOWSUN_BLOOM, SUN_SHADOWS_DEFAULT
P.SUN_SHADOW_ORDER = { "off", "basic", "full" }
P.SUN_SHADOW_MODE = SUN_SHADOW_MODE

function P.NormalPeriod()
	local period = ns.Auto and ns.Auto.Period and ns.Auto.Period("lowsun") or nil
	return P.IsPeriod(period) and period or "day"
end

function P.LowSunInForce()
	return ns.db ~= nil and ns.db.appliedPeriod == "lowsun"
end

local function ChosenSunBloom()
	local value = ns.db and tonumber(ns.db.lowSunBloom)
	if not value or value < 0 or value > 1 then
		return nil
	end
	return math.floor(value * 10 + 0.5) / 10
end

local function NormalBloom()
	local bloom = P.Bloom()
	if bloom ~= nil then
		return bloom
	end
	return Lookup(ns.db and ns.db.previous, "bloomUserMult")
end

local function CappedByNormalBloom(value)
	local normal = tonumber(NormalBloom())
	if normal == nil and not P.LowSunInForce() then
		normal = tonumber(Cvar.Read("bloomUserMult"))
	end
	return normal and math.min(value, normal) or value
end

function P.LowSunBloom()
	return CappedByNormalBloom(ChosenSunBloom() or LOWSUN_BLOOM)
end

function P.IsSunShadows(value)
	return type(value) == "string" and SUN_SHADOW_MODE[value] ~= nil
end

function P.SunShadows()
	local value = ns.db and ns.db.lowSunShadows
	return P.IsSunShadows(value) and value or SUN_SHADOWS_DEFAULT
end

function P.SunShadowsName(value)
	return L[SUN_SHADOW_KEYS[value] or SUN_SHADOW_KEYS[SUN_SHADOWS_DEFAULT]]
end

function P.SunShadowStatus(id)
	local wanted = SUN_SHADOW_MODE[P.SunShadows()]
	if not wanted then
		return "off"
	end
	if id == "city" then
		return "city", wanted
	end
	if not Cvar.Has("shadowMode") then
		return "missing", wanted
	end
	local base, saving = P.ShadowBase()
	if base == nil then
		return "own", wanted
	end
	if base >= wanted then
		return "enough", wanted, base, saving
	end
	return "rules", wanted, base, saving
end

function P.SunShadowNotes()
	local db = ns.db or {}
	local status, _, base, saving = P.SunShadowStatus(db.active or db.base or "")
	if status == "off" then
		return { { text = L.SUN_SHADOWS_OFF_NOTE } }
	elseif status == "city" then
		return { { text = L.SUN_SHADOWS_CITY } }
	elseif status == "missing" then
		return { { text = L.SUN_SHADOWS_MISSING } }
	elseif status ~= "rules" then
		return { { text = L.SUN_SHADOWS_NOT_NEEDED } }
	end
	local notes = {}
	if saving then
		notes[#notes + 1] = { text = L.SUN_SHADOWS_OVER_LAB:format(Cvar.Text(base)), overLab = true }
	end
	notes[#notes + 1] = { text = L.SUN_SHADOWS_COST }
	return notes
end

function P.SunShadowMode(id)
	if not P.LowSunInForce() or not P.DEF[id] then
		return nil
	end
	local status, wanted = P.SunShadowStatus(id)
	return status == "rules" and wanted or nil
end

function P.BloomInForce()
	if P.LowSunInForce() then
		return P.LowSunBloom()
	end
	return P.Bloom()
end

function P.AdoptLook()
	local db = ns.db
	if not db or CleanLook(db.customDay) then
		return false
	end
	local look = CurrentPicture()
	if not look then
		return false
	end
	db.customDay = look
	if not P.IsLook(db.lookDay) then
		db.lookDay = "custom"
	end
	return true
end

local function ClaimPeriod(period)
	local db = ns.db
	local applied = db.appliedPeriod or "day"
	if applied == period or (applied ~= "lowsun" and period ~= "lowsun") then
		db.appliedPeriod = period
	end
end

function P.SettlePeriod()
	local db = ns.db
	if db and db.appliedPeriod == "lowsun" and P.Period() ~= "lowsun" then
		db.appliedPeriod = P.Period()
	end
end

function P.AdoptLookFrom(values)
	local db = ns.db
	if not db then
		return false
	end
	local look = {}
	for _, name in ipairs(LOOK_KEYS) do
		look[name] = Lookup(values, name)
	end
	look = CleanLook(look)
	if not look then
		return false
	end
	local period = P.Period()
	if period == "lowsun" then
		period = P.NormalPeriod()
		db["custom" .. SLOT[period]] = look
		db["look" .. SLOT[period]] = "custom"
		return true
	end
	db["custom" .. SLOT[period]] = look
	db["look" .. SLOT[period]] = "custom"
	ClaimPeriod(period)
	return true
end

local TRIAL_SECONDS = 15
P.TRIAL_SECONDS = TRIAL_SECONDS
local trial = nil
local trialToken = 0

function P.TrialActive()
	return trial ~= nil
end

function P.TrialKind()
	return trial and (trial.kind or "look") or nil
end

function P.TrialInfo()
	if trial then
		return trial.style, trial.left, trial.period
	end
	return nil
end

local function EndTrial()
	local done = trial
	trial = nil
	if ns.db then
		ns.db.lookTrial = nil
	end
	if done and done.kind == "lowsun" and ns.Auto and ns.Auto.ForceLowSun then
		ns.Auto.ForceLowSun(false)
	end
	return done
end

function P.PushUndoLook(label)
	local done = trial and EndTrial() or nil
	if done and ns.State and ns.State.Push then
		ns.State.Push(label, done.before)
	else
		PushUndo(label)
	end
end

local function CancelPendingPicture()
	for _, name in ipairs(LOOK_KEYS) do
		ns.CancelPending("picture:" .. name)
	end
end

local function SunChanges(changes, entering)
	local db = ns.db
	if Cvar.Has("bloomUserMult") then
		local bloom
		if entering then
			Remember({ "bloomUserMult" })
			bloom = P.LowSunBloom()
		else
			bloom = NormalBloom()
		end
		if bloom ~= nil then
			changes[#changes + 1] = { "bloomUserMult", bloom }
		end
	end
	if db.active and Cvar.Has("shadowMode") then
		local mode = P.SunShadowMode(db.active) or (P.ShadowBase())
		if mode ~= nil then
			changes[#changes + 1] = { "shadowMode", mode }
		end
	end
end

local function WriteLook(action, onDone, notice)
	return ns.WhenSafe("look", function()
		ns.Guard(function()
			local db = ns.db
			local period = P.Period()
			local was = db.appliedPeriod
			local look = P.LookValues(period)
			local changes = {
				{ "Brightness", look.Brightness }, { "Contrast", look.Contrast }, { "Gamma", look.Gamma },
			}
			db.appliedPeriod = period
			if period == "lowsun" or was == "lowsun" then
				SunChanges(changes, period == "lowsun")
				if action == L.ACTION_NIGHT then
					action = L.ACTION_LOWSUN
				end
			end
			local summary = ns.ApplyChanges(changes, nil, action or L.ACTION_LOOK)
			if onDone then
				onDone(summary, period)
			end
			Refresh()
		end)
	end, notice)
end

local function FollowLowSun()
	local db = ns.db
	local applied, period = db.appliedPeriod or "day", P.Period()
	if applied ~= period and (applied == "lowsun" or period == "lowsun") and ns.Auto and ns.Auto.CheckPeriod then
		ns.Auto.CheckPeriod()
	end
end

local function LookText(look)
	return L.LOOK_VALUES_TEXT:format(Cvar.Text(look.Brightness), Cvar.Text(look.Contrast), Cvar.Text(look.Gamma))
end
P.LookText = LookText

local function PeriodSuffix(period)
	if ns.Auto and ns.Auto.Scheduled and ns.Auto.Scheduled() then
		return L[(PERIODS[period] or PERIODS.day).suffixKey]
	end
	return ""
end

local function LookAction(id)
	return L.UNDO_LOOK:format(P.LookName(id))
end

local WINDOW_KEYS = { dawn = "LOWSUN_DAWN", dusk = "LOWSUN_DUSK" }

function P.SunWindowName(id)
	return L[WINDOW_KEYS[id] or WINDOW_KEYS.dawn]
end

function P.SunWindowsText()
	local Auto, parts = ns.Auto, {}
	for _, id in ipairs(Auto.WINDOWS) do
		local from, to = Auto.Window(id)
		parts[#parts + 1] = L.LOWSUN_WINDOW_TEXT:format(P.SunWindowName(id), Auto.ClockText(from), Auto.ClockText(to))
	end
	return table.concat(parts, ", ")
end

function P.SunNowText()
	local info = ns.Auto.LowSunInfo()
	local clock = info.hour and ("%02d:%02d"):format(info.hour, info.minute or 0) or nil
	if info.reason == "window" then
		return L.LOWSUN_NOW_WINDOW:format(clock, P.SunWindowName(info.window))
	elseif info.reason == "outside" then
		return L.LOWSUN_NOW_OUTSIDE:format(clock)
	elseif info.reason == "trial" then
		return L.LOWSUN_NOW_TRIAL
	elseif info.reason == "instance" then
		return L.LOWSUN_NOW_INSTANCE
	elseif info.reason == "paused" then
		return L.LOWSUN_NOW_PAUSED
	elseif info.reason == "noclock" then
		return L.LOWSUN_NOW_NOCLOCK
	end
	return L.LOWSUN_NOW_OFF
end

local SUN_FIELDS = { "lookLowSun", "customLowSun", "lowSunBloom", "lowSunShadows" }
local function SunFields()
	local db, out = ns.db, {}
	for _, key in ipairs(SUN_FIELDS) do
		out[key] = db[key]
	end
	out.customLowSun = CleanLook(db.customLowSun)
	return out
end

local function WatchPeriods()
	if ns.Auto and ns.Auto.PeriodWatch then
		ns.Auto.PeriodWatch()
	end
end

local function KeepLowSun()
	local db = ns.db
	local done = EndTrial()
	if ns.State and ns.State.Push then
		ns.State.Push(L.UNDO_LOWSUN_ON, done.before)
	end
	db.lowSunAuto = true
	ns.Print(L.LOWSUN_ON:format(P.SunWindowsText()))
	ns.Detail(L.LOWSUN_ON_NOW:format(P.SunNowText()))
	WriteLook(L.ACTION_LOWSUN)
	WatchPeriods()
	Refresh()
	return true
end

local function RevertLowSun(timeout)
	local db = ns.db
	local done = EndTrial()
	for _, key in ipairs(SUN_FIELDS) do
		db[key] = done.saved and done.saved[key] or nil
	end
	ns.Print(timeout and L.LOWSUN_TRY_UNCONFIRMED or L.LOWSUN_TRY_DISCARDED)
	WriteLook(L.ACTION_LOWSUN_BACK)
	WatchPeriods()
	Refresh()
	return true
end

function P.KeepLook()
	local db = ns.db
	if not db or not trial then
		return false
	end
	if trial.kind == "lowsun" then
		return KeepLowSun()
	end
	local done = EndTrial()
	if ns.State and ns.State.Push then
		ns.State.Push(LookAction(done.style), done.before)
	end
	db["look" .. SLOT[done.period]] = done.style
	ns.Print(L.LOOK_KEPT:format(P.LookName(done.style), PeriodSuffix(done.period)))
	WriteLook(LookAction(done.style))
	Refresh()
	return true
end

function P.RevertLook(timeout)
	if not ns.db or not trial then
		return false
	end
	if not timeout and Busy() then
		return false
	end
	if trial.kind == "lowsun" then
		return RevertLowSun(timeout)
	end
	local done = EndTrial()
	local back = P.LookName(P.Style(P.Period()))
	if timeout then
		ns.Print(L.LOOK_UNCONFIRMED:format(P.LookName(done.style), back))
	else
		ns.Print(L.LOOK_DISCARDED:format(P.LookName(done.style), back))
	end
	WriteLook(L.ACTION_LOOK_BACK:format(back))
	Refresh()
	return true
end

local function TrialTick(mine)
	if not trial or trial.token ~= mine then
		return
	end
	if not (ns.Bench and ns.Bench.IsRunning()) then
		trial.left = trial.left - 1
		if trial.left <= 0 then
			P.RevertLook(true)
			return
		end
		Refresh()
	end
	ns.After(1, function()
		TrialTick(mine)
	end)
end

function P.FinishStaleTrial()
	local db = ns.db
	if not db or not db.lookTrial or trial then
		return false
	end
	db.lookTrial = nil
	WriteLook(L.ACTION_LOOK_STALE, function(summary)
		if summary.changed > 0 then
			ns.Print(L.LOOK_STALE_NOTICE:format(P.LookName(P.Style(P.Period()))))
		end
	end)
	return true
end

local function PickLowSunTrialLook(id)
	local db = ns.db
	local key = "custom" .. SLOT.lowsun
	if id == "custom" and not CleanLook(db[key]) then
		db[key] = CurrentPicture()
	end
	db["look" .. SLOT.lowsun] = id
	trial.style, trial.left = id, TRIAL_SECONDS
	CancelPendingPicture()
	ns.Print(L.LOOK_SET:format(P.LookName(id), PeriodSuffix("lowsun"), LookText(P.LookValues("lowsun"))))
	WriteLook(LookAction(id))
	Refresh()
	return id
end

function P.SetLook(id)
	local db = ns.db
	if not db or not P.IsLook(id) or Busy() then
		return
	end
	P.AdoptLook()
	if trial and trial.kind == "lowsun" then
		return PickLowSunTrialLook(id)
	end
	FollowLowSun()
	local period = P.Period()
	local name = P.LookName(id)
	P.PushUndoLook(LookAction(id))
	local key = "custom" .. SLOT[period]
	if id == "custom" and not CleanLook(db[key]) then
		db[key] = CurrentPicture()
	end
	db["look" .. SLOT[period]] = id
	CancelPendingPicture()
	ns.Print(L.LOOK_SET:format(name, PeriodSuffix(period), LookText(P.LookValues(period))))
	WriteLook(LookAction(id), nil, L.COMBAT_LOOK)
	Refresh()
	return id
end

function P.TryLook(id)
	local db = ns.db
	if not db or not P.IsLook(id) or Busy() then
		return
	end
	P.AdoptLook()
	if trial and trial.kind == "lowsun" then
		return PickLowSunTrialLook(id)
	end
	if id == "custom" or ns.InCombat() then
		return P.SetLook(id)
	end
	FollowLowSun()
	local period = P.Period()
	if trial and trial.period ~= period then
		EndTrial()
	end
	local name = P.LookName(id)
	if not trial and id == P.Style(period) then
		CancelPendingPicture()
		WriteLook(LookAction(id))
		Refresh()
		return id
	end
	if trial and id == P.Style(period) then
		P.RevertLook()
		return id
	end
	if not trial then
		trial = { period = period, before = ns.State and ns.State.Capture(LookAction(id)) or nil }
	end
	trialToken = trialToken + 1
	trial.token, trial.style, trial.left = trialToken, id, TRIAL_SECONDS
	db.lookTrial = true
	CancelPendingPicture()
	local look = P.LookValues(period, id)
	ns.ApplyChanges({
		{ "Brightness", look.Brightness }, { "Contrast", look.Contrast }, { "Gamma", look.Gamma },
	}, nil, LookAction(id))
	ns.Print(L.LOOK_TRIAL:format(name, LookText(look), TRIAL_SECONDS, P.LookName(P.Style(period))))
	local mine = trialToken
	ns.After(1, function()
		TrialTick(mine)
	end)
	Refresh()
	return id
end

function P.SetNightAuto(state)
	local db = ns.db
	if not db or Busy() then
		return
	end
	if state == nil then
		state = db.nightAuto ~= true
	end
	state = state and true or false
	if state == (db.nightAuto == true) then
		Refresh()
		return
	end
	P.AdoptLook()
	P.PushUndoLook(state and L.UNDO_NIGHT_ON or L.UNDO_NIGHT_OFF)
	db.nightAuto = state
	CancelPendingPicture()
	if state then
		local night = ns.Auto and ns.Auto.NightInfo and ns.Auto.NightInfo()
		ns.Print(L.NIGHT_ON:format(P.LookName(P.Style("night")), P.LookName(P.Style("day")), P.PeriodName(P.Period())))
		if night == nil then
			ns.Detail(L.NIGHT_UNKNOWN_DETAIL)
		end
	else
		ns.Print(L.NIGHT_OFF:format(P.LookName(P.Style("day"))))
	end
	WriteLook(L.ACTION_NIGHT, nil, L.COMBAT_LOOK_LATER)
	if ns.Auto and ns.Auto.PeriodWatch then
		ns.Auto.PeriodWatch()
	end
	Refresh()
	return state
end

function P.ToggleNightAuto()
	return P.SetNightAuto(nil)
end

function P.SetLowSunAuto(state)
	local db = ns.db
	if not db or Busy() then
		return
	end
	if state == nil then
		state = db.lowSunAuto ~= true
	end
	state = state and true or false
	if state == (db.lowSunAuto == true) then
		Refresh()
		return
	end
	P.AdoptLook()
	P.PushUndoLook(state and L.UNDO_LOWSUN_ON or L.UNDO_LOWSUN_OFF)
	db.lowSunAuto = state or nil
	CancelPendingPicture()
	if state then
		Remember({ "bloomUserMult" })
		ns.Print(L.LOWSUN_ON:format(P.SunWindowsText()))
		ns.Detail(L.LOWSUN_ON_NOW:format(P.SunNowText()))
		if P.SunShadows() ~= "off" then
			ns.Detail(L.SUN_SHADOWS_SET:format(P.SunShadowsName(P.SunShadows())))
			for _, line in ipairs(P.SunShadowNotes()) do
				ns.Detail(line.text)
			end
		end
	else
		ns.Print(L.LOWSUN_OFF)
	end
	WriteLook(L.ACTION_LOWSUN, nil, L.COMBAT_LOOK_LATER)
	WatchPeriods()
	Refresh()
	return state
end

function P.ToggleLowSunAuto()
	return P.SetLowSunAuto(nil)
end

function P.TryLowSun()
	local db = ns.db
	if not db or Busy() then
		return false
	end
	local refusal = (ns.Setup and ns.Setup.IsRunning() and L.LOWSUN_TRY_SETUP)
		or (not db.active and L.LOWSUN_TRY_PAUSED)
		or (ns.InCombat() and L.LOWSUN_TRY_COMBAT)
		or (P.InInstance() and L.LOWSUN_TRY_INSTANCE)
		or nil
	if refusal then
		ns.Print(refusal)
		Refresh()
		return false
	end
	if trial and trial.kind == "lowsun" then
		trial.left = TRIAL_SECONDS
		Refresh()
		return true
	end
	if trial then
		P.RevertLook()
	end
	FollowLowSun()
	if P.Period() == "lowsun" then
		ns.Print(L.LOWSUN_TRY_ALREADY)
		Refresh()
		return false
	end
	P.AdoptLook()
	CancelPendingPicture()
	local before = ns.State and ns.State.Capture(L.UNDO_LOWSUN_ON) or nil
	trialToken = trialToken + 1
	trial = { kind = "lowsun", period = "lowsun", style = P.Style("lowsun"), token = trialToken,
		left = TRIAL_SECONDS, before = before, saved = SunFields() }
	db.lookTrial = true
	ns.Auto.ForceLowSun(true)
	WatchPeriods()
	WriteLook(L.ACTION_LOWSUN_TRY)
	ns.Print(L.LOWSUN_TRIAL:format(TRIAL_SECONDS))
	local mine = trialToken
	ns.After(1, function()
		TrialTick(mine)
	end)
	Refresh()
	return true
end

function P.SetSunShadows(value)
	local db = ns.db
	if not db or not P.IsSunShadows(value) or Busy() then
		return
	end
	if value == P.SunShadows() then
		Refresh()
		return value
	end
	if trial and trial.kind == "lowsun" then
		trial.left = TRIAL_SECONDS
	else
		PushUndo(L.UNDO_SUN_SHADOWS:format(P.SunShadowsName(value)))
	end
	db.lowSunShadows = value ~= SUN_SHADOWS_DEFAULT and value or nil
	ns.Print(L.SUN_SHADOWS_SET:format(P.SunShadowsName(value)))
	if value ~= "off" then
		for _, line in ipairs(P.SunShadowNotes()) do
			ns.Detail(line.text)
		end
	end
	if P.LowSunInForce() then
		WriteLook(L.ACTION_LOWSUN, nil, L.COMBAT_LOOK_LATER)
	end
	Refresh()
	return value
end

function P.SetSunWindow(id, from, to, live)
	local db, Auto = ns.db, ns.Auto
	if not db or not Auto or not Auto.IsWindow(id) or Busy() then
		return false
	end
	local oldFrom, oldTo = Auto.Window(id)
	from, to = from or oldFrom, to or oldTo
	if not Auto.ValidWindow(from, to) then
		ns.Print(L.LOWSUN_WINDOW_BAD)
		return false
	end
	if from == oldFrom and to == oldTo then
		Refresh()
		return true
	end
	if live and ns.State and ns.State.Touch then
		ns.State.Touch(L.UNDO_SUN_WINDOW)
	else
		PushUndo(L.UNDO_SUN_WINDOW)
	end
	Auto.SetWindow(id, from, to)
	if not live then
		ns.Print(L.LOWSUN_WINDOW_SET:format(P.SunWindowName(id), Auto.ClockText(from), Auto.ClockText(to)))
		if from == to then
			ns.Detail(L.LOWSUN_WINDOW_EMPTY)
		elseif db.lowSunAuto == true then
			ns.Detail(L.LOWSUN_ON_NOW:format(P.SunNowText()))
		end
	end
	Auto.CheckPeriod()
	Refresh()
	return true
end

function P.RecoverLowSun()
	local db = ns.db
	if not db or db.lowSunAuto ~= true or db.appliedPeriod == "lowsun" or P.Period() == "lowsun" then
		return false
	end
	if not P.LOOKS[P.Style("lowsun")] and not CleanLook(db.customLowSun) then
		return false
	end
	local now, sun, normal = CurrentPicture(), P.LookValues("lowsun"), P.LookValues(P.Period())
	if not now then
		return false
	end
	local function Same(a, b)
		for _, name in ipairs(LOOK_KEYS) do
			if not Cvar.Equal(a[name], b[name]) then
				return false
			end
		end
		return true
	end
	if Same(now, sun) and not Same(sun, normal) then
		db.appliedPeriod = "lowsun"
		return true
	end
	return false
end

function P.ApplyPeriod()
	return WriteLook(L.ACTION_NIGHT, function(summary, period)
		if summary.changed == 0 then
			return
		end
		local look = P.LookName(P.Style(period))
		if period == "lowsun" then
			local window = ns.Auto.LowSunInfo().window
			ns.Print(L.PERIOD_CHANGED_LOWSUN:format(window and P.SunWindowName(window) or P.PeriodName(period), look))
		else
			ns.Print(L.PERIOD_CHANGED:format(P.PeriodName(period), look))
		end
	end)
end

local function EditCustom(name, value)
	local db = ns.db
	P.AdoptLook()
	if trial and trial.kind == "lowsun" then
		trial.left = TRIAL_SECONDS
	elseif trial then
		P.KeepLook()
	end
	FollowLowSun()
	local period = P.Period()
	local applied = db.appliedPeriod or "day"
	local stale = applied ~= period and (applied == "lowsun" or period == "lowsun")
	local look = (not stale and not ns.InCombat() and CurrentPicture()) or P.LookValues(period)
	look[name] = value
	db["custom" .. SLOT[period]] = CleanLook(look)
	db["look" .. SLOT[period]] = "custom"
end

function P.SetPicture(name, value)
	value = tonumber(value)
	if not PICTURE[name] or not value or not ns.db then
		return
	end
	value = Snap(name, value)
	if name == "ResampleSharpness" then
		ns.db.sharpness = value
		DropSharpnessOverride()
	else
		EditCustom(name, value)
	end
	local key = "picture:" .. name
	local notice = not ns.IsPending(key) and L.COMBAT_PICTURE or nil
	return ns.WhenSafe(key, function()
		ns.Guard(function()
			ns.ApplyChanges({ { name, value } }, nil, L.ACTION_IMAGE)
		end)
	end, notice)
end

function P.SetSharpness(value)
	return P.SetPicture("ResampleSharpness", value)
end

function P.PictureValue(name)
	if name == "ResampleSharpness" then
		return P.Sharpness()
	end
	local value = tonumber(Cvar.Read(name))
	if not value then
		return P.NEUTRAL[name]
	end
	return value
end

function P.NeutralImage()
	local db = ns.db
	if not db then
		return
	end
	P.AdoptLook()
	P.PushUndoLook(L.UNDO_NEUTRAL_IMAGE)
	for name in pairs(PICTURE) do
		ns.CancelPending("picture:" .. name)
	end
	ns.CancelPending("look")
	return ns.WhenSafe("picture", function()
		ns.Guard(function()
			db.sharpness = SHARPNESS_DEFAULT
			DropSharpnessOverride()
			FollowLowSun()
			local period = P.Period()
			db["look" .. SLOT[period]] = "neutral"
			ClaimPeriod(period)
			local summary = ns.ApplyChanges({
				{ "Brightness", P.NEUTRAL.Brightness }, { "Contrast", P.NEUTRAL.Contrast },
				{ "Gamma", P.NEUTRAL.Gamma }, { "ResampleSharpness", SHARPNESS_DEFAULT },
			})
			if summary.changed > 0 then
				ns.Print(L.NEUTRAL_IMAGE_SET)
			else
				ns.Print(L.NEUTRAL_IMAGE_ALREADY)
			end
			Refresh()
		end)
	end, L.COMBAT_PICTURE)
end

local AA_KEYS = { [0] = "AA_NONE", [1] = "AA_LOW", [2] = "AA_HIGH" }
local RESAMPLE_KEYS = { [3] = "RESAMPLE_FSR", [2] = "RESAMPLE_BICUBIC", [1] = "RESAMPLE_BILINEAR" }
local WEATHER_KEYS = { [0] = "WEATHER_NONE", [1] = "WEATHER_LITTLE", [2] = "WEATHER_NORMAL", [3] = "WEATHER_HEAVY" }

function P.AntiAliasName(value)
	return AA_KEYS[value] and L[AA_KEYS[value]] or "?"
end

function P.ResampleName(value)
	return RESAMPLE_KEYS[value] and L[RESAMPLE_KEYS[value]] or "?"
end

function P.WeatherName(value)
	return WEATHER_KEYS[value] and L[WEATHER_KEYS[value]] or "?"
end

local LIVE = {
	bloom = { cvar = "bloomUserMult", min = 0, max = 1, step = 0.1 },
	camera = { cvar = "cameraDistanceMaxZoomFactor", min = 1, max = 2.6, step = 0.1 },
}
P.LIVE = LIVE

local function LiveNumber(key, value)
	local def = LIVE[key]
	value = tonumber(value)
	if not def or not value or value < def.min - 1e-6 or value > def.max + 1e-6 then
		return nil
	end
	return math.floor(value * 10 + 0.5) / 10
end

function P.Bloom()
	return LiveNumber("bloom", ns.db and ns.db.bloom)
end

function P.Camera()
	return LiveNumber("camera", ns.db and ns.db.camera)
end

function P.AlwaysSharpen()
	return ns.db ~= nil and ns.db.alwaysSharpen == true
end

function P.NoGrey()
	return ns.db ~= nil and ns.db.noGrey == true
end

function P.AntiAlias()
	local value = ns.db and ns.db.antialias
	if value == 0 or value == 1 then
		return value
	end
	return AA_FXAA_HIGH
end

function P.Resample()
	local value = ns.db and ns.db.resample
	if value == 1 or value == 2 then
		return value
	end
	return FSR
end

function P.Weather()
	local value = ns.db and ns.db.weather
	if value == 0 or value == 1 or value == 2 or value == 3 then
		return value
	end
	return nil
end

function P.MaskedBy(name)
	local db = ns.db
	local value = Lookup(db and db.overrides, name)
	if value ~= nil then
		return Cvar.Text(value)
	end
	return nil
end

function P.LiveValue(key)
	local def = LIVE[key]
	if not def then
		return nil
	end
	if key == "bloom" and ns.db and P.Period() == "lowsun" then
		return P.LowSunBloom()
	end
	local value = LiveNumber(key, ns.db and ns.db[key])
	if value == nil then
		value = tonumber(Cvar.Read(def.cvar))
	end
	if value == nil then
		value = tonumber(P.RuntimeDefault(def.cvar)) or def.max
	end
	return math.max(def.min, math.min(def.max, value))
end

function P.SetLive(key, value)
	local def = LIVE[key]
	value = tonumber(value)
	if not def or not value or not ns.db then
		return
	end
	value = math.max(def.min, math.min(def.max, value))
	value = math.floor(value * 10 + 0.5) / 10
	local slot, capped = key, false
	if key == "bloom" then
		if trial and trial.kind == "lowsun" then
			trial.left = TRIAL_SECONDS
		end
		FollowLowSun()
		if P.Period() == "lowsun" then
			slot = "lowSunBloom"
			local asked = value
			value = CappedByNormalBloom(asked)
			capped = value < asked
		end
	end
	Remember({ def.cvar })
	ns.db[slot] = value
	if capped then
		Refresh()
	end
	local pending = "pref:" .. key
	local notice = not ns.IsPending(pending) and L.COMBAT_PICTURE or nil
	return ns.WhenSafe(pending, function()
		ns.Guard(function()
			ns.ApplyChanges({ { def.cvar, value } }, nil, L.ACTION_IMAGE)
		end)
	end, notice)
end

local Reapply = P.Reapply

local function MaskNotice(name, what)
	local masked = P.MaskedBy(name)
	if masked ~= nil then
		ns.Detail(L.LAB_MASKS:format(what, masked))
	end
end

function P.SetAntiAlias(value)
	local db = ns.db
	value = tonumber(value)
	if not db or not AA_KEYS[value] or Busy() then
		return
	end
	if value == P.AntiAlias() then
		Refresh()
		return value
	end
	PushUndo(L.UNDO_ANTIALIAS:format(P.AntiAliasName(value)))
	db.antialias = value ~= AA_FXAA_HIGH and value or nil
	ns.Print(L.ANTIALIAS_SET:format(P.AntiAliasName(value)))
	MaskNotice("ffxAntiAliasingMode", L.MASK_ANTIALIAS)
	Reapply()
	return value
end

function P.SetResample(value)
	local db = ns.db
	value = tonumber(value)
	if not db or not RESAMPLE_KEYS[value] or Busy() then
		return
	end
	if value == P.Resample() then
		Refresh()
		return value
	end
	PushUndo(L.UNDO_RESAMPLE:format(P.ResampleName(value)))
	db.resample = value ~= FSR and value or nil
	ns.Print(L.RESAMPLE_SET:format(P.ResampleName(value)))
	MaskNotice("ResampleQuality", L.MASK_RESAMPLE)
	if db.active and P.Scale(db.active) >= 1 and not (db.dynamic == true and P.DynamicAvailable()) then
		ns.Detail(L.RESAMPLE_NOT_USED:format(P.Name(db.active)))
	end
	Reapply()
	return value
end

function P.SetAlwaysSharpen(state)
	local db = ns.db
	if not db or Busy() then
		return
	end
	state = state and true or false
	if state == P.AlwaysSharpen() then
		Refresh()
		return state
	end
	PushUndo(state and L.UNDO_SHARPEN_ALWAYS or L.UNDO_SHARPEN_SCALED)
	db.alwaysSharpen = state or nil
	if state then
		ns.Print(L.SHARPEN_ALWAYS_SET)
	else
		ns.Print(L.SHARPEN_SCALED_SET)
	end
	Reapply()
	return state
end

local WEATHER_NAMES = { "weatherDensity", "RAIDweatherDensity" }

function P.SetWeather(value)
	local db = ns.db
	if not db or Busy() then
		return
	end
	if value == "auto" then
		value = nil
	end
	if value ~= nil then
		value = tonumber(value)
		if not value or not WEATHER_KEYS[value] then
			return
		end
	end
	if value == P.Weather() then
		Refresh()
		return value
	end
	if value == nil then
		PushUndo(L.UNDO_WEATHER_AUTO)
		local base = type(db.weatherBase) == "table" and db.weatherBase or {}
		db.weather, db.weatherBase = nil, nil
		ns.Print(L.WEATHER_AUTO_SET)
		local changes = {}
		for _, name in ipairs(WEATHER_NAMES) do
			if base[name] ~= nil and Cvar.Has(name) then
				changes[#changes + 1] = { name, base[name] }
			end
		end
		ns.WhenSafe("pref:weather", function()
			ns.Guard(function()
				ns.ApplyChanges(changes, nil, L.ACTION_WEATHER)
				Refresh()
			end)
		end, L.COMBAT_LATER)
		Refresh()
		return nil
	end
	PushUndo(L.UNDO_WEATHER:format(P.WeatherName(value)))
	if P.Weather() == nil then
		db.weatherBase = {}
		for _, name in ipairs(WEATHER_NAMES) do
			local current = Cvar.Has(name) and Cvar.Read(name) or nil
			if current ~= nil then
				db.weatherBase[name] = tostring(current)
			end
		end
	end
	ns.CancelPending("pref:weather")
	db.weather = value
	ns.Print(L.WEATHER_SET:format(P.WeatherName(value), value))
	Reapply()
	return value
end

function P.SetNoGrey(state)
	local db = ns.db
	if not db or Busy() then
		return
	end
	state = state and true or false
	if state == P.NoGrey() then
		Refresh()
		return state
	end
	if state then
		PushUndo(L.UNDO_NO_GREY)
		Remember(GREY)
		ns.CancelPending("pref:grey")
		db.noGrey = true
		ns.Print(L.NO_GREY_SET)
		Reapply()
		return true
	end
	PushUndo(L.UNDO_GREY)
	db.noGrey = nil
	ns.Print(L.GREY_SET)
	local changes = {}
	for _, name in ipairs(GREY) do
		if Cvar.Has(name) then
			changes[#changes + 1] = { name, P.RuntimeDefault(name) or Lookup(db.previous, name) or 1 }
		end
	end
	ns.WhenSafe("pref:grey", function()
		ns.Guard(function()
			ns.ApplyChanges(changes, nil, L.UNDO_GREY)
			Refresh()
		end)
	end, L.COMBAT_LATER)
	Refresh()
	return false
end

local function CopyMap(map)
	if type(map) ~= "table" then
		return nil
	end
	local out = {}
	for key, value in pairs(map) do
		out[key] = value
	end
	return out
end

function P.SettledPicture(values)
	local sun = P.LowSunInForce()
	if not trial and not sun then
		return values
	end
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	local look = P.LookValues(sun and P.NormalPeriod() or P.Period())
	for _, name in ipairs(LOOK_KEYS) do
		if out[name] ~= nil then
			out[name] = Cvar.Text(look[name])
		end
	end
	if sun then
		local bloom = NormalBloom()
		if out.bloomUserMult ~= nil and bloom ~= nil then
			out.bloomUserMult = Cvar.Text(bloom)
		end
		local db = ns.db
		if out.shadowMode ~= nil and db.active and P.SunShadowMode(db.active) then
			out.shadowMode = Cvar.Text((P.ShadowBase()))
		end
	end
	return out
end

local function LowSunState()
	local db = ns.db or {}
	local state = {
		auto = db.lowSunAuto == true or nil,
		look = P.IsLook(db.lookLowSun) and db.lookLowSun ~= LOWSUN_LOOK_DEFAULT and db.lookLowSun or nil,
		custom = CleanLook(db.customLowSun),
		bloom = ChosenSunBloom(),
		shadows = P.SunShadows() ~= SUN_SHADOWS_DEFAULT and P.SunShadows() or nil,
		windows = ns.Auto and ns.Auto.CleanWindows and ns.Auto.CleanWindows(db.lowSunWindows) or nil,
	}
	if next(state) == nil then
		return nil
	end
	return state
end

function P.ImageState()
	local db = ns.db or {}
	local period = P.Period()
	if period == "lowsun" then
		period = P.NormalPeriod()
	end
	return {
		period = period,
		lowSun = LowSunState(),
		lookDay = P.Style("day"),
		lookNight = P.Style("night"),
		customDay = CleanLook(db.customDay),
		customNight = CleanLook(db.customNight),
		nightAuto = db.nightAuto == true,
		bloom = P.Bloom(),
		camera = P.Camera(),
		alwaysSharpen = P.AlwaysSharpen() or nil,
		noGrey = P.NoGrey() or nil,
		antialias = P.AntiAlias() ~= AA_FXAA_HIGH and P.AntiAlias() or nil,
		resample = P.Resample() ~= FSR and P.Resample() or nil,
		weather = P.Weather(),
		weatherBase = P.Weather() ~= nil and CopyMap(db.weatherBase) or nil,
	}
end

function P.RestoreImageState(image, cvars)
	local db = ns.db
	if not db then
		return false
	end
	EndTrial()
	if type(image) ~= "table" then
		P.AdoptLookFrom(cvars)
		return false
	end
	db.lookDay = P.IsLook(image.lookDay) and image.lookDay or "custom"
	db.lookNight = P.IsLook(image.lookNight) and image.lookNight ~= NIGHT_LOOK_DEFAULT
		and image.lookNight or nil
	db.customDay = CleanLook(image.customDay) or CleanLook(db.customDay)
	db.customNight = CleanLook(image.customNight)
	db.nightAuto = image.nightAuto == true
	db.bloom = LiveNumber("bloom", image.bloom)
	db.camera = LiveNumber("camera", image.camera)
	db.alwaysSharpen = image.alwaysSharpen == true or nil
	db.noGrey = image.noGrey == true or nil
	db.antialias = (image.antialias == 0 or image.antialias == 1) and image.antialias or nil
	db.resample = (image.resample == 1 or image.resample == 2) and image.resample or nil
	db.weather = WEATHER_KEYS[image.weather] and image.weather or nil
	db.weatherBase = db.weather ~= nil and CopyMap(image.weatherBase) or nil
	local sun = type(image.lowSun) == "table" and image.lowSun or {}
	local bloom = tonumber(sun.bloom)
	db.lowSunAuto = sun.auto == true or nil
	db.lookLowSun = P.IsLook(sun.look) and sun.look ~= LOWSUN_LOOK_DEFAULT and sun.look or nil
	db.customLowSun = CleanLook(sun.custom)
	db.lowSunBloom = bloom and bloom >= 0 and bloom <= 1 and bloom or nil
	db.lowSunShadows = P.IsSunShadows(sun.shadows) and sun.shadows ~= SUN_SHADOWS_DEFAULT and sun.shadows or nil
	db.lowSunWindows = ns.Auto and ns.Auto.CleanWindows and ns.Auto.CleanWindows(sun.windows) or nil
	if ns.Auto and ns.Auto.PeriodWatch then
		ns.Auto.PeriodWatch()
	end
	return true
end

function P.PrefValues(values, id, image)
	local db = ns.db
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	local period = P.Period()
	if period == "lowsun" then
		db.appliedPeriod = period
	elseif db.appliedPeriod == "lowsun" then
		db.appliedPeriod = period
	end
	for _, change in ipairs((P.Build(id))) do
		if change.pref and (change.period or P.MaskedBy(change[1]) == nil) then
			out[change[1]] = Cvar.Text(change[2])
		end
	end
	if period == "lowsun" then
		Remember({ "bloomUserMult" })
		local look = P.LookValues(period)
		for _, name in ipairs(LOOK_KEYS) do
			out[name] = Cvar.Text(look[name])
		end
	elseif type(image) == "table" then
		if P.IsPeriod(image.period) and image.period ~= period then
			local look = P.LookValues(period)
			for _, name in ipairs(LOOK_KEYS) do
				out[name] = Cvar.Text(look[name])
			end
		end
		db.appliedPeriod = period
	end
	return out
end

function P.ExtraValues(values, hasImage)
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	if hasImage then
		local previous = ns.db and ns.db.previous
		for _, name in ipairs(EFFECTS) do
			if Lookup(out, name) == nil and P.ExtraManaged(name) and Cvar.Has(name) then
				out[name] = tostring(Lookup(previous, name))
			end
		end
	end
	return out
end

local IMAGE_STATE_KEYS = { "lookDay", "lookNight", "customDay", "customNight", "nightAuto", "bloom",
	"camera", "alwaysSharpen", "noGrey", "antialias", "resample", "weather", "lowSun" }

function P.SameImageState(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return true
	end
	local function Same(x, y)
		if type(x) == "table" or type(y) == "table" then
			if type(x) ~= "table" or type(y) ~= "table" then
				return false
			end
			for key, value in pairs(x) do
				if type(value) == "table" or type(y[key]) == "table" then
					if not Same(value, y[key]) then
						return false
					end
				elseif type(value) == "boolean" or type(y[key]) == "boolean" then
					if value ~= y[key] then
						return false
					end
				elseif not Cvar.Equal(value, y[key]) then
					return false
				end
			end
			for key in pairs(y) do
				if x[key] == nil then
					return false
				end
			end
			return true
		end
		if type(x) == "number" or type(y) == "number" then
			return Cvar.Equal(x, y)
		end
		return x == y
	end
	for _, key in ipairs(IMAGE_STATE_KEYS) do
		if not Same(a[key], b[key]) then
			return false
		end
	end
	return true
end
