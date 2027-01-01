-- Evenframe: interface pieces (buttons, checkboxes, choice groups, sliders, cards, text
-- field). No libraries and no UIDropDownMenu.
-- The game's templates (UIPanelButtonTemplate, UICheckButtonTemplate, InputBoxTemplate,
-- UIPanelCloseButton) are checked before use; when one is missing, an own version is drawn
-- with plain colour textures.

local _, ns = ...
local L = ns.L

local W = {}
ns.W = W

W.FONT_TITLE = "GameFontNormalLarge"
W.FONT_HEADING = "GameFontNormal"
W.FONT_TEXT = "GameFontHighlight"
W.FONT_SMALL = "GameFontHighlightSmall"
W.FONT_MUTED = "GameFontDisableSmall"

-- Palette: dark background, sky-blue accent (the colour of the addon name) and green for "active".
W.C = {
	bg = { 0.05, 0.06, 0.08, 0.96 },
	header = { 0.09, 0.11, 0.15, 1 },
	edge = { 0.25, 0.45, 0.6, 0.9 },
	card = { 0.11, 0.12, 0.15, 0.95 },
	cardActive = { 0.08, 0.2, 0.16, 0.95 },
	flat = { 0.15, 0.16, 0.2, 0.95 },
	selected = { 0.16, 0.42, 0.6, 0.95 },
	accent = { 0.4, 0.8, 1, 1 },
	active = { 0.2, 1, 0.6, 1 },
	muted = { 0.3, 0.32, 0.38, 1 },
	track = { 0.22, 0.24, 0.3, 1 },
}

W.HEX_ACCENT, W.HEX_ACTIVE, W.HEX_GOLD, W.HEX_GREY, W.HEX_RED = "|cff66ccff", "|cff33ff99", "|cffffd200", "|cff9d9d9d", "|cffff7777"

local function Unpack(color, alpha)
	return color[1], color[2], color[3], alpha or color[4]
end
W.Unpack = Unpack

---------------------------------------------------------------------------
-- Checked templates
---------------------------------------------------------------------------

local templateCache = {}

-- true / false when the client can tell; nil when there is no way to know (it is tried).
local function TemplateKnown(template)
	if templateCache[template] ~= nil then
		return templateCache[template]
	end
	local known
	if C_XMLUtil and C_XMLUtil.GetTemplateInfo then
		local ok, info = pcall(C_XMLUtil.GetTemplateInfo, template)
		if ok then
			known = info ~= nil
		end
	end
	templateCache[template] = known
	return known
end

-- Creates a frame from a template when it exists; otherwise (or when that fails), without
-- one. Returns the frame and whether it carries the template.
function W.Create(kind, parent, template, name)
	if template and TemplateKnown(template) ~= false then
		local ok, frame = pcall(CreateFrame, kind, name, parent, template)
		if ok and frame then
			return frame, true
		end
		templateCache[template] = false
	end
	return CreateFrame(kind, name, parent), false
end

---------------------------------------------------------------------------
-- Basics
---------------------------------------------------------------------------

function W.Fill(frame, color, layer, alpha)
	local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
	texture:SetAllPoints()
	texture:SetColorTexture(Unpack(color, alpha))
	return texture
end

-- A 1 px border made of four textures (no BackdropTemplate).
function W.Border(frame, color, size)
	size = size or 1
	local edges = {}
	local function Edge(a, b, width, height)
		local texture = frame:CreateTexture(nil, "BORDER")
		texture:SetPoint(a)
		texture:SetPoint(b)
		if width then
			texture:SetWidth(width)
		end
		if height then
			texture:SetHeight(height)
		end
		edges[#edges + 1] = texture
	end
	Edge("TOPLEFT", "TOPRIGHT", nil, size)
	Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, size)
	Edge("TOPLEFT", "BOTTOMLEFT", size, nil)
	Edge("TOPRIGHT", "BOTTOMRIGHT", size, nil)
	local border = {}
	function border.SetColor(_, newColor, alpha)
		for _, texture in ipairs(edges) do
			texture:SetColorTexture(Unpack(newColor, alpha))
		end
	end
	border:SetColor(color)
	return border
