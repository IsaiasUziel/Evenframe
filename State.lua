local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar

local State = {}
ns.State = State

local NAME_MAX = 40

local function Refresh()
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
end

local function Busy()
	return ns.Profiles.Busy()
end

local function Copy(map)
	local out = {}
	for key, value in pairs(type(map) == "table" and map or {}) do
		out[key] = value
	end
	return out
end

local function CopyCaps(caps)
	local out = {}
	for id, cap in pairs(type(caps) == "table" and caps or {}) do
		if type(cap) == "number" then
			out[id] = cap
		end
	end
	return out
end

local function ExperimentalValues()
	local values = {}
	for _, name in ipairs(ns.Profiles.EXPERIMENTAL) do
		if Cvar.Has(name) then
			local value = Cvar.Read(name)
			if value ~= nil then
				values[name] = tostring(value)
			end
		end
	end
	return values
end

function State.Capture(label)
	local db = ns.db or {}
	local P = ns.Profiles
	local saved = ns.Bench and ns.Bench.SavedValues and ns.Bench.SavedValues()
	return {
		t = time and time() or 0,
		label = label,
		cvars = P.SettledPicture(saved and Copy(saved) or P.Snapshot()),
		exp = ExperimentalValues(),
		state = {
			active = db.active,
			base = db.base,
			hz = db.hz,
			sharpness = db.sharpness,
			fog = P.Fog(),
			image = P.ImageState(),
			tier = P.Tier(),
			raidPreset = db.raidPreset == true or nil,
			fpsTarget = tonumber(db.fpsTarget),
			scaleRelief = P.ScaleRelief(),
			dynamic = db.dynamic and true or false,
			auto = db.auto and true or false,
			experimental = db.experimental and true or nil,
			caps = CopyCaps(db.caps),
			overrides = Copy(db.overrides),
			overrideBase = Copy(db.overrideBase),
		},
	}
end

