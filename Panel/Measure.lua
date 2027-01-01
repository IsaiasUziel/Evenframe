-- Evenframe panel, Measure page: the 20 s measurement, the comparison of the profiles with
-- its diagnosis, the FPS counter, the table of the last results, addon memory and the
-- experimental renderer options.

local _, ns = ...
local W, L, Panel = ns.W, ns.L, ns.Panel

local GOLD, GREEN, GREY, RED = W.HEX_GOLD, W.HEX_ACTIVE, W.HEX_GREY, W.HEX_RED
local INNER = Panel.INNER
local MEASURE_SECONDS = 20
local TABLE_ROWS = 8

local COLUMNS = {
	{ titleKey = "MEA_COL_PROFILE", x = 0, width = 96, justify = "LEFT" },
	{ titleKey = "MEA_COL_ZONE", x = 96, width = 150, justify = "LEFT" },
	{ titleKey = "MEA_COL_SCALE", x = 246, width = 56, justify = "RIGHT" },
	{ titleKey = "MEA_COL_MEAN", x = 302, width = 62, justify = "RIGHT" },
	{ titleKey = "MEA_COL_LOW", x = 364, width = 66, justify = "RIGHT" },
	{ titleKey = "MEA_COL_STUTTER", x = 430, width = 70, justify = "RIGHT" },
}

-- Short form of "scale needed for N fps" in the diagnosis of the last comparison.
local function ShortScale(fps, scale, note)
	if note == "unreachable" then
		return L.MEA_SCALE_UNREACHABLE:format(fps)
	elseif note == "minimum" then
		return L.MEA_SCALE_MINIMUM:format(fps, Panel.Percent(scale))
	elseif note == "spare" then
		return L.MEA_SCALE_SPARE:format(fps, Panel.Percent(scale))
	elseif note == "ok" then
		return L.MEA_SCALE_OK:format(fps, Panel.Percent(scale))
	end
	return L.MEA_SCALE_UNKNOWN:format(fps)
end

-- One or two lines with the diagnosis of a comparison.
function Panel.FitText(fit)
	local percent = math.floor((tonumber(fit.r2) or 0) * 100 + 0.5)
	if fit.kind == "refresh" then
		return GREEN .. L.MEA_FIT_REFRESH .. "|r"
	elseif fit.kind == "pixel" then
		local text = L.MEA_FIT_PIXEL:format(fit.fixed, fit.slope, percent, ShortScale(30, fit.scale30, fit.note30))
		if fit.cap and fit.cap ~= 30 then
			text = text .. "; " .. ShortScale(fit.cap, fit.scaleCap, fit.noteCap)
		end
		return text .. "."
	elseif fit.kind == "cpu" then
		return L.MEA_FIT_CPU
	elseif fit.kind == "inconsistent" then
		return RED .. L.MEA_FIT_INCONSISTENT_HEAD .. "|r" .. L.MEA_FIT_INCONSISTENT
	end
	return L.MEA_FIT_MIXED:format(tonumber(fit.fixed) or 0, tonumber(fit.slope) or 0, percent)
end