end

function W.Text(parent, font, text, width, justify)
	local fontString = parent:CreateFontString(nil, "OVERLAY", font or W.FONT_TEXT)
	if width then
		fontString:SetWidth(width)
	end
	fontString:SetJustifyH(justify or "LEFT")
	if fontString.SetJustifyV then
		fontString:SetJustifyV("TOP")
	end
	if text then
		fontString:SetText(text)
	end
	return fontString
end

-- Text placed at the top left (x, y relative to the parent).
function W.Label(parent, text, x, y, font, width)
	local fontString = W.Text(parent, font or W.FONT_HEADING, text, width)
	fontString:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	return fontString
end

function W.Place(widget, parent, x, y)
	widget:ClearAllPoints()
	widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	return widget
end

function W.Separator(parent, y, width)
	local line = parent:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(Unpack(W.C.edge, 0.35))
	line:SetHeight(1)
	line:SetWidth(width)
	line:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	return line
end

-- Tooltip with a title line + an explanation (the trade-off of each control).
-- text may be a function that returns the text at the moment it is shown.
function W.Tooltip(widget, title, text)
	widget.tipTitle, widget.tipText = title, text
	if widget.tipHooked then
		return widget
	end
	widget.tipHooked = true
	local function Enter(self)
		if not GameTooltip or not self.tipTitle then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.tipTitle, 1, 0.82, 0)
		local body = self.tipText
		if type(body) == "function" then
			local ok, value = pcall(body, self)
			body = ok and value or nil
		end
		if body and body ~= "" then
			GameTooltip:AddLine(body, 1, 1, 1, true)
		end
		GameTooltip:Show()
	end
	local function Leave()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end
	if widget.HookScript then
		widget:HookScript("OnEnter", Enter)
		widget:HookScript("OnLeave", Leave)
	else
		widget:SetScript("OnEnter", Enter)
		widget:SetScript("OnLeave", Leave)
	end
	return widget
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

-- Own flat button: the base of tabs and choice groups, and the fallback of UIPanelButtonTemplate.
function W.Flat(parent, width, height, text, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width, height)
	button.bg = W.Fill(button, W.C.flat)
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	button.border = W.Border(button, W.C.muted)
	button.label = button:CreateFontString(nil, "OVERLAY", W.FONT_TEXT)
	button.label:SetPoint("CENTER", button, "CENTER", 0, 0)
	button.label:SetText(text or "")
	function button.SetLabel(self, value)
		self.label:SetText(value)
	end
	function button.SetSelected(self, selected)
		self.selected = selected and true or false
		if self.selected then
			self.bg:SetColorTexture(Unpack(W.C.selected))
			self.border:SetColor(W.C.accent)
			self.label:SetTextColor(1, 1, 1)
		else
			self.bg:SetColorTexture(Unpack(W.C.flat))
			self.border:SetColor(W.C.muted)
			self.label:SetTextColor(0.78, 0.78, 0.8)
		end
	end
	function button.SetUsable(self, usable)
		if usable then
			self:Enable()
			self:SetAlpha(1)
		else
			self:Disable()
			self:SetAlpha(0.45)
		end
	end
	button:SetScript("OnClick", function(self, mouseButton)
		if onClick then
			ns.Guard(onClick, self, mouseButton)
		end
	end)
	button:SetSelected(false)
	return button
end

-- The game's standard button (UIPanelButtonTemplate); when it is missing, a flat one.
function W.Button(parent, text, width, onClick, height)
	height = height or 24
	local button, templated = W.Create("Button", parent, "UIPanelButtonTemplate")
	if not templated then
		button:Hide()
		button = W.Flat(parent, width, height, text, onClick)
		button.SetText = button.SetLabel
		return button
	end
	button:SetSize(width, height)
	button:SetText(text)
	button:SetScript("OnClick", function(self, mouseButton)
		if onClick then
			ns.Guard(onClick, self, mouseButton)
		end
	end)
	function button.SetUsable(self, usable)
		if usable then
			self:Enable()
		else
			self:Disable()
		end
	end
	return button
