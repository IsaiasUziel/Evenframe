-- Evenframe test harness: a simulated game client (no game needed).
-- It fakes C_CVar (with a log of every write), CreateFrame, C_Timer, events and slash
-- commands, loads the addon files in the order of the .toc and fires the login events.
--
--   local World = dofile("tests/world.lua")
--   local w = World.New({ ... })   -- see the options below
--   w.login()
--   w.slash("sharp")
--
-- Every World.New replaces the fake globals, so one world is alive at a time.

local World = {}

local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
World.HERE = HERE

-- Which addon to load. EVENFRAME_ADDON_DIR points the suites at a changed copy of the addon
-- (tests/mutations.lua does that to prove the suites notice a defect).
local elsewhere = os.getenv("EVENFRAME_ADDON_DIR")
World.ADDON = {
	dir = (elsewhere and elsewhere ~= "") and (elsewhere:gsub("/*$", "/")) or (HERE .. "/../"),
	toc = "Evenframe.toc",
	name = "Evenframe",
	db = "EvenframeDB",
	slash = "EVENFRAME",
}

---------------------------------------------------------------------------
-- Checks
---------------------------------------------------------------------------

local realPrint = print
World.print = realPrint
local pass, fail = 0, 0
local failures = {}
local scenarioName = "?"

