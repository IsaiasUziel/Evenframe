-- Evenframe: first setup.
-- A small window that fits the addon to the computer it runs on:
--   1. "hz"         the player says the refresh rate of the screen (the game does not report it)
--   2. "measure"    20 s of the usual benchmark, with the settings the player already has
--   3. "recommend"  a quality tier with the reason in plain words; the player may pick another
--   4. "keep"       the tier is applied and a countdown asks whether to keep it; with no
--                   answer everything goes back to how it was
-- Nothing is written before step 4: until then the only thing the addon has done is the
-- backup. "Skip and choose by hand" closes the window without applying anything.
-- It runs again from the panel (Options) and with /ef setup: that is how the addon is
-- adapted to another computer, screen or graphics card.

local _, ns = ...
local L = ns.L

local Setup = {}
ns.Setup = Setup

local MEASURE_SECONDS = 20
local KEEP_SECONDS = 15
-- Frame rate with the player's own settings that earns each tier.
local HIGH_FPS, MEDIUM_FPS = 80, 40
-- Under this, the Performance profile also lowers its render scale.
local RELIEF_FPS, STRONG_RELIEF_FPS = 30, 20
local RELIEF, STRONG_RELIEF = 0.85, 0.75
local TARGET_MIN = 30
local WIDTH, HEIGHT, PAD = 456, 340, 16
local INNER = WIDTH - PAD * 2

Setup.MEASURE_SECONDS, Setup.KEEP_SECONDS = MEASURE_SECONDS, KEEP_SECONDS
Setup.HIGH_FPS, Setup.MEDIUM_FPS, Setup.RELIEF_FPS = HIGH_FPS, MEDIUM_FPS, RELIEF_FPS

-- run: { step, hz, entry (the measurement), advice, tier (the one chosen), before (capture
-- from before applying), wasDone, left (seconds of the countdown), token, note }
local run = nil
local token = 0
local frame, ui

local function RefreshPanel()
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
end

function Setup.IsRunning()
	return run ~= nil
end

-- Step in progress and seconds left of its countdown (nil when the window is closed).
function Setup.Step()
	if run then
		return run.step, run.left
	end
	return nil
end

-- What the window is working with (for the tests and /ef diag).
function Setup.State()
	return run
end

---------------------------------------------------------------------------
-- Recommendation
---------------------------------------------------------------------------

-- fps: average of the measurement. ceiling, ceilingFps: what held the frame rate, if
-- anything (see Bench.Ceiling). hz: refresh rate of the screen.
-- Returns { tier, reason, fps, hz, target, relief, limited, limit }:
--   reason   "refresh" (it reached the refresh rate), "fast", "medium" or "slow"
--   target   frame rate the medium and high tiers aim their caps at
--   relief   extra render scale reduction for Performance (only when it measured slow)
--   limited  "cap" or "vsync" when something held the frame rate below the refresh rate, so
--            the real limit of the computer is not known; limit: at how many fps
function Setup.Advise(fps, ceiling, ceilingFps, hz)
	fps = tonumber(fps)
	hz = tonumber(hz) or ns.Profiles.Hz()
	if not fps or fps <= 0 then
		return nil
	end
	local advice = { fps = fps, hz = hz }
	if ceiling == "refresh" then
		advice.tier, advice.reason, advice.target = "high", "refresh", hz
		return advice
	end
	if fps >= HIGH_FPS then
		advice.tier, advice.reason = "high", "fast"
	elseif fps >= MEDIUM_FPS then
		advice.tier, advice.reason = "medium", "medium"
	else
		advice.tier, advice.reason = "light", "slow"
	end
	advice.target = math.max(TARGET_MIN, math.min(hz, math.floor(fps + 0.5)))
	if ceiling == "cap" or ceiling == "vsync" then
		advice.limited, advice.limit = ceiling, tonumber(ceilingFps) or fps
	elseif fps < RELIEF_FPS then
		advice.relief = fps < STRONG_RELIEF_FPS and STRONG_RELIEF or RELIEF
	end
	return advice
end

local REASON_KEYS = {
	refresh = "SETUP_REASON_REFRESH", fast = "SETUP_REASON_FAST", medium = "SETUP_REASON_MEDIUM",
	slow = "SETUP_REASON_SLOW",
}