end

function W.CloseButton(parent, onClick)
	local button, templated = W.Create("Button", parent, "UIPanelCloseButton")
	if not templated then
		button:Hide()
		button = W.Flat(parent, 24, 24, "X", onClick)
	else
		button:SetScript("OnClick", function()
			ns.Guard(onClick)
		end)
	end
	button:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -4, -4)
	return button
end

---------------------------------------------------------------------------
-- Checkbox
---------------------------------------------------------------------------

function W.Check(parent, label, onClick)
	local check, templated = W.Create("CheckButton", parent, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	if not templated then
		check:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
		check:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
		check:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
		check:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
		check:SetDisabledCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
	end
	local text = check.Text
	if type(text) ~= "table" or not text.SetText then
		text = check:CreateFontString(nil, "OVERLAY", W.FONT_TEXT)
		text:SetPoint("LEFT", check, "RIGHT", 4, 0)
	elseif text.SetFontObject then
		text:SetFontObject(W.FONT_TEXT)
	end
	text:SetText(label)
	check.label = text
	local function Clicked(self)
		if onClick then
			ns.Guard(onClick, self:GetChecked() and true or false, self)
		end
	end
	-- HookScript keeps the sound of the template.
	if check.HookScript then
		check:HookScript("OnClick", Clicked)
	else
		check:SetScript("OnClick", Clicked)
	end
	function check.SetUsable(self, usable)
		if usable then
			self:Enable()
			self.label:SetAlpha(1)
		else
			self:Disable()
			self.label:SetAlpha(0.5)
		end
	end
	return check
end

---------------------------------------------------------------------------
-- Choice group (like radio buttons, without a drop-down menu)
---------------------------------------------------------------------------

-- options: { { value = ..., text = "...", tip = "..." }, ... }
function W.Choice(parent, options, width, height, gap, onPick)
	local group = { buttons = {}, parent = parent, width = width, gap = gap }
	for index, option in ipairs(options) do
		local button = W.Flat(parent, width, height, option.text, function()
			if onPick then
				onPick(option.value)
			end
		end)
		button.value = option.value
		if option.tip then
			W.Tooltip(button, option.tipTitle or option.text, option.tip)
		end
		group.buttons[index] = button
	end
	function group.Place(self, x, y)
		for index, button in ipairs(self.buttons) do
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", self.parent, "TOPLEFT", x + (index - 1) * (self.width + self.gap), y)
		end
	end
	function group.Set(self, value)
		for _, button in ipairs(self.buttons) do
			button:SetSelected(button.value == value)
		end
	end
	return group
end

---------------------------------------------------------------------------
-- Profile card
---------------------------------------------------------------------------

function W.Card(parent, width, height, onClick)
	local card = CreateFrame("Button", nil, parent)
	card:SetSize(width, height)
	card.bg = W.Fill(card, W.C.card)
	local highlight = card:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.06)
	card.border = W.Border(card, W.C.muted)
	card.title = W.Text(card, W.FONT_TITLE)
	card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
	card.badge = W.Text(card, W.FONT_SMALL, nil, nil, "RIGHT")
	card.badge:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
	card.desc = W.Text(card, W.FONT_SMALL, nil, width - 20)
	card.desc:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -30)
	card.info = W.Text(card, W.FONT_MUTED, nil, width - 20)
	card.info:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -47)
	function card.SetActive(self, active)
		if active then
			self.bg:SetColorTexture(Unpack(W.C.cardActive))
			self.border:SetColor(W.C.active)
			self.title:SetTextColor(Unpack(W.C.active))
			self.badge:SetText(W.HEX_ACTIVE .. L.CARD_ACTIVE .. "|r")
		else
			self.bg:SetColorTexture(Unpack(W.C.card))
			self.border:SetColor(W.C.muted)
			self.title:SetTextColor(1, 0.82, 0)
			self.badge:SetText("")
		end
	end
	card:SetScript("OnClick", function(self, mouseButton)
		if onClick then
			ns.Guard(onClick, self, mouseButton)
		end
	end)
	card:SetActive(false)
	return card