-- Tooltip of the last comparison: the values each profile was measured with.
local function CompareTooltip()
	local compare = ns.db and ns.db.lastCompare
	if type(compare) ~= "table" or type(compare.rows) ~= "table" or #compare.rows == 0 then
		return nil
	end
	local lines = {}
	local function Line(name, effective, warnings)
		local parts = {}
		for _, cvar in ipairs(ns.Bench.TRACKED) do
			if type(effective) == "table" and effective[cvar] ~= nil then
				parts[#parts + 1] = cvar .. " " .. tostring(effective[cvar])
			end
		end
		local text = name .. ": " .. (#parts > 0 and table.concat(parts, ", ") or L.MEA_NO_DATA)
		if type(warnings) == "table" and #warnings > 0 then
			text = text .. "\n   " .. RED .. L.MEA_UNEXPECTED:format(table.concat(warnings, ", ")) .. "|r"
		end
		lines[#lines + 1] = text
	end
	for _, row in ipairs(compare.rows) do
		Line(ns.Profiles.Name(row.profile), row.effective, row.warnings)
	end
	if type(compare.again) == "table" then
		Line(L.MEA_AT_THE_END:format(ns.Profiles.Name(compare.again.profile)), compare.again.effective,
			compare.again.warnings)
	end
	return table.concat(lines, "\n")
end
Panel.CompareTooltip = CompareTooltip

local function Build(page)
	local Bench = ns.Bench
	local ui = { cells = {} }
	local profiles = #ns.Profiles.ORDER

	local measureText = L.MEA_MEASURE:format(MEASURE_SECONDS)
	ui.measure = W.Button(page, measureText, 120, function()
		Bench.Measure(MEASURE_SECONDS)
	end)
	W.Place(ui.measure, page, 0, 0)
	W.Tooltip(ui.measure, measureText, L.MEA_MEASURE_TIP:format(MEASURE_SECONDS))
	ui.compare = W.Button(page, L.MEA_COMPARE, 150, function()
		Bench.Compare()
	end)
	W.Place(ui.compare, page, 128, 0)
	W.Tooltip(ui.compare, L.MEA_COMPARE, L.MEA_COMPARE_TIP:format(profiles, profiles * 15))
	ui.stop = W.Button(page, L.BUTTON_STOP, 80, function()
		Bench.Stop("user")
	end)
	W.Place(ui.stop, page, 286, 0)
	W.Tooltip(ui.stop, L.BUTTON_STOP, L.MEA_STOP_TIP)
	ui.fps = W.Check(page, L.MEA_COUNTER, function(checked)
		Bench.SetOverlay(checked)
	end)
	W.Place(ui.fps, page, 382, 0)
	W.Tooltip(ui.fps, L.MEA_COUNTER, L.MEA_COUNTER_TIP)

	ui.state = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.state:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -32)

	W.Label(page, L.MEA_HISTORY, 0, -62)
	for _, column in ipairs(COLUMNS) do
		local header = Panel.OneLine(W.Text(page, W.FONT_MUTED, L[column.titleKey], column.width, column.justify))
		header:SetPoint("TOPLEFT", page, "TOPLEFT", column.x, -82)
	end
	for row = 1, TABLE_ROWS do
		ui.cells[row] = {}
		for index, column in ipairs(COLUMNS) do
			local cell = Panel.OneLine(W.Text(page, W.FONT_SMALL, nil, column.width, column.justify))
			cell:SetPoint("TOPLEFT", page, "TOPLEFT", column.x, -82 - row * 16)
			ui.cells[row][index] = cell
		end
	end
	ui.empty = W.Text(page, W.FONT_MUTED, L.MEA_EMPTY:format(measureText), INNER)
	ui.empty:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -100)

	W.Label(page, L.MEA_LAST_COMPARE, 0, -222)
	ui.compareText = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.compareText:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -240)
	-- Hovering the comparison shows the values each profile was measured with.
	ui.compareHover = CreateFrame("Frame", nil, page)
	ui.compareHover:SetSize(INNER, 78)
	ui.compareHover:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -240)
	ui.compareHover:EnableMouse(true)
	W.Tooltip(ui.compareHover, L.MEA_COMPARE_VALUES, CompareTooltip)

	W.Separator(page, -322, INNER)
	W.Label(page, L.MEA_ADVANCED, 0, -332)
	-- To the right of "Advanced": it only reads, it changes no setting.
	ui.memory = W.Button(page, L.MEA_MEMORY, 160, function()
		Bench.Memory()
	end, 22)
	W.Place(ui.memory, page, INNER - 160, -328)
	W.Tooltip(ui.memory, L.MEA_MEMORY, L.MEA_MEMORY_TIP)
	ui.experimental = W.Check(page, L.MEA_RENDERER, function(checked, check)
		if checked then
			check:SetChecked(false) -- it gets ticked only after confirming
			ns.UI.ConfirmExperimental()
		else
			ns.Profiles.Experimental("off")
		end
	end)
	W.Place(ui.experimental, page, -2, -352)
	W.Tooltip(ui.experimental, L.MEA_RENDERER, L.MEA_RENDERER_TIP)
	ui.expStatus = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.expStatus:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -382)
	return ui
end

