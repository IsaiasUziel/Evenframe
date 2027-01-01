-- Evenframe: image. Brightness, contrast, gamma and sharpening; looks with a keep-or-revert
-- trial; automatic night; and the optional effects (bloom, antialiasing, resampling, rain and
-- snow, grey filter on death, camera distance).

local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar
local P = ns.Profiles

local Lookup, Remember, PushUndo, Busy, Refresh = P.Lookup, P.Remember, P.PushUndo, P.Busy, P.Refresh
local AA_FXAA_HIGH, FSR = P.AA_DEFAULT, P.RESAMPLE_DEFAULT
local SHARPNESS_DEFAULT = P.SHARPNESS_DEFAULT
local GREY, EFFECTS = P.GREY, P.EFFECT_NAMES

---------------------------------------------------------------------------
-- Brightness, contrast, gamma and sharpening (Image tab and /ef image)
---------------------------------------------------------------------------

-- Ranges of the game's own Graphics menu: min, max, step. Gamma moves in steps of 0.05 so
-- the looks can be shown as they are (1.25, 0.95).
local PICTURE = {
	Brightness = { 0, 100, 1 },
	Contrast = { 0, 100, 1 },
	Gamma = { 0.3, 2.8, 0.05 },
	ResampleSharpness = { P.SHARPNESS_MIN, P.SHARPNESS_MAX, 0.1 },
}
P.PICTURE_RANGES = PICTURE

-- Looks: a look is brightness, contrast and gamma, nothing else. Starting values that are
-- easy to retouch: this is the ONLY table with the numbers of each look. "Custom" is not
-- here: it is whatever the player sets with the sliders.
P.LOOKS = {
	neutral = { nameKey = "LOOK_NEUTRAL", tipKey = "LOOK_NEUTRAL_TIP", Brightness = 50, Contrast = 50, Gamma = 1.0 },
	vivid = { nameKey = "LOOK_VIVID", tipKey = "LOOK_VIVID_TIP", Brightness = 50, Contrast = 65, Gamma = 1.0 },
	night = { nameKey = "LOOK_NIGHT", tipKey = "LOOK_NIGHT_TIP", Brightness = 55, Contrast = 55, Gamma = 1.25 },
	lowsun = { nameKey = "LOOK_LOWSUN", tipKey = "LOOK_LOWSUN_TIP", Brightness = 48, Contrast = 45, Gamma = 0.95 },
}
-- Order of the panel buttons and of /ef look.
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

-- Sharpening chosen by hand replaces the Lab saving "no sharpening pass".
local function DropSharpnessOverride()
	local db = ns.db
	if db and type(db.overrides) == "table" and db.overrides.ResampleSharpness ~= nil then
		db.overrides.ResampleSharpness = nil
		db.overrideBase.ResampleSharpness = nil
		ns.Print(L.SHARPNESS_OVERRIDE_DROPPED)
	end
end

---------------------------------------------------------------------------
-- Looks and periods
--
-- A period is a stretch of game time with its own look: "day" always exists, and the
-- scheduled ones (see Auto.lua; today only "night") take over while they are switched on and
-- active. One slot per period: the look chosen for it (db.lookDay, db.lookNight) and its own
-- custom values (db.customDay, db.customNight). "The period you are in is the one you edit":
-- a look picked or a slider moved at night changes the night slot; by day, the day slot.
-- With no scheduled period switched on (automatic night is off by default) only the day
-- slot is ever used.
--
-- Profiles do NOT write brightness, contrast or gamma. A look is written only when the
-- player picks it, when day turns to night with automatic night, and when a capture is
-- applied (undo or saved setup).
---------------------------------------------------------------------------

local LOOK_KEYS = { "Brightness", "Contrast", "Gamma" }
-- Per period: the suffix of its db keys (db.lookDay, db.customNight...), the look it uses
-- until the player picks another, and its texts. A new period is one more row here plus its
-- schedule in Auto.lua.
local PERIODS = {
	day = { slot = "Day", look = "custom", nameKey = "PERIOD_DAY", suffixKey = "PERIOD_SUFFIX_DAY" },
	night = { slot = "Night", look = "night", nameKey = "PERIOD_NIGHT", suffixKey = "PERIOD_SUFFIX_NIGHT" },
}
local SLOT = {}
for id, period in pairs(PERIODS) do
	SLOT[id] = period.slot
