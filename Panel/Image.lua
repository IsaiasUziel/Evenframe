-- Evenframe panel, Image page, split in two sub-pages with a selector on top:
--   light    image looks with their keep-or-go-back countdown, automatic night, brightness,
--            contrast, gamma, bloom and fog
--   effects  sharpening, edge smoothing, resampling, rain and snow, grey filter on death
--            and camera distance
-- Measures (y relative to each container, which is 508 x 434 and starts at y -32):
--   light    0 heading and status - -20 looks - -48 keep / go back - -76 automatic night
--            -108 brightness | contrast - -170 gamma | bloom - -242 fog - -296 note
--   effects  0 sharpening - -58 sharpen at 100% - -92 smoothing | resampling - -140 notice
--            (up to three lines) - -180 rain and snow - -232 grey filter - -264 camera
--            -326 note

local _, ns = ...
local W, L, Panel = ns.W, ns.L, ns.Panel

local GOLD, GREY = W.HEX_GOLD, W.HEX_GREY
local INNER = Panel.INNER
local SUB_TOP = -32
local SUB_HEIGHT = Panel.PAGE_HEIGHT + SUB_TOP -- 434
local COL2 = 262 -- second column (two pieces of 246 with 16 between them)
local SUBS = { "light", "effects" }
local SUB_DEFAULT = "light"
local WRITE_EVERY = 0.2 -- seconds between two writes of the same slider

Panel.IMAGE_LAYOUT = { width = INNER, height = Panel.PAGE_HEIGHT, subTop = SUB_TOP, subHeight = SUB_HEIGHT }

local function SharpnessWord(value)
	if value <= 0.15 then
		return L.IMG_SHARP_MAX
	elseif value <= 0.6 then
		return L.IMG_SHARP_MODERATE
	elseif value <= 1.2 then
		return L.IMG_SHARP_SOFT
	end
	return L.IMG_SHARP_VERY_SOFT
end

local function ShowSub(ui)
	for id, container in pairs(ui.pages) do
		if id == ui.sub then
			container:Show()
		else
			container:Hide()
		end
	end
	ui.subChoice:Set(ui.sub)
end

-- Look in use, keep / go back bar and status line ("Now: day - Vivid look").
local function RefreshLooks(ui)
	local P, db = ns.Profiles, ns.db
	local period = P.Period()
	local trialLook, left = P.TrialInfo()
	local look = trialLook or P.Style(period)
	ui.looks:Set(look)
	if trialLook then
		ui.lookHint:Hide()
		ui.keepText:SetText(GOLD .. L.IMG_KEEP_QUESTION:format(left) .. "|r")
		ui.keepText:Show()
		ui.keep:Show()
		ui.revert:Show()
	else
		ui.keepText:Hide()
		ui.keep:Hide()
		ui.revert:Hide()
		ui.lookHint:Show()
	end
	local night = ns.Auto.NightInfo()
	local text
	if night == nil then
		text = L.IMG_NOW:format(GOLD, P.LookName(look))
	else
		text = L.IMG_NOW_PERIOD:format(P.PeriodName(night and "night" or "day"), GOLD, P.LookName(look))
	end
	if trialLook then
		text = text .. L.IMG_ON_TRIAL
	elseif db.nightAuto == true then
		local other = period == "night" and "day" or "night"
		text = text .. L.IMG_OTHER_PERIOD:format(P.PeriodName(other), P.LookName(P.Style(other)))
	end
	ui.status:SetText(text)
end
Panel.RefreshLooks = RefreshLooks

