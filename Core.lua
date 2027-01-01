-- Evenframe: core.
-- Chat output, protected calls, game events, the combat queue, the CVar layer (read, compare,
-- write and read back), the re-assert pass, the backup of the original settings and the
-- saved data.
--
-- Ground rule: never write a CVar that this client does not have, that the client locks, or
-- that already holds the requested value. Every write to a "graphics*" quality control makes
-- the game derive its hidden CVars again, and some writes cause a visible hitch.

local addonName, ns = ...
local L = ns.L

ns.name = addonName
ns.VERSION = "2.0.0"
ns.SCHEMA = 1 -- layout of EvenframeDB

local PREFIX = "|cff66ccffEvenframe|r: "

function ns.Print(message)
	print(PREFIX .. tostring(message))
end

-- An indented follow-up line under a ns.Print line.
function ns.Detail(message)
	print("   " .. tostring(message))
end

-- "1 change", "3 changes".
function ns.Changes(count)
	count = tonumber(count) or 0
	return (count == 1 and L.CHANGES_ONE or L.CHANGES_MANY):format(count)
end

-- Lua errors are usually hidden from the player, so a failure is reported in chat and kept
-- for /ef diag. Returns true when fn ran without raising.
ns.errorCount = 0
function ns.Guard(fn, ...)
	local ok, problem = pcall(fn, ...)
	if not ok then
		local text = tostring(problem)
		ns.errorCount = ns.errorCount + 1
		if ns.db then
			ns.db.lastError = text
		end
		ns.Print(L.CORE_ERROR:format(text:match("^[^\n]*") or text))
	end
	return ok
end

function ns.InCombat()
	return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

function ns.After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, function()
			ns.Guard(fn)
		end)
	else
		ns.Guard(fn)
	end
end

-- Lower case without accents, so typed commands match either spelling. The byte sequences
-- are the UTF-8 forms of the accented vowels, lower and upper case.
local UNACCENT = {
	["\195\161"] = "a", ["\195\169"] = "e", ["\195\173"] = "i", ["\195\179"] = "o", ["\195\186"] = "u",
	["\195\129"] = "a", ["\195\137"] = "e", ["\195\141"] = "i", ["\195\147"] = "o", ["\195\154"] = "u",
}
function ns.Plain(text)
	if type(text) ~= "string" then
		return ""
	end
	local out = text:lower()
	for accented, plain in pairs(UNACCENT) do
		out = out:gsub(accented, plain)
	end
	return out
end

-- Words accepted besides the English ones, by group ("profiles", "commands"...). The locale
-- files fill ns.Aliases; an alias works whatever language is chosen.
function ns.Alias(group, word)
	local words = ns.Aliases and ns.Aliases[group]
	return words and words[word] or nil
end

function ns.IsMac()
	return type(IsMacClient) == "function" and IsMacClient() and true or false
end

---------------------------------------------------------------------------
-- Game events
--
-- One hidden frame receives every event the addon cares about and hands it to the
-- subscribers in the order they signed up. Asking the client for an event name it does not
-- know raises an error inside the game API, so the registration runs protected and the
-- caller learns whether it worked.
---------------------------------------------------------------------------

local hub = CreateFrame("Frame")
local subscribers = {} -- event name -> handlers, in subscription order