end
local NIGHT_LOOK_DEFAULT = PERIODS.night.look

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
-- "Low sun", "low-sun" and "lowsun" are the same.
function P.LookFromInput(text)
	local word = ns.Plain(text):gsub("[%s_%-]+", "")
	return LOOK_ALIASES[word] or ns.Alias("looks", word)
end

-- A copy { Brightness, Contrast, Gamma } within range; nil when a number is missing.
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

-- Brightness, contrast and gamma the game has now (nil when one cannot be read).
local function CurrentPicture()
	local look = {}
	for _, name in ipairs(LOOK_KEYS) do
		look[name] = Cvar.Read(name)
	end
	return CleanLook(look)
end

-- The period in force: "day" unless a scheduled period is switched on and active.
function P.Period()
	local period = ns.Auto and ns.Auto.Period and ns.Auto.Period() or nil
	return P.IsPeriod(period) and period or "day"
end

-- Look chosen for a period (by default: Custom by day, Night at night).
function P.Style(period)
	local def = PERIODS[period] or PERIODS.day
	local chosen = (ns.db or {})["look" .. def.slot]
	return P.IsLook(chosen) and chosen or def.look
end

-- Brightness, contrast and gamma of a period's look (by default, the current period).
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

-- Adoption, once: the brightness, contrast and gamma the player already had become the
-- Custom look for the day, and it is selected. Nothing is written: the image stays exactly
-- the same. Core calls this on PLAYER_LOGIN before anything else, and everything that touches
-- the looks tries it first, so the CVars are read BEFORE they are written.
function P.AdoptLook()
	local db = ns.db
	if not db or CleanLook(db.customDay) then
		return false
	end
	local look = CurrentPicture()
	if not look then
		return false -- cannot be read yet: tried again next time
	end
	db.customDay = look
	if not P.IsLook(db.lookDay) then
		db.lookDay = "custom"
	end
	return true
end

-- The values in values (a backup, or a capture without looks) become the Custom look of the
-- current period, and it is selected. Nothing is written.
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
	db["custom" .. SLOT[period]] = look
	db["look" .. SLOT[period]] = "custom"
	db.appliedPeriod = period
	return true
end

-- Trying a look: picked in the panel, it is shown at once and there are 15 s to keep it.
-- Meanwhile the slot does NOT change (db.lookDay / db.lookNight keep the previous look): with
-- no answer, writing the look of the current period again is enough. db.lookTrial marks a
-- trial in progress, so it can be reverted after a reload.
local TRIAL_SECONDS = 15
P.TRIAL_SECONDS = TRIAL_SECONDS
local trial = nil -- { period, style, before (capture from before), token, left }
local trialToken = 0

function P.TrialActive()
	return trial ~= nil
end

-- Look on trial, seconds left and period; nil when there is no trial.
function P.TrialInfo()
	if trial then
		return trial.style, trial.left, trial.period
	end
	return nil
end

-- Ends the trial without writing anything. Returns what there was.
local function EndTrial()
	local done = trial
	trial = nil
	if ns.db then
		ns.db.lookTrial = nil
	end
	return done
end

-- Undo step for an image change. A look on trial is dropped and the step is the state from
-- BEFORE the trial (not the half-tried image).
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

-- Writes the look of the current period. The values are worked out when it runs (not when it
-- is requested): after combat, whatever is selected by then applies. onDone(summary, period).
local function WriteLook(action, onDone, notice)
	return ns.WhenSafe("look", function()
		ns.Guard(function()
			local db = ns.db
			local period = P.Period()
			local look = P.LookValues(period)
			local summary = ns.ApplyChanges({
				{ "Brightness", look.Brightness }, { "Contrast", look.Contrast }, { "Gamma", look.Gamma },
			}, nil, action or L.ACTION_LOOK)
			db.appliedPeriod = period
			if onDone then
				onDone(summary, period)
			end
			Refresh()
		end)
	end, notice)
