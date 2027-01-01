-- Evenframe: ways in and commands.
--   /ef and /evenframe, the minimap button (own, no libraries), the addon menu next to the
--   minimap (AddonCompartmentFunc), Options > AddOns, confirmation dialogs, help and
--   diagnosis. The panel itself lives in Panel.lua and Panel/.

local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar

local UI = {}
ns.UI = UI

local GOLD, GREEN, RED, GREY = "|cffffd200", "|cff33ff99", "|cffff7777", "|cff9d9d9d"
local ICON = "Interface\\AddOns\\" .. tostring(ns.name) .. "\\media\\icon"
UI.ICON = ICON

local function YesNo(value)
	return value and (GREEN .. L.YES .. "|r") or (RED .. L.NO .. "|r")
end

local function Percent(scale)
	return math.floor((tonumber(scale) or 1) * 100 + 0.5)
end

local function When(t, long)
	t = tonumber(t)
	if not date or not t or t <= 0 then
		return "?"
	end
	return date(long and L.DATE_LONG or L.DATE_SHORT, t)
end

---------------------------------------------------------------------------
-- Picking a profile (panel cards and /ef <profile>)
---------------------------------------------------------------------------

-- Sharp, Balanced and Performance also become the default profile. City is applied without
-- changing the default profile.
function UI.PickProfile(id)
	local db = ns.db
	local P = ns.Profiles
	if not db or not P.IsProfile(id) then
		return
	end
	if ns.Bench.IsRunning() then
		ns.Print(L.PICK_BUSY)
		return
	end
	if ns.Setup and ns.Setup.IsRunning() then
		ns.Print(L.PICK_SETUP_OPEN)
		return
	end
	ns.State.Push(L.UNDO_PROFILE:format(P.Name(id)))
	-- Choosing a profile by hand is as good as finishing the first setup.
	db.setupDone = true
	if not P.IsBase(id) then
		ns.Auto.NoteManualPick()
		P.Apply(id)
		return
	end
	db.base = id
	if db.auto and ns.Auto.InCapital() then
		ns.Auto.NoteManualPick()
		P.Apply(id)
		ns.Detail(L.PICK_KEPT_IN_CAPITAL)
		return
	end
	ns.Auto.ClearOverride()
	P.Apply(id)
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------

function UI.Refresh()
	if ns.Panel then
		ns.Panel.Refresh()
	end
end

function UI.Toggle()
	ns.Panel.Toggle()
end

-- tab: id of the page to open on (optional).
function UI.Show(tab)
	ns.Panel.Show(tab)
end

---------------------------------------------------------------------------
-- Language
---------------------------------------------------------------------------

local LANGUAGE_WORDS = { english = "en", spanish = "es" }

-- Code of a language from what the player typed ("es", "spanish"...), or nil.
function UI.LanguageFromInput(text)
	local word = ns.Plain(text)
	if ns.IsLanguage(word) then
		return word
	end
	return LANGUAGE_WORDS[word] or ns.Alias("languages", word)
end

local function LanguageName(code)
	for _, language in ipairs(ns.Languages()) do
		if language.code == code then
			return language.name
		end
	end
	return tostring(code)
end

-- Panel selector and /ef lang. Chat texts change at once; the texts already placed on the
-- panel change when the interface is reloaded.
function UI.SetLanguage(code)
	local db = ns.db
	if not db or not ns.IsLanguage(code) then
		return
	end
	if code == ns.Language() then
		ns.Print(L.LANGUAGE_ALREADY:format(LanguageName(code)))
		UI.Refresh()
		return code
	end
	db.lang = code
	ns.SetLanguage(code)
	ns.Print(L.LANGUAGE_SET:format(LanguageName(code)))
	UI.Refresh()
	return code
end

---------------------------------------------------------------------------
-- Confirmation dialogs
---------------------------------------------------------------------------

local POPUP_RESTORE = "EVENFRAME_RESTORE"
local POPUP_EXPERIMENTAL = "EVENFRAME_EXPERIMENTAL"
local POPUP_DELETE = "EVENFRAME_DELETE"

local function PopupsAvailable()
	return type(StaticPopupDialogs) == "table" and type(StaticPopup_Show) == "function"
end

-- false only when showing it raised an error (then the action goes ahead unconfirmed).
local function ShowPopup(name, textArg, data)
	return (pcall(StaticPopup_Show, name, textArg, nil, data))
end

