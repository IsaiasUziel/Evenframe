-- The panel: tabs found by id, every page inside its bounds in both languages, and the
-- controls of each page doing what the commands do.

local H = ...
local World, check, eq, scenario = H.World, H.check, H.eq, H.scenario
local look, lookOf, undoCount = H.look, H.lookOf, H.undoCount

local TABS = { "profiles", "image", "saved", "measure", "lab", "options" }
local PAGE_W, PAGE_H = 508, 466
local BLOOM, CAM, AA, RQ, RAS = "bloomUserMult", "cameraDistanceMaxZoomFactor", "ffxAntiAliasingMode", "ResampleQuality",
	"ResampleAlwaysSharpen"
local GCE, WD = "graphicsComputeEffects", "weatherDensity"
local OWN = { Brightness = "47", Contrast = "58", Gamma = "1.1" }

local function anchorOn(point, x, y, width, height)
	local ax, ay = x, y
	if point:find("RIGHT") then
		ax = x + width
	elseif not point:find("LEFT") then
		ax = x + width / 2
	end
	if point:find("BOTTOM") then
		ay = y - height
	elseif not point:find("TOP") then
		ay = y - height / 2
	end
	return ax, ay
end

-- Rectangle (x, y, width, height) of a piece measured from the top left corner of root; y is
-- negative downwards, as in the game. nil when it cannot be worked out.
local function rectOf(object, root, depth)
	depth = depth or 0
	if object == root then
		return 0, 0, root.__w or 0, root.__h or 0
	end
	if depth > 12 or type(object) ~= "table" or type(object.__points) ~= "table" or #object.__points ~= 1 then
		return nil
	end
	local point, rel, relPoint, ox, oy = unpack(object.__points[1], 1, 5)
	if point == "ALL" then
		return nil
	end
	rel = rel or object.__parent
	local rx, ry, rw, rh = rectOf(rel, root, depth + 1)
	if not rx then
		return nil
	end
	local width, height = object.__w or 0, object.__h or 0
	local ax, ay = anchorOn(relPoint or point, rx, ry, rw, rh)
	local px, py = anchorOn(point, 0, 0, width, height)
	return ax + ox - px, ay + oy - py, width, height
end

local function inside(ancestor, object)
	local guard = 0
	while object and guard < 12 do
		if object == ancestor then
			return true
		end
		object = object.__parent
		guard = guard + 1
	end
	return false
end

-- Pieces of a page that stick out of it, and how many could be measured.
local function outsiders(w, page)
	local measured, outside = 0, {}
	for _, object in ipairs(w.frames) do
		if object ~= page and inside(page, object) then
			local x, y, width, height = rectOf(object, page)
			if x then
				measured = measured + 1
				-- The art of a checkbox has an empty margin: it is placed 2 px to the left on purpose.
				local left = object.__kind == "CheckButton" and -2.01 or -0.01
				if x < left or y > 0.01 or x + width > PAGE_W + 0.01 or -y + height > PAGE_H + 0.01 then
					outside[#outside + 1] = ("%s at x=%s y=%s %sx%s (%s)"):format(tostring(object.__kind), x, y, width, height,
						tostring(object.__text))
				end
			end
		end
	end
	return outside, measured
end

local function tabOf(w, id)
	local _, tabs = w.ns.Panel.Debug()
	return tabs[w.ns.Panel.TabIndex(id)]
end