end

local function LookText(look)
	return L.LOOK_VALUES_TEXT:format(Cvar.Text(look.Brightness), Cvar.Text(look.Contrast), Cvar.Text(look.Gamma))
end
P.LookText = LookText

-- " by day" / " at night", only while a scheduled period is switched on (otherwise there is
-- just the day).
local function PeriodSuffix(period)
	if ns.Auto and ns.Auto.Scheduled and ns.Auto.Scheduled() then
		return L[(PERIODS[period] or PERIODS.day).suffixKey]
	end
	return ""
end

local function LookAction(id)
	return L.UNDO_LOOK:format(P.LookName(id))
end

-- Keeps the look on trial: it becomes the look of the period it was picked in. One undo step
-- (the state from before trying it).
function P.KeepLook()
	local db = ns.db
	if not db or not trial then
		return false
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

-- Goes back to the look from before the trial. timeout: the 15 s ran out with no answer.
function P.RevertLook(timeout)
	if not ns.db or not trial then
		return false
	end
	if not timeout and Busy() then
		return false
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
	-- The image is not touched during a measurement: the countdown waits.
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

-- After a reload or a logout with a trial in progress: nobody confirmed it, so the look that
-- was selected comes back.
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

-- /ef look <name>, the Custom button and any look picked in combat: applied directly, with
-- no countdown, leaving one undo step.
function P.SetLook(id)
	local db = ns.db
	if not db or not P.IsLook(id) or Busy() then
		return
	end
	P.AdoptLook()
	local period = P.Period()
	local name = P.LookName(id)
	P.PushUndoLook(LookAction(id))
	local key = "custom" .. SLOT[period]
	if id == "custom" and not CleanLook(db[key]) then
		-- No custom values for this period yet: the ones in use now count.
		db[key] = CurrentPicture()
	end
	db["look" .. SLOT[period]] = id
	CancelPendingPicture()
	ns.Print(L.LOOK_SET:format(name, PeriodSuffix(period), LookText(P.LookValues(period))))
	WriteLook(LookAction(id), nil, L.COMBAT_LOOK)
	Refresh()
	return id
end

-- Panel buttons: a preset look is shown at once and opens the countdown "Keep this look?
-- (15)". With no answer the previous one comes back: that way an unusable image (too dark to
-- find the button) fixes itself.
function P.TryLook(id)
	local db = ns.db
	if not db or not P.IsLook(id) or Busy() then
		return
	end
	P.AdoptLook()
	if id == "custom" or ns.InCombat() then
		return P.SetLook(id)
	end
	local period = P.Period()
	if trial and trial.period ~= period then
		EndTrial() -- day turned to night mid-trial: start over
	end
	local name = P.LookName(id)
	if not trial and id == P.Style(period) then
		-- Already the look in use: written again in case something moved it. No countdown.
		CancelPendingPicture()
		WriteLook(LookAction(id))
		Refresh()
		return id
	end
	if trial and id == P.Style(period) then
		-- Picking the previous look during the trial is the same as "Go back".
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

-- /ef night and the "Automatic night" checkbox. Off by default.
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

-- Automatic change from day to night (or back): called by Auto. No undo step and, at most,
-- one chat line (only when something really changed). In combat, when it ends.
function P.ApplyPeriod()
	return WriteLook(L.ACTION_NIGHT, function(summary, period)
		if summary.changed > 0 then
			ns.Print(L.PERIOD_CHANGED:format(P.PeriodName(period), P.LookName(P.Style(period))))
		end
	end)
end

