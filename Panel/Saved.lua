-- Evenframe panel, Saved page: save, apply and delete named setups, undo the last change
-- and restore the settings from before the addon.

local _, ns = ...
local W, L, Panel = ns.W, ns.L, ns.Panel

local GREEN, GREY = W.HEX_ACTIVE, W.HEX_GREY
local INNER = Panel.INNER
local ROW_HEIGHT = 32
local LIST_HEIGHT = 208 -- six rows and a half: the half row shows that there are more

local function Build(page)
	local State = ns.State
	local ui = { rows = {} }

	W.Label(page, L.SAV_HEADING, 0, 0)
	local intro = W.Text(page, W.FONT_SMALL, L.SAV_INTRO, INNER)
	intro:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -18)

	local function Save()
		local name = ui.name:GetText()
		if State.Save(name) then
			ui.name:SetText("")
			ui.lastDefault = nil
		end
		ui.name:ClearFocus()
		Panel.Refresh()
	end
	ui.name = W.EditBox(page, 284, 40)
	W.Place(ui.name, page, 6, -42)
	ui.name:SetScript("OnEnterPressed", function()
		ns.Guard(Save)
	end)
	W.Tooltip(ui.name, L.SAV_NAME, L.SAV_NAME_TIP)
	ui.inputs = { ui.name }
	ui.save = W.Button(page, L.SAV_SAVE, 210, Save)
	W.Place(ui.save, page, 298, -42)
	W.Tooltip(ui.save, L.SAV_SAVE, L.SAV_SAVE_TIP:format(ns.SNAPSHOT_MAX))

	ui.listTitle = W.Label(page, L.SAV_LIST, 0, -80)

	local list = CreateFrame("Frame", nil, page)
	list:SetSize(INNER, LIST_HEIGHT)
	W.Place(list, page, 0, -100)
	W.Fill(list, W.C.card, "BACKGROUND", 0.6)
	W.Border(list, W.C.muted)

	local scroll = CreateFrame("ScrollFrame", nil, list)
	scroll:SetPoint("TOPLEFT", list, "TOPLEFT", 1, -1)
	scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -14, 1)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(INNER - 16, ROW_HEIGHT)
	scroll:SetScrollChild(child)

	local bar = CreateFrame("Slider", nil, list)
	bar:SetOrientation("VERTICAL")
	bar:SetWidth(8)
	bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -3, -3)
	bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -3, 3)
	local barTrack = bar:CreateTexture(nil, "BACKGROUND")
	barTrack:SetAllPoints()
	barTrack:SetColorTexture(W.Unpack(W.C.track))
	local barThumb = bar:CreateTexture(nil, "OVERLAY")
	barThumb:SetColorTexture(W.Unpack(W.C.accent))
	barThumb:SetSize(8, 28)
	bar:SetThumbTexture(barThumb)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	bar:SetValue(0)
	bar:SetScript("OnValueChanged", function(_, value)
		scroll:SetVerticalScroll(tonumber(value) or 0)
	end)
	local function Wheel(_, delta)
		local low, high = bar:GetMinMaxValues()
		local value = (tonumber(bar:GetValue()) or 0) - (delta or 0) * ROW_HEIGHT
		bar:SetValue(math.max(tonumber(low) or 0, math.min(tonumber(high) or 0, value)))
	end
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", Wheel)
	ui.scroll, ui.child, ui.bar = scroll, child, bar

	ui.empty = W.Text(list, W.FONT_MUTED, L.SAV_EMPTY, INNER - 40, "CENTER")
	ui.empty:SetPoint("CENTER", list, "CENTER", 0, 0)

	for index = 1, ns.SNAPSHOT_MAX do
		local row = CreateFrame("Frame", nil, child)
		row:SetSize(INNER - 16, ROW_HEIGHT)
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
		row.bg = W.Fill(row, W.C.flat, "BACKGROUND", index % 2 == 0 and 0.35 or 0.15)
		row.mark = row:CreateTexture(nil, "ARTWORK")
		row.mark:SetColorTexture(W.Unpack(W.C.active))
		row.mark:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
		row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
		row.mark:SetWidth(3)
		row.name = Panel.OneLine(W.Text(row, W.FONT_TEXT, nil, 330))
		row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -3)
		row.info = Panel.OneLine(W.Text(row, W.FONT_MUTED, nil, 330))
		row.info:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -18)
		row.apply = W.Button(row, L.SAV_APPLY, 74, function()
			State.ApplySnapshot(row.id)
		end, 22)
		row.apply:SetPoint("RIGHT", row, "RIGHT", -70, 0)
		W.Tooltip(row.apply, L.SAV_APPLY, L.SAV_APPLY_TIP)
		row.delete = W.Button(row, L.SAV_DELETE, 62, function()
			ns.UI.ConfirmDelete(row.id)
		end, 22)
		row.delete:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		W.Tooltip(row.delete, L.SAV_DELETE, L.SAV_DELETE_TIP)
		ui.rows[index] = row
	end

	W.Separator(page, -322, INNER)
	ui.undo = W.Button(page, L.SAV_UNDO, 200, function()
		State.Undo()
	end)
	W.Place(ui.undo, page, 0, -334)
	W.Tooltip(ui.undo, L.SAV_UNDO, function()
		local label = State.UndoLabel()
		return label and L.SAV_UNDO_TIP:format(label) or L.UNDO_NOTHING
	end)
	ui.undoInfo = Panel.OneLine(W.Text(page, W.FONT_SMALL, nil, INNER - 210))
	ui.undoInfo:SetPoint("LEFT", ui.undo, "RIGHT", 10, 0)

	ui.restore = W.Button(page, L.BUTTON_RESTORE, 200, function()
		ns.UI.ConfirmRestore()
	end)
	W.Place(ui.restore, page, 0, -368)
	W.Tooltip(ui.restore, L.BUTTON_RESTORE, L.BUTTON_RESTORE_TIP)
	ui.restoreInfo = Panel.OneLine(W.Text(page, W.FONT_SMALL, nil, INNER - 210))
	ui.restoreInfo:SetPoint("LEFT", ui.restore, "RIGHT", 10, 0)

	local foot = W.Text(page, W.FONT_MUTED, L.SAV_FOOT:format(ns.UNDO_MAX), INNER)
	foot:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -406)
	return ui
