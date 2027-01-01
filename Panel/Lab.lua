-- Evenframe panel, Lab page: tests settings one at a time (current value, cheaper value,
-- current value again) and lets the player keep the ones that pay off as a layer on top of
-- every profile.

local _, ns = ...
local W, L, Panel = ns.W, ns.L, ns.Panel

local GOLD, GREEN, GREY, RED = W.HEX_GOLD, W.HEX_ACTIVE, W.HEX_GREY, W.HEX_RED
local INNER = Panel.INNER
local ROW_HEIGHT = 20
local REPEAT_X, REPEAT_WIDTH = 456, 52

local COLUMNS = {
	{ titleKey = "LABP_COL_USE", x = 0, width = 24, justify = "LEFT" },
	{ titleKey = "LABP_COL_SETTING", x = 24, width = 108, justify = "LEFT" },
	{ titleKey = "LABP_COL_CHANGE", x = 134, width = 62, justify = "LEFT" },
	{ titleKey = "LABP_COL_SAVING", x = 198, width = 76, justify = "RIGHT" },
	{ titleKey = "LABP_COL_NOISE", x = 278, width = 34, justify = "RIGHT" },
	{ titleKey = "LABP_COL_VISUAL", x = 320, width = 132, justify = "LEFT" },
}

-- A text that may take up to "lines" lines (when the client supports it).
local function Lines(fontString, lines)
	if fontString.SetWordWrap then
		fontString:SetWordWrap(true)
	end
	if fontString.SetMaxLines then
		fontString:SetMaxLines(lines)
	end
	return fontString
end

local function RowTooltip(row)
	local lab = ns.db and ns.db.lab
	local result
	for _, entry in ipairs(lab and lab.results or {}) do
		if entry.cvar == row.cvar then
			result = entry
		end
	end
	if not result then
		return nil
	end
	local Lab, Cvar = ns.Lab, ns.Cvar
	local gain = Lab.FpsGain(result.base, result.saving)
	local text = L.LABP_ROW_TIP:format(Cvar.Text(result.a), Cvar.Text(result.b), result.cvar, Lab.Visual(result.cvar),
		result.saving, gain and (" (~%+.1f fps)"):format(gain) or "", result.noise or 0, tonumber(result.a1) or 0,
		tonumber(result.bms) or 0, tonumber(result.a2) or 0)
	if not Lab.Reliable(result.saving, result.noise) then
		text = text .. "\n" .. GREY .. L.LABP_UNRELIABLE .. "|r"
	end
	if result.repeated then
		text = text .. "\n" .. L.LABP_REPEATED_ON:format(Panel.When(result.repeated))
	end
	return text
end

