-- Evenframe: main panel (EvenframePanel), 540x580, movable, with one tab per page.
-- This file owns the window and the tab bar. Each page lives in Panel/<Page>.lua and signs up
-- with Panel.Register; pages are found by their id ("profiles", "image"...), never by the
-- text on the tab, so they work the same in every language.
-- ESC closes it (UISpecialFrames). Its position is kept in EvenframeDB.panel.

local _, ns = ...
local W = ns.W
local L = ns.L

local Panel = {}
ns.Panel = Panel

local WIDTH, HEIGHT = 540, 580
local PAD = 16
local INNER = WIDTH - PAD * 2 -- 508
local CONTENT_TOP = -98
local TAB_HEIGHT, TAB_GAP = 26, 5
local FRAME_NAME = "EvenframePanel"

Panel.WIDTH, Panel.HEIGHT, Panel.PAD, Panel.INNER = WIDTH, HEIGHT, PAD, INNER
Panel.PAGE_HEIGHT = HEIGHT + CONTENT_TOP - PAD -- 466

local frame
local registered = {} -- page definitions, in tab order
local tabs = {} -- built tabs: { button, page, def, ui }
local current = 1

---------------------------------------------------------------------------
-- Helpers shared by the pages
---------------------------------------------------------------------------

function Panel.Percent(scale)
	return math.floor((tonumber(scale) or 1) * 100 + 0.5)
end

function Panel.Now()
	return GetTime and GetTime() or 0
end

-- Coloured "yes" / "no" for a CVar that is on when it holds 1.
function Panel.OnOff(value)
	return ns.Cvar.Equal(value, "1") and (W.HEX_ACTIVE .. L.YES .. "|r") or (W.HEX_GREY .. L.NO .. "|r")
end

function Panel.OneLine(fontString)
	if fontString.SetWordWrap then
		fontString:SetWordWrap(false)
	end
	return fontString
end

-- A saved moment as short text; long = with the year.
function Panel.When(t, long)
	t = tonumber(t)
	if not date or not t or t <= 0 then
		return "?"
	end
	return date(long and L.DATE_LONG or L.DATE_SHORT, t)
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------

-- def: id, nameKey (tab text), tipKey (tab tooltip), build(page) -> ui, refresh(ui).
function Panel.Register(def)
	registered[#registered + 1] = def
end

-- Position of a page in the tab bar (nil when there is no such page).
function Panel.TabIndex(id)
	for index, def in ipairs(registered) do
		if def.id == id then
			return index
		end
	end
	return nil
end

function Panel.CurrentTab()
	local def = registered[current]
	return def and def.id or nil
end

-- The widgets of a built page (nil before the panel was opened for the first time).
function Panel.Ui(id)
	local tab = tabs[Panel.TabIndex(id) or 0]
	return tab and tab.ui or nil
end

local function ShowTab(index)
	current = index
	for i, tab in ipairs(tabs) do
		tab.button:SetSelected(i == index)
		if i == index then
			tab.page:Show()
		else
			tab.page:Hide()
		end
	end
end

local function SavePosition(self)
	local db = ns.db
	if not db then
		return
	end
	local point, _, relativePoint, x, y = self:GetPoint(1)
	if point then
		db.panel.point, db.panel.relativePoint, db.panel.x, db.panel.y = point, relativePoint, x, y
	end
end

local function Build()
	-- The only global name of the addon besides the saved data and the compartment function.
	local f = CreateFrame("Frame", FRAME_NAME, UIParent)
	f:SetSize(WIDTH, HEIGHT)
	f:SetFrameStrata("HIGH") -- under the confirmation dialogs (DIALOG)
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
		SavePosition(self)
	end)

	W.Fill(f, W.C.bg)
	local header = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	header:SetColorTexture(W.Unpack(W.C.header))
	header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
	header:SetHeight(48)
	W.Border(f, W.C.edge)

	local title = W.Text(f, W.FONT_TITLE, W.HEX_ACCENT .. "Evenframe|r")
	title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -9)
	local subtitle = W.Text(f, W.FONT_SMALL, L.PANEL_SUBTITLE)
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	local version = W.Text(f, W.FONT_MUTED, "v" .. tostring(ns.VERSION), nil, "RIGHT")
	version:SetPoint("TOPRIGHT", f, "TOPRIGHT", -38, -16)
	local close = W.CloseButton(f, function()
		f:Hide()
	end)
	W.Tooltip(close, L.PANEL_CLOSE, L.PANEL_CLOSE_TIP)

	-- The tabs share the inner width whatever their number.
	local count = math.max(1, #registered)
	local tabWidth = (INNER - (count - 1) * TAB_GAP) / count
	for index, def in ipairs(registered) do
		local button = W.Flat(f, tabWidth, TAB_HEIGHT, L[def.nameKey], function()
			Panel.SelectTab(def.id)
		end)
		button:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (index - 1) * (tabWidth + TAB_GAP), -58)
		button.id = def.id
		if button.label.SetFontObject then
			button.label:SetFontObject(W.FONT_SMALL)
		end
		W.Tooltip(button, L[def.nameKey], L[def.tipKey])
		local page = CreateFrame("Frame", nil, f)
		page:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, CONTENT_TOP)
		page:SetSize(INNER, Panel.PAGE_HEIGHT)
		page:Hide()
		tabs[index] = { button = button, page = page, def = def }
		tabs[index].ui = def.build(page)
	end
	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(W.Unpack(W.C.edge, 0.5))
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -88)
	line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -88)

	local saved = ns.db and ns.db.panel
	f:ClearAllPoints()
	if saved and saved.point then
		f:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, tonumber(saved.x) or 0, tonumber(saved.y) or 0)
	else
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	end
	ShowTab(Panel.TabIndex(saved and saved.tab) or 1)

	f:SetScript("OnShow", function()
		ns.Guard(Panel.Refresh)
	end)
	f:SetScript("OnHide", function()
		-- A text field that kept the focus would go on swallowing the keyboard.
		for _, entry in ipairs(tabs) do
			for _, box in ipairs(entry.ui.inputs or {}) do
				if box.ClearFocus then
					box:ClearFocus()
				end
			end
		end
	end)
	f:Hide()
	-- ESC closes it.
	if type(UISpecialFrames) == "table" then
		table.insert(UISpecialFrames, FRAME_NAME)
	end
	return f
end

function Panel.SelectTab(id)
	local index = Panel.TabIndex(id)
	if not frame or not index or not tabs[index] then
		return
	end
	ShowTab(index)
	if ns.db then
		ns.db.panel.tab = id
	end
	Panel.Refresh()
end

function Panel.Refresh()
	if not frame or not frame:IsShown() or not ns.db then
		return
	end
	local tab = tabs[current]
	if tab then
		ns.Guard(tab.def.refresh, tab.ui)
	end
end

-- id: page to open on (optional; otherwise the last one used).
function Panel.Show(id)
	if not ns.db then
		return
	end
	frame = frame or Build()
	local index = id and Panel.TabIndex(id)
	if index and tabs[index] then
		ShowTab(index)
	end
	if frame:IsShown() then
		Panel.Refresh()
	else
		frame:Show()
	end
end

function Panel.Hide()
	if frame then
		frame:Hide()
	end
end

function Panel.IsShown()
	return frame ~= nil and frame:IsShown() and true or false
end

function Panel.Toggle()
	if Panel.IsShown() then
		Panel.Hide()
	else
		Panel.Show()
	end
end

-- For the tests: the window and the pieces of each page.
function Panel.Debug()
	return frame, tabs
end