end

local function Refresh(ui)
	local db, State, P = ns.db, ns.State, ns.Profiles
	local list = db.snapshots
	local count = #list

	-- Proposed name: the date and time (renewed for as long as the player leaves it alone).
	local focused = ui.name.HasFocus and ui.name:HasFocus()
	if not focused then
		local text = ui.name:GetText() or ""
		if text == "" or text == ui.lastDefault then
			ui.lastDefault = State.DefaultName()
			ui.name:SetText(ui.lastDefault)
		end
	end
	ui.save:SetUsable(count < ns.SNAPSHOT_MAX)
	ui.listTitle:SetText(L.SAV_LIST_COUNT:format(count, ns.SNAPSHOT_MAX))

	ui.child:SetHeight(math.max(ROW_HEIGHT, count * ROW_HEIGHT))
	local range = math.max(0, count * ROW_HEIGHT - LIST_HEIGHT + 2)
	ui.bar:SetMinMaxValues(0, range)
	if range > 0 then
		ui.bar:Show()
	else
		ui.bar:Hide()
	end
	if (tonumber(ui.bar:GetValue()) or 0) > range then
		ui.bar:SetValue(range)
	end
	if ui.scroll.UpdateScrollChildRect then
		ui.scroll:UpdateScrollChildRect()
	end
	if count == 0 then
		ui.empty:Show()
	else
		ui.empty:Hide()
	end

	for index, row in ipairs(ui.rows) do
		local snapshot = list[index]
		if snapshot then
			row.id = snapshot.id
			local inUse = db.currentSnapshot == snapshot.id
			row.name:SetText(inUse and (GREEN .. snapshot.name .. "|r  " .. GREY .. L.SAV_IN_USE .. "|r") or snapshot.name)
			local state = snapshot.state or {}
			local info = ("%s, %s"):format(Panel.When(snapshot.t), P.Name(state.active))
			if tonumber(snapshot.fps) then
				info = info .. L.SAV_ROW_FPS:format(snapshot.fps, tonumber(snapshot.low) or 0)
			else
				info = info .. L.SAV_ROW_UNMEASURED
			end
			row.info:SetText(info)
			if inUse then
				row.mark:Show()
			else
				row.mark:Hide()
			end
			row:Show()
		else
			row.id = nil
			row:Hide()
		end
	end

	local undoCount = State.UndoCount()
	ui.undo:SetUsable(undoCount > 0)
	local label = State.UndoLabel()
	ui.undoInfo:SetText(undoCount > 0
		and (undoCount == 1 and L.SAV_UNDO_ONE or L.SAV_UNDO_MANY):format(undoCount, tostring(label or "?"))
		or (GREY .. L.SAV_UNDO_NONE .. "|r"))

	local backupCount = 0
	for _ in pairs(type(db.backup) == "table" and db.backup or {}) do
		backupCount = backupCount + 1
	end
	ui.restore:SetUsable(backupCount > 0)
	ui.restoreInfo:SetText(backupCount > 0 and L.SAV_BACKUP:format(Panel.When(db.backupTime, true), backupCount)
		or (GREY .. L.SAV_NO_BACKUP .. "|r"))
end

Panel.Register({ id = "saved", nameKey = "TAB_SAVED", tipKey = "TAB_SAVED_TIP", build = Build, refresh = Refresh })