-- Moving a brightness, contrast or gamma slider edits the Custom look of the current period
-- and selects it. With a look on trial, moving a slider counts as keeping it.
local function EditCustom(name, value)
	local db = ns.db
	P.AdoptLook()
	if trial then
		P.KeepLook()
	end
	local period = P.Period()
	-- Starts from what is on screen now (in case something moved a CVar from outside); in
	-- combat the writes are queued, so it starts from the selected look.
	local look = (not ns.InCombat() and CurrentPicture()) or P.LookValues(period)
	look[name] = value
	db["custom" .. SLOT[period]] = CleanLook(look)
	db["look" .. SLOT[period]] = "custom"
end

-- A live adjustment (the panel already limits the rate to about 5 per second).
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

-- Preferred sharpening (0 = strongest, 2 = weakest): saved, and used by every profile.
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

-- /ef image: brightness 50, contrast 50, gamma 1.0 (the Neutral look) and sharpening 0.4.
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
			local period = P.Period()
			db["look" .. SLOT[period]] = "neutral"
			db.appliedPeriod = period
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

---------------------------------------------------------------------------
-- Effects: the player's preferences, the same in every profile (Image tab)
--
-- RULE: untouched (nil), everything stays as without the preference. Either the addon does
-- not write that CVar (bloom, rain and snow, grey filter, camera), or it writes the usual
-- value (high FXAA, FSR, sharpening only when resampling). The default is stored as nil.
--
--   db.bloom          bloomUserMult 0.0-1.0
--   db.alwaysSharpen  ResampleAlwaysSharpen 1 (true) instead of 0
--   db.antialias      ffxAntiAliasingMode 0 none, 1 low FXAA, (nil = 2 high FXAA). Never 3 or 4.
--   db.resample       ResampleQuality 1 bilinear, 2 bicubic, (nil = 3 FSR)
--   db.weather        weatherDensity and RAIDweatherDensity 0-3 (nil = derived by the game)
--   db.noGrey         ffxDeath and ffxNether at 0 (true)
--   db.camera         cameraDistanceMaxZoomFactor 1.0-2.6
--
-- Profiles write them in their hidden layer (see P.Build), so they take the usual path: after
-- the controls, re-assert after 0.3 s and 1.5 s, combat queue.
-- The Lab wins: when it has a saving on the same CVar (antialiasing or resampling), its value
-- is written and the player's choice stays saved underneath (the panel says so).
---------------------------------------------------------------------------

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

-- Live sliders: db key -> CVar and range.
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

-- Bloom chosen (nil = untouched).
function P.Bloom()
	return LiveNumber("bloom", ns.db and ns.db.bloom)
end

-- Maximum camera distance chosen (nil = untouched).
function P.Camera()
	return LiveNumber("camera", ns.db and ns.db.camera)
end

function P.AlwaysSharpen()
	return ns.db ~= nil and ns.db.alwaysSharpen == true
end

function P.NoGrey()
	return ns.db ~= nil and ns.db.noGrey == true
end

-- ffxAntiAliasingMode written by the profiles: 0, 1 or 2 (2 unless another was chosen).
function P.AntiAlias()
	local value = ns.db and ns.db.antialias
	if value == 0 or value == 1 then
		return value
	end
	return AA_FXAA_HIGH
end

-- ResampleQuality written by the profiles that resample: 1, 2 or 3 (FSR unless another was chosen).
function P.Resample()
	local value = ns.db and ns.db.resample
	if value == 1 or value == 2 then
		return value
	end
	return FSR
end

-- Rain and snow chosen: 0-3 (nil = automatic, the game decides).
function P.Weather()
	local value = ns.db and ns.db.weather
	if value == 0 or value == 1 or value == 2 or value == 3 then
		return value
	end
	return nil
end

-- Value of a Lab saving on that CVar (nil when there is none): it rules over the preference.
function P.MaskedBy(name)
	local db = ns.db
	local value = Lookup(db and db.overrides, name)
	if value ~= nil then
		return Cvar.Text(value)
	end
	return nil
end

-- What the slider shows: the preference or, untouched, what the game has now.
function P.LiveValue(key)
	local def = LIVE[key]
	if not def then
		return nil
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

