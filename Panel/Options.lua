-- Evenframe panel, Options page: refresh rate of the screen, language, minimap button, the
-- first setup and what to do before uninstalling.
-- Layout (y from the top of the page): 0 refresh rate - -20 choices - -50 caps - -84 language
-- -162 minimap button - -206 first setup - -310 uninstalling - -424 other addons.

local _, ns = ...
local W, L, Panel = ns.W, ns.L, ns.Panel

local GOLD, GREEN, GREY = W.HEX_GOLD, W.HEX_ACTIVE, W.HEX_GREY
local INNER = Panel.INNER
local HZ_WIDTH, HZ_GAP = 54, 4

local function Build(page)
	local P = ns.Profiles
	local ui = {}

	-- Refresh rate: the game does not report it, so the player chooses it.
	local hzLabel = W.Label(page, L.OPT_HZ, 0, 0)
	local hzHelp = W.Text(page, W.FONT_MUTED, L.OPT_HZ_HELP)
	hzHelp:SetPoint("LEFT", hzLabel, "RIGHT", 8, 0)
	local hzOptions = {}
	for _, hz in ipairs(P.HZ_CHOICES) do
		hzOptions[#hzOptions + 1] = {
			value = hz,
			text = L.OPT_HZ_VALUE:format(hz),
			tip = function()
				return L.OPT_HZ_TIP:format(hz, P.CapsTextAt(hz))
			end,
		}
	end
	ui.hz = W.Choice(page, hzOptions, HZ_WIDTH, 22, HZ_GAP, function(hz)
		P.SetHz(hz)
	end)
	ui.hz:Place(0, -20)
	-- Any other rate: typed here (or with /ef hz <n>).
	ui.hzCustom = W.EditBox(page, 52, 3)
	W.Place(ui.hzCustom, page, #P.HZ_CHOICES * (HZ_WIDTH + HZ_GAP) + 8, -19)
	if ui.hzCustom.SetNumeric then
		ui.hzCustom:SetNumeric(true)
	end
	ui.hzCustom:SetScript("OnEnterPressed", function(self)
		local text = self:GetText()
		self:ClearFocus()
		if text and text ~= "" then
			ns.Guard(P.SetHz, text)
		end
		Panel.Refresh()
	end)
	W.Tooltip(ui.hzCustom, L.OPT_HZ_CUSTOM, L.OPT_HZ_CUSTOM_TIP:format(P.HZ_MIN, P.HZ_MAX))
	ui.inputs = { ui.hzCustom }
	ui.caps = Panel.OneLine(W.Text(page, W.FONT_SMALL, nil, INNER))
	ui.caps:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -50)

	-- Language: English by default whatever the language of the game.
	local languageLabel = W.Label(page, L.OPT_LANGUAGE, 0, -84)
	local languageHelp = W.Text(page, W.FONT_MUTED, L.OPT_LANGUAGE_HELP)
	languageHelp:SetPoint("LEFT", languageLabel, "RIGHT", 8, 0)
	local languages = {}
	for _, language in ipairs(ns.Languages()) do
		languages[#languages + 1] = { value = language.code, text = language.name }
	end
	ui.language = W.Choice(page, languages, 120, 22, 6, function(code)
		ns.UI.SetLanguage(code)
	end)
	ui.language:Place(0, -104)
	ui.builtIn = ns.Language()
	ui.reload = W.Button(page, L.OPT_RELOAD, 170, function()
		if type(ReloadUI) == "function" then
			ReloadUI()
		end
	end, 22)
	W.Place(ui.reload, page, INNER - 170, -104)
	W.Tooltip(ui.reload, L.OPT_RELOAD, L.OPT_RELOAD_TIP)
	ui.languageNote = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.languageNote:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -132)

	ui.minimap = W.Check(page, L.OPT_MINIMAP, function(checked)
		ns.UI.SetMinimapShown(checked)
	end)
	W.Place(ui.minimap, page, -2, -162)
	W.Tooltip(ui.minimap, L.OPT_MINIMAP, L.OPT_MINIMAP_TIP)

	-- First setup: measures this computer and recommends a tier. Run it again after
	-- changing computer, screen or graphics card.
	W.Separator(page, -196, INNER)
	W.Label(page, L.OPT_SETUP, 0, -206)
	local setupText = W.Text(page, W.FONT_SMALL, L.OPT_SETUP_TEXT, INNER)
	setupText:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -224)
	ui.setup = W.Button(page, L.OPT_SETUP_RUN, 200, function()
		ns.Setup.Start()
	end)
	W.Place(ui.setup, page, 0, -262)
	W.Tooltip(ui.setup, L.OPT_SETUP_RUN, L.OPT_SETUP_TIP)
	ui.setupInfo = Panel.OneLine(W.Text(page, W.FONT_SMALL, nil, INNER - 210))
	ui.setupInfo:SetPoint("LEFT", ui.setup, "RIGHT", 10, 0)

	-- Uninstalling: the game keeps the graphics settings, not the addon.
	W.Separator(page, -300, INNER)
	W.Label(page, L.OPT_UNINSTALL, 0, -310)
	local uninstallText = W.Text(page, W.FONT_SMALL, L.OPT_UNINSTALL_TEXT, INNER)
	uninstallText:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -328)
	ui.restore = W.Button(page, L.BUTTON_RESTORE, 200, function()
		ns.UI.ConfirmRestore()
	end)
	W.Place(ui.restore, page, 0, -380)
	W.Tooltip(ui.restore, L.BUTTON_RESTORE, L.BUTTON_RESTORE_TIP)

	ui.other = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.other:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -424)
	return ui
end

local function Refresh(ui)
	local db, P = ns.db, ns.Profiles
	local hz = P.Hz()
	ui.hz:Set(hz)
	local preset = false
	for _, value in ipairs(P.HZ_CHOICES) do
		if value == hz then
			preset = true
		end
	end
	local focused = ui.hzCustom.HasFocus and ui.hzCustom:HasFocus()
	if not focused then
		ui.hzCustom:SetText(preset and "" or tostring(hz))
	end
	ui.caps:SetText(L.OPT_CAPS:format(P.CapsText()))

	local code = ns.Language()
	ui.language:Set(code)
	-- The texts already placed keep the language the panel was built in until a reload.
	ui.languageNote:SetText(ui.builtIn ~= code and (GOLD .. L.OPT_LANGUAGE_PENDING .. "|r")
		or (GREY .. L.OPT_LANGUAGE_NOTE .. "|r"))

	ui.minimap:SetChecked(not (db.minimap and db.minimap.hide))

	ui.setup:SetUsable(not (ns.Bench.IsRunning() or ns.Setup.IsRunning()))
	if ns.Setup.IsRunning() then
		ui.setupInfo:SetText(GOLD .. L.OPT_SETUP_RUNNING .. "|r")
	elseif db.setupDone then
		ui.setupInfo:SetText(GREEN .. L.OPT_SETUP_DONE:format(P.TierName()) .. "|r")
	else
		ui.setupInfo:SetText(GOLD .. L.OPT_SETUP_PENDING .. "|r")
	end

	local backupCount = 0
	for _ in pairs(type(db.backup) == "table" and db.backup or {}) do
		backupCount = backupCount + 1
	end
	ui.restore:SetUsable(backupCount > 0)

	local other = ns.OtherGraphicsAddon()
	ui.other:SetText(other and L.OTHER_ADDON_NOTICE:format(other) or "")
end

Panel.Register({ id = "options", nameKey = "TAB_OPTIONS", tipKey = "TAB_OPTIONS_TIP", build = Build, refresh = Refresh })