function UI.ConfirmRestore()
	if not PopupsAvailable() then
		ns.Profiles.Restore()
		return
	end
	StaticPopupDialogs[POPUP_RESTORE] = {
		text = L.POPUP_RESTORE_TEXT,
		button1 = L.POPUP_RESTORE_OK,
		button2 = L.POPUP_CANCEL,
		OnAccept = function()
			ns.Guard(ns.Profiles.Restore)
		end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		preferredIndex = 3,
	}
	if not ShowPopup(POPUP_RESTORE) then
		ns.Profiles.Restore()
	end
end

function UI.ConfirmExperimental()
	if not PopupsAvailable() then
		ns.Profiles.Experimental("")
		return
	end
	StaticPopupDialogs[POPUP_EXPERIMENTAL] = {
		text = L.POPUP_RENDERER_TEXT:format(ns.Profiles.QuitHint()),
		button1 = L.POPUP_RENDERER_OK,
		button2 = L.POPUP_CANCEL,
		OnAccept = function()
			ns.Guard(ns.Profiles.Experimental, "")
		end,
		OnCancel = function()
			UI.Refresh()
		end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		preferredIndex = 3,
	}
	if not ShowPopup(POPUP_EXPERIMENTAL) then
		ns.Profiles.Experimental("")
	end
end

function UI.ConfirmDelete(id)
	local snapshot = ns.State.Find(id)
	if not snapshot then
		return
	end
	if not PopupsAvailable() then
		ns.State.Delete(id)
		return
	end
	StaticPopupDialogs[POPUP_DELETE] = {
		text = L.POPUP_DELETE_TEXT,
		button1 = L.POPUP_DELETE_OK,
		button2 = L.POPUP_CANCEL,
		OnAccept = function(_, data)
			ns.Guard(ns.State.Delete, data)
		end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		preferredIndex = 3,
	}
	if not ShowPopup(POPUP_DELETE, snapshot.name, id) then
		ns.State.Delete(id)
	end
end

---------------------------------------------------------------------------
-- Minimap button (own: a round button on the rim of the minimap, no library)
---------------------------------------------------------------------------

local minimapButton
local atan2 = math.atan2 or function(y, x)
	return math.atan(y, x)
end

local function MinimapRadius()
	local width = Minimap and tonumber(Minimap:GetWidth()) or 140
	return width / 2 + 5
end

local function PlaceMinimapButton(angle)
	if not minimapButton then
		return
	end
	local radians = math.rad(tonumber(angle) or 200)
	local radius = MinimapRadius()
	minimapButton:ClearAllPoints()
	minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(radians) * radius, math.sin(radians) * radius)
end

local function MinimapTooltip(self)
	if not GameTooltip then
		return
	end
	local db, P = ns.db, ns.Profiles
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("Evenframe", 0.4, 0.8, 1)
	if db and db.active then
		GameTooltip:AddLine(L.MINIMAP_PROFILE:format(P.Name(db.active), Percent(Cvar.Read("RenderScale")),
			P.Cap(db.active)), 1, 1, 1)
	else
		GameTooltip:AddLine(L.MINIMAP_PAUSED, 0.62, 0.62, 0.62)
	end
	local last = db and db.last
	if type(last) == "table" and tonumber(last.fps) then
		GameTooltip:AddLine(L.MINIMAP_LAST:format(last.fps, tonumber(last.low) or 0), 1, 1, 1)
	end
	GameTooltip:AddLine(L.MINIMAP_HINT, 0.62, 0.62, 0.62, true)
	GameTooltip:Show()
end