function World.check(name, cond, detail)
	if cond then
		pass = pass + 1
	else
		fail = fail + 1
		local text = ("[%s] %s%s"):format(scenarioName, name, detail ~= nil and (" -- " .. tostring(detail)) or "")
		failures[#failures + 1] = text
		realPrint("  FAIL " .. text)
	end
	return cond and true or false
end

function World.eq(name, got, want)
	return World.check(name, tostring(got) == tostring(want), ("got %s, want %s"):format(tostring(got), tostring(want)))
end

function World.near(a, b, tolerance)
	a, b = tonumber(a), tonumber(b)
	return a ~= nil and b ~= nil and math.abs(a - b) < (tolerance or 1e-4)
end

function World.deepcopy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = World.deepcopy(v)
	end
	return out
end

function World.deepequal(a, b)
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not World.deepequal(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

function World.scenario(name, fn)
	scenarioName = name
	local before = fail
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then
		World.check("the scenario ends without a Lua error", false, err)
	end
	realPrint(("%s %s"):format(fail == before and "ok  " or "FAIL", name))
end

-- Prints the totals and returns the exit code.
function World.report(title)
	realPrint(("%s: %d checks passed, %d failed"):format(title or "tests", pass, fail))
	return fail == 0 and 0 or 1
end

function World.counts()
	return pass, fail
end

-- A field a test reads from a fake widget: nil when the addon never set it (plain indexing
-- would return the fake's catch-all method instead).
function World.field(object, key)
	return rawget(object, key)
end

---------------------------------------------------------------------------
-- Reading the .toc
---------------------------------------------------------------------------

function World.tocFiles(addon)
	addon = addon or World.ADDON
	local files, fields = {}, {}
	for raw in io.lines(addon.dir .. addon.toc) do
		local line = raw:gsub("\r", "")
		local key, value = line:match("^##%s*([^:]+):%s*(.-)%s*$")
		if key then
			fields[key] = value
		elseif line ~= "" and not line:match("^#") then
			files[#files + 1] = (line:gsub("\\", "/"))
		end
	end
	return files, fields
end

---------------------------------------------------------------------------
-- Client CVars: the values a freshly installed game could have (value, default).
---------------------------------------------------------------------------

local INITIAL = {
	RenderScale = { "1", "1" }, maxFPS = { "100", "100" }, useMaxFPS = { "0", "0" }, maxFPSBk = { "30", "30" },
	useMaxFPSBk = { "1", "1" }, Brightness = { "50", "50" }, Contrast = { "50", "50" }, Gamma = { "1", "1" },
	ResampleSharpness = { "0.2", "0.2" }, ResampleQuality = { "1", "1" }, graphicsViewDistance = { "7", "6" },
	graphicsEnvironmentDetail = { "7", "6" }, graphicsGroundClutter = { "6", "6" },
	graphicsTextureResolution = { "2", "2" }, graphicsShadowQuality = { "2", "2" }, shadowMode = { "2", "2" },
	shadowSoft = { "1", "1" }, shadowBlendCascades = { "1", "1" }, volumeFog = { "1", "1" },
	maxLightDist = { "2048", "2048" }, reflectionMode = { "3", "3" }, textureFilteringMode = { "5", "5" },
	ffxAntiAliasingMode = { "0", "0" }, ffxGlow = { "1", "1" }, graphicsParticleDensity = { "3", "3" },
	graphicsLiquidDetail = { "2", "2" }, graphicsSpellDensity = { "2", "2" }, graphicsComputeEffects = { "2", "2" },
	graphicsSSAO = { "2", "2" }, graphicsDepthEffects = { "2", "2" },
	DynamicRenderScaleMin = { "0.33", "0.33" }, targetFPS = { "60", "60" },
	GxCompatOptionalGpuFeatures = { "1", "1" }, GxCompatWorkSubmitOptimizations = { "1", "1" },
	GxCompatAsyncShaderCompilation = { "1", "1" }, GxCompatCommandListMultiThreading = { "1", "1" },
	componentTextureLevel = { "0", "0" }, RAIDcomponentTextureLevel = { "1", "0" }, animFrameSkipLOD = { "0", "0" },
	bloomUserMult = { "1", "1" }, ffxDeath = { "1", "1" }, ffxNether = { "1", "1" },
	cameraDistanceMaxZoomFactor = { "2.6", "1.9" },
}
World.INITIAL = INITIAL

---------------------------------------------------------------------------
-- The simulated world
---------------------------------------------------------------------------

-- opts:
--   addon      which addon to load (World.ADDON by default)
--   db(w, P)   returns the saved data the session starts with (or nil: a new install)
--   zone       name of the zone the player is in
--   window     { x, y }: size of the game window in pixels (2560 x 1440 by default)
--   cvars      starting values (name -> value); defaults (name -> game default)
--   missing    CVars this client does not have; locked: CVars the client locks
--   names      fixed list of client CVars (otherwise: everything the addon manages)
--   extra      more client CVars (name -> { value, default })
--   inherit    an earlier world: its CVar values carry over, as after a /reload
--   supports(name, value, raid)  false when the game does not support that value here
--   derive     "sync" or "delayed": the game re-derives hidden CVars from compute effects
--   stomp      name -> value the game overwrites one frame after a quality control is written
--   dayTime    "ok", "error", "odd" or nil (C_DateAndTime.IsDayTime); clock: GetGameTime exists
--   noDiel     registering DIEL_CYCLE_CHANGED raises an error
--   vsync      value of the read-only vsync CVar
--   mac        IsMacClient() answers true
--   popups     confirmation dialogs exist (w.popup holds the one on screen)
--   tooltips   GameTooltip exists (w.tooltip holds its lines)
--   minimap    the minimap exists
--   loaded     name -> true: other addons that are loaded
function World.New(opts)
	opts = opts or {}
	local addon = opts.addon or World.ADDON
	local w = { now = 1700000000, timers = {}, seq = 0, frames = {}, log = {}, writes = {}, writeLog = {},
		allWrites = {}, zone = opts.zone or "Quiet Meadow", combat = false, instance = false, cvars = {},
		isDay = true, hour = 12, minute = 0, noDiel = opts.noDiel, addon = addon, speed = 0 }
	local window = opts.window or { x = 2560, y = 1440 }
	w.window = window

	-- CVars ----------------------------------------------------------------
	function w.define(name, value, default)
		w.cvars[name:lower()] = { name = name, value = tostring(value), default = tostring(default or value) }
	end
	function w.get(name)
		local entry = w.cvars[name:lower()]
		return entry and entry.value or nil
	end
	-- A change made by the game or by the player with /console: not a write of the addon.
	function w.raw(name, value)
		local entry = w.cvars[name:lower()]
		if entry then
			entry.value = tostring(value)
		end
	end
	w.derive = opts.derive
	function w.count(name)
		return w.writes[name:lower()] or 0
	end
	function w.totalWrites()
		local total = 0
		for _, count in pairs(w.writes) do
			total = total + count
		end
		return total
	end
	function w.resetWrites()
		w.writes, w.writeLog = {}, {}
	end
	local locked = {}
	for _, name in ipairs(opts.locked or {}) do
		locked[name:lower()] = true
	end
	C_CVar = {
		GetCVar = function(name)
			local entry = w.cvars[tostring(name):lower()]
			return entry and entry.value or nil
		end,
		SetCVar = function(name, value)
			local key = tostring(name):lower()
			local entry = w.cvars[key]
			if not entry then
				return false
			end
			if locked[key] then
				return false
			end
			w.writes[key] = (w.writes[key] or 0) + 1
			w.writeLog[#w.writeLog + 1] = ("%s: %s -> %s"):format(entry.name, entry.value, tostring(value))
			w.allWrites[#w.allWrites + 1] = w.writeLog[#w.writeLog]
			local stored = tostring(value)
			-- opts.clamp(name, value) -> the value the game really keeps.
			if opts.clamp then
				local kept = opts.clamp(entry.name, stored)
				if kept ~= nil then
					stored = tostring(kept)
				end
			end
			entry.value = stored
			-- opts.stomp: after a quality control is written, the game re-derives one frame later
			-- and overwrites those CVars (name -> value), as it does with the hidden ones.
			if opts.stomp and (key:find("^graphics") or key:find("^raidgraphics")) then
				w.seq = w.seq + 1
				w.timers[#w.timers + 1] = { at = w.now + 0.1, seq = w.seq, fn = function()
					for other, stomped in pairs(opts.stomp) do
						w.raw(other, stomped)
					end
					w.stomped = (w.stomped or 0) + 1
				end }
			end
			-- opts.derive: like the game, writing the control re-derives its hidden CVars. "sync":
			-- at that very moment. "delayed": also once more a frame later, overwriting what the
			-- addon wrote on top (shadows and Lab savings).
			if w.derive and key == "graphicscomputeeffects" then
				local function Derive(stomp)
					local level = tonumber(entry.value) or 0
					local on = level >= 1 and "1" or "0"
					w.raw("volumeFog", on)
					w.raw("volumeFogLevel", tostring(level))
					w.raw("particulatesEnabled", on)
					w.raw("clusteredShading", on)
					if stomp then
						w.raw("shadowSoft", "1")
						w.raw("shadowMode", "2")
					end
					w.derived = (w.derived or 0) + 1
				end
				Derive(false)
				if w.derive == "delayed" then
					w.seq = w.seq + 1
					w.timers[#w.timers + 1] = { at = w.now + 0.1, seq = w.seq, fn = function()
						Derive(true)
					end }
				end
			end
			return true
		end,
		-- value, defaultValue, isStoredServerAccount, isStoredServerCharacter, isLockedFromUser, isSecure, isReadOnly
		GetCVarInfo = function(name)
			local key = tostring(name):lower()
			local entry = w.cvars[key]
			if not entry then
				return nil
			end
			return entry.value, entry.default, false, false, false, false, locked[key] or false
		end,
		GetCVarDefault = function(name)
			local entry = w.cvars[tostring(name):lower()]
			return entry and entry.default or nil
		end,
	}
	GetCVar, SetCVar = nil, nil

	-- Time and timers --------------------------------------------------------
	C_Timer = {
		After = function(seconds, fn)
			w.seq = w.seq + 1
			w.timers[#w.timers + 1] = { at = w.now + (tonumber(seconds) or 0), fn = fn, seq = w.seq }
		end,
	}
	time = function()
		return math.floor(w.now)
	end
	date = function(format, t)
		return os.date(format, t or math.floor(w.now))
	end
	GetTime = function()
		return w.now
	end
	local function runDue(limit)
		while true do
			local best, bestIndex
			for index, timer in ipairs(w.timers) do
				if timer.at <= limit and (not best or timer.at < best.at or (timer.at == best.at and timer.seq < best.seq)) then
					best, bestIndex = timer, index
				end
			end
			if not best then
				return
			end
			table.remove(w.timers, bestIndex)
			if best.at > w.now then
				w.now = best.at
			end
			best.fn()
		end
	end
	function w.advance(seconds)
		local target = w.now + seconds
		runDue(target)
		w.now = target
	end
	-- Frames drawn: moves the clock and calls the OnUpdate scripts (measurements).
	-- dt: seconds per frame (1 / fps).
	function w.frames_for(seconds, dt)
		dt = dt or 0.05
		local steps = math.floor(seconds / dt + 0.5)
		for _ = 1, steps do
			local target = w.now + dt
			runDue(target)
			w.now = target
			for _, frame in ipairs(w.frames) do
				local fn = frame.__scripts.OnUpdate
				if fn then
					fn(frame, dt)
				end
			end
		end
	end

	-- Widgets ----------------------------------------------------------------
	local NewFrame
	NewFrame = function(parent, kind, name)
		local frame = { __scripts = {}, __events = {}, __shown = true, __parent = parent, __kind = kind, __points = {},
			__name = name, __enabled = true }
		function frame:SetScript(script, fn)
			self.__scripts[script] = fn
		end
		function frame:GetScript(script)
			return self.__scripts[script]
		end
		function frame:HookScript(script, fn)
			local previous = self.__scripts[script]
			if previous then
				self.__scripts[script] = function(...)
					previous(...)
					fn(...)
				end
			else
				self.__scripts[script] = fn
			end
		end
		function frame:RegisterEvent(event)
			if w.noDiel and event == "DIEL_CYCLE_CHANGED" then
				error("Frame:RegisterEvent(): Attempt to register unknown event \"" .. event .. "\"")
			end
			self.__events[event] = true
		end
		function frame:UnregisterEvent(event)
			self.__events[event] = nil
		end
		function frame:SetPoint(point, rel, relPoint, x, y)
			if type(rel) == "number" then
				rel, relPoint, x, y = nil, nil, rel, relPoint
			end
			self.__points[#self.__points + 1] = { point, rel, relPoint, x or 0, y or 0 }
		end
		function frame:ClearAllPoints()
			self.__points = {}
		end
		function frame:SetAllPoints()
			self.__points = { { "ALL" } }
		end
		function frame:GetPoint()
			return nil
		end
		function frame:SetSize(width, height)
			self.__w, self.__h = width, height
		end
		function frame:SetWidth(width)
			self.__w = width
		end
		function frame:SetHeight(height)
			self.__h = height
		end
		function frame:GetWidth()
			return self.__w or 0
		end
		function frame:GetHeight()
			return self.__h or 0
		end
		function frame:SetText(text)
			self.__text = text
		end
		function frame:GetText()
			return self.__text
		end
		function frame:SetFontObject(font)
			self.__font = font
		end
		function frame:SetWordWrap(wrap)
			self.__nowrap = not wrap
		end
		function frame:SetMinMaxValues(low, high)
			self.__min, self.__max = low, high
		end
		function frame:GetMinMaxValues()
			return self.__min or 0, self.__max or 0
		end
		function frame:SetValue(value)
			self.__value = value
			if self.__scripts.OnValueChanged then
				self.__scripts.OnValueChanged(self, value)
			end
		end
		function frame:GetValue()
			return self.__value or 0
		end
		function frame:SetChecked(checked)
			self.__checked = checked and true or false
		end
		function frame:GetChecked()
			return self.__checked or false
		end
		function frame:Enable()
			self.__enabled = true
		end
		function frame:Disable()
			self.__enabled = false
		end
		function frame:IsEnabled()
			return self.__enabled
		end
		function frame:HasFocus()
			return false
		end
		function frame:Show()
			local was = self.__shown
			self.__shown = true
			if not was and self.__scripts.OnShow then
				self.__scripts.OnShow(self)
			end
		end
		function frame:Hide()
			local was = self.__shown
			self.__shown = false
			if was and self.__scripts.OnHide then
				self.__scripts.OnHide(self)
			end
		end
		function frame:IsShown()
			return self.__shown
		end
		setmetatable(frame, { __index = function(_, key)
			-- Only names shaped like widget methods (SetAlpha, EnableMouse...) answer; a field
			-- the addon has not set (lower case: tipHooked, label...) reads as nil, as in the game.
			if type(key) ~= "string" or not key:find("^%u") then
				return nil
			end
			if key:find("^Create") then
				return function(self, _, _, font)
					local child = NewFrame(self, key)
					child.__font = font
					return child
				end
			elseif key:find("^Get") then
				return function()
					return 0
				end
			elseif key:find("^Is") then
				return function()
					return false
				end
			end
			return function() end
		end })
		w.frames[#w.frames + 1] = frame
		if name then
			_G[name] = frame
			w.globals = w.globals or {}
			w.globals[#w.globals + 1] = name
		end
		return frame
	end
	CreateFrame = function(kind, name, parent, template)
		local frame = NewFrame(parent, kind, name)
		frame.__template = template
		return frame
	end
	UIParent = NewFrame(nil, "UIParent")
	function w.fire(event, ...)
		for _, frame in ipairs(w.frames) do
			if frame.__events[event] and frame.__scripts.OnEvent then
				frame.__scripts.OnEvent(frame, event, ...)
			end
		end
	end
	-- A click on a fake button, checkbox or card.
	function w.click(widget, checked)
		if widget.__kind == "CheckButton" then
			if checked == nil then
				checked = not widget:GetChecked()
			end
			widget:SetChecked(checked)
		end
		local fn = widget.__scripts.OnClick
		if fn then
			fn(widget, "LeftButton")
		end
	end

	-- The rest of the game API ------------------------------------------------
	print = function(...)
		local parts = {}
		for index = 1, select("#", ...) do
			parts[#parts + 1] = tostring((select(index, ...)))
		end
		w.log[#w.log + 1] = table.concat(parts, " ")
	end
	function w.logHas(text, from)
		for index = from or 1, #w.log do
			if w.log[index]:find(text, 1, true) then
				return true
			end
		end
		return false
	end
	function w.logCount(text, from)
		local count = 0
		for index = from or 1, #w.log do
			if w.log[index]:find(text, 1, true) then
				count = count + 1
			end
		end
		return count
	end
	InCombatLockdown = function()
		return w.combat
	end
	IsInInstance = function()
		return w.instance
	end
	GetRealZoneText = function()
		return w.zone
	end
	IsResting = function()
		return false
	end
	GetBuildInfo = function()
		return "1.16.0", "99999", "Jan 1 2000", 16001
	end
	IsMacClient = function()
		return opts.mac and true or false
	end
	C_VideoOptions = {
		GetCurrentGameWindowSize = function()
			return { x = window.x, y = window.y }
		end,
	}
	if opts.supports then
		C_VideoOptions.IsGraphicsSettingValueSupported = function(name, value, raid)
			return opts.supports(name, value, raid) == false and 1 or nil
		end
		C_VideoOptions.IsGraphicsCVarValueSupported = function(name, value)
			return opts.supports(name, value, false) == false and 1 or nil
		end
	end
	IsGraphicsSettingValueSupported, IsGraphicsCVarValueSupported = nil, nil
	GetPhysicalScreenSize = function()
		return window.x, window.y
	end
	C_AddOns = {
		IsAddOnLoaded = function(name)
			return opts.loaded and opts.loaded[name] and true or false
		end,
	}
	IsAddOnLoaded = nil
	C_Map, Settings, C_XMLUtil = nil, nil, nil
	ReloadUI = function()
		w.reloads = (w.reloads or 0) + 1
	end
	if opts.minimap then
		Minimap = NewFrame(UIParent, "Minimap")
		Minimap:SetSize(140, 140)
	else
		Minimap = nil
	end
	if opts.tooltips then
		w.tooltip = { lines = {} }
		GameTooltip = {
			SetOwner = function() end,
			SetText = function(_, text)
				w.tooltip.lines = { tostring(text) }
			end,
			AddLine = function(_, text)
				w.tooltip.lines[#w.tooltip.lines + 1] = tostring(text)
			end,
			Show = function()
				w.tooltip.shown = true
			end,
			Hide = function()
				w.tooltip.shown = false
			end,
		}
	else
		GameTooltip = nil
	end
	if opts.popups then
		StaticPopupDialogs = {}
		StaticPopup_Show = function(name, textArg, _, data)
			w.popup = { name = name, def = StaticPopupDialogs[name], arg = textArg, data = data }
			return w.popup
		end
		function w.acceptPopup()
			local popup = w.popup
			w.popup = nil
			popup.def.OnAccept(nil, popup.data)
		end
		function w.cancelPopup()
			local popup = w.popup
			w.popup = nil
			if popup.def.OnCancel then
				popup.def.OnCancel(nil, popup.data, "clicked")
			end
		end
	else
		StaticPopupDialogs, StaticPopup_Show = nil, nil
	end
	-- Day and night. opts.dayTime: "ok" (IsDayTime returns w.isDay), "error" (it raises),
	-- "odd" (it does not return a boolean) or nil (it does not exist). opts.clock: GetGameTime
	-- exists (w.hour, w.minute).
	if opts.dayTime == "ok" then
		C_DateAndTime = { IsDayTime = function()
			return w.isDay
		end }
	elseif opts.dayTime == "error" then
		C_DateAndTime = { IsDayTime = function()
			error("IsDayTime is broken")
		end }
	elseif opts.dayTime == "odd" then
		C_DateAndTime = { IsDayTime = function()
			return "daytime"
		end }
	else
		C_DateAndTime = nil
	end
	if opts.clock then
		GetGameTime = function()
			return w.hour, w.minute
		end
	else
		GetGameTime = nil
	end
	-- Movement, for the Lab (it pauses while the player moves).
	GetUnitSpeed = function()
		return w.speed
	end
	UISpecialFrames, BackdropTemplateMixin = {}, nil
	SlashCmdList = {}
	_G["SLASH_" .. addon.slash .. "1"], _G["SLASH_" .. addon.slash .. "2"] = nil, nil
	_G[addon.db] = nil

	-- Loading the addon --------------------------------------------------------
	local ns = {}
	w.ns = ns
	for _, file in ipairs(World.tocFiles(addon)) do
		local chunk, err = loadfile(addon.dir .. file)
		if not chunk then
			error("cannot load " .. file .. ": " .. tostring(err))
		end
		chunk(addon.name, ns)
	end
	local P = ns.Profiles
	-- A text key no language defines is a test failure wherever it happens.
	w.missingTexts = {}
	ns.OnMissingText = function(key)
		w.missingTexts[#w.missingTexts + 1] = tostring(key)
	end

	-- Client CVars: everything the addon manages except the "missing" ones.
	local missing = { bloomenable = true }
	for _, name in ipairs(opts.missing or {}) do
		missing[name:lower()] = true
	end
	w.names = opts.names or P.ManagedNames(true)
	for _, name in ipairs(w.names) do
		if not missing[name:lower()] then
			local pair = INITIAL[name] or { "0", "0" }
			w.define(name, pair[1], pair[2])
		end
	end
	for name, pair in pairs(opts.extra or {}) do
		if not missing[name:lower()] then
			w.define(name, pair[1], pair[2] or pair[1])
		end
	end
	if opts.vsync ~= nil then
		w.define("vsync", opts.vsync, "1")
	end
	for name, value in pairs(opts.cvars or {}) do
		if w.cvars[name:lower()] then
			w.cvars[name:lower()].value = tostring(value)
		end
	end
	for name, value in pairs(opts.defaults or {}) do
		if w.cvars[name:lower()] then
			w.cvars[name:lower()].default = tostring(value)
		end
	end
	-- opts.inherit: another session (like a /reload: the CVars stay as they were).
	if opts.inherit then
		for key, entry in pairs(opts.inherit.cvars) do
			if w.cvars[key] then
				w.cvars[key].value = entry.value
			end
		end
	end
	-- opts.exact: exact values of any CVar (lower-case key), after all of the above.
	for key, value in pairs(opts.exact or {}) do
		if w.cvars[key] then
			w.cvars[key].value = value
		end
	end
	if opts.db then
		_G[addon.db] = opts.db(w, P)
	end
	-- opts.manual: what the player changed by hand (/console) after the last profile.
	for name, value in pairs(opts.manual or {}) do
		w.raw(name, value)
	end
	local saved = _G[addon.db]
	w.backup0 = saved and World.deepcopy(saved.backup) or nil

	function w.slash(text)
		SlashCmdList[addon.slash](text or "")
	end
	function w.login()
		w.fire("ADDON_LOADED", addon.name)
		w.fire("PLAYER_LOGIN")
		w.fire("PLAYER_ENTERING_WORLD", true, false)
		w.advance(6)
		if not w.backup0 then
			w.backup0 = World.deepcopy(ns.db and ns.db.backup)
		end
	end
	function w.enterZone(zone)
		w.zone = zone
		w.fire("ZONE_CHANGED_NEW_AREA")
		w.advance(4)
	end
	function w.enterCombat()
		w.combat = true
		w.fire("PLAYER_REGEN_DISABLED")
	end
	function w.leaveCombat()
		w.combat = false
		w.fire("PLAYER_REGEN_ENABLED")
		w.advance(3)
	end
	-- Hovers every widget that has a tooltip, so a broken tooltip text fails here.
	function w.hoverAll()
		local count = 0
		for _, frame in ipairs(w.frames) do
			if rawget(frame, "tipTitle") and frame.__scripts.OnEnter then
				frame.__scripts.OnEnter(frame)
				count = count + 1
			end
		end
		return count
	end
	-- Writes that must never happen, whatever the scenario: a CVar the addon does not manage
	-- or is barred from, and the values known to cause trouble in this client.
	function w.unsafeWrites()
		local bad, managed, renderer = {}, {}, {}
		for _, name in ipairs(P.ManagedNames(true)) do
			managed[name:lower()] = true
		end
		for _, name in ipairs(P.EXPERIMENTAL or {}) do
			renderer[name:lower()] = true
		end
		for _, line in ipairs(w.allWrites) do
			local name, value = line:match("^(.-): .- %-> (.*)$")
			local key, number = name:lower(), tonumber(value)
			if not managed[key] then
				bad[#bad + 1] = "not managed: " .. line
			elseif ns.Cvar.Forbidden(name, renderer[key]) then
				bad[#bad + 1] = "never-write list: " .. line
			elseif key:find("shadowquality$") and number == 1 then
				bad[#bad + 1] = "shadow quality 1: " .. line
			elseif key == "ffxantialiasingmode" and (number == 3 or number == 4) then
				bad[#bad + 1] = "antialiasing 3 or 4: " .. line
			elseif key:find("liquiddetail$") and not key:find("pbr") and number and number >= 3 then
				bad[#bad + 1] = "liquid detail 3: " .. line
			elseif key == "reflectionmode" and number == 4 then
				bad[#bad + 1] = "reflection mode 4: " .. line
			end
		end
		return bad
	end
	-- No Lua error caught by the addon, no text key left undefined, backup untouched, and
	-- nothing written that must never be.
	function w.finalChecks()
		local unsafe = w.unsafeWrites()
		World.check("no unsafe write", #unsafe == 0, unsafe[1])
		World.check("no internal error in the chat", not w.logHas("internal error") and not w.logHas("error interno"))
		World.check("no db.lastError", ns.db and ns.db.lastError == nil, ns.db and ns.db.lastError)
		World.check("no undefined text key", #w.missingTexts == 0, table.concat(w.missingTexts, ", "))
		World.check("the backup is untouched", World.deepequal(ns.db.backup, w.backup0))
	end
	return w
end

return World