local function SameMap(a, b)
	a, b = a or {}, b or {}
	for key, value in pairs(a) do
		if not Cvar.Equal(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local STATE_KEYS = { "active", "base", "hz", "sharpness", "dynamic", "auto", "experimental" }
local TIER_KEYS = { "tier", "raidPreset", "fpsTarget", "scaleRelief" }

local function SameField(x, y)
	if type(x) == "number" or type(y) == "number" then
		return Cvar.Equal(x, y)
	end
	return x == y
end

local function Comparable(capture, other)
	local P = ns.Profiles
	local cvars = P.PinValues(capture.cvars)
	if capture.state.fog == nil and P.IsProfile(capture.state.active) then
		cvars = P.FogValues(cvars)
	end
	for _, name in ipairs(P.EFFECT_NAMES) do
		if other.cvars[name] == nil then
			cvars[name] = nil
		end
	end
	return cvars
end

function State.Equal(a, b)
	if not ns.ValidCapture(a) or not ns.ValidCapture(b) then
		return false
	end
	for _, key in ipairs(STATE_KEYS) do
		if not SameField(a.state[key], b.state[key]) then
			return false
		end
	end
	if a.state.fog ~= nil and b.state.fog ~= nil and a.state.fog ~= b.state.fog then
		return false
	end
	if a.state.tier ~= nil and b.state.tier ~= nil then
		for _, key in ipairs(TIER_KEYS) do
			if not SameField(a.state[key], b.state[key]) then
				return false
			end
		end
	end
	if not ns.Profiles.SameImageState(a.state.image, b.state.image) then
		return false
	end
	return SameMap(a.state.caps, b.state.caps) and SameMap(a.state.overrides, b.state.overrides)
		and SameMap(Comparable(a, b), Comparable(b, a)) and SameMap(a.exp, b.exp)
end

local function RestoreState(state, cvars)
	local db, P = ns.db, ns.Profiles
	db.active = P.IsProfile(state.active) and state.active or nil
	db.base = P.IsProfile(state.base) and state.base or nil
	local hz = tonumber(state.hz)
	if hz and hz >= P.HZ_MIN and hz <= P.HZ_MAX then
		db.hz = math.floor(hz + 0.5)
	end
	local sharpness = tonumber(state.sharpness)
	if sharpness and sharpness >= P.SHARPNESS_MIN and sharpness <= P.SHARPNESS_MAX then
		db.sharpness = sharpness
	end
	if P.IsFog(state.fog) then
		db.fog = state.fog
		db.fogLevelHeld = state.fog == "stable" or nil
	end
	if P.IsTier(state.tier) then
		db.tier = state.tier
		db.raidPreset = state.raidPreset == true or nil
		db.fpsTarget = tonumber(state.fpsTarget)
		local relief = tonumber(state.scaleRelief)
		db.scaleRelief = relief and relief >= 0.5 and relief < 1 and relief or nil
	end
	if type(state.dynamic) == "boolean" then
		db.dynamic = state.dynamic
	end
	if type(state.auto) == "boolean" then
		db.auto = state.auto
	end
	db.experimental = state.experimental and true or nil
	local caps = {}
	for id, cap in pairs(type(state.caps) == "table" and state.caps or {}) do
		if P.IsProfile(id) and type(cap) == "number" then
			caps[id] = cap
		end
	end
	db.caps = caps
	if type(state.overrides) == "table" then
		local overrides, base = {}, {}
		for name, value in pairs(state.overrides) do
			if not Cvar.Forbidden(name) and (not ns.Lab or ns.Lab.IsCandidate(name)) then
				overrides[name] = value
				if type(state.overrideBase) == "table" and state.overrideBase[name] ~= nil then
					base[name] = state.overrideBase[name]
				end
			end
		end
		db.overrides, db.overrideBase = overrides, base
	end
	return P.RestoreImageState(state.image, cvars)
end

function State.ApplyCapture(capture, opts)
	opts = opts or {}
	if not ns.db or not ns.ValidCapture(capture) or Busy() then
		return
	end
	return ns.WhenSafe("settings", function()
		ns.Guard(function()
			local db, P = ns.db, ns.Profiles
			local image = RestoreState(capture.state, capture.cvars) and capture.state.image or nil
			local action = tostring(opts.action or capture.label or capture.name or L.STATE_DEFAULT_ACTION)
			local values = opts.exact and P.FillCrowd(capture.cvars) or P.CaptureValues(capture.cvars)
			values = P.ExtraValues(values, image ~= nil)
			if db.active then
				values = P.FogValues(values)
				values = P.PrefValues(values, db.active, image)
			else
				P.SettlePeriod()
			end
			local summary = P.WriteValues(values, action)
			local layer = P.ApplyOverrides(false, action)
			summary.changed = summary.changed + layer.changed
			local experimental = {}
			for name, value in pairs(type(capture.exp) == "table" and capture.exp or {}) do
				if Cvar.Has(name) and not Cvar.Equal(Cvar.Read(name), value) then
					experimental[name] = value
				end
			end
			P.WriteExperimental(experimental, function(count)
				if count > 0 then
					ns.Detail(L.STATE_RENDERER_CHANGED:format(P.QuitHint()))
					Refresh()
				end
			end)
			db.currentSnapshot = capture.id
			if ns.Auto and ns.Auto.NoteManualPick then
				ns.Auto.NoteManualPick()
			end
			if opts.done then
				opts.done(summary)
			end
			Refresh()
		end)
	end, opts.notice)
end

function State.Push(label, capture)
	local db = ns.db
	if not db or type(db.undo) ~= "table" then
		return
	end
	if ns.ValidCapture(capture) then
		capture.label = label
	else
		capture = State.Capture(label)
	end
	db.currentSnapshot = nil
	local stack = db.undo
	local top = stack[#stack]
	if top and State.Equal(top, capture) then
		top.label, top.t = label, capture.t
		return
	end
	stack[#stack + 1] = capture
	while #stack > ns.UNDO_MAX do
		table.remove(stack, 1)
	end
end

function State.UndoCount()
	return ns.db and type(ns.db.undo) == "table" and #ns.db.undo or 0
end

function State.UndoLabel()
	local stack = ns.db and ns.db.undo
	local top = type(stack) == "table" and stack[#stack] or nil
	return top and top.label or nil
end

function State.Undo()
	local db = ns.db
	if not db or Busy() then
		return
	end
	if ns.Profiles.TrialActive() then
		ns.Profiles.RevertLook()
		Refresh()
		return
	end
	local stack = db.undo
	local current = State.Capture()
	while #stack > 0 and State.Equal(stack[#stack], current) do
		table.remove(stack)
	end
	local entry = table.remove(stack)
	if not entry then
		ns.Print(L.UNDO_NOTHING)
		Refresh()
		return
	end
	local what = tostring(entry.label or L.UNDO_LAST_CHANGE)
	return State.ApplyCapture(entry, {
		action = L.UNDO_ACTION:format(what),
		notice = L.COMBAT_UNDO,
		done = function(summary)
			ns.Print(L.UNDO_DONE:format(what, ns.Changes(summary.changed), #db.undo))
		end,
	})
end

local session = { open = false, token = 0 }

function State.Touch(label)
	if not session.open then
		State.Push(label)
		session.open = true
	end
	session.token = session.token + 1
	local mine = session.token
	ns.After(1.5, function()
		if mine == session.token then
			session.open = false
		end
	end)
end

local function CleanName(text)
	text = tostring(text or ""):gsub("[\r\n\t]", " "):gsub("|", "/")
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	local out = {}
	for char in text:gmatch("[\1-\127\194-\244][\128-\191]*") do
		if #out >= NAME_MAX then
			break
		end
		out[#out + 1] = char
	end
	return (table.concat(out):gsub("%s+$", ""))
end
State.CleanName = CleanName

function State.DefaultName()
	return date and date(L.SNAPSHOT_DATE_NAME) or L.STATE_DEFAULT_ACTION
end

function State.Find(id)
	local list = ns.db and ns.db.snapshots or {}
	for index, snapshot in ipairs(list) do
		if snapshot.id == id then
			return snapshot, index
		end
	end
	return nil
end

function State.Count()
	return ns.db and type(ns.db.snapshots) == "table" and #ns.db.snapshots or 0
end

function State.Save(name)
	local db = ns.db
	if not db then
		return
	end
	if #db.snapshots >= ns.SNAPSHOT_MAX then
		ns.Print(L.SNAPSHOT_FULL:format(ns.SNAPSHOT_MAX))
		return
	end
	name = CleanName(name)
	if name == "" then
		name = State.DefaultName()
	end
	if ns.Profiles.TrialActive() then
		ns.Profiles.KeepLook()
	end
	local capture = State.Capture()
	capture.label = nil
	db.snapSeq = (tonumber(db.snapSeq) or 0) + 1
	capture.id = db.snapSeq
	capture.name = name
	local last = db.last
	if type(last) == "table" and tonumber(last.fps) and tonumber(last.t) then
		local started = last.t - (tonumber(last.seconds) or 0)
		if not db.lastChange or started >= db.lastChange then
			capture.fps, capture.low, capture.fpsT = last.fps, last.low, last.t
		end
	end
	table.insert(db.snapshots, 1, capture)
	db.currentSnapshot = capture.id
	ns.Print(L.SNAPSHOT_SAVED:format(name))
	Refresh()
	return capture
end

function State.ApplySnapshot(id)
	local snapshot = State.Find(id)
	if not snapshot then
		ns.Print(L.SNAPSHOT_GONE)
		Refresh()
		return
	end
	if Busy() then
		return
	end
	if ns.Profiles.TrialActive() then
		ns.Profiles.RevertLook()
	end
	State.Push(L.UNDO_APPLY_SNAPSHOT:format(snapshot.name))
	return State.ApplyCapture(snapshot, {
		action = L.ACTION_SNAPSHOT:format(tostring(snapshot.name)),
		notice = L.COMBAT_SNAPSHOT,
		done = function(summary)
			ns.Print(L.SNAPSHOT_APPLIED:format(snapshot.name, ns.Changes(summary.changed)))
		end,
	})
end

function State.Delete(id)
	local db = ns.db
	local snapshot, index = State.Find(id)
	if not db or not snapshot then
		return
	end
	table.remove(db.snapshots, index)
	if db.currentSnapshot == id then
		db.currentSnapshot = nil
	end
	ns.Print(L.SNAPSHOT_DELETED:format(snapshot.name))
	Refresh()
end

function State.NoteMeasurement(entry)
	local db = ns.db
	if not db or not db.currentSnapshot or type(entry) ~= "table" then
		return
	end
	local snapshot = State.Find(db.currentSnapshot)
	if not snapshot then
		db.currentSnapshot = nil
		return
	end
	local started = (tonumber(entry.t) or 0) - (tonumber(entry.seconds) or 0)
	if db.lastChange and started < db.lastChange then
		return
	end
	snapshot.fps, snapshot.low, snapshot.fpsT = entry.fps, entry.low, entry.t
end