local function CreateMinimapButton()
	if minimapButton or not Minimap or not Minimap.GetCenter then
		return minimapButton
	end
	local button = CreateFrame("Button", nil, Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("AnyUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture(136477) -- the game's round highlight for minimap buttons
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(50, 50)
	border:SetTexture(136430) -- the game's ring for minimap buttons
	border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(24, 24)
	background:SetTexture(136467) -- the game's dark disc for minimap buttons
	background:SetPoint("CENTER", button, "CENTER", 0, 0)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetTexture(ICON)
	icon:SetPoint("CENTER", button, "CENTER", 0, 0)

	button:SetScript("OnClick", function()
		ns.Guard(UI.Toggle)
	end)
	button:SetScript("OnEnter", MinimapTooltip)
	button:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
	button:SetScript("OnDragStart", function(self)
		self:LockHighlight()
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local px, py = GetCursorPosition()
			local scale = tonumber(Minimap:GetEffectiveScale()) or 1
			if not mx or not px or scale == 0 then
				return
			end
			local angle = math.deg(atan2(py / scale - my, px / scale - mx)) % 360
			if ns.db then
				ns.db.minimap.angle = angle
			end
			PlaceMinimapButton(angle)
		end)
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
	end)
	minimapButton = button
	PlaceMinimapButton(ns.db and ns.db.minimap.angle)
	return button
end

function UI.UpdateMinimap()
	local db = ns.db
	if not db then
		return
	end
	if db.minimap.hide then
		if minimapButton then
			minimapButton:Hide()
		end
		return
	end
	local button = CreateMinimapButton()
	if button then
		PlaceMinimapButton(db.minimap.angle)
		button:Show()
	end
end

function UI.SetMinimapShown(shown)
	local db = ns.db
	if not db then
		return
	end
	db.minimap.hide = not shown
	UI.UpdateMinimap()
	ns.Print(shown and L.MINIMAP_SHOWN or L.MINIMAP_HIDDEN)
	UI.Refresh()
end

---------------------------------------------------------------------------
-- Options > AddOns and the addon menu next to the minimap
---------------------------------------------------------------------------

local optionsRegistered = false

local function RegisterOptions()
	if optionsRegistered or type(Settings) ~= "table" or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
		or type(Settings.RegisterAddOnCategory) ~= "function" then
		return
	end
	optionsRegistered = true
	local canvas = CreateFrame("Frame")
	local title = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	title:SetPoint("TOPLEFT", canvas, "TOPLEFT", 16, -16)
	title:SetText("|cff66ccffEvenframe|r")
	local text = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
	text:SetWidth(560)
	text:SetJustifyH("LEFT")
	text:SetText(L.OPTIONS_TEXT)
	local open = ns.W.Button(canvas, L.OPTIONS_OPEN, 160, function()
		if SettingsPanel and HideUIPanel then
			pcall(HideUIPanel, SettingsPanel)
		end
		UI.Show()
	end)
	open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -16)
	local hint = canvas:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -10)
	hint:SetText(L.OPTIONS_HINT)
	local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, canvas, "Evenframe")
	if ok and category then
		pcall(Settings.RegisterAddOnCategory, category)
	end
end