-- Bloom and camera, live from their slider (like brightness, contrast and gamma): saved and
-- written now; from then on the profiles keep them.
function P.SetLive(key, value)
	local def = LIVE[key]
	value = tonumber(value)
	if not def or not value or not ns.db then
		return
	end
	value = math.max(def.min, math.min(def.max, value))
	value = math.floor(value * 10 + 0.5) / 10
	Remember({ def.cvar }) -- how it was before the first change
	ns.db[key] = value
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

-- Edge smoothing: 0 none, 1 low, 2 high.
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

-- Resampling: 3 FSR, 2 bicubic, 1 bilinear. Only matters in the profiles that resample.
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

-- "Sharpen at 100% too": the sharpening pass even without resampling.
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

-- Rain and snow: 0-3, or nil / "auto" to hand it back to the game.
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
		-- What the game had decided: "Automatic" goes back to this.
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

-- "Remove the grey filter on death". Unticked, the game defaults come back and the addon
-- stops touching them.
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

---------------------------------------------------------------------------
-- Looks and effects in captures (undo and saved setups)
---------------------------------------------------------------------------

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

-- With a look on trial, a capture stores the brightness, contrast and gamma of the previous
-- look (the trial does not count yet), not the half-tried ones. Never modifies values.
function P.SettledPicture(values)
	if not trial then
		return values
	end
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	local look = P.LookValues(P.Period())
	for _, name in ipairs(LOOK_KEYS) do
		if out[name] ~= nil then
			out[name] = Cvar.Text(look[name])
		end
	end
	return out
end

-- What a capture stores in state.image. With a look on trial the previous one is stored (the
-- trial does not count yet). period: whether the capture was made by day or at night.
function P.ImageState()
	local db = ns.db or {}
	return {
		period = P.Period(),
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

-- Leaves looks and effects as the capture stored them. cvars: the CVars of the capture.
-- A capture without them (image == nil) leaves the preferences as they are, and its
-- brightness, contrast and gamma become the Custom look of the current period. Returns true
-- when the capture carried looks. Writes no CVar.
function P.RestoreImageState(image, cvars)
	local db = ns.db
	if not db then
		return false
	end
	EndTrial() -- what is being recovered rules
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
	if ns.Auto and ns.Auto.PeriodWatch then
		ns.Auto.PeriodWatch()
	end
	return true
end

-- Values of a capture ready to be written with a profile active, as far as looks and effects
-- go. Never modifies values.
--   * Preferences set by hand rule over whatever the capture holds, as the profile id would
--     write them (like the fog): an old capture does not quietly undo them. When the Lab has
--     a saving on that CVar it is left alone here (the Lab layer is written afterwards).
--   * image (the capture's state.image, when it has one): brightness, contrast and gamma are
--     put back as they are, unless the capture is from the other period (made by day and it
--     is night now, or the reverse, with automatic night): then the look of the current
--     period counts, not the time the capture was made.
function P.PrefValues(values, id, image)
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	for _, change in ipairs((P.Build(id))) do
		if change.pref and P.MaskedBy(change[1]) == nil then
			out[change[1]] = Cvar.Text(change[2])
		end
	end
	if type(image) == "table" then
		local period = P.Period()
		if P.IsPeriod(image.period) and image.period ~= period then
			local look = P.LookValues(period)
			for _, name in ipairs(LOOK_KEYS) do
				out[name] = Cvar.Text(look[name])
			end
		end
		ns.db.appliedPeriod = period
	end
	return out
end

-- A capture made BEFORE the player touched an effect does not hold its value (it was not
-- managed then). Going back to it, the effect returns to how it was before the first change.
-- Never modifies values.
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
	"camera", "alwaysSharpen", "noGrey", "antialias", "resample", "weather" }

-- Two equal state.image tables (so steps that change nothing are neither stacked nor undone).
function P.SameImageState(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return true -- one of the captures has no looks: they cannot be compared
	end
	local function Same(x, y)
		if type(x) == "table" or type(y) == "table" then
			if type(x) ~= "table" or type(y) ~= "table" then
				return false
			end
			for key, value in pairs(x) do
				if not Cvar.Equal(value, y[key]) then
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