end

---------------------------------------------------------------------------
-- Slider (own Slider with plain colour textures: it does not depend on templates)
---------------------------------------------------------------------------

-- opts: label, min, max, step, width, format(v) -> text, left, right (texts at both ends),
-- onChange(v) (only when the player moves it), tip. holderWidth: total width of the piece
-- (bar + value); width + 110 by default.
function W.Slider(parent, opts)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(opts.holderWidth or (opts.width + 110), 52)
	holder.title = W.Label(holder, opts.label, 0, 0, W.FONT_HEADING)

	local slider = CreateFrame("Slider", nil, holder)
	slider:SetOrientation("HORIZONTAL")
	slider:SetSize(opts.width, 18)
	slider:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -18)
	slider:SetMinMaxValues(opts.min, opts.max)
	slider:SetValueStep(opts.step)
	if slider.SetObeyStepOnDrag then
		slider:SetObeyStepOnDrag(true)
	end
	slider:EnableMouse(true)
	if slider.EnableMouseWheel then
		slider:EnableMouseWheel(true)
	end
	local hit = slider:CreateTexture(nil, "BACKGROUND")
	hit:SetAllPoints()
	hit:SetColorTexture(0, 0, 0, 0)
	local track = slider:CreateTexture(nil, "ARTWORK")
	track:SetColorTexture(Unpack(W.C.track))
	track:SetHeight(4)
	track:SetPoint("LEFT", slider, "LEFT", 0, 0)
	track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
	local thumb = slider:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(Unpack(W.C.accent))
	thumb:SetSize(10, 18)
	slider:SetThumbTexture(thumb)
	holder.slider = slider

	holder.value = W.Text(holder, W.FONT_TEXT)
	holder.value:SetPoint("LEFT", slider, "RIGHT", 12, 0)
	if opts.left then
		holder.left = W.Text(holder, W.FONT_MUTED, opts.left)
		holder.left:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
	end
	if opts.right then
		holder.right = W.Text(holder, W.FONT_MUTED, opts.right, nil, "RIGHT")
		holder.right:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
	end

	local function Snap(value)
		value = math.max(opts.min, math.min(opts.max, tonumber(value) or opts.min))
		value = opts.min + math.floor((value - opts.min) / opts.step + 0.5) * opts.step
		return math.floor(value * 100 + 0.5) / 100
	end

	slider:SetScript("OnValueChanged", function(_, value)
		value = Snap(value)
		holder.value:SetText(opts.format and opts.format(value) or tostring(value))
		if holder.updating then
			return
		end
		if opts.onChange then
			ns.Guard(opts.onChange, value)
		end
	end)
	slider:SetScript("OnMouseWheel", function(self, delta)
		self:SetValue(Snap((tonumber(self:GetValue()) or opts.min) + (delta or 0) * opts.step))
	end)

	-- Sets the value without notifying (when the panel refreshes).
	function holder.Set(self, value)
		value = Snap(value)
		self.updating = true
		slider:SetValue(value)
		self.updating = false
		self.value:SetText(opts.format and opts.format(value) or tostring(value))
	end
	if opts.tip then
		W.Tooltip(slider, opts.label, opts.tip)
		W.Tooltip(holder, opts.label, opts.tip)
		holder:EnableMouse(true)
	end
	return holder
end

---------------------------------------------------------------------------
-- Text field
---------------------------------------------------------------------------

function W.EditBox(parent, width, maxLetters)
	local box, templated = W.Create("EditBox", parent, "InputBoxTemplate")
	box:SetSize(width, 24)
	box:SetAutoFocus(false)
	if maxLetters and box.SetMaxLetters then
		box:SetMaxLetters(maxLetters)
	end
	if not templated then
		box:SetFontObject(ChatFontNormal or W.FONT_TEXT)
		box:SetTextInsets(6, 6, 0, 0)
		W.Fill(box, W.C.card)
		W.Border(box, W.C.muted)
	end
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	return box
end