-- Addon menu of the minimap bar (## AddonCompartmentFunc in the .toc).
function Evenframe_OnAddonCompartmentClick()
	ns.Guard(UI.Toggle)
end

---------------------------------------------------------------------------
-- Help
---------------------------------------------------------------------------

-- The help is a list of locale keys; a few lines depend on what this client offers.
local HELP = {
	"HELP_PANEL", "HELP_PROFILES", "HELP_TIER", "HELP_RAID", "HELP_SETUP", "HELP_UNDO", "HELP_SAVE", "HELP_AUTO",
	"HELP_MEASURE", "HELP_COMPARE", "HELP_STOP", "HELP_LAB", "HELP_LAB_STOP", "HELP_HISTORY", "HELP_MEMORY", "HELP_FPS",
	"HELP_HZ", "HELP_CAP", "HELP_DYNAMIC", "HELP_IMAGE", "HELP_LOOK", "HELP_NIGHT", "HELP_FOG", "HELP_MINIMAP",
	"HELP_LANG", "HELP_EXPERIMENTAL", "HELP_RESTORE", "HELP_DIAG",
}

function UI.Help()
	ns.Print(L.HELP_HEADER)
	for _, key in ipairs(HELP) do
		if key == "HELP_COMPARE" then
			ns.Detail(L.HELP_COMPARE:format(#ns.Profiles.ORDER))
		elseif key ~= "HELP_DYNAMIC" or ns.Profiles.DynamicAvailable() then
			ns.Detail(L[key])
		end
	end
end

-- /ef look (no name): the look in use and the ones to choose from.
function UI.LookStatus()
	local P = ns.Profiles
	local db = ns.db or {}
	local trialLook = P.TrialInfo()
	if db.nightAuto == true then
		ns.Print(L.LOOK_STATUS_NIGHT:format(GOLD, P.LookName(P.Style("day")), GOLD, P.LookName(P.Style("night")),
			P.PeriodName(P.Period())))
	else
		ns.Print(L.LOOK_STATUS:format(GOLD, P.LookName(P.Style("day")), P.LookText(P.LookValues("day"))))
	end
	if trialLook then
		ns.Detail(L.LOOK_STATUS_TRIAL:format(P.LookName(trialLook)))
	end
	ns.Detail(L.LOOK_USAGE)
end

-- /ef tier (no name).
function UI.TierStatus()
	local P = ns.Profiles
	ns.Print(L.TIER_STATUS:format(GOLD, P.TierName(), P.TierDescription()))
	ns.Detail(L.TIER_USAGE)
end

---------------------------------------------------------------------------
-- Diagnosis
---------------------------------------------------------------------------

-- Three lines of /ef diag: looks, day and night detection, and the effects chosen.
local function ImageLines()
	local P, db = ns.Profiles, ns.db or {}
	local trialLook, left = P.TrialInfo()
	ns.Detail(L.DG_LOOKS:format(P.LookName(P.Style("day")), P.LookText(P.LookValues("day")),
		P.LookName(P.Style("night")), P.LookText(P.LookValues("night")), P.PeriodName(P.Period()),
		trialLook and L.DG_LOOKS_TRIAL:format(P.LookName(trialLook), left) or ""))

	local status = ns.Auto.NightStatus()
	local dayTimeKeys = { day = "DG_DAYTIME_DAY", night = "DG_DAYTIME_NIGHT", error = "DG_DAYTIME_ERROR",
		other = "DG_DAYTIME_OTHER" }
	local dayTime = L[dayTimeKeys[status.dayTime] or "DG_DAYTIME_MISSING"]
	local event = status.event and L.DG_EVENT_ON:format(status.eventCount,
		status.eventLast and L.DG_EVENT_LAST:format(status.eventLast) or "") or L.DG_EVENT_MISSING
	local clock = status.hour and ("%02d:%02d"):format(status.hour, status.minute or 0) or L.DG_UNAVAILABLE
	local now = status.night == nil and L.DG_UNKNOWN or P.PeriodName(status.night and "night" or "day")
	ns.Detail(L.DG_NIGHT:format(YesNo(db.nightAuto == true), now, tostring(status.source), dayTime, event, clock,
		ns.Auto.NIGHT_FROM, ns.Auto.NIGHT_TO, ns.Auto.PERIOD_TICK, status.watching and L.DG_WATCH_ON or L.DG_WATCH_OFF,
		P.PeriodName(db.appliedPeriod or "day")))

	local function Number(value)
		return value ~= nil and Cvar.Text(value) or L.DG_UNTOUCHED
	end
	local weather = P.Weather()
	ns.Detail(L.DG_EFFECTS:format(Number(P.Bloom()), YesNo(P.AlwaysSharpen()), P.AntiAliasName(P.AntiAlias()),
		P.ResampleName(P.Resample()), weather ~= nil and ("%s (%d)"):format(P.WeatherName(weather), weather)
			or L.DG_AUTOMATIC, YesNo(P.NoGrey()), Number(P.Camera())))
	for _, item in ipairs({ { "ffxAntiAliasingMode", "MASK_ANTIALIAS" }, { "ResampleQuality", "MASK_RESAMPLE" } }) do
		local masked = P.MaskedBy(item[1])
		if masked ~= nil then
			ns.Detail(L.LAB_MASKS:format(L[item[2]], item[1] .. "=" .. masked))
		end
	end
	local current = {}
	for _, name in ipairs({ "bloomUserMult", "weatherDensity", "RAIDweatherDensity", "ffxDeath", "ffxNether",
		"cameraDistanceMaxZoomFactor" }) do
		local text = Cvar.Has(name) and (name .. "=" .. tostring(Cvar.Read(name))) or (name .. ": " .. L.DG_MISSING)
		if P.IsExtra(name) and not P.ExtraManaged(name) then
			text = text .. L.DG_UNMANAGED
		end
		current[#current + 1] = text
	end
	ns.Detail(L.DG_EFFECTS_NOW:format(table.concat(current, ", ")))
end

local function JoinKeys(map)
	local list = {}
	for key, detail in pairs(map or {}) do
		if detail == true then
			list[#list + 1] = key
		else
			list[#list + 1] = key .. "=" .. tostring(detail)
		end
	end
	table.sort(list)
	return list
end

local function ShowValue(name)
	local value = Cvar.Read(name)
	return name .. "=" .. (value ~= nil and tostring(value) or "?")
end

-- Read only: what C_CVar.GetCVarInfo says (value, default and whether it is protected).
local INFO_CVARS = { "linear", "RenderFormat", "giQuality", "bloomEnable", "shadowMode", "volumeFog",
	"ResampleQuality", "HDROutput" }

local function CVarInfo(name)
	if not (C_CVar and C_CVar.GetCVarInfo) then
		return name .. ": " .. L.DG_INFO_NO_API
	end
	local ok, value, default, _, _, isLocked, isSecure, isReadOnly = pcall(C_CVar.GetCVarInfo, name)
	if not ok then
		return name .. ": " .. L.DG_INFO_ERROR
	end
	if value == nil then
		return name .. ": " .. L.DG_MISSING
	end
	local flags = {}
	if isReadOnly then
		flags[#flags + 1] = L.DG_FLAG_READONLY
	end
	if isLocked then
		flags[#flags + 1] = L.DG_FLAG_LOCKED
	end
	if isSecure then
		flags[#flags + 1] = L.DG_FLAG_SECURE
	end
	if Cvar.Forbidden(name) then
		flags[#flags + 1] = L.DG_FLAG_NEVER
	end
	return L.DG_INFO:format(name, tostring(value), tostring(default),
		#flags > 0 and (", " .. table.concat(flags, ", ")) or "")
end

local FIT_KIND_KEYS = { pixel = "DG_FIT_PIXEL", cpu = "DG_FIT_CPU", mixed = "DG_FIT_MIXED",
	inconsistent = "DG_FIT_INCONSISTENT", refresh = "DG_FIT_REFRESH" }
local FIT_NOTE_KEYS = { ok = "DG_NOTE_OK", unreachable = "DG_NOTE_UNREACHABLE", minimum = "DG_NOTE_MINIMUM",
	spare = "DG_NOTE_SPARE", nodata = "DG_NOTE_NODATA" }

local function FitNote(note)
	return FIT_NOTE_KEYS[note] and L[FIT_NOTE_KEYS[note]] or tostring(note)
end

local function FitLine(fit)
	if type(fit) ~= "table" or not tonumber(fit.slope) then
		return L.DG_FIT_NONE
	end
	local drift = tonumber(fit.drift)
	local driftText = drift and L.DG_FIT_DRIFT:format(drift < 0 and "-" or "+", math.floor(math.abs(drift) * 100 + 0.5))
		or ""
	local kind = FIT_KIND_KEYS[fit.kind] and L[FIT_KIND_KEYS[fit.kind]] or "?"
	if fit.kind == "inconsistent" or fit.kind == "refresh" then
		-- No coefficients: they mean nothing here.
		return L.DG_FIT_PLAIN:format(When(fit.t), tostring(fit.zone or "?"), kind, driftText)
	end
	local text = L.DG_FIT:format(When(fit.t), tostring(fit.zone or "?"), kind, fit.fixed, fit.slope,
		tonumber(fit.r2) or 0, driftText)
	local parts = {}
	if fit.note30 then
		parts[#parts + 1] = L.DG_FIT_SCALE:format(30, fit.scale30 and (Percent(fit.scale30) .. "% (" .. FitNote(fit.note30) .. ")")
			or FitNote(fit.note30))
	end
	if fit.noteCap and fit.cap then
		parts[#parts + 1] = L.DG_FIT_SCALE:format(fit.cap, fit.scaleCap and (Percent(fit.scaleCap) .. "% ("
			.. FitNote(fit.noteCap) .. ")") or FitNote(fit.noteCap))
	end
	if #parts > 0 then
		text = text .. L.DG_FIT_SCALES:format(table.concat(parts, ", "))
	end
	return text .. "."
end

-- "shadowMode 2->0 after Performance (13:14)", the most recent first.
local function ReassertLine(db)
	local log = type(db.reasserted) == "table" and db.reasserted or {}
	if #log == 0 then
		return L.DG_REASSERT_NONE:format(ns.reassertCount or 0)
	end
	local parts = {}
	for index = #log, math.max(1, #log - 7), -1 do
		local entry = log[index]
		parts[#parts + 1] = L.DG_REASSERT_ITEM:format(tostring(entry.cvar), tostring(entry.found),
			tostring(entry.wanted), tostring(entry.after), When(entry.t))
	end
	return L.DG_REASSERT:format(ns.reassertCount or 0, #log, table.concat(parts, "; "))
end

local function LabLine(lab)
	if type(lab) ~= "table" or type(lab.results) ~= "table" then
		return L.DG_LAB_NONE
	end
	local parts = {}
	for _, row in ipairs(lab.results) do
		parts[#parts + 1] = ("%s %.1f ms%s"):format(row.cvar, tonumber(row.saving) or 0, row.use and "*" or "")
	end
	return L.DG_LAB:format(When(lab.t), tostring(lab.zone or "?"), ns.Profiles.Name(lab.profile),
		lab.partial and L.DG_LAB_PARTIAL or "", table.concat(parts, ", "))
end

local DIAG_BUCKETS = {
	{ "unsupported", "DG_BUCKET_UNSUPPORTED" },
	{ "failed", "DG_BUCKET_FAILED" },
	{ "clamped", "DG_BUCKET_CLAMPED" },
	{ "refused", "DG_BUCKET_REFUSED" },
	{ "readonly", "DG_BUCKET_READONLY" },
}

function UI.Diag()
	local P = ns.Profiles
	local db = ns.db or {}
	ns.Print(L.DG_HEADER:format(ns.VERSION, tostring(db.schema or "?"), LanguageName(ns.Language())))

	local version, build, toc
	if GetBuildInfo then
		local ok, v, b, _, t = pcall(GetBuildInfo)
		if ok then
			version, build, toc = v, b, t
		end
	end
	ns.Detail(L.DG_CLIENT:format(tostring(toc or "?"), tostring(version or "?"), tostring(build or "?")))

	local w, h, source = P.WindowSize()
	if w then
		ns.Detail(L.DG_WINDOW:format(math.floor(w), math.floor(h), w * h / 1000000, source))
	else
		ns.Detail(L.DG_WINDOW_UNKNOWN)
	end
	if GetPhysicalScreenSize then
		local ok, pw, ph = pcall(GetPhysicalScreenSize)
		if ok and tonumber(pw) and tonumber(ph) then
			ns.Detail(("GetPhysicalScreenSize: %dx%d."):format(math.floor(pw), math.floor(ph)))
		end
	end

	local raidText = P.RaidPresetForced() and L.DG_RAID_ALWAYS or YesNo(P.RaidPreset())
	ns.Detail(L.DG_TIER:format(P.TierName(), raidText, tostring(db.fpsTarget or "-"),
		P.ScaleRelief() and (Percent(P.ScaleRelief()) .. "%") or "-", YesNo(db.setupDone)))

	local parts = {}
	for _, id in ipairs(P.ORDER) do
		parts[#parts + 1] = ("%s %d%%"):format(P.Name(id), Percent(P.Scale(id)))
	end
	local minScale, maxScale = P.RenderScaleLimits()
	ns.Detail(L.DG_SCALES:format(table.concat(parts, ", "), minScale and (Percent(minScale) .. "%") or "?",
		maxScale and (Percent(maxScale) .. "%") or "?"))

	local secondary = P.SecondaryLighting()
	ns.Detail(L.DG_LIGHTING:format(secondary == nil and "?" or (secondary and L.YES or L.NO), P.ParticleLow()))

	local dynamicText = P.DynamicAvailable() and YesNo(db.dynamic) or (GREY .. L.DG_UNAVAILABLE .. "|r")
	ns.Detail(L.DG_PROFILE:format(P.Name(db.active), P.Name(db.base), YesNo(db.auto), dynamicText, P.Sharpness()))
	ns.Detail(L.DG_FOG:format(P.FogName(P.Fog()), P.ComputeEffects(), ShowValue("graphicsComputeEffects")))
	ImageLines()
	local detected = P.DetectedHz()
	ns.Detail(L.DG_SCREEN:format(P.Hz(), detected and L.DG_SCREEN_DETECTED:format(math.floor(detected + 0.5))
		or L.DG_SCREEN_UNDETECTED))
	ns.Detail(L.DG_CAPS:format(P.CapsText()))

	local now = {}
	for _, name in ipairs({ "RenderScale", "ResampleQuality", "ResampleSharpness", "ResampleAlwaysSharpen",
		"DynamicRenderScale", "ffxAntiAliasingMode", "graphicsTextureResolution", "graphicsShadowQuality",
		"shadowSoft", "graphicsComputeEffects", "ffxGlow", "componentTextureLevel", "animFrameSkipLOD",
		"maxFPS", "useMaxFPS", "maxFPSBk", "Brightness", "Contrast", "Gamma" }) do
		now[#now + 1] = ShowValue(name)
	end
	ns.Detail(L.DG_NOW:format(table.concat(now, ", ")))
	local info = {}
	for _, name in ipairs(INFO_CVARS) do
		info[#info + 1] = CVarInfo(name)
	end
	ns.Detail("GetCVarInfo: " .. table.concat(info, "; ") .. ".")
	local shadows = {}
	for _, name in ipairs({ "shadowMode", "shadowSoft", "shadowBlendCascades", "clusteredShading", "maxLightDist",
		"volumeFog" }) do
		shadows[#shadows + 1] = Cvar.Has(name) and ShowValue(name) or (name .. ": " .. L.DG_MISSING)
	end
	ns.Detail(L.DG_SHADOWS:format(table.concat(shadows, ", ")))
	ns.Detail(ReassertLine(db))
	ns.Detail(L.DG_OVERRIDES:format(P.OverridesText()))
	ns.Detail(FitLine(db.fit))
	ns.Detail(LabLine(db.lab))

	if P.RaidAvailable() then
		ns.Detail(L.DG_RAID:format(ShowValue("RAIDsettingsEnabled")))
	else
		ns.Detail(L.DG_RAID_MISSING)
	end

	local backupCount = 0
	for _ in pairs(type(db.backup) == "table" and db.backup or {}) do
		backupCount = backupCount + 1
	end
	ns.Detail(L.DG_BACKUP:format(backupCount, When(db.backupTime, true)))
	ns.Detail(L.DG_SAVED:format(ns.State.Count(), ns.SNAPSHOT_MAX, ns.State.UndoCount(),
		YesNo(not (db.minimap and db.minimap.hide))))

	local missing, locked = {}, {}
	for _, name in ipairs(P.ManagedNames(true)) do
		if not Cvar.Has(name) then
			missing[#missing + 1] = name
		elseif Cvar.Locked(name) then
			locked[#locked + 1] = name
		end
	end
	ns.Detail(L.DG_MISSING_LIST:format(#missing > 0 and table.concat(missing, ", ") or L.OVERRIDES_NONE))
	if #locked > 0 then
		ns.Detail(L.DG_LOCKED_LIST:format(table.concat(locked, ", ")))
	end
	for _, item in ipairs(DIAG_BUCKETS) do
		local list = JoinKeys(ns.diag[item[1]])
		if #list > 0 then
			ns.Detail(L[item[2]] .. ": " .. table.concat(list, ", "))
		end
	end

	local other = ns.OtherGraphicsAddon()
	ns.Detail(L.DG_OTHER_ADDON:format(other and (RED .. other .. "|r") or L.OVERRIDES_NONE))
	local experimental = {}
	local _, _, restart = P.ExperimentalStatus()
	for _, name in ipairs(P.EXPERIMENTAL) do
		local start = ns.sessionStart and ns.sessionStart[name]
		local text = ShowValue(name)
		if start ~= nil and not Cvar.Equal(start, Cvar.Read(name)) then
			text = text .. L.DG_AT_START:format(start)
		end
		experimental[#experimental + 1] = text
	end
	ns.Detail(L.DG_EXPERIMENTAL:format(YesNo(db.experimental), table.concat(experimental, ", "),
		restart and (", " .. RED .. L.DG_NEEDS_RESTART .. "|r") or ""))
	if db.lastError then
		ns.Detail(L.DG_LAST_ERROR:format(tostring(db.lastError):match("^[^\n]*")))
	end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

-- English words; the locale files add their own through ns.Aliases.commands / .words.
local COMMANDS = {
	ui = "ui", panel = "ui", profile = "profile", help = "help", ["?"] = "help", measure = "measure",
	compare = "compare", stop = "stop", lab = "lab", history = "history", memory = "memory", fps = "fps",
	auto = "auto", cap = "cap", hz = "hz", dynamic = "dynamic", restore = "restore", image = "image",
	look = "look", looks = "look", night = "night", fog = "fog", undo = "undo", save = "save",
	minimap = "minimap", experimental = "experimental", diag = "diag", lang = "lang", language = "lang",
	setup = "setup", tier = "tier", raid = "raid",
}
local WORDS = { on = "on", off = "off", yes = "on", no = "off", stop = "stop", minimal = "minimal", full = "full" }

local function Command(word)
	return COMMANDS[word] or ns.Alias("commands", word)
end

-- "on", "off", "stop", "minimal", "full"... from what was typed, in either language.
local function Word(text)
	local word = ns.Plain(text):gsub("%s+", "")
	return WORDS[word] or ns.Alias("words", word) or word
end
UI.Word = Word

function UI.Command(message)
	if not ns.db then
		ns.Print(L.CMD_LOADING)
		return
	end
	message = tostring(message or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local first, rest = message:match("^(%S*)%s*(.-)$")
	first = ns.Plain(first or "")
	rest = rest or ""
	local P = ns.Profiles

	local profile = P.FromInput(first)
	local command = Command(first)
	if first == "" then
		UI.Toggle()
	elseif command == "ui" then
		UI.Show()
	elseif profile and not command then
		UI.PickProfile(profile)
	elseif command == "profile" then
		local id = P.FromInput(rest)
		if id then
			UI.PickProfile(id)
		else
			ns.Print(L.CMD_PROFILES)
		end
	elseif command == "help" then
		UI.Help()
	elseif command == "measure" then
		ns.Bench.Measure(rest)
	elseif command == "compare" then
		ns.Bench.Compare()
	elseif command == "stop" then
		ns.Bench.Stop("user")
	elseif command == "lab" then
		local sub = Word(rest)
		if sub == "stop" then
			ns.Lab.Stop("user")
		elseif sub == "" then
			UI.Show("lab")
			ns.Lab.Start()
		else
			ns.Print(L.CMD_LAB_USAGE)
		end
	elseif command == "history" then
		ns.Bench.PrintHistory()
	elseif command == "memory" then
		ns.Bench.Memory()
	elseif command == "fps" then
		ns.Bench.ToggleOverlay()
	elseif command == "auto" then
		ns.Auto.Toggle()
	elseif command == "cap" then
		P.SetCap(rest)
	elseif command == "hz" then
		P.SetHz(rest)
	elseif command == "dynamic" then
		P.ToggleDynamic()
	elseif command == "restore" then
		P.Restore()
	elseif command == "image" then
		P.NeutralImage()
	elseif command == "look" then
		local id = P.LookFromInput(rest)
		if ns.Plain(rest):gsub("%s+", "") == "" then
			UI.LookStatus()
		elseif id then
			P.SetLook(id)
		else
			ns.Print(L.CMD_LOOKS)
		end
	elseif command == "night" then
		P.ToggleNightAuto()
	elseif command == "fog" then
		local sub = Word(rest)
		if sub == "" then
			P.ToggleFog()
		elseif P.IsFog(sub) then
			P.SetFog(sub)
		else
			ns.Print(L.CMD_FOG_USAGE)
		end
	elseif command == "tier" then
		local id = P.TierFromInput(rest)
		if ns.Plain(rest):gsub("%s+", "") == "" then
			UI.TierStatus()
		elseif id then
			P.SetTier(id)
		else
			ns.Print(L.TIER_USAGE)
		end
	elseif command == "raid" then
		local sub = Word(rest)
		if sub == "" then
			P.SetRaidPreset(not P.RaidPreset())
		elseif sub == "on" or sub == "off" then
			P.SetRaidPreset(sub == "on")
		else
			ns.Print(L.CMD_RAID_USAGE)
		end
	elseif command == "setup" then
		ns.Setup.Start()
	elseif command == "lang" then
		local code = UI.LanguageFromInput(rest)
		if code then
			UI.SetLanguage(code)
		else
			ns.Print(L.CMD_LANG_USAGE:format(LanguageName(ns.Language())))
		end
	elseif command == "undo" then
		ns.State.Undo()
	elseif command == "save" then
		ns.State.Save(rest)
	elseif command == "minimap" then
		UI.SetMinimapShown(ns.db.minimap.hide)
	elseif command == "experimental" then
		P.Experimental(rest)
	elseif command == "diag" then
		UI.Diag()
	else
		ns.Print(L.CMD_UNKNOWN:format(first))
	end
	UI.Refresh()
end

SLASH_EVENFRAME1 = "/ef"
SLASH_EVENFRAME2 = "/evenframe"
SlashCmdList["EVENFRAME"] = function(message)
	ns.Guard(UI.Command, message)
end

---------------------------------------------------------------------------
-- Start: minimap button, Options > AddOns, first setup and the other-addon notice
---------------------------------------------------------------------------

ns.Listen("PLAYER_LOGIN", function()
	UI.UpdateMinimap()
	RegisterOptions()
end)

local greeted = false
ns.Listen("PLAYER_ENTERING_WORLD", function()
	if greeted then
		return
	end
	greeted = true
	ns.After(4, function()
		if ns.db and not ns.db.setupDone then
			ns.Setup.Offer()
		end
		ns.WarnOtherAddon()
	end)
end)