local function RefreshNote(ui)
	local P, db = ns.Profiles, ns.db
	local combat = ns.InCombat() and (GOLD .. L.IMG_COMBAT .. "|r") or nil

	-- Light
	local lines = {}
	if db.nightAuto == true then
		lines[#lines + 1] = L.IMG_NIGHT_NOTE:format(P.LookName(P.Style("day")), P.LookName(P.Style("night")),
			P.PeriodName(P.Period()))
		if ns.Auto.NightInfo() == nil then
			lines[#lines + 1] = GOLD .. L.IMG_NIGHT_UNKNOWN .. "|r"
		end
	else
		lines[#lines + 1] = L.IMG_CUSTOM_NOTE
	end
	if P.Bloom() == nil then
		lines[#lines + 1] = GREY .. L.IMG_BLOOM_UNTOUCHED .. "|r"
	end
	lines[#lines + 1] = combat
	ui.noteLight:SetText(table.concat(lines, "\n"))

	-- Effects: says so when the Lab hides a choice (its savings rule).
	local masked = {}
	local aa, resample = P.MaskedBy("ffxAntiAliasingMode"), P.MaskedBy("ResampleQuality")
	if aa ~= nil then
		masked[#masked + 1] = L.IMG_MASK_ITEM:format(L.MASK_ANTIALIAS, tonumber(aa) and P.AntiAliasName(tonumber(aa)) or aa)
	end
	if resample ~= nil then
		masked[#masked + 1] = L.IMG_MASK_ITEM:format(L.MASK_RESAMPLE,
			tonumber(resample) and P.ResampleName(tonumber(resample)) or resample)
	end
	if #masked > 0 then
		ui.mask:SetText(GOLD .. L.IMG_MASK_TEXT:format(table.concat(masked, L.LIST_AND)) .. "|r")
	else
		ui.mask:SetText(GREY .. L.IMG_EFFECTS_SCOPE .. "|r")
	end

	lines = {}
	local scale = Panel.Percent(ns.Cvar.Read("RenderScale"))
	if scale < 100 then
		lines[#lines + 1] = L.IMG_SCALE_UNDER:format(scale)
	elseif P.AlwaysSharpen() then
		lines[#lines + 1] = L.IMG_SCALE_FULL_SHARPEN
	else
		lines[#lines + 1] = L.IMG_SCALE_FULL
	end
	lines[#lines + 1] = L.IMG_SAVED_SHARPNESS:format(P.Sharpness())
	if db.overrides and db.overrides.ResampleSharpness ~= nil then
		lines[#lines + 1] = GOLD .. L.IMG_LAB_NO_SHARPEN .. "|r"
	end
	lines[#lines + 1] = combat
	ui.note:SetText(table.concat(lines, "\n"))
end
Panel.RefreshImageNote = RefreshNote

local function Build(page)
	local P = ns.Profiles
	local ui = { sliders = {}, pages = {}, lastInput = -10, sub = SUB_DEFAULT }

	ui.subChoice = W.Choice(page, {
		{ value = "light", text = L.IMG_SUB_LIGHT, tip = L.IMG_SUB_LIGHT_TIP },
		{ value = "effects", text = L.IMG_SUB_EFFECTS, tip = L.IMG_SUB_EFFECTS_TIP },
	}, 96, 22, 6, function(value)
		Panel.SelectImageSub(value)
	end)
	ui.subChoice:Place(0, 0)
	ui.undo = W.Button(page, L.BUTTON_UNDO, 110, function()
		ns.State.Undo()
	end, 22)
	W.Place(ui.undo, page, INNER - 110, 0)
	W.Tooltip(ui.undo, L.BUTTON_UNDO, function()
		if P.TrialActive() then
			return L.IMG_UNDO_TIP_TRIAL
		end
		local label = ns.State.UndoLabel()
		return label and L.IMG_UNDO_TIP:format(label) or L.UNDO_NOTHING
	end)

	for _, id in ipairs(SUBS) do
		local container = CreateFrame("Frame", nil, page)
		container:SetSize(INNER, SUB_HEIGHT)
		W.Place(container, page, 0, SUB_TOP)
		ui.pages[id] = container
	end
	local light, effects = ui.pages.light, ui.pages.effects

	-- At most one write per slider every WRITE_EVERY seconds (each write costs a frame).
	local pending, scheduled = {}, false
	local function Flush()
		scheduled = false
		if next(pending) == nil then
			return
		end
		-- Moving brightness, contrast or gamma with a look on trial counts as keeping it.
		if P.TrialActive() and (pending.Brightness or pending.Contrast or pending.Gamma) then
			P.KeepLook()
		end
		ns.State.Touch(L.IMG_UNDO_STEP)
		local batch = pending
		pending = {}
		for name, value in pairs(batch) do
			if P.LIVE[name] then
				P.SetLive(name, value)
			else
				P.SetPicture(name, value)
			end
		end
		if ui.note then
			RefreshLooks(ui)
			RefreshNote(ui)
		end
	end
	local function Queue(name, value)
		ui.lastInput = Panel.Now()
		pending[name] = value
		if not scheduled then
			scheduled = true
			ns.After(WRITE_EVERY, Flush)
		end
	end

	-----------------------------------------------------------------------
	-- Light
	-----------------------------------------------------------------------
	W.Label(light, L.IMG_LOOK_HEADING, 0, 0)
	ui.status = Panel.OneLine(W.Text(light, W.FONT_SMALL, nil, 380, "RIGHT"))
	ui.status:SetPoint("TOPRIGHT", light, "TOPRIGHT", 0, -1)

	local lookOptions = {}
	for _, id in ipairs(P.LOOK_ORDER) do
		local look = P.LOOKS[id]
		lookOptions[#lookOptions + 1] = {
			value = id, text = P.LookName(id), tipTitle = L.IMG_LOOK_TIP_TITLE:format(P.LookName(id)),
			tip = look and L.IMG_LOOK_TIP:format(P.LookTip(id), P.LookText(look), P.TRIAL_SECONDS) or L.IMG_LOOK_CUSTOM_TIP,
		}
	end
	ui.looks = W.Choice(light, lookOptions, 96, 22, 7, function(id)
		P.TryLook(id)
	end)
	ui.looks:Place(0, -20)

	ui.lookHint = Panel.OneLine(W.Text(light, W.FONT_MUTED, L.IMG_LOOK_HINT:format(P.TRIAL_SECONDS), INNER))
	ui.lookHint:SetPoint("TOPLEFT", light, "TOPLEFT", 0, -53)
	ui.keepText = Panel.OneLine(W.Text(light, W.FONT_TEXT, nil, 268))
	ui.keepText:SetPoint("TOPLEFT", light, "TOPLEFT", 0, -53)
	ui.keep = W.Button(light, L.IMG_KEEP, 110, function()
		P.KeepLook()
	end, 22)
	W.Place(ui.keep, light, 276, -48)
	W.Tooltip(ui.keep, L.IMG_KEEP, L.IMG_KEEP_TIP)
	ui.revert = W.Button(light, L.IMG_REVERT, 110, function()
		P.RevertLook()
	end, 22)
	W.Place(ui.revert, light, 392, -48)
	W.Tooltip(ui.revert, L.IMG_REVERT, L.IMG_REVERT_TIP)

	ui.night = W.Check(light, L.IMG_NIGHT, function(checked)
		P.SetNightAuto(checked)
	end)
	W.Place(ui.night, light, 0, -76)
	W.Tooltip(ui.night, L.IMG_NIGHT, L.IMG_NIGHT_TIP)
	ui.nightHelp = Panel.OneLine(W.Text(light, W.FONT_MUTED, L.IMG_NIGHT_HELP, 336))
	ui.nightHelp:SetPoint("TOPLEFT", light, "TOPLEFT", 172, -82)

	local defs = {
		{ name = "Brightness", label = L.IMG_BRIGHTNESS, min = 0, max = 100, step = 1, pattern = "%d", x = 0, y = -108,
			left = L.IMG_DARKER, right = L.IMG_LIGHTER, tip = L.IMG_BRIGHTNESS_TIP },
		{ name = "Contrast", label = L.IMG_CONTRAST, min = 0, max = 100, step = 1, pattern = "%d", x = COL2, y = -108,
			left = L.IMG_FLATTER, right = L.IMG_STRONGER, tip = L.IMG_CONTRAST_TIP },
		{ name = "Gamma", label = L.IMG_GAMMA, min = 0.3, max = 2.8, step = 0.05, pattern = "%.2f", x = 0, y = -170,
			left = L.IMG_DARKER, right = L.IMG_LIGHTER, tip = L.IMG_GAMMA_TIP },
		{ live = "bloom", label = L.IMG_BLOOM, min = 0, max = 1, step = 0.1, pattern = "%.1f", x = COL2, y = -170,
			left = L.IMG_BLOOM_LEFT, right = L.IMG_BLOOM_RIGHT, tip = L.IMG_BLOOM_TIP },
	}
	for _, def in ipairs(defs) do
		local holder = W.Slider(light, {
			label = def.label, min = def.min, max = def.max, step = def.step, width = 170, holderWidth = 246,
			left = def.left, right = def.right, tip = def.tip,
			format = function(value)
				return def.pattern:format(value)
			end,
			onChange = function(value)
				Queue(def.live or def.name, value)
			end,
		})
		W.Place(holder, light, def.x, def.y)
		holder.cvar, holder.live, holder.inverted = def.name or false, def.live or false, false
		ui.sliders[#ui.sliders + 1] = holder
	end

	-- Fog: one preference for every profile (compute effects 1 or 0).
	W.Separator(light, -232, INNER)
	local fogLabel = W.Label(light, L.IMG_FOG, 0, -242)
	local fogHelp = W.Text(light, W.FONT_MUTED, L.IMG_FOG_HELP)
	fogHelp:SetPoint("LEFT", fogLabel, "RIGHT", 8, 0)
	ui.fog = W.Choice(light, {
		{ value = "full", text = L.IMG_FOG_FULL, tipTitle = L.IMG_FOG_FULL_TITLE, tip = L.IMG_FOG_FULL_TIP },
		{ value = "minimal", text = L.IMG_FOG_MINIMAL, tipTitle = L.IMG_FOG_MINIMAL_TITLE, tip = L.IMG_FOG_MINIMAL_TIP },
	}, 120, 22, 6, function(value)
		P.SetFog(value)
	end)
	ui.fog:Place(0, -262)

	ui.noteLight = W.Text(light, W.FONT_SMALL, nil, INNER)
	ui.noteLight:SetPoint("TOPLEFT", light, "TOPLEFT", 0, -296)

	-----------------------------------------------------------------------
	-- Effects
	-----------------------------------------------------------------------
	-- Sharpening: the game's value runs backwards (0 = the sharpest). The bar shows
	-- 2 - value so that "sharper" is to the right, as in the game's own menu.
	local sharp = W.Slider(effects, {
		label = L.IMG_SHARPNESS, min = 0, max = 2, step = 0.1, width = 330,
		left = L.IMG_SOFTER, right = L.IMG_SHARPER, tip = L.IMG_SHARPNESS_TIP,
		format = function(barValue)
			local value = math.floor((2 - barValue) * 10 + 0.5) / 10
			return ("%.1f (%s)"):format(value, SharpnessWord(value))
		end,
		onChange = function(barValue)
			Queue("ResampleSharpness", 2 - barValue)
		end,
	})
	W.Place(sharp, effects, 0, 0)
	sharp.cvar, sharp.live, sharp.inverted = "ResampleSharpness", false, true
	ui.sliders[#ui.sliders + 1] = sharp

	ui.always = W.Check(effects, L.IMG_ALWAYS, function(checked)
		P.SetAlwaysSharpen(checked)
	end)
	W.Place(ui.always, effects, 0, -58)
	W.Tooltip(ui.always, L.IMG_ALWAYS, L.IMG_ALWAYS_TIP)

	W.Label(effects, L.IMG_AA, 0, -92)
	ui.aa = W.Choice(effects, {
		{ value = 0, text = L.IMG_AA_NONE, tipTitle = L.IMG_AA_NONE_TITLE, tip = L.IMG_AA_NONE_TIP },
		{ value = 1, text = L.IMG_AA_LOW, tipTitle = L.IMG_AA_LOW_TITLE, tip = L.IMG_AA_LOW_TIP },
		{ value = 2, text = L.IMG_AA_HIGH, tipTitle = L.IMG_AA_HIGH_TITLE, tip = L.IMG_AA_HIGH_TIP },
	}, 78, 22, 6, function(value)
		P.SetAntiAlias(value)
	end)
	ui.aa:Place(0, -112)

	W.Label(effects, L.IMG_RESAMPLE, COL2, -92)
	ui.resample = W.Choice(effects, {
		{ value = 3, text = L.IMG_RESAMPLE_FSR, tipTitle = L.IMG_RESAMPLE_FSR_TITLE, tip = L.IMG_RESAMPLE_FSR_TIP },
		{ value = 2, text = L.IMG_RESAMPLE_BICUBIC, tipTitle = L.IMG_RESAMPLE_BICUBIC_TITLE, tip = L.IMG_RESAMPLE_BICUBIC_TIP },
		{ value = 1, text = L.IMG_RESAMPLE_BILINEAR, tipTitle = L.IMG_RESAMPLE_BILINEAR_TITLE,
			tip = L.IMG_RESAMPLE_BILINEAR_TIP },
	}, 78, 22, 6, function(value)
		P.SetResample(value)
	end)
	ui.resample:Place(COL2, -112)

	ui.mask = W.Text(effects, W.FONT_SMALL, nil, INNER)
	ui.mask:SetPoint("TOPLEFT", effects, "TOPLEFT", 0, -140)

	local weatherLabel = W.Label(effects, L.IMG_WEATHER, 0, -180)
	local weatherHelp = W.Text(effects, W.FONT_MUTED, L.IMG_WEATHER_HELP)
	weatherHelp:SetPoint("LEFT", weatherLabel, "RIGHT", 8, 0)
	local weatherOptions = { { value = "auto", text = L.IMG_WEATHER_AUTO, tipTitle = L.IMG_WEATHER_AUTO_TITLE,
		tip = L.IMG_WEATHER_AUTO_TIP } }
	local weatherTips = { [0] = L.IMG_WEATHER_TIP_0, [1] = L.IMG_WEATHER_TIP_1, [2] = L.IMG_WEATHER_TIP_2,
		[3] = L.IMG_WEATHER_TIP_3 }
	local weatherTexts = { [0] = L.IMG_WEATHER_0, [1] = L.IMG_WEATHER_1, [2] = L.IMG_WEATHER_2, [3] = L.IMG_WEATHER_3 }
	for value = 0, 3 do
		weatherOptions[#weatherOptions + 1] = { value = value, text = weatherTexts[value],
			tipTitle = L.IMG_WEATHER_TIP_TITLE:format(P.WeatherName(value)), tip = weatherTips[value] .. L.IMG_WEATHER_SCOPE }
	end
	ui.weather = W.Choice(effects, weatherOptions, 96, 22, 7, function(value)
		P.SetWeather(value)
	end)
	ui.weather:Place(0, -200)

	ui.grey = W.Check(effects, L.IMG_GREY, function(checked)
		P.SetNoGrey(checked)
	end)
	W.Place(ui.grey, effects, 0, -232)
	W.Tooltip(ui.grey, L.IMG_GREY, L.IMG_GREY_TIP)

	local camera = W.Slider(effects, {
		label = L.IMG_CAMERA, min = 1, max = 2.6, step = 0.1, width = 330,
		left = L.IMG_CLOSER, right = L.IMG_FARTHER, tip = L.IMG_CAMERA_TIP,
		format = function(value)
			return ("%.1f"):format(value)
		end,
		onChange = function(value)
			Queue("camera", value)
		end,
	})
	W.Place(camera, effects, 0, -264)
	camera.cvar, camera.live, camera.inverted = false, "camera", false
	ui.sliders[#ui.sliders + 1] = camera

	ui.note = W.Text(effects, W.FONT_SMALL, nil, INNER)
	ui.note:SetPoint("TOPLEFT", effects, "TOPLEFT", 0, -326)

	local saved = ns.db and ns.db.panel and ns.db.panel.imageSub
	if saved and ui.pages[saved] then
		ui.sub = saved
	end
	ShowSub(ui)
	return ui
end

local function Refresh(ui)
	local P, db = ns.Profiles, ns.db
	ShowSub(ui)
	-- A slider is not overwritten while the player is moving it.
	if Panel.Now() - ui.lastInput > 1 then
		for _, holder in ipairs(ui.sliders) do
			local value
			if holder.live then
				value = P.LiveValue(holder.live)
			else
				value = P.PictureValue(holder.cvar)
			end
			if holder.inverted then
				value = 2 - value
			end
			holder:Set(value)
		end
	end
	ui.undo:SetUsable(ns.State.UndoCount() > 0 or P.TrialActive())
	ui.fog:Set(P.Fog())
	ui.night:SetChecked(db.nightAuto == true)
	ui.always:SetChecked(P.AlwaysSharpen())
	ui.grey:SetChecked(P.NoGrey())
	ui.aa:Set(P.AntiAlias())
	ui.resample:Set(P.Resample())
	ui.weather:Set(P.Weather() or "auto")
	RefreshLooks(ui)
	RefreshNote(ui)
end

-- Sub-page of Image: "light" or "effects". Remembered in EvenframeDB.panel.imageSub.
function Panel.SelectImageSub(id)
	local ui = Panel.Ui("image")
	if not ui or not ui.pages[id] then
		return
	end
	ui.sub = id
	if ns.db then
		ns.db.panel.imageSub = id
	end
	ShowSub(ui)
	Panel.Refresh()
end

function Panel.ImageSub()
	local ui = Panel.Ui("image")
	return ui and ui.sub or nil
end

Panel.Register({ id = "image", nameKey = "TAB_IMAGE", tipKey = "TAB_IMAGE_TIP", build = Build, refresh = Refresh })