local function Build(page)
	local Lab = ns.Lab
	local ui = { rows = {} }

	ui.start = W.Button(page, L.LABP_START, 140, function()
		Lab.Start()
	end)
	W.Place(ui.start, page, 0, 0)
	W.Tooltip(ui.start, L.LABP_START, L.LABP_START_TIP)
	ui.stop = W.Button(page, L.BUTTON_STOP, 80, function()
		Lab.Stop("user")
	end)
	W.Place(ui.stop, page, 148, 0)
	W.Tooltip(ui.stop, L.BUTTON_STOP, L.LABP_STOP_TIP)
	ui.estimate = Panel.OneLine(W.Text(page, W.FONT_MUTED, nil, 270))
	ui.estimate:SetPoint("TOPLEFT", page, "TOPLEFT", 238, -6)

	local intro = W.Text(page, W.FONT_SMALL, L.LABP_INTRO, INNER)
	intro:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -30)
	ui.progress = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.progress:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -62)

	for _, column in ipairs(COLUMNS) do
		local header = Panel.OneLine(W.Text(page, W.FONT_MUTED, L[column.titleKey], column.width, column.justify))
		header:SetPoint("TOPLEFT", page, "TOPLEFT", column.x, -94)
	end
	for index = 1, #Lab.CANDIDATES do
		local y = -110 - (index - 1) * ROW_HEIGHT
		local row = {}
		-- The row area (without the tick and the button): a tooltip with the whole text.
		row.hover = CreateFrame("Frame", nil, page)
		row.hover:SetSize(REPEAT_X - 26, ROW_HEIGHT)
		row.hover:SetPoint("TOPLEFT", page, "TOPLEFT", 24, y)
		row.hover:EnableMouse(true)
		W.Tooltip(row.hover, L.LABP_RESULT, function()
			return row.cvar and RowTooltip(row) or nil
		end)
		row.check = W.Check(page, "", function(checked)
			if row.cvar then
				Lab.SetUse(row.cvar, checked)
			end
		end)
		row.check:SetSize(20, 20)
		W.Place(row.check, page, 2, y + 2)
		W.Tooltip(row.check, L.LABP_COL_USE, function()
			if not row.cvar then
				return nil
			end
			return L.LABP_USE_TIP:format(Lab.Label(row.cvar), Lab.Visual(row.cvar))
		end)
		row.cells = {}
		for column = 2, #COLUMNS do
			local def = COLUMNS[column]
			local cell = Panel.OneLine(W.Text(page, W.FONT_SMALL, nil, def.width, def.justify))
			cell:SetPoint("TOPLEFT", page, "TOPLEFT", def.x, y - 3)
			row.cells[column] = cell
		end
		row.again = W.Flat(page, REPEAT_WIDTH, 18, L.LABP_REPEAT, function()
			if row.cvar then
				Lab.Repeat(row.cvar)
			end
		end)
		row.again.label:SetFontObject(W.FONT_SMALL)
		W.Place(row.again, page, REPEAT_X, y)
		W.Tooltip(row.again, L.LABP_REPEAT, L.LABP_REPEAT_TIP)
		ui.rows[index] = row
	end
	ui.empty = W.Text(page, W.FONT_MUTED, L.LAB_NO_RESULTS, INNER)
	ui.empty:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -112)

	ui.apply = W.Button(page, L.LABP_APPLY, 170, function()
		Lab.ApplySelected()
	end)
	W.Place(ui.apply, page, 0, -336)
	W.Tooltip(ui.apply, L.LABP_APPLY, L.LABP_APPLY_TIP)
	ui.clear = W.Button(page, L.LABP_CLEAR, 260, function()
		ns.Profiles.ClearOverrides()
	end)
	W.Place(ui.clear, page, 178, -336)
	W.Tooltip(ui.clear, L.LABP_CLEAR, L.LABP_CLEAR_TIP)
	-- Active and skipped can take several lines: each one goes under the previous one.
	ui.active = Lines(W.Text(page, W.FONT_SMALL, nil, INNER), 3)
	ui.active:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -366)
	ui.skipped = Lines(W.Text(page, W.FONT_MUTED, nil, INNER), 2)
	ui.skipped:SetPoint("TOPLEFT", ui.active, "BOTTOMLEFT", 0, -4)
	local foot = Lines(W.Text(page, W.FONT_MUTED, L.LABP_FOOT, INNER), 2)
	foot:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 2)
	return ui
end