local function Refresh(ui)
	local db, P, Bench = ns.db, ns.Profiles, ns.Bench
	local running = Bench.IsRunning()
	ui.measure:SetUsable(not running)
	ui.compare:SetUsable(not running)
	ui.stop:SetUsable(running)
	ui.fps:SetChecked(Bench.OverlayShown())
	if running then
		ui.state:SetText(GOLD .. L.MEA_RUNNING .. "|r")
	else
		ui.state:SetText(GREY .. L.MEA_IDLE .. "|r")
	end

	local history = db.history
	local shown = 0
	for row = 1, TABLE_ROWS do
		local entry = history[#history - row + 1]
		local cells = ui.cells[row]
		if entry then
			shown = shown + 1
			local fps, cap = tonumber(entry.fps) or 0, tonumber(entry.cap)
			local fpsText = ("%.1f"):format(fps)
			-- Green: it reached its limit (the cap, or the refresh rate of the screen).
			if entry.ceiling or (cap and fps >= cap * 0.97) then
				fpsText = GREEN .. fpsText .. "|r"
			elseif cap and fps < cap * 0.85 then
				fpsText = RED .. fpsText .. "|r"
			end
			cells[1]:SetText(P.Name(entry.profile))
			cells[2]:SetText(tostring(entry.zone or "?"))
			cells[3]:SetText(("%d%%"):format(Panel.Percent(entry.scale)))
			cells[4]:SetText(fpsText)
			cells[5]:SetText(("%.0f"):format(tonumber(entry.low) or 0))
			cells[6]:SetText(("%.1f%%"):format(tonumber(entry.stutter) or 0))
		else
			for _, cell in ipairs(cells) do
				cell:SetText("")
			end
		end
	end
	if shown == 0 then
		ui.empty:Show()
	else
		ui.empty:Hide()
	end

	local compare = db.lastCompare
	if type(compare) == "table" and type(compare.rows) == "table" and #compare.rows > 0 then
		local parts = {}
		for _, row in ipairs(compare.rows) do
			local text = ("%s %.0f (%.0f)"):format(P.Name(row.profile), tonumber(row.fps) or 0, tonumber(row.low) or 0)
			if tonumber(row.cap) and (tonumber(row.fps) or 0) >= row.cap then
				text = GREEN .. text .. "|r"
			end
			if type(row.warnings) == "table" and #row.warnings > 0 then
				text = text .. RED .. "!|r" -- measured with other values than expected (see the tooltip)
			end
			parts[#parts + 1] = text
		end
		local text = L.MEA_COMPARE_HEAD:format(Panel.When(compare.t), tostring(compare.zone or "?"),
			table.concat(parts, ", "))
		local drift = tonumber(compare.drift)
		if drift and type(compare.again) == "table" then
			local driftText = L.MEA_DRIFT:format(P.Name(compare.again.profile), drift < 0 and "-" or "+",
				math.floor(math.abs(drift) * 100 + 0.5))
			if math.abs(drift) > Bench.DRIFT_LIMIT then
				driftText = RED .. driftText .. L.MEA_DRIFT_HIGH .. "|r"
			end
			text = text .. "\n" .. driftText .. "."
		end
		local fit = db.fit
		if type(fit) == "table" and fit.t == compare.t then
			text = text .. "\n" .. Panel.FitText(fit)
		end
		ui.compareText:SetText(text)
	else
		ui.compareText:SetText(GREY .. L.MEA_NO_COMPARE .. "|r")
	end

	local rows, allOn, restart = P.ExperimentalStatus()
	if #rows == 0 then
		ui.experimental:SetChecked(false)
		ui.experimental:SetUsable(false)
		ui.expStatus:SetText(GREY .. L.MEA_RENDERER_MISSING .. "|r")
	else
		ui.experimental:SetUsable(true)
		ui.experimental:SetChecked(allOn)
		local parts = {}
		for _, row in ipairs(rows) do
			parts[#parts + 1] = ("%s: %s"):format(row.label, Panel.OnOff(row.value))
		end
		local text = table.concat(parts, ", ") .. "."
		if restart then
			text = text .. "\n" .. RED .. L.MEA_RENDERER_RESTART:format(P.QuitHint()) .. "|r"
		end
		ui.expStatus:SetText(text)
	end
end

Panel.Register({ id = "measure", nameKey = "TAB_MEASURE", tipKey = "TAB_MEASURE_TIP", build = Build, refresh = Refresh })