scenario("panel: six tabs, found by id", function()
	local w = H.Installed({ tooltips = true })
	local ns = w.ns
	local Panel, db = ns.Panel, ns.db
	check("closed at first", not Panel.IsShown())
	w.resetWrites()
	H.run(w, "")
	check("/ef opens it", Panel.IsShown())
	eq("opening the panel writes nothing", w.totalWrites(), 0)
	local frame, tabs = Panel.Debug()
	check("window built", frame ~= nil and frame:IsShown())
	eq("six tabs", #tabs, 6)
	for index, id in ipairs(TABS) do
		eq("tab " .. index .. " is " .. id, tabs[index].def.id .. "/" .. tostring(Panel.TabIndex(id)), id .. "/" .. index)
		eq("page width: " .. id, tabs[index].page.__w, PAGE_W)
		eq("page height: " .. id, tabs[index].page.__h, PAGE_H)
		check("ui of " .. id, type(Panel.Ui(id)) == "table" and Panel.Ui(id) == tabs[index].ui)
	end
	eq("size declared", Panel.INNER .. "/" .. Panel.PAGE_HEIGHT, PAGE_W .. "/" .. PAGE_H)
	-- The visible text is never what finds a tab.
	for _, text in ipairs({ "Profiles", "Image", "Options", w.ns.Locales.esES.TAB_PROFILES, "", "PROFILES" }) do
		eq("no tab is found by its text: '" .. text .. "'", tostring(Panel.TabIndex(text)), "nil")
	end
	eq("nor by number", tostring(Panel.TabIndex(2)), "nil")
	for _, id in ipairs(TABS) do
		Panel.SelectTab(id)
		eq("select " .. id, Panel.CurrentTab(), id)
		local shown = {}
		for _, tab in ipairs(tabs) do
			if tab.page:IsShown() then
				shown[#shown + 1] = tab.def.id
			end
			eq("button marked only for the current tab: " .. tab.def.id, tab.button.selected, tab.def.id == id)
		end
		eq("only that page is shown", table.concat(shown, " "), id)
		eq("remembered", db.panel.tab, id)
		w.click(tabs[Panel.TabIndex(id)].button)
		eq("a click on the tab button does the same", Panel.CurrentTab(), id)
	end
	Panel.SelectTab("nothing")
	eq("an unknown id changes nothing", Panel.CurrentTab(), "options")
	Panel.Show("lab")
	eq("Show(id) opens on that tab", Panel.CurrentTab(), "lab")
	Panel.Hide()
	check("hidden", not Panel.IsShown())
	Panel.Toggle()
	check("toggle opens", Panel.IsShown())
	eq("on the tab it was left on", Panel.CurrentTab(), "lab")
	Panel.Toggle()
	check("toggle closes", not Panel.IsShown())
	H.run(w, "ui")
	check("/ef ui opens it", Panel.IsShown())
	eq("no setting written by any of this", w.totalWrites(), 0)
	check("tooltips render", w.hoverAll() > 60)
	w.finalChecks()

	-- The tab is remembered in the next session; a tab that no longer exists falls back.
	local w2 = H.Reload(w, {})
	w2.login()
	w2.ns.Panel.Show()
	eq("next session: the last tab the player clicked", w2.ns.Panel.CurrentTab(), "options")
	w2.finalChecks()
	local saved = World.deepcopy(w.ns.db)
	saved.panel.tab = w.ns.Locales.esES.TAB_IMAGE -- a visible text where an id belongs
	local w3 = World.New({ db = function()
		return saved
	end, inherit = w })
	w3.login()
	w3.ns.Panel.Show()
	eq("a stored tab that is not an id: the first tab", w3.ns.Panel.CurrentTab(), "profiles")
end)

scenario("panel: nothing leaves its page, in either language", function()
	for _, language in ipairs({ "en", "es" }) do
		local first = H.Installed({})
		H.run(first, "lang " .. language)
		H.run(first, "save One")
		H.run(first, "save Two")
		local w = H.Reload(first, { tooltips = true, dayTime = "ok", clock = true, popups = true, minimap = true })
		w.login()
		local ns = w.ns
		local Panel = ns.Panel
		eq(language .. ": language of the session", ns.Language(), language)
		local total = 0
		for _, id in ipairs(TABS) do
			Panel.Show(id)
			local page = tabOf(w, id).page
			local outside, measured = outsiders(w, page)
			total = total + measured
			check(("%s: pieces measured on %s"):format(language, id), measured >= 12, measured)
			check(("%s: no piece outside the page on %s"):format(language, id), #outside == 0, table.concat(outside, "; "))
		end
		check(language .. ": pieces measured in all", total >= 350, total)
		-- Both sub-pages of Image, and each state that shows other pieces.
		for _, sub in ipairs({ "light", "effects" }) do
			Panel.Show("image")
			Panel.SelectImageSub(sub)
			local outside = outsiders(w, tabOf(w, "image").page)
			check(("%s: Image / %s inside the page"):format(language, sub), #outside == 0, table.concat(outside, "; "))
		end
		ns.Profiles.TryLook("vivid")
		Panel.Refresh()
		local outside = outsiders(w, tabOf(w, "image").page)
		check(language .. ": Image with a look on trial inside the page", #outside == 0, table.concat(outside, "; "))
		ns.Profiles.RevertLook()
		w.advance(3)
		check(language .. ": tooltips render", w.hoverAll() > 60)
		w.finalChecks()
	end
end)

scenario("panel: Image tab, sub-pages Light and Effects and their controls", function()
	local w = H.Veteran({ dayTime = "ok", clock = true, manual = OWN, tooltips = true, window = { x = 3840, y = 2160 } })
	local ns = w.ns
	local P, Panel = ns.Profiles, ns.Panel
	w.login()
	local db = ns.db
	w.resetWrites()
	Panel.Show("image")
	local tab = tabOf(w, "image")
	local ui, page = tab.ui, tab.page
	eq("opening the panel writes nothing", w.totalWrites(), 0)
	eq("sizes declared", ("%d/%d/%d/%d"):format(Panel.IMAGE_LAYOUT.width, Panel.IMAGE_LAYOUT.height, Panel.IMAGE_LAYOUT.subTop,
		Panel.IMAGE_LAYOUT.subHeight), "508/466/-32/434")
	check("two containers", ui.pages.light ~= nil and ui.pages.effects ~= nil and ui.pages.light ~= ui.pages.effects)
	eq("Light | Effects selector, by id", #ui.subChoice.buttons .. ui.subChoice.buttons[1].value .. ui.subChoice.buttons[2].value,
		"2lighteffects")

	-- Light by default; change; remembered.
	eq("default: Light", Panel.ImageSub(), "light")
	check("Light shown, Effects hidden", ui.pages.light:IsShown() and not ui.pages.effects:IsShown())
	w.click(ui.subChoice.buttons[2])
	eq("click on Effects", Panel.ImageSub(), "effects")
	check("Effects shown, Light hidden", ui.pages.effects:IsShown() and not ui.pages.light:IsShown())
	eq("remembered in the saved data", db.panel.imageSub, "effects")
	eq("button marked", tostring(ui.subChoice.buttons[1].selected) .. tostring(ui.subChoice.buttons[2].selected), "falsetrue")
	w.click(ui.subChoice.buttons[1])
	check("back to Light", ui.pages.light:IsShown() and not ui.pages.effects:IsShown())
	Panel.SelectImageSub("nothing")
	eq("an unknown sub-page changes nothing", Panel.ImageSub(), "light")
	eq("changing sub-page writes nothing", w.totalWrites(), 0)

	-- Nothing leaves the page, and each container has its share of pieces.
	local perPage, lowest = { light = 0, effects = 0 }, 0
	for _, object in ipairs(w.frames) do
		if object ~= page and inside(page, object) then
			local x, y, _, height = rectOf(object, page)
			if x then
				if object ~= ui.pages.light and object ~= ui.pages.effects then
					lowest = math.max(lowest, -y + height)
				end
				for name, container in pairs(ui.pages) do
					if inside(container, object) and object ~= container then
						perPage[name] = perPage[name] + 1
					end
				end
			end
		end
	end
	local outside, measured = outsiders(w, page)
	check("pieces measured", measured >= 100, measured)
	check("pieces measured on Light", perPage.light >= 50, perPage.light)
	check("pieces measured on Effects", perPage.effects >= 40, perPage.effects)
	check("no piece outside the page", #outside == 0, table.concat(outside, "; "))
	for name, container in pairs(ui.pages) do
		local x, y, width, height = rectOf(container, page)
		eq("container " .. name, ("%s/%s/%s/%s"):format(x, y, width, height), "0/-32/508/434")
	end
	check("the lowest piece leaves room for its note", lowest <= PAGE_H - 40, lowest)

	-- Light: looks with the countdown, from the buttons.
	eq("5 looks", #ui.looks.buttons, 5)
	local order = {}
	for index, button in ipairs(ui.looks.buttons) do
		order[index] = button.value
	end
	eq("order of the looks, by id", table.concat(order, " "), "custom neutral vivid night lowsun")
	Panel.Refresh()
	check("status", tostring(ui.status.__text):find("Now: ", 1, true) and tostring(ui.status.__text):find("Custom", 1, true),
		ui.status.__text)
	check("Custom marked", ui.looks.buttons[1].selected)
	check("keep bar hidden", not ui.keep:IsShown() and not ui.revert:IsShown() and ui.lookHint:IsShown())
	local undo = undoCount(w)
	w.click(ui.looks.buttons[3]) -- Vivid
	eq("click on Vivid: seen", look(w), lookOf(P, "vivid"))
	check("click on Vivid: marked and bar shown", ui.looks.buttons[3].selected and ui.keep:IsShown() and ui.revert:IsShown()
		and not ui.lookHint:IsShown())
	check("countdown text (15)", tostring(ui.keepText.__text):find("Keep this look? (15)", 1, true), ui.keepText.__text)
	w.advance(3)
	check("the count goes down in the panel (12)", tostring(ui.keepText.__text):find("(12)", 1, true), ui.keepText.__text)
	check("status: on trial", tostring(ui.status.__text):find("on trial", 1, true), ui.status.__text)
	w.click(ui.revert)
	w.advance(1)
	eq("Go back: image", look(w), "47/58/1.1")
	check("Go back: bar hidden and Custom marked", not ui.keep:IsShown() and ui.looks.buttons[1].selected)
	w.click(ui.looks.buttons[4]) -- Night
	w.click(ui.keep)
	w.advance(1)
	eq("Keep: look", db.lookDay .. " " .. look(w), "night " .. lookOf(P, "night"))
	eq("Keep: one undo step", undoCount(w), undo + 1)
	w.click(ui.looks.buttons[5]) -- Low sun, unanswered
	w.advance(16)
	eq("unanswered: Night is back", db.lookDay .. " " .. look(w), "night " .. lookOf(P, "night"))
	check("unanswered: bar hidden", not ui.keep:IsShown() and ui.looks.buttons[4].selected)
	-- The Undo button at the top, in the middle of a trial, is Go back.
	w.click(ui.looks.buttons[3])
	w.click(ui.undo)
	w.advance(1)
	eq("Undo mid-trial: goes back", look(w) .. " " .. undoCount(w), lookOf(P, "night") .. " " .. (undo + 1))

	-- Sliders: one write at most every 0.2 s and a single undo step per burst.
	local sliders = {}
	for _, holder in ipairs(ui.sliders) do
		sliders[holder.cvar or holder.live] = holder
	end
	for _, key in ipairs({ "Brightness", "Contrast", "Gamma", "bloom", "ResampleSharpness", "camera" }) do
		check("slider " .. key, sliders[key] ~= nil)
	end
	undo = undoCount(w)
	w.advance(2)
	w.resetWrites()
	sliders.Brightness.slider:SetValue(52)
	sliders.Brightness.slider:SetValue(53)
	sliders.Brightness.slider:SetValue(58)
	w.advance(0.3)
	eq("brightness: live", w.get("Brightness"), "58")
	eq("brightness: a single write per burst", w.count("Brightness"), 1)
	sliders.Gamma.slider:SetValue(1.35)
	w.advance(0.3)
	eq("gamma: steps of 0.05", w.get("Gamma"), "1.35")
	eq("sliders: Custom", db.lookDay .. "/" .. db.customDay.Brightness .. "/" .. db.customDay.Gamma, "custom/58/1.35")
	sliders.bloom.slider:SetValue(0.4)
	w.advance(0.3)
	eq("bloom: live", w.get(BLOOM) .. "/" .. tostring(db.bloom), "0.4/0.4")
	eq("one burst: one undo step", undoCount(w), undo + 1)
	w.advance(3)
	sliders.bloom.slider:SetValue(0.6)
	w.advance(0.3)
	eq("another burst: another step", undoCount(w), undo + 2)
	w.click(ui.undo)
	w.advance(3)
	eq("Undo: bloom of the burst before", w.get(BLOOM), "0.4")
	w.click(ui.undo)
	w.advance(3)
	eq("Undo again: before anything was touched", w.get(BLOOM) .. "/" .. tostring(db.bloom) .. "/" .. look(w),
		"1/nil/" .. lookOf(P, "night"))

	-- Automatic night from the checkbox.
	w.click(ui.night, true)
	w.advance(1)
	eq("Automatic night checkbox", db.nightAuto, true)
	w.isDay, w.hour = false, 22
	w.fire("DIEL_CYCLE_CHANGED")
	w.advance(1)
	check("status: night", tostring(ui.status.__text):find("Now: night - ", 1, true)
		and tostring(ui.status.__text):find("day: Night", 1, true), ui.status.__text)
	check("note of Light: for the night", tostring(ui.noteLight.__text):find("stays for the night", 1, true), ui.noteLight.__text)
	w.click(ui.night, false)
	w.advance(1)
	eq("checkbox unticked", db.nightAuto, false)
	w.isDay, w.hour = true, 12

	-- Fog (on Light).
	w.click(ui.fog.buttons[2])
	w.advance(3)
	eq("minimal fog from Light", db.fog .. "/" .. w.get(GCE), "minimal/0")

	-- Effects
	Panel.SelectImageSub("effects")
	eq("smoothing: 3 choices, never 3 or 4", #ui.aa.buttons .. ":" .. ui.aa.buttons[1].value .. ui.aa.buttons[2].value
		.. ui.aa.buttons[3].value, "3:012")
	eq("resampling: FSR, bicubic, bilinear", #ui.resample.buttons .. ":" .. ui.resample.buttons[1].value
		.. ui.resample.buttons[2].value .. ui.resample.buttons[3].value, "3:321")
	check("default: High and FSR marked", ui.aa.buttons[3].selected and ui.resample.buttons[1].selected)
	check("default: Automatic marked", ui.weather.buttons[1].selected and ui.weather.buttons[1].value == "auto")
	check("default: checkboxes unticked", not ui.always:GetChecked() and not ui.grey:GetChecked())
	w.click(ui.aa.buttons[2])
	w.advance(3)
	eq("click on Low", w.get(AA) .. "/" .. tostring(db.antialias), "1/1")
	check("Low marked", ui.aa.buttons[2].selected and not ui.aa.buttons[3].selected)
	w.click(ui.resample.buttons[3])
	w.advance(3)
	eq("click on Bilinear", w.get(RQ) .. "/" .. tostring(db.resample), "1/1")
	check("tooltip of bilinear: the Lab can measure it", tostring(ui.resample.buttons[3].tipText):find("The Lab can measure", 1, true))
	w.click(ui.weather.buttons[5])
	w.advance(3)
	eq("click on Heavy", w.get(WD) .. "/" .. tostring(db.weather), "3/3")
	w.click(ui.weather.buttons[1])
	w.advance(3)
	eq("click on Automatic", tostring(db.weather), "nil")
	w.click(ui.always, true)
	w.advance(3)
	eq("sharpen at 100% checkbox", w.get(RAS), "1")
	w.click(ui.grey, true)
	w.advance(3)
	eq("grey filter checkbox", w.get("ffxDeath") .. w.get("ffxNether"), "00")
	check("checkboxes ticked after a refresh", ui.always:GetChecked() and ui.grey:GetChecked())
	sliders.camera.slider:SetValue(2.0)
	w.advance(0.3)
	eq("camera: live", w.get(CAM) .. "/" .. tostring(db.camera), "2/2")
	sliders.ResampleSharpness.slider:SetValue(2 - 0.7)
	w.advance(0.3)
	eq("sharpening: still works", w.get("ResampleSharpness") .. "/" .. tostring(db.sharpness), "0.7/0.7")

	-- The notice when a Lab saving covers a choice.
	check("no savings: no notice", not tostring(ui.mask.__text):find("The Lab sets", 1, true), ui.mask.__text)
	P.SetOverrides({ [AA] = 1, [RQ] = 1 }, { AA, RQ })
	w.advance(3)
	w.click(ui.aa.buttons[1])
	w.advance(3)
	check("notice: the Lab sets smoothing and resampling", tostring(ui.mask.__text):find("The Lab sets", 1, true)
		and tostring(ui.mask.__text):find("edge smoothing to low", 1, true)
		and tostring(ui.mask.__text):find("resampling to bilinear", 1, true), ui.mask.__text)
	check("the choice stays marked (None)", ui.aa.buttons[1].selected)
	eq("but the Lab rules", w.get(AA), "1")
	P.ClearOverrides()
	w.advance(3)
	check("saving removed: no notice", not tostring(ui.mask.__text):find("The Lab sets", 1, true), ui.mask.__text)
	eq("and the choice counts", w.get(AA), "0")

	for _, id in ipairs(TABS) do
		Panel.SelectTab(id)
	end
	Panel.SelectTab("image")
	H.run(w, "help")
	check("help: /ef look and /ef night", w.logHas("/ef look <custom | neutral | vivid | night | lowsun>")
		and w.logHas("/ef night - Automatic night"))
	check("tooltips render", w.hoverAll() > 60)
	w.finalChecks()

	-- The sub-page is remembered between sessions.
	local w2 = H.Reload(w, {})
	w2.login()
	w2.ns.Panel.Show("image")
	local ui2 = w2.ns.Panel.Ui("image")
	eq("next session: opens on Effects", w2.ns.Panel.ImageSub(), "effects")
	check("next session: Effects shown", ui2.pages.effects:IsShown() and not ui2.pages.light:IsShown())
	w2.finalChecks()
end)

scenario("panel: Profiles tab", function()
	local w = H.Installed({ tooltips = true })
	local ns = w.ns
	local P, Panel, db = ns.Profiles, ns.Panel, ns.db
	Panel.Show("profiles")
	local ui = Panel.Ui("profiles")
	local ids = {}
	for index, card in ipairs(ui.cards) do
		ids[index] = card.id
	end
	eq("four cards, by id", table.concat(ids, " "), "sharp balanced performance city")
	local function card(id)
		for _, one in ipairs(ui.cards) do
			if one.id == id then
				return one
			end
		end
	end
	local undo = undoCount(w)
	w.click(card("sharp"))
	w.advance(3)
	eq("a click on a card applies the profile", db.active, "sharp")
	eq("one undo step", undoCount(w), undo + 1)
	check("status names the profile", tostring(ui.status:GetText()):find("Sharp", 1, true) ~= nil, ui.status:GetText())
	w.click(card("city"))
	w.advance(3)
	eq("City by hand", db.active .. "/" .. db.base, "city/sharp")
	-- Default profile: the three base profiles, by id.
	eq("default profile choices", #ui.default.buttons .. ":" .. ui.default.buttons[1].value .. " " .. ui.default.buttons[2].value
		.. " " .. ui.default.buttons[3].value, "3:sharp balanced performance")
	w.click(ui.default.buttons[3])
	w.advance(3)
	eq("default profile from the panel", db.base, "performance")
	check("marked", ui.default.buttons[3].selected and not ui.default.buttons[1].selected)
	-- Automatic City and dynamic scale checkboxes.
	check("automatic City ticked", ui.auto:GetChecked())
	w.click(ui.auto, false)
	w.advance(3)
	eq("automatic City off from the panel", db.auto, false)
	w.click(ui.auto, true)
	w.advance(3)
	eq("and on again", db.auto, true)
	if P.DynamicAvailable() then
		w.click(ui.dynamic, true)
		w.advance(3)
		eq("dynamic scale on", db.dynamic, true)
		w.click(ui.dynamic, false)
		w.advance(3)
		eq("dynamic scale off", db.dynamic, false)
	end
	-- Paused: no card is active and the status says so.
	H.run(w, "restore")
	check("paused: status", tostring(ui.status:GetText()):find("paused", 1, true) ~= nil, ui.status:GetText())
	w.click(card("balanced"))
	w.advance(3)
	eq("a card ends the pause", db.active, "balanced")
	-- In combat a click waits.
	w.enterCombat()
	w.click(card("performance"))
	w.advance(2)
	eq("combat: not yet", db.active, "balanced")
	w.leaveCombat()
	eq("combat: afterwards", db.active, "performance")
	check("tooltips render", w.hoverAll() > 20)
	w.finalChecks()
end)

scenario("panel: Saved tab", function()
	local w = H.Installed({ tooltips = true, popups = true })
	local ns = w.ns
	local Panel, State, db = ns.Panel, ns.State, ns.db
	Panel.Show("saved")
	local ui = Panel.Ui("saved")
	eq("nothing saved yet", #db.snapshots, 0)
	ui.name:SetText("Going well")
	w.click(ui.save)
	w.advance(1)
	eq("saved from the panel", #db.snapshots .. "/" .. db.snapshots[1].name, "1/Going well")
	eq("the box is cleared for the next one", ui.name:GetText() ~= "Going well", true)
	H.run(w, "sharp")
	w.ns.Profiles.SetPicture("Gamma", 1.2)
	w.advance(3)
	ui.name:SetText("Second")
	ui.name.__scripts.OnEnterPressed(ui.name)
	w.advance(1)
	eq("Enter saves too", #db.snapshots .. "/" .. db.snapshots[1].name, "2/Second")
	Panel.Refresh()
	check("two rows shown", ui.rows[1]:IsShown() and ui.rows[2]:IsShown() and not (ui.rows[3] and ui.rows[3]:IsShown()))
	-- Apply the older one.
	local older = db.snapshots[2]
	w.click(ui.rows[2].apply)
	w.advance(3)
	eq("Apply: profile and gamma of that setup", db.active .. "/" .. w.get("Gamma"), "balanced/" .. older.cvars.Gamma)
	eq("it is marked as the current one", db.currentSnapshot, older.id)
	-- Undo from the tab.
	w.click(ui.undo)
	w.advance(3)
	eq("Undo: back to Sharp", db.active, "sharp")
	-- Delete asks first.
	w.click(ui.rows[1].delete)
	check("Delete asks", w.popup ~= nil)
	w.cancelPopup()
	eq("cancelled: still two", #db.snapshots, 2)
	w.click(ui.rows[1].delete)
	w.acceptPopup()
	w.advance(1)
	eq("accepted: one left", #db.snapshots .. "/" .. db.snapshots[1].name, "1/Going well")
	-- Restore asks first, and says when the backup was made.
	check("backup line", tostring(ui.restoreInfo:GetText()):find("%d") ~= nil, ui.restoreInfo:GetText())
	w.click(ui.restore)
	check("Restore asks", w.popup ~= nil)
	w.cancelPopup()
	eq("cancelled: still active", db.active, "sharp")
	w.click(ui.restore)
	w.acceptPopup()
	w.advance(3)
	eq("accepted: paused", db.active, nil)
	check("the saved setups survive a restore", #db.snapshots == 1 and State.Count() == 1)
	-- The limit.
	for index = 1, ns.SNAPSHOT_MAX + 2 do
		H.run(w, "save Number " .. index)
	end
	eq("never more than the limit", #db.snapshots, ns.SNAPSHOT_MAX)
	Panel.Refresh()
	check("Save is disabled at the limit", not ui.save:IsEnabled())
	check("tooltips render", w.hoverAll() > 10)
	w.finalChecks()
end)

scenario("panel: Options tab", function()
	local w = H.Installed({ tooltips = true, popups = true, minimap = true })
	local ns = w.ns
	local P, Panel, db = ns.Profiles, ns.Panel, ns.db
	Panel.Show("options")
	local ui = Panel.Ui("options")
	local rates = {}
	for index, button in ipairs(ui.hz.buttons) do
		rates[index] = button.value
	end
	eq("refresh rates offered", table.concat(rates, " "), "60 75 120 144 165 240 360")
	eq("60 Hz until told otherwise", P.Hz(), 60)
	check("60 marked", ui.hz.buttons[1].selected)
	w.click(ui.hz.buttons[4])
	w.advance(3)
	eq("a click sets the rate", P.Hz() .. "/" .. tostring(db.hz), "144/144")
	check("144 marked", ui.hz.buttons[4].selected and not ui.hz.buttons[1].selected)
	check("the caps line follows", tostring(ui.caps:GetText()):find(P.CapsText(), 1, true) ~= nil, ui.caps:GetText())
	eq("the cap of the active profile follows", w.get("maxFPS"), tostring(P.Cap(db.active)))
	-- Another rate, typed.
	ui.hzCustom:SetText("100")
	ui.hzCustom.__scripts.OnEnterPressed(ui.hzCustom)
	w.advance(3)
	eq("a typed rate", P.Hz(), 100)
	local marked = 0
	for _, button in ipairs(ui.hz.buttons) do
		marked = marked + (button.selected and 1 or 0)
	end
	eq("no preset marked for another rate", marked, 0)
	for _, bad in ipairs({ "10", "9999", "fast", "" }) do
		ui.hzCustom:SetText(bad)
		ui.hzCustom.__scripts.OnEnterPressed(ui.hzCustom)
		w.advance(3)
		eq("a rate that makes no sense is refused: '" .. bad .. "'", P.Hz(), 100)
	end
	-- Minimap button.
	check("minimap button ticked", ui.minimap:GetChecked())
	w.click(ui.minimap, false)
	eq("hidden from the panel", db.minimap.hide, true)
	w.click(ui.minimap, true)
	eq("shown again", db.minimap.hide and true or false, false)
	-- First setup.
	check("the setup line says it was skipped or done", ui.setupInfo:GetText() ~= nil and ui.setupInfo:GetText() ~= "")
	w.click(ui.setup)
	check("the button opens the first setup", ns.Setup.IsRunning())
	Panel.Refresh()
	check("and is disabled while it runs", not ui.setup:IsEnabled())
	ns.Setup.Skip()
	Panel.Refresh()
	check("enabled again", ui.setup:IsEnabled())
	-- Uninstalling: restore first.
	local found = false
	for _, object in ipairs(w.frames) do
		if type(object.__text) == "string" and object.__text:find("restore them first", 1, true) then
			found = true
		end
	end
	check("the note about uninstalling is on the page", found)
	w.click(ui.restore)
	check("Restore asks", w.popup ~= nil and tostring(w.popup.def.text):find("original graphics settings", 1, true) ~= nil)
	w.acceptPopup()
	w.advance(3)
	eq("restored: paused", db.active, nil)
	check("no notice about other addons", ui.other:GetText() == nil or ui.other:GetText() == "")
	check("tooltips render", w.hoverAll() > 10)
	w.finalChecks()

	-- With another graphics addon loaded: said once in the chat and on this page.
	local w2 = H.Installed({ loaded = { ["Mac-ever"] = true } })
	eq("one notice in the chat", w2.logCount("is loaded too and applies its own graphics settings"), 1)
	w2.ns.Panel.Show("options")
	check("and on the Options page", tostring(w2.ns.Panel.Ui("options").other:GetText()):find("Mac-ever", 1, true) ~= nil,
		w2.ns.Panel.Ui("options").other:GetText())
	w2.finalChecks()
end)

scenario("panel: the minimap button and the game's addon list", function()
	local w = H.Installed({ minimap = true, tooltips = true })
	local ns = w.ns
	local button
	for _, object in ipairs(w.frames) do
		if object.__parent == Minimap and object.__kind == "Button" then
			button = object
		end
	end
	check("minimap button exists", button ~= nil)
	if button then
		check("shown", button:IsShown())
		w.click(button)
		check("a click opens the panel", ns.Panel.IsShown())
		w.click(button)
		check("another click closes it", not ns.Panel.IsShown())
		H.run(w, "minimap")
		check("/ef minimap hides it", not button:IsShown() and ns.db.minimap.hide == true)
		H.run(w, "minimap")
		check("and shows it again", button:IsShown())
	end
	check("the icon is the addon's own file", tostring(ns.UI.ICON):find("Evenframe\\media\\icon", 1, true) ~= nil, ns.UI.ICON)
	w.finalChecks()
end)