-- The recommendation in plain words.
function Setup.AdviceText(advice)
	if type(advice) ~= "table" then
		return ""
	end
	local P = ns.Profiles
	local text
	if advice.reason == "refresh" then
		text = L.SETUP_REASON_REFRESH:format(advice.hz, P.TierName(advice.tier))
	else
		text = L[REASON_KEYS[advice.reason] or "SETUP_REASON_SLOW"]:format(advice.fps, P.TierName(advice.tier))
	end
	if advice.limited == "cap" then
		text = text .. " " .. L.SETUP_LIMITED_CAP:format(advice.limit)
	elseif advice.limited == "vsync" then
		text = text .. " " .. L.SETUP_LIMITED_VSYNC:format(advice.limit)
	end
	if advice.relief then
		text = text .. " " .. L.SETUP_RELIEF:format(math.floor(advice.relief * 100 + 0.5))
	end
	return text
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function Show(widget, shown)
	if shown then
		widget:Show()
	else
		widget:Hide()
	end
end

local function PlaceButtons(primary, secondary)
	Show(ui.primary, primary ~= nil)
	Show(ui.secondary, secondary ~= nil)
	if primary then
		ui.primary:SetText(primary)
	end
	if secondary then
		ui.secondary:SetText(secondary)
	end
end

local function Render()
	if not frame or not run then
		return
	end
	local P = ns.Profiles
	local step = run.step
	Show(ui.hzRow, step == "hz")
	Show(ui.tierRow, step == "recommend")
	ui.primary:SetUsable(true)
	if step == "hz" then
		ui.body:SetText(L.SETUP_INTRO:format(MEASURE_SECONDS))
		ui.hz:Set(run.hz)
		local preset = false
		for _, value in ipairs(P.HZ_CHOICES) do
			preset = preset or value == run.hz
		end
		if not (ui.hzCustom.HasFocus and ui.hzCustom:HasFocus()) then
			ui.hzCustom:SetText(preset and "" or tostring(run.hz))
		end
		ui.detail:SetText(run.note and (ns.W.HEX_GOLD .. run.note .. "|r") or L.SETUP_HZ_HINT)
		PlaceButtons(L.SETUP_MEASURE:format(MEASURE_SECONDS), L.SETUP_SKIP)
	elseif step == "measure" then
		ui.body:SetText(L.SETUP_MEASURING:format(run.left or MEASURE_SECONDS))
		ui.detail:SetText(L.SETUP_MEASURING_HINT)
		PlaceButtons(nil, L.SETUP_CANCEL)
	elseif step == "recommend" then
		local entry, advice = run.entry, run.advice
		ui.body:SetText(L.SETUP_RESULT:format(entry.fps, tonumber(entry.low) or 0, Setup.AdviceText(advice)))
		ui.tier:Set(run.tier)
		local detail = P.TierName(run.tier) .. ": " .. P.TierDescription(run.tier)
		if run.tier ~= advice.tier then
			detail = detail .. "\n" .. ns.W.HEX_GOLD .. L.SETUP_NOT_RECOMMENDED:format(P.TierName(advice.tier)) .. "|r"
		end
		ui.detail:SetText(detail)
		PlaceButtons(L.SETUP_APPLY:format(P.TierName(run.tier)), L.SETUP_SKIP)
	elseif step == "keep" then
		ui.body:SetText(L.SETUP_KEEP_QUESTION:format(P.TierName(run.tier), P.Name(run.profile), run.left or KEEP_SECONDS))
		ui.detail:SetText(L.SETUP_KEEP_HINT)
		PlaceButtons(L.SETUP_KEEP, L.SETUP_BACK)
	end
end