local function Refresh(ui)
	local db, Lab, P, Cvar = ns.db, ns.Lab, ns.Profiles, ns.Cvar
	local running = Lab.IsRunning()
	local busy = ns.Bench.IsRunning()
	ui.start:SetUsable(not busy)
	ui.stop:SetUsable(running)
	if running then
		ui.estimate:SetText("")
		ui.progress:SetText(GOLD .. (Lab.Progress() or L.LABP_TESTING) .. "|r")
	else
		local list = Lab.Plan()
		local seconds = Lab.EstimateSeconds(#list)
		ui.estimate:SetText(#list > 0 and L.LABP_ESTIMATE:format(math.floor(seconds / 60), seconds % 60, #list)
			or L.LABP_NOTHING)
		local lab = db.lab
		if lab then
			local text = L.LABP_SUMMARY:format(Panel.When(lab.t), tostring(lab.zone or "?"), P.Name(lab.profile),
				Panel.Percent(lab.scale), tonumber(lab.baseMs) or 0, lab.partial and (", " .. RED .. L.LABP_PARTIAL .. "|r") or "")
			-- At the refresh rate the screen was the limit, so no saving could show.
			if tonumber(lab.atRefresh) then
				text = text .. "\n" .. GOLD .. L.LABP_AT_REFRESH:format(lab.atRefresh) .. "|r"
			end
			ui.progress:SetText(text)
		else
			ui.progress:SetText(GREY .. L.LABP_NEVER .. "|r")
		end
	end

	local results = db.lab and db.lab.results or {}
	local repeating = Lab.Repeating()
	for index, row in ipairs(ui.rows) do
		local result = results[index]
		if result then
			row.cvar = result.cvar
			row.check:SetChecked(result.use and true or false)
			row.check:SetUsable(not running)
			row.check:Show()
			row.hover:Show()
			row.again:Show()
			row.again:SetUsable(not busy)
			row.again:SetLabel(repeating == result.cvar and "..." or L.LABP_REPEAT)
			local reliable = Lab.Reliable(result.saving, result.noise)
			local gain = Lab.FpsGain(result.base, result.saving)
			local texts = {
				[2] = Lab.Label(result.cvar),
				[3] = ("%s -> %s"):format(Cvar.Text(result.a), Cvar.Text(result.b)),
				[4] = ("%.1f ms%s"):format(result.saving, gain and (" (%+.1f)"):format(gain) or ""),
				[5] = ("%.1f"):format(result.noise or 0),
				[6] = Lab.Visual(result.cvar),
			}
			for column = 2, #COLUMNS do
				local text = texts[column]
				if not reliable then
					text = GREY .. text .. "|r" -- unreliable: the whole row in grey
				elseif column == 4 and result.auto then
					text = GREEN .. text .. "|r"
				end
				row.cells[column]:SetText(text)
			end
			row.reliable = reliable
		else
			row.cvar = nil
			row.check:Hide()
			row.hover:Hide()
			row.again:Hide()
			for column = 2, #COLUMNS do
				row.cells[column]:SetText("")
			end
		end
	end
	if #results == 0 then
		ui.empty:Show()
	else
		ui.empty:Hide()
	end
	ui.apply:SetUsable(#results > 0 and not running)
	ui.clear:SetUsable(P.OverrideCount() > 0 and not running)
	-- Short labels ("Soft shadows 0") so that they fit.
	local active = {}
	for _, name in ipairs(P.OverrideNames()) do
		active[#active + 1] = ("%s %s"):format(Lab.Label(name), Cvar.Text(db.overrides[name]))
	end
	ui.active:SetText(L.LABP_ACTIVE:format(#active > 0 and table.concat(active, ", ") or L.OVERRIDES_NONE))
	local skipped = db.lab and db.lab.skipped or {}
	if not running and #skipped > 0 then
		-- Grouped by reason, so that it fits in two or three lines.
		local reasons, byReason = {}, {}
		for _, entry in ipairs(skipped) do
			local reason = Lab.SkipReason(entry)
			if not byReason[reason] then
				byReason[reason] = {}
				reasons[#reasons + 1] = reason
			end
			local list = byReason[reason]
			list[#list + 1] = Lab.Label(entry.cvar)
		end
		local parts = {}
		for _, reason in ipairs(reasons) do
			parts[#parts + 1] = ("%s (%s)"):format(table.concat(byReason[reason], ", "), reason)
		end
		ui.skipped:SetText(L.LABP_SKIPPED:format(table.concat(parts, "; ")))
	else
		ui.skipped:SetText("")
	end
end

Panel.Register({ id = "lab", nameKey = "TAB_LAB", tipKey = "TAB_LAB_TIP", build = Build, refresh = Refresh })