-- Returns false when this client has no such event (nothing is subscribed then).
function ns.Listen(event, handler)
	local list = subscribers[event]
	if list == nil then
		if not pcall(hub.RegisterEvent, hub, event) then
			return false
		end
		list = {}
		subscribers[event] = list
	end
	list[#list + 1] = handler
	return true
end

hub:SetScript("OnEvent", function(_, event, ...)
	local list = subscribers[event]
	-- Counted up front: a handler that subscribes while the event is being delivered starts
	-- with the next event.
	local count = list and #list or 0
	for index = 1, count do
		ns.Guard(list[index], ...)
	end
end)

---------------------------------------------------------------------------
-- Combat queue: no setting is touched in combat; the work runs when combat ends.
-- One key per kind of task, and the latest request for a key replaces the earlier one.
---------------------------------------------------------------------------

local queueOrder, queued = {}, {}

-- Runs fn now, or after combat. Returns "combat" when it was queued.
function ns.WhenSafe(key, fn, notice)
	if not ns.InCombat() then
		return fn()
	end
	if not queued[key] then
		queueOrder[#queueOrder + 1] = key
	end
	queued[key] = fn
	if notice then
		ns.Print(notice)
	end
	return "combat"
end

function ns.CancelPending(key)
	queued[key] = nil
end

function ns.IsPending(key)
	return queued[key] ~= nil
end

ns.Listen("PLAYER_REGEN_ENABLED", function()
	local order, tasks = queueOrder, queued
	queueOrder, queued = {}, {}
	for _, key in ipairs(order) do
		local task = tasks[key]
		if task then
			ns.Guard(task)
		end
	end
end)

---------------------------------------------------------------------------
-- CVar layer
---------------------------------------------------------------------------

local Cvar = {}
ns.Cvar = Cvar

-- Writes that did not go through, for /ef diag (this session only): name -> detail or true.
ns.diag = {
	missing = {},     -- this client has no such CVar
	readonly = {},    -- the client locks it
	refused = {},     -- on the addon's never-write list
	unsupported = {}, -- the game says the value is not supported on this computer
	failed = {},      -- the game ignored the write
	clamped = {},     -- the game stored a different value
}

local function Record(bucket, name, detail)
	local entries = ns.diag[bucket]
	if entries then
		entries[name] = detail ~= nil and tostring(detail) or true
	end
end

-- Never written: image format, graphics API, window and resolution, the master quality
-- preset, debug switches and settings that caused trouble in earlier builds of the client.
local NEVER_WRITE = {
	renderformat = true, raidrenderformat = true, gxapi = true,
	graphicsquality = true, raidgraphicsquality = true,
	giquality = true, raidgiquality = true, linear = true, ssaotype = true,
	useshadowmapping = true, volumefoguse16bittexture = true, physicslevel = true,
	vsync = true, notcheddisplaymode = true, hdroutput = true, lowlatencymode = true,
	graphicslightmode = true, raidgraphicslightmode = true,
	msaaquality = true, msaaalphatest = true,
}

-- The only Gx* CVars ever written, and only by /ef experimental (or when undoing it).
local RENDERER_OPTIONS = {
	gxcompatoptionalgpufeatures = true,
	gxcompatworksubmitoptimizations = true,
	gxcompatasyncshadercompilation = true,
	gxcompatcommandlistmultithreading = true,
}

-- true when the addon must not write this CVar. allowRenderer opens the four renderer
-- options above and nothing else.
function Cvar.Forbidden(name, allowRenderer)
	local key = name:lower()
	if NEVER_WRITE[key] or key:find("^clientsettings_") then
		return true
	end
	if key:find("^gx") then
		return not (allowRenderer and RENDERER_OPTIONS[key])
	end
	return false
end

-- pcall for a game function that may not exist in this client.
local function Try(fn, ...)
	if type(fn) ~= "function" then
		return false
	end
	return pcall(fn, ...)
end

-- Current value as the client reports it (text), or nil.
function Cvar.Read(name)
	local ok, value = Try(C_CVar and C_CVar.GetCVar, name)
	if ok and value ~= nil then
		return value
	end
	ok, value = Try(GetCVar, name)
	if ok then
		return value
	end
	return nil
end

-- What the client says about a CVar: whether it exists and whether the player is barred
-- from changing it. GetCVarInfo answers both: no value means there is no such CVar, and the
-- "locked from user", "secure" and "read only" flags each mean it cannot be changed. On a
-- client without that function, a default value or a current value proves the CVar exists,
-- and nothing can tell whether it is locked, so it is treated as open.
local function Inspect(name)
	local info = C_CVar and C_CVar.GetCVarInfo
	if type(info) == "function" then
		local answer = { pcall(info, name) }
		if answer[1] then
			if answer[2] == nil then
				return false, false
			end
			return true, (answer[6] or answer[7] or answer[8]) and true or false
		end
	end
	local ok, default = Try(C_CVar and C_CVar.GetCVarDefault, name)
	if ok and default ~= nil then
		return true, false
	end
	return Cvar.Read(name) ~= nil, false
end

function Cvar.Has(name)
	local exists = Inspect(name)
	return exists
end

function Cvar.Locked(name)
	local exists, locked = Inspect(name)
	return exists and locked
end

-- Exists and is open to changes.
function Cvar.Writable(name)
	local exists, locked = Inspect(name)
	return exists and not locked
end

-- The client stores numbers as text and does not always give back the digits it was given:
-- 0.9 can come back as "0.89999997615814", and 1 as "1" or "1.000000". Two values are the
-- same setting when they read as numbers less than TOLERANCE apart; anything that is not a
-- number on both sides is compared as text. A missing value only equals a missing value.
local TOLERANCE = 0.0001
Cvar.TOLERANCE = TOLERANCE

local function Numeric(value)
	return tonumber(tostring(value))
end

function Cvar.Equal(left, right)
	if left == nil or right == nil then
		return left == nil and right == nil
	end
	local a, b = Numeric(left), Numeric(right)
	if a and b and (a == b or math.abs(a - b) < TOLERANCE) then
		return true
	end
	return tostring(left) == tostring(right)
end

-- Text form used for every write: whole numbers without decimals, fractions with at most
-- three decimals and no trailing zeros ("0.9", never "0.900").
function Cvar.Text(value)
	if type(value) ~= "number" then
		return tostring(value)
	end
	if value % 1 == 0 then
		return ("%d"):format(value)
	end
	local text = ("%.3f"):format(value)
	text = text:gsub("0+$", "")
	text = text:gsub("%.$", "")
	return text
end

-- A game function by name, from C_VideoOptions or the globals.
function ns.GameFunction(name)
	if C_VideoOptions and type(C_VideoOptions[name]) == "function" then
		return C_VideoOptions[name]
	end
	local fn = _G[name]
	if type(fn) == "function" then
		return fn
	end
	return nil
end

-- The same checks the game's own Graphics menu runs before offering a value: quality
-- controls through IsGraphicsSettingValueSupported and texture filtering through
-- IsGraphicsCVarValueSupported. Both answer nothing (or zero) for a supported value. When
-- the check is missing or fails, the value is not objected to.
local CHECKED_AS_CVAR = { texturefilteringmode = true }

function Cvar.Allowed(name, value)
	local key = name:lower()
	local number = tonumber(value) or value
	local ran, code = false, nil
	if key:find("^graphics") or key:find("^raidgraphics") then
		ran, code = Try(ns.GameFunction("IsGraphicsSettingValueSupported"), name, number, key:find("^raid") ~= nil)
	elseif CHECKED_AS_CVAR[key] then
		ran, code = Try(ns.GameFunction("IsGraphicsCVarValueSupported"), name, number)
	end
	if not ran then
		return true
	end
	return code == nil or code == 0 or code == false
end

-- Values the addon has just written and checks again a moment later (see "Re-assert").
-- lower-case name -> { name, value, action }
local watched, watchOrder = {}, {}

-- When the addon writes a watched CVar again, the newer value is the one to keep.
local function Rewatch(name, value)
	local entry = watched[name:lower()]
	if entry then
		entry.value = tostring(value)
	end
end

-- Writes one CVar, but only when that can change something: the CVar must exist, be open,
-- be off the never-write list, hold a different value and accept the new one. The current
-- value is read right before writing (never taken from a list computed earlier) and read
-- back right after, because the game may keep something other than what it was given.
-- Outcomes:
--   "kept"         it already held the value; nothing was written
--   "written"      written, and the read-back matches
--   "clamped"      written, but the game stored a different value
--   "missing"      this client has no such CVar
--   "readonly"     the client locks it
--   "refused"      on the never-write list
--   "unsupported"  the game reports the value as not supported here
--   "failed"       bad arguments, or the game ignored the write
function Cvar.Write(name, value, allowRenderer)
	if type(name) ~= "string" or value == nil then
		return "failed"
	end
	if Cvar.Forbidden(name, allowRenderer) then
		Record("refused", name)
		return "refused"
	end
	local exists, locked = Inspect(name)
	if not exists then
		Record("missing", name)
		return "missing"
	end
	if locked then
		Record("readonly", name)
		return "readonly"
	end
	local wanted = Cvar.Text(value)
	local before = Cvar.Read(name)
	if Cvar.Equal(before, wanted) then
		Rewatch(name, wanted)
		return "kept"
	end
	if not Cvar.Allowed(name, wanted) then
		Record("unsupported", name, wanted)
		return "unsupported"
	end
	if not Try(C_CVar and C_CVar.SetCVar, name, wanted) then
		Try(SetCVar, name, wanted)
	end
	local after = Cvar.Read(name)
	if Cvar.Equal(after, wanted) then
		Rewatch(name, wanted)
		return "written"
	end
	if after ~= nil and not Cvar.Equal(after, before) then
		Record("clamped", name, after)
		Rewatch(name, after)
		return "clamped"
	end
	Record("failed", name, wanted)
	return "failed"
end

local function IsQualityControl(name)
	local key = type(name) == "string" and name:lower() or ""
	return key:find("^graphics") ~= nil or key:find("^raidgraphics") ~= nil
end
ns.IsQualityControl = IsQualityControl

-- changes: ordered list { { name, value }, ... }. The order matters (see Profiles.lua).
-- action: who asked ("Performance", "Undo"...), for the re-assert log.
-- Returns { changed, same, failed }.
function ns.ApplyChanges(changes, allowRenderer, action)
	local summary = { changed = 0, same = 0, failed = 0 }
	local written, controlChanged = {}, false
	for _, change in ipairs(changes or {}) do
		local name = change[1]
		local outcome = Cvar.Write(name, change[2], allowRenderer)
		if outcome == "written" or outcome == "clamped" then
			summary.changed = summary.changed + 1
			if IsQualityControl(name) then
				controlChanged = true
			end
		elseif outcome == "kept" then
			summary.same = summary.same + 1
		elseif outcome ~= "missing" then
			-- A CVar this client does not have is not a failure.
			summary.failed = summary.failed + 1
		end
		if outcome == "written" or outcome == "kept" then
			written[#written + 1] = { name, Cvar.Text(change[2]) }
		elseif outcome == "clamped" then
			-- The game kept another value: that one is watched, not the requested one.
			written[#written + 1] = { name, tostring(Cvar.Read(name)) }
		end
	end
	-- Time of the last real change: a later measurement describes the current settings.
	if summary.changed > 0 and ns.db then
		ns.db.lastChange = time and time() or nil
	end
	ns.Expect(written, action, controlChanged)
	return summary
end

---------------------------------------------------------------------------
-- Re-assert. Writing a quality control (graphics*) makes the game derive its hidden CVars
-- again: sometimes at once (the write order already deals with that) and sometimes one or
-- more frames later, overwriting what the addon wrote on top (shadows, Lab overrides...).
-- After every write, everything written is read again 0.3 s and 1.5 s after the last one,
-- and whatever moved is written back, respecting the combat queue and the never-write
-- list. Each correction is logged.
---------------------------------------------------------------------------

local REASSERT_DELAYS = { 0.3, 1.5 }
local REASSERT_LOG_MAX = 20
local reassertRound = 0
ns.reassertCount = 0

-- Logs one correction (the Lab uses it too).
function ns.LogDrift(name, wanted, found, action)
	ns.reassertCount = ns.reassertCount + 1
	local db = ns.db
	if not db then
		return
	end
	if type(db.reasserted) ~= "table" then
		db.reasserted = {}
	end
	local log = db.reasserted
	log[#log + 1] = {
		t = time and time() or 0, cvar = tostring(name), wanted = tostring(wanted), found = tostring(found),
		after = tostring(action or L.REASSERT_SOME_CHANGE),
	}
	while #log > REASSERT_LOG_MAX do
		table.remove(log, 1)
	end
end

local function ForgetWatched()
	watched, watchOrder = {}, {}
end

local function Reassert(final)
	-- With dynamic render scale on, the game moves the scale on purpose.
	local dynamic = Cvar.Equal(Cvar.Read("DynamicRenderScale"), "1")
	local fixed = 0
	-- Quality controls first (a corrected control derives again), then everything else.
	for pass = 1, 2 do
		for _, key in ipairs(watchOrder) do
			local entry = watched[key]
			if entry and (pass == 1) == IsQualityControl(entry.name) and not Cvar.Forbidden(entry.name)
				and not (dynamic and key == "renderscale") then
				local current = Cvar.Read(entry.name)
				if current ~= nil and not Cvar.Equal(current, entry.value) then
					local outcome = Cvar.Write(entry.name, entry.value)
					if outcome == "written" or outcome == "clamped" then
						fixed = fixed + 1
						ns.LogDrift(entry.name, entry.value, current, entry.action)
					end
				end
			end
		end
	end
	if final then
		ForgetWatched()
	end
	if fixed > 0 and ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
	return fixed
end

local function ScheduleReassert()
	reassertRound = reassertRound + 1
	local round = reassertRound
	for index, delay in ipairs(REASSERT_DELAYS) do
		local final = index == #REASSERT_DELAYS
		ns.After(delay, function()
			if round ~= reassertRound then
				return -- something was written later: the check restarts from that write
			end
			ns.WhenSafe("reassert", function()
				if round == reassertRound then
					ns.Guard(Reassert, final)
				end
			end)
		end)
	end
end

-- written: { { name, value }, ... } just written. reset: a quality control changed, so what
-- was being watched before no longer holds (the game derives again on purpose).
function ns.Expect(written, action, reset)
	if reset then
		ForgetWatched()
	end
	if not written or #written == 0 then
		return
	end
	for _, item in ipairs(written) do
		local name = item[1]
		if type(name) == "string" then
			local key = name:lower()
			if not watched[key] then
				watchOrder[#watchOrder + 1] = key
			end
			watched[key] = { name = name, value = tostring(item[2]), action = action or L.REASSERT_SOME_CHANGE }
		end
	end
	ScheduleReassert()
end

-- Stops watching (when the Lab starts: it changes values on purpose).
function ns.CancelReassert()
	reassertRound = reassertRound + 1
	ForgetWatched()
	ns.CancelPending("reassert")
end

-- For the tests and /ef diag.
function ns.ExpectedCount()
	return #watchOrder
end
ns.Reassert = Reassert

---------------------------------------------------------------------------
-- Backup: the first time, the current value of EVERY CVar the addon might touch is saved.
-- Names added by a later version are saved the first time they are seen (before the addon
-- has ever written them), except the ones listed in Profiles.NO_APPEND_BACKUP: those only
-- enter a NEW backup, and nothing is appended to one that already exists (on restore they
-- go back to their default instead).
---------------------------------------------------------------------------

-- Returns true when the backup was created by this call.
function ns.TakeBackup(names)
	local db = ns.db
	if not db then
		return false
	end
	local fresh = false
	if type(db.backup) ~= "table" then
		db.backup = {}
		db.backupTime = time and time() or nil
		fresh = true
	end
	local noAppend = not fresh and ns.Profiles and ns.Profiles.NO_APPEND_BACKUP or {}
	for _, name in ipairs(names or {}) do
		if db.backup[name] == nil and not noAppend[name:lower()] and Cvar.Has(name) then
			local value = Cvar.Read(name)
			if value ~= nil then
				db.backup[name] = tostring(value)
			end
		end
	end
	return fresh
end

---------------------------------------------------------------------------
-- Other addons that write graphics settings
---------------------------------------------------------------------------

function ns.IsAddOnLoaded(name)
	local ok, loaded = Try(C_AddOns and C_AddOns.IsAddOnLoaded, name)
	if ok then
		return loaded and true or false
	end
	ok, loaded = Try(IsAddOnLoaded, name)
	if ok then
		return loaded and true or false
	end
	return false
end

-- Addons known to apply their own graphics presets. Two addons writing the same settings
-- undo each other's work, so the player is told once per session.
local GRAPHICS_ADDONS = { "Mac-ever" }

function ns.OtherGraphicsAddon()
	for _, name in ipairs(GRAPHICS_ADDONS) do
		if ns.IsAddOnLoaded(name) then
			return name
		end
	end
	return nil
end

local otherWarned = false
function ns.WarnOtherAddon()
	local other = ns.OtherGraphicsAddon()
	if otherWarned or not other then
		return
	end
	otherWarned = true
	ns.Print(L.OTHER_ADDON_NOTICE:format(other))
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

local SNAPSHOT_MAX, UNDO_MAX = 10, 10
ns.SNAPSHOT_MAX, ns.UNDO_MAX = SNAPSHOT_MAX, UNDO_MAX

-- A usable capture (undo step or saved setup): CVar values plus the addon's own state.
local function ValidCapture(entry)
	return type(entry) == "table" and type(entry.cvars) == "table" and type(entry.state) == "table"
end
ns.ValidCapture = ValidCapture

local function OneOf(value, ...)
	for index = 1, select("#", ...) do
		if value == (select(index, ...)) then
			return true
		end
	end
	return false
end

-- A name -> text map with only well-formed entries, or nil when nothing is left.
local function TextMap(map)
	local clean = {}
	for name, value in pairs(type(map) == "table" and map or {}) do
		if type(name) == "string" and (type(value) == "string" or type(value) == "number") then
			clean[name] = tostring(value)
		end
	end
	return next(clean) ~= nil and clean or nil
end

-- Repairs whatever is malformed, in place. Anything missing or invalid counts as "not set",
-- which always means "the addon does not manage that".
-- RULE: db.backup (the player's original settings) is never cleared or rewritten here.
local function Sanitize(db)
	if type(db.sharpness) ~= "number" or db.sharpness < 0 or db.sharpness > 2 then
		db.sharpness = 0.4
	end

	local snapshots, seenIds, maxId = {}, {}, 0
	for _, entry in ipairs(type(db.snapshots) == "table" and db.snapshots or {}) do
		if ValidCapture(entry) and type(entry.id) == "number" and not seenIds[entry.id] and #snapshots < SNAPSHOT_MAX then
			if type(entry.name) ~= "string" or entry.name == "" then
				entry.name = L.SNAPSHOT_FALLBACK_NAME:format(entry.id)
			end
			if type(entry.exp) ~= "table" then
				entry.exp = {}
			end
			seenIds[entry.id] = true
			maxId = math.max(maxId, entry.id)
			snapshots[#snapshots + 1] = entry
		end
	end
	db.snapshots = snapshots
	if type(db.snapSeq) ~= "number" or db.snapSeq < maxId then
		db.snapSeq = maxId
	end
	if db.currentSnapshot ~= nil and not seenIds[db.currentSnapshot] then
		db.currentSnapshot = nil
	end

	local undo = {}
	for _, entry in ipairs(type(db.undo) == "table" and db.undo or {}) do
		if ValidCapture(entry) then
			if type(entry.exp) ~= "table" then
				entry.exp = {}
			end
			undo[#undo + 1] = entry
		end
	end
	while #undo > UNDO_MAX do
		table.remove(undo, 1)
	end
	db.undo = undo

	if type(db.minimap) ~= "table" then
		db.minimap = {}
	end
	if type(db.minimap.hide) ~= "boolean" then
		db.minimap.hide = false
	end
	if type(db.minimap.angle) ~= "number" then
		db.minimap.angle = 200
	end
	if db.lastChange ~= nil and type(db.lastChange) ~= "number" then
		db.lastChange = nil
	end
	if db.lastCompare ~= nil and type(db.lastCompare) ~= "table" then
		db.lastCompare = nil
	end

	-- Lab overrides (a layer on top of the profiles), the last Lab result and the diagnosis
	-- of the last comparison.
	local isCandidate = ns.Lab and ns.Lab.IsCandidate or function()
		return false
	end
	local overrides, overrideBase = {}, {}
	for name, value in pairs(type(db.overrides) == "table" and db.overrides or {}) do
		if type(name) == "string" and isCandidate(name) and not Cvar.Forbidden(name)
			and (type(value) == "string" or type(value) == "number") then
			overrides[name] = value
		end
	end
	for name, value in pairs(type(db.overrideBase) == "table" and db.overrideBase or {}) do
		if overrides[name] ~= nil and (type(value) == "string" or type(value) == "number") then
			overrideBase[name] = value
		end
	end
	db.overrides, db.overrideBase = overrides, overrideBase
	if db.lab ~= nil and (type(db.lab) ~= "table" or type(db.lab.results) ~= "table") then
		db.lab = nil
	end
	if db.fit ~= nil and (type(db.fit) ~= "table" or type(db.fit.slope) ~= "number") then
		db.fit = nil
	end

	-- Re-assert log (only shown by /ef diag).
	if db.reasserted ~= nil then
		local log = {}
		for _, entry in ipairs(type(db.reasserted) == "table" and db.reasserted or {}) do
			if type(entry) == "table" and type(entry.cvar) == "string" then
				log[#log + 1] = entry
			end
		end
		while #log > REASSERT_LOG_MAX do
			table.remove(log, 1)
		end
		db.reasserted = log
	end
	-- Last addon-memory reading (/ef memory).
	if db.memory ~= nil and (type(db.memory) ~= "table" or type(db.memory.top) ~= "table") then
		db.memory = nil
	end

	-- Fog preference. db.fogAdopted (not touched here) records that the one-time check for a
	-- hand-made "compute effects 0" already ran (see Profiles.AdoptFog).
	if db.fog ~= nil and not OneOf(db.fog, "full", "minimal") then
		db.fog = nil
	end

	-- Looks, automatic night and effects (see Image.lua). All optional. The day values of
	-- the Custom look are filled in at login from the brightness, contrast and gamma the
	-- player already had (Profiles.AdoptLook).
	local P = ns.Profiles
	local isLook = P and P.IsLook or function()
		return false
	end
	local cleanLook = P and P.CleanLook or function()
		return nil
	end
	for _, key in ipairs({ "lookDay", "lookNight" }) do
		if db[key] ~= nil and not isLook(db[key]) then
			db[key] = nil
		end
	end
	for _, key in ipairs({ "customDay", "customNight" }) do
		if db[key] ~= nil then
			db[key] = cleanLook(db[key])
		end
	end
	if type(db.nightAuto) ~= "boolean" then
		db.nightAuto = false
	end
	if not OneOf(db.appliedPeriod, "day", "night") then
		db.appliedPeriod = nil
	end
	if db.lookTrial ~= true then
		db.lookTrial = nil
	end
	for _, key in ipairs({ "alwaysSharpen", "noGrey" }) do
		if db[key] ~= true then
			db[key] = nil
		end
	end
	if not OneOf(db.antialias, 0, 1) then
		db.antialias = nil -- 2 (high FXAA) is the default and is stored as "not set"
	end
	if not OneOf(db.resample, 1, 2) then
		db.resample = nil -- 3 (FSR) is the default and is stored as "not set"
	end
	if not OneOf(db.weather, 0, 1, 2, 3) then
		db.weather = nil
	end
	for key, range in pairs({ bloom = { 0, 1 }, camera = { 1, 2.6 } }) do
		local value = db[key]
		if value ~= nil and (type(value) ~= "number" or value < range[1] or value > range[2]) then
			db[key] = nil
		end
	end
	for _, key in ipairs({ "weatherBase", "previous" }) do
		if db[key] ~= nil then
			db[key] = TextMap(db[key])
		end
	end
	if db.weather == nil then
		db.weatherBase = nil
	end

	-- Language, tier and first setup.
	if not ns.IsLanguage(db.lang) then
		db.lang = ns.DEFAULT_LANGUAGE
	end
	local isTier = P and P.IsTier or function()
		return false
	end
	if not isTier(db.tier) then
		db.tier = P and P.TIER_DEFAULT or "light"
	end
	if db.setupDone ~= true then
		db.setupDone = nil
	end
	if db.raidPreset ~= nil and type(db.raidPreset) ~= "boolean" then
		db.raidPreset = nil
	end
	if db.fpsTarget ~= nil and (type(db.fpsTarget) ~= "number" or db.fpsTarget < 10 or db.fpsTarget > 1000) then
		db.fpsTarget = nil
	end
	if db.scaleRelief ~= nil and (type(db.scaleRelief) ~= "number" or db.scaleRelief < 0.5 or db.scaleRelief >= 1) then
		db.scaleRelief = nil
	end
	db.schema = ns.SCHEMA
end

local function InitDB()
	if type(EvenframeDB) ~= "table" then
		EvenframeDB = {}
	end
	local db = EvenframeDB
	if type(db.auto) ~= "boolean" then
		db.auto = true
	end
	if type(db.dynamic) ~= "boolean" then
		db.dynamic = false
	end
	-- Screen refresh rate, for the FPS caps. The first setup asks for it.
	local P = ns.Profiles
	local hzMin, hzMax, hzDefault = P and P.HZ_MIN or 48, P and P.HZ_MAX or 360, P and P.HZ_DEFAULT or 60
	if type(db.hz) ~= "number" or db.hz < hzMin or db.hz > hzMax then
		db.hz = hzDefault
	end
	for _, key in ipairs({ "caps", "history", "overlay", "panel" }) do
		if type(db[key]) ~= "table" then
			db[key] = {}
		end
	end
	-- A malformed backup (not a table) cannot restore anything: it is set aside, not
	-- deleted, and a new one is taken. A valid backup is never touched.
	if db.backup ~= nil and type(db.backup) ~= "table" then
		db.backupInvalid = db.backup
		db.backup = nil
	end
	local isProfile = ns.IsProfile or function()
		return false
	end
	if db.base ~= nil and not isProfile(db.base) then
		db.base = nil
	end
	if db.active ~= nil and not isProfile(db.active) then
		db.active = nil
	end
	for id, cap in pairs(db.caps) do
		if not isProfile(id) or type(cap) ~= "number" then
			db.caps[id] = nil
		end
	end
	local history = {}
	for _, entry in ipairs(db.history) do
		if type(entry) == "table" and type(entry.fps) == "number" then
			history[#history + 1] = entry
		end
	end
	db.history = history
	if db.last ~= nil and type(db.last) ~= "table" then
		db.last = nil
	end
	Sanitize(db)
	ns.db = db
	ns.SetLanguage(db.lang)
end

ns.Listen("ADDON_LOADED", function(loadedName)
	if loadedName == addonName then
		InitDB()
	end
end)

-- PLAYER_LOGIN: every CVar is loaded by now. Core subscribes before the other files, so the
-- backup exists before the automatic modes or the interface do anything.
ns.Listen("PLAYER_LOGIN", function()
	if not ns.db then
		InitDB()
	end
	local names = ns.Profiles and ns.Profiles.ManagedNames(true) or {}
	ns.firstRun = ns.TakeBackup(names)
	-- Before anything applies a profile (the city mode waits 3 s after entering the world),
	-- check once whether compute effects were already at 0, to keep that as "minimal fog".
	if ns.Profiles and ns.Profiles.AdoptFog then
		ns.Profiles.AdoptFog(4)
	end
	-- The brightness, contrast and gamma already in use become the Custom look for the day
	-- (once, reading the CVars before anything writes them). The image does not change.
	if ns.Profiles and ns.Profiles.AdoptLook then
		ns.Profiles.AdoptLook()
	end
	-- Renderer options this session started with: if they change, the game has to be
	-- restarted for them to take effect (the panel says so).
	ns.sessionStart = {}
	for _, name in ipairs(ns.Profiles and ns.Profiles.EXPERIMENTAL or {}) do
		local value = Cvar.Read(name)
		if value ~= nil then
			ns.sessionStart[name] = tostring(value)
		end
	end
end)