local function Build()
	local W = ns.W
	local f = CreateFrame("Frame", nil, UIParent)
	f:SetSize(WIDTH, HEIGHT)
	f:SetFrameStrata("DIALOG")
	if f.SetToplevel then
		f:SetToplevel(true)
	end
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
	end)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	W.Fill(f, W.C.bg)
	local header = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	header:SetColorTexture(W.Unpack(W.C.header))
	header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
	header:SetHeight(36)
	W.Border(f, W.C.edge)
	local title = W.Text(f, W.FONT_TITLE, W.HEX_ACCENT .. "Evenframe|r  " .. L.SETUP_TITLE)
	title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -9)
	local close = W.CloseButton(f, function()
		Setup.Cancel()
	end)
	W.Tooltip(close, L.PANEL_CLOSE, L.SETUP_CLOSE_TIP)

	local parts = {}
	parts.body = W.Text(f, W.FONT_TEXT, nil, INNER)
	parts.body:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -50)
	if parts.body.SetJustifyV then
		parts.body:SetJustifyV("TOP")
	end

	-- Refresh rate: the usual ones plus a field for any other.
	local P = ns.Profiles
	parts.hzRow = CreateFrame("Frame", nil, f)
	parts.hzRow:SetSize(INNER, 24)
	parts.hzRow:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -196)
	local hzOptions = {}
	for _, hz in ipairs(P.HZ_CHOICES) do
		hzOptions[#hzOptions + 1] = { value = hz, text = tostring(hz) }
	end
	parts.hz = W.Choice(parts.hzRow, hzOptions, 44, 22, 4, function(hz)
		Setup.SetHz(hz)
	end)
	parts.hz:Place(0, 0)
	parts.hzCustom = W.EditBox(parts.hzRow, 46, 3)
	W.Place(parts.hzCustom, parts.hzRow, #P.HZ_CHOICES * 48 + 8, 1)
	if parts.hzCustom.SetNumeric then
		parts.hzCustom:SetNumeric(true)
	end
	local function TakeCustom(self)
		local text = self:GetText()
		if text and text ~= "" then
			ns.Guard(Setup.SetHz, text)
		end
	end
	parts.hzCustom:SetScript("OnEnterPressed", function(self)
		TakeCustom(self)
		self:ClearFocus()
	end)
	parts.hzCustom:SetScript("OnEditFocusLost", TakeCustom)
	W.Tooltip(parts.hzCustom, L.OPT_HZ_CUSTOM, L.OPT_HZ_CUSTOM_TIP:format(P.HZ_MIN, P.HZ_MAX))
	local unit = W.Text(parts.hzRow, W.FONT_MUTED, "Hz")
	unit:SetPoint("LEFT", parts.hzCustom, "RIGHT", 6, 0)

	parts.tierRow = CreateFrame("Frame", nil, f)
	parts.tierRow:SetSize(INNER, 24)
	parts.tierRow:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -196)
	local tierOptions = {}
	for _, id in ipairs(P.TIERS) do
		tierOptions[#tierOptions + 1] = { value = id, text = P.TierName(id), tip = function()
			return P.TierDescription(id)
		end }
	end
	parts.tier = W.Choice(parts.tierRow, tierOptions, 136, 22, 8, function(id)
		Setup.Choose(id)
	end)
	parts.tier:Place(0, 0)

	parts.detail = W.Text(f, W.FONT_SMALL, nil, INNER)
	parts.detail:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -230)
	if parts.detail.SetJustifyV then
		parts.detail:SetJustifyV("TOP")
	end

	parts.primary = W.Button(f, "", 204, function()
		Setup.Primary()
	end)
	parts.primary:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 14)
	parts.secondary = W.Button(f, "", 204, function()
		Setup.Secondary()
	end)
	parts.secondary:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 14)
	f:Hide()
	return f, parts
end

local function Open()
	if not frame then
		frame, ui = Build()
	end
	frame:Show()
	Render()
	RefreshPanel()
end

local function Close()
	token = token + 1
	run = nil
	if frame then
		if ui.hzCustom.ClearFocus then
			ui.hzCustom:ClearFocus()
		end
		frame:Hide()
	end
	RefreshPanel()
end

---------------------------------------------------------------------------
-- Steps
---------------------------------------------------------------------------

-- Opens the window on its first step. Returns true when it opened.
function Setup.Start()
	local db, P = ns.db, ns.Profiles
	if not db then
		return false
	end
	if run then
		Open()
		return true
	end
	if (ns.Bench and ns.Bench.IsRunning()) or (ns.Lab and ns.Lab.IsRunning()) then
		ns.Print(L.BENCH_BUSY)
		return false
	end
	if ns.InCombat() then
		ns.Print(L.SETUP_IN_COMBAT)
		return false
	end
	if P.InInstance() then
		ns.Print(L.SETUP_NOT_IN_INSTANCE)
		return false
	end
	-- A look on trial is settled first: its countdown would overlap this one.
	if P.TrialActive() then
		P.RevertLook()
	end
	run = { step = "hz", hz = P.Hz() }
	Open()
	return true
end

-- Refresh rate for this setup. Saved only when the recommendation is accepted.
function Setup.SetHz(value)
	if not run or run.step ~= "hz" then
		return
	end
	local P = ns.Profiles
	local hz = tonumber((tostring(value or ""):gsub("[Hh][Zz]%s*$", "")))
	if not hz or hz < P.HZ_MIN or hz > P.HZ_MAX then
		run.note = L.HZ_BAD_NUMBER:format(tostring(value), P.HZ_MIN, P.HZ_MAX)
		Render()
		return
	end
	run.hz, run.note = math.floor(hz + 0.5), nil
	Render()
	return run.hz
end

local function MeasureTick(mine)
	if mine ~= token or not run or run.step ~= "measure" then
		return
	end
	local seconds, elapsed = ns.Bench.Progress()
	if seconds then
		run.left = math.max(0, math.floor(seconds - (elapsed or 0) + 0.5))
	end
	Render()
	ns.After(1, function()
		MeasureTick(mine)
	end)
end

local function Measured(mine, entry)
	if mine ~= token or not run or run.step ~= "measure" then
		return
	end
	token = token + 1
	if type(entry) ~= "table" or not tonumber(entry.fps) then
		run.step, run.note = "hz", L.SETUP_MEASURE_FAILED
		Render()
		RefreshPanel()
		return
	end
	run.entry = entry
	run.advice = Setup.Advise(entry.fps, entry.ceiling, entry.ceilingFps, run.hz)
	if not run.advice then
		run.step, run.note = "hz", L.SETUP_MEASURE_FAILED
	else
		run.step, run.tier, run.note = "recommend", run.advice.tier, nil
	end
	Render()
	RefreshPanel()
end

-- Step 2: the usual benchmark, with the settings the player has right now.
function Setup.Measure()
	if not run or run.step ~= "hz" then
		return false
	end
	if ui and ui.hzCustom.ClearFocus then
		ui.hzCustom:ClearFocus()
	end
	if ns.InCombat() then
		run.note = L.SETUP_IN_COMBAT
		Render()
		return false
	end
	token = token + 1
	local mine = token
	run.step, run.left, run.note = "measure", MEASURE_SECONDS, nil
	local started = ns.Bench.Measure(MEASURE_SECONDS, function(entry)
		ns.Guard(Measured, mine, entry)
	end, run.hz)
	if not started then
		run.step, run.note = "hz", L.SETUP_MEASURE_FAILED
		Render()
		return false
	end
	Render()
	ns.After(1, function()
		MeasureTick(mine)
	end)
	RefreshPanel()
	return true
end

-- Step 3: the player may pick another tier than the recommended one.
function Setup.Choose(tier)
	if not run or run.step ~= "recommend" or not ns.Profiles.IsTier(tier) then
		return
	end
	run.tier = tier
	Render()
	return tier
end

local function KeepTick(mine)
	if mine ~= token or not run or run.step ~= "keep" then
		return
	end
	run.left = (run.left or KEEP_SECONDS) - 1
	if run.left <= 0 then
		Setup.Revert(true)
		return
	end
	Render()
	ns.After(1, function()
		KeepTick(mine)
	end)
end

-- Step 4: applies the tier and opens the countdown.
function Setup.Accept()
	if not run or run.step ~= "recommend" then
		return false
	end
	local db, P = ns.db, ns.Profiles
	if ns.InCombat() then
		ns.Print(L.SETUP_IN_COMBAT)
		return false
	end
	if P.InInstance() then
		ns.Print(L.SETUP_NOT_IN_INSTANCE)
		return false
	end
	local before = ns.State.Capture(L.UNDO_SETUP)
	local wasDone = db.setupDone
	local profile = P.ApplySetup({
		hz = run.hz, tier = run.tier, fpsTarget = run.advice.target, scaleRelief = run.advice.relief,
	})
	if not profile then
		return false
	end
	ns.State.Push(L.UNDO_SETUP, before)
	run.before, run.wasDone, run.profile = before, wasDone, profile
	token = token + 1
	local mine = token
	run.step, run.left = "keep", KEEP_SECONDS
	ns.Print(L.SETUP_APPLIED:format(P.TierName(run.tier), P.Name(profile), KEEP_SECONDS))
	Render()
	ns.After(1, function()
		KeepTick(mine)
	end)
	RefreshPanel()
	return true
end

function Setup.Keep()
	if not run or run.step ~= "keep" then
		return false
	end
	local P = ns.Profiles
	ns.Print(L.SETUP_KEPT:format(P.TierName(run.tier), P.CapsText()))
	ns.Detail(L.SETUP_KEPT_DETAIL)
	Close()
	return true
end

-- Back to how everything was before step 4. timeout: nobody answered.
function Setup.Revert(timeout)
	if not run or run.step ~= "keep" then
		return false
	end
	local db = ns.db
	local before, wasDone = run.before, run.wasDone
	token = token + 1
	run.step, run.before, run.left = "recommend", nil, nil
	-- The undo step stored in step 4 would lead to the same place: it is dropped.
	local stack = db.undo
	if type(stack) == "table" and stack[#stack] == before then
		table.remove(stack)
	end
	db.setupDone = wasDone
	ns.State.ApplyCapture(before, {
		exact = true,
		action = L.ACTION_SETUP_BACK,
		notice = L.COMBAT_UNDO,
		done = function(summary)
			-- Restoring a capture counts as a manual pick; this one was not.
			if not db.active and ns.Auto then
				ns.Auto.ClearOverride()
			end
			ns.Print((timeout and L.SETUP_REVERTED_TIMEOUT or L.SETUP_REVERTED):format(ns.Changes(summary.changed)))
		end,
	})
	Render()
	RefreshPanel()
	return true
end

-- "Skip and choose by hand": nothing is applied and the setup is not offered again.
function Setup.Skip()
	if not run or run.step == "keep" or run.step == "measure" then
		return false
	end
	ns.db.setupDone = true
	Close()
	ns.Print(L.SETUP_SKIPPED)
	if ns.UI and ns.UI.Show then
		ns.UI.Show("profiles")
	end
	return true
end

-- "Cancel" while measuring: the measurement stops and the window goes back to its first step.
function Setup.StopMeasure()
	if not run or run.step ~= "measure" then
		return false
	end
	token = token + 1
	run.step, run.note = "hz", nil
	if ns.Bench.IsRunning() then
		ns.Bench.Stop("setup")
	end
	Render()
	RefreshPanel()
	return true
end

-- Closing the window: a measurement in progress stops and a countdown in progress goes back.
-- Nothing stays applied and, when the setup was never finished, it stays pending.
function Setup.Cancel()
	if not run then
		return false
	end
	if run.step == "measure" then
		Setup.StopMeasure()
	elseif run.step == "keep" then
		Setup.Revert()
	end
	local pending = not ns.db.setupDone
	Close()
	if pending then
		ns.Print(L.SETUP_CLOSED_PENDING)
	end
	return true
end

-- The two buttons of the window.
function Setup.Primary()
	if not run then
		return
	end
	if run.step == "hz" then
		return Setup.Measure()
	elseif run.step == "recommend" then
		return Setup.Accept()
	elseif run.step == "keep" then
		return Setup.Keep()
	end
end

function Setup.Secondary()
	if not run then
		return
	end
	if run.step == "measure" then
		return Setup.StopMeasure()
	elseif run.step == "keep" then
		return Setup.Revert()
	end
	return Setup.Skip()
end

-- First session: the window opens by itself once. In combat or inside an instance it only
-- says how to open it later.
function Setup.Offer()
	local db = ns.db
	if not db or db.setupDone or run then
		return false
	end
	if ns.InCombat() or ns.Profiles.InInstance() or (ns.Bench and ns.Bench.IsRunning()) then
		ns.Print(L.SETUP_OFFER_LATER)
		return false
	end
	ns.Print(L.SETUP_OFFER)
	return Setup.Start()
end

-- Entering combat or an instance while it waits for an answer does not cancel anything by
-- itself: the measurement stops on its own rules and the countdown reverts through the
-- combat queue. For the tests: the pieces of the window.
function Setup.Debug()
	return frame, ui
end
