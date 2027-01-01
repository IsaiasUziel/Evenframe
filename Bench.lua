-- Evenframe: measurement (/ef measure), A/B comparison (/ef compare), history, addon memory
-- and the FPS counter (/ef fps). The time of every frame comes from the "elapsed" of OnUpdate.

local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar

local Bench = {}
ns.Bench = Bench

local MIN_SECONDS, MAX_SECONDS, DEFAULT_SECONDS = 5, 120, 20
Bench.DEFAULT_SECONDS = DEFAULT_SECONDS
local COMPARE_WARMUP, COMPARE_MEASURE = 3, 12
local DRIFT_LIMIT = 0.08 -- 8%: more than that between the first and the last run = heat or scene
Bench.DRIFT_LIMIT = DRIFT_LIMIT

-- What is noted when each profile starts being measured (to see whether it measured what it
-- should).
local TRACKED = { "RenderScale", "ResampleQuality", "shadowMode", "shadowSoft", "clusteredShading", "volumeFog",
	"maxLightDist", "graphicsComputeEffects", "componentTextureLevel", "animFrameSkipLOD" }
Bench.TRACKED = TRACKED
local HISTORY_MAX = 20
local SKIP_FRAMES = 2 -- the first frames after starting usually carry earlier work

local driver = CreateFrame("Frame")
local run = nil

-- true also while the Lab runs (for everything else it is "a measurement in progress").
function Bench.IsRunning()
	return run ~= nil or (ns.Lab ~= nil and ns.Lab.IsRunning())
end

-- During /ef compare or the Lab: the values from before it started (the ones that will be
-- put back at the end).
function Bench.SavedValues()
	if run then
		return run.snapshot
	end
	return ns.Lab and ns.Lab.SavedValues() or nil
end

local function Refresh()
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
end

local function Zone()
	local zone = GetRealZoneText and GetRealZoneText() or nil
	if type(zone) ~= "string" or zone == "" then
		return "?"
	end
	return zone
end
Bench.Zone = Zone

local function CurrentScale()
	return tonumber(Cvar.Read("RenderScale")) or 1
end

local function Percent(scale)
	return math.floor((tonumber(scale) or 1) * 100 + 0.5)
end

-- Average FPS, 1% low (99th percentile of the frame time), median (ms) and % of hitches
-- (frames that take more than twice the median).
local function Stats(frames)
	local count = #frames
	if count < 10 then
		return nil
	end
	local total = 0
	local sorted = {}
	for i = 1, count do
		total = total + frames[i]
		sorted[i] = frames[i]
	end
	if total <= 0 then
		return nil
	end
	table.sort(sorted)
	local median
	local half = math.floor(count / 2)
	if count % 2 == 1 then
		median = sorted[half + 1]
	else
		median = (sorted[half] + sorted[half + 1]) / 2
	end
	local p99 = sorted[math.max(1, math.ceil(count * 0.99))]
	local hitches = 0
	local limit = median * 2
	for i = 1, count do
		if frames[i] > limit then
			hitches = hitches + 1
		end
	end
	return {
		fps = count / total,
		low = p99 > 0 and 1 / p99 or 0,
		median = median * 1000,
		stutter = hitches / count * 100,
		frames = count,
	}
end
Bench.Stats = Stats

---------------------------------------------------------------------------
-- What holds the frame rate, other than the computer
--
-- A frame rate that sits at the FPS cap, at the refresh rate of the screen or, with vertical
-- sync on, at a whole fraction of it, says nothing about how fast the computer is: it says
-- the limit was reached. Those measurements must not be read as "the processor is the limit".
---------------------------------------------------------------------------

local PINNED = 0.97 -- within 3% counts as "sitting at" a limit

local function VerticalSync()
	-- Read only: the addon never writes vsync.
	return Cvar.Equal(Cvar.Read("vsync"), "1")
end

-- Returns the kind of limit and its value in fps, or nil when nothing holds the frame rate:
--   "refresh"  it reaches the refresh rate of the screen
--   "cap"      it sits at the FPS cap in force (cap: that cap, nil when there is none)
--   "vsync"    vertical sync holds it at a whole fraction of the refresh rate
-- hz: refresh rate to judge against (the chosen one when omitted).
function Bench.Ceiling(fps, cap, hz)
	fps = tonumber(fps)
	if not fps or fps <= 0 then
		return nil
	end
	hz = tonumber(hz) or ns.Profiles.Hz()
	if fps >= hz * PINNED then
		return "refresh", hz
	end
	cap = tonumber(cap)
	if cap and cap > 0 and fps >= cap * PINNED then
		return "cap", cap
	end
	if VerticalSync() then
		for divisor = 2, 4 do
			local step = hz / divisor
			if math.abs(fps - step) <= step * (1 - PINNED) then
				return "vsync", step
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Diagnosis of the comparison: least-squares line of the frame time (median, ms) against
-- the megapixels each profile draws.
--   ms = fixed + slope * MP
-- When it fits well and the slope is clear, the cost is per pixel (the scale rules).
-- Only when the profiles perform almost the same and the slope is about 0 is the limit the
-- processor or the scene.
---------------------------------------------------------------------------

-- points: { { mp = ..., ms = ... }, ... }. nil without at least 3 distinct points.
function Bench.Fit(points)
	local n = #points
	if n < 3 then
		return nil
	end
	local sx, sy = 0, 0
	for _, p in ipairs(points) do
		sx, sy = sx + p.mp, sy + p.ms
	end
	local mx, my = sx / n, sy / n
	local sxx, sxy, syy = 0, 0, 0
	for _, p in ipairs(points) do
		local dx, dy = p.mp - mx, p.ms - my
		sxx, sxy, syy = sxx + dx * dx, sxy + dx * dy, syy + dy * dy
	end
	if sxx < 1e-6 then
		return nil
	end
	local slope = sxy / sxx
	local r2 = syy > 1e-9 and (sxy * sxy) / (sxx * syy) or 1
	local low, high = math.huge, -math.huge
	for _, p in ipairs(points) do
		low, high = math.min(low, p.ms), math.max(high, p.ms)
	end
	return { fixed = my - slope * mx, slope = slope, r2 = r2, n = n, mean = my, spread = high - low }
end

-- Render scale to reach fps: sqrt(((1000/fps) - fixed) / slope / screen MP), within the game's
-- limits. Returns the scale and a note ("ok", "unreachable", "minimum", "spare", "nodata").
function Bench.ScaleFor(fps, fit, screenMP)
	local budget = 1000 / fps
	if not fit or not screenMP or screenMP <= 0 or fit.slope <= 0 then
		return nil, "nodata"
	end
	if budget <= fit.fixed then
		return nil, "unreachable"
	end
	local scale = math.sqrt((budget - fit.fixed) / fit.slope / screenMP)
	local minScale, maxScale = ns.Profiles.RenderScaleLimits()
	minScale, maxScale = minScale or 0.33, maxScale or 1
	if scale >= maxScale then
		return maxScale, "spare"
	end
	if scale < minScale then
		return minScale, "minimum"
	end
	return scale, "ok"
end

local function ScaleText(fps, scale, note, fit)
	if note == "unreachable" then
		return L.SCALE_UNREACHABLE:format(fps, fit.fixed, 1000 / fps)
	elseif note == "minimum" then
		return L.SCALE_MINIMUM:format(fps, Percent(scale))
	elseif note == "spare" then
		return L.SCALE_SPARE:format(fps, Percent(scale))
	elseif note == "ok" then
		return L.SCALE_OK:format(fps, Percent(scale))
	end
	return L.SCALE_NO_DATA:format(fps)
end

local function ScreenMP()
	local w, h = ns.Profiles.WindowSize()
	if not w or not h then
		return nil
	end
	return w * h / 1000000
end

-- The slope limits were found on slow frames (40 ms and more). They are kept as they are
-- from REFERENCE_MS up and shrink in proportion below it: on a computer that draws a frame
-- in 8 ms, a slope of half a millisecond per megapixel already matters.
local REFERENCE_MS = 40
local SLOPE_FLAT, SLOPE_CLEAR = 1, 2 -- ms per megapixel at REFERENCE_MS or slower
local SPREAD_SHARE = 0.05 -- profiles within 5% of the mean frame time perform "the same"

local function Relative(limit, mean)
	return limit * math.min(1, mean / REFERENCE_MS)
end

-- Returns the diagnosis (a table) with its text lines. cap: cap of the profile in use.
-- drift: (last - first) / first of the profile repeated at the end (nil without one).
-- ceiling: { kind, value } when every profile sat at the same limit (see Bench.Ceiling).
-- Numbers are only given when the line makes sense: positive slope, R2 >= 0.7 and no drift.
function Bench.Diagnose(points, screenMP, cap, drift, ceiling)
	local fit = Bench.Fit(points)
	if not fit then
		return nil
	end
	fit.screenMP, fit.cap, fit.drift = screenMP, cap, drift
	fit.lines = {}
	local drifted = drift ~= nil and math.abs(drift) > DRIFT_LIMIT
	local flat, clear = Relative(SLOPE_FLAT, fit.mean), Relative(SLOPE_CLEAR, fit.mean)
	if not drifted and ceiling then
		fit.kind = "refresh"
		fit.lines[#fit.lines + 1] = L.DIAG_REFRESH:format(ceiling.value)
	elseif not drifted and fit.spread <= fit.mean * SPREAD_SHARE and math.abs(fit.slope) < flat then
		fit.kind = "cpu"
		fit.lines[#fit.lines + 1] = L.DIAG_CPU
	elseif drifted or fit.slope <= 0 or fit.r2 < 0.7 then
		fit.kind = "inconsistent"
		fit.lines[#fit.lines + 1] = L.DIAG_INCONSISTENT
	elseif fit.r2 >= 0.85 and fit.slope > clear then
		fit.kind = "pixel"
		fit.lines[#fit.lines + 1] = L.DIAG_PIXEL:format(fit.fixed, fit.slope, math.floor(fit.r2 * 100 + 0.5))
		local s30, n30 = Bench.ScaleFor(30, fit, screenMP)
		fit.scale30, fit.note30 = s30, n30
		local parts = { ScaleText(30, s30, n30, fit) }
		if cap and cap ~= 30 then
			local sCap, nCap = Bench.ScaleFor(cap, fit, screenMP)
			fit.scaleCap, fit.noteCap = sCap, nCap
			parts[#parts + 1] = ScaleText(cap, sCap, nCap, fit)
		end
		fit.lines[#fit.lines + 1] = L.DIAG_SCALE_FOR:format(table.concat(parts, "; "))
	else
		fit.kind = "mixed"
		fit.lines[#fit.lines + 1] = L.DIAG_MIXED:format(fit.fixed, fit.slope, math.floor(fit.r2 * 100 + 0.5))
	end
	return fit
end

local function RestoreSnapshot(snapshot)
	if not snapshot then
		return
	end
	ns.WhenSafe("settings", function()
		ns.Guard(function()
			ns.Profiles.WriteValues(snapshot, L.ACTION_COMPARE_RESTORE)
			Refresh()
		end)
	end)
end

local function CurrentCap()
	if Cvar.Equal(Cvar.Read("useMaxFPS"), "1") then
		return tonumber(Cvar.Read("maxFPS"))
	end
	return nil
end

local function FinishMeasure(finished)
	local result = finished.results[1]
	local stats = result and result.stats
	if not stats then
		ns.Print(L.BENCH_TOO_SHORT)
		if finished.onDone then
			finished.onDone(nil)
		end
		return
	end
	local db = ns.db
	local entry = {
		t = time and time() or 0,
		fps = stats.fps, low = stats.low, median = stats.median, stutter = stats.stutter,
		seconds = finished.seconds, profile = db and db.active or "-", zone = Zone(),
		scale = CurrentScale(), cap = CurrentCap(),
	}
	-- What held the frame rate, if anything ("refresh", "cap" or "vsync") and at how many fps.
	entry.ceiling, entry.ceilingFps = Bench.Ceiling(stats.fps, entry.cap, finished.hz)
	if db then
		db.history[#db.history + 1] = entry
		while #db.history > HISTORY_MAX do
			table.remove(db.history, 1)
		end
		db.last = entry
		if ns.State and ns.State.NoteMeasurement then
			ns.State.NoteMeasurement(entry)
		end
	end
	ns.Print(L.BENCH_RESULT:format(entry.seconds or 0, entry.zone, ns.Profiles.Name(entry.profile), Percent(entry.scale)))
	ns.Detail(L.BENCH_RESULT_DETAIL:format(stats.fps, stats.low, stats.median, stats.stutter))
	if entry.ceiling == "refresh" then
		ns.Detail(L.BENCH_AT_REFRESH:format(entry.ceilingFps))
	elseif entry.ceiling == "cap" then
		ns.Detail(L.BENCH_AT_CAP:format(entry.cap))
	elseif entry.ceiling == "vsync" then
		ns.Detail(L.BENCH_AT_VSYNC:format(entry.ceilingFps, finished.hz or ns.Profiles.Hz()))
	elseif entry.cap and stats.fps < entry.cap * 0.85 then
		if entry.profile == "performance" or entry.profile == "city" then
			ns.Detail(L.BENCH_BELOW_CAP_LIGHTEST:format(entry.cap))
		else
			ns.Detail(L.BENCH_BELOW_CAP:format(entry.cap))
		end
	end
	if stats.stutter > 5 then
		ns.Detail(L.BENCH_STUTTER)
	end
	if finished.onDone then
		finished.onDone(entry)
	end
end

-- Values in force of the tracked CVars (the ones that exist).
local function Effective()
	local values = {}
	for _, name in ipairs(TRACKED) do
		if Cvar.Has(name) then
			local value = Cvar.Read(name)
			if value ~= nil then
				values[name] = tostring(value)
			end
		end
	end
	return values
end
Bench.Effective = Effective

-- Differences between what was measured and what the profile (with its savings) wants.
local function Mismatches(profile, values)
	local wanted = ns.Profiles.ExpectedValues(profile)
	local list = {}
	for _, name in ipairs(TRACKED) do
		local want = wanted[name]
		if want ~= nil and values[name] ~= nil and not Cvar.Equal(values[name], want) then
			list[#list + 1] = L.BENCH_MISMATCH:format(name, values[name], want)
		end
	end
	return list
end
Bench.Mismatches = Mismatches

local function FinishCompare(finished)
	RestoreSnapshot(finished.snapshot)
	local P = ns.Profiles
	local rows = {}
	ns.Print(L.COMPARE_HEADER:format(Zone(), COMPARE_MEASURE))
	local byProfile, fastest, first, again = {}, nil, nil, nil
	for _, result in ipairs(finished.results) do
		local name = P.Name(result.profile)
		local stats = result.stats
		if result.again then
			again = result
		elseif stats then
			local verdict
			if stats.low >= result.cap then
				verdict = L.COMPARE_SMOOTH
			elseif stats.fps >= result.cap then
				verdict = L.COMPARE_DIPS
			else
				verdict = L.COMPARE_SHORT
			end
			ns.Detail(L.COMPARE_ROW:format(name, Percent(result.scale), result.cap, stats.fps, stats.low, stats.median,
				stats.stutter, verdict))
			if #result.warnings > 0 then
				ns.Detail(L.COMPARE_WARNING:format(name, table.concat(result.warnings, ", ")))
			end
			byProfile[result.profile] = result
			first = first or result
			if not fastest or stats.fps > fastest.fps then
				fastest = { profile = result.profile, fps = stats.fps }
			end
			rows[#rows + 1] = {
				profile = result.profile, fps = stats.fps, low = stats.low, median = stats.median,
				stutter = stats.stutter, scale = result.scale, cap = result.cap,
				effective = result.effective, warnings = result.warnings,
			}
		else
			ns.Detail(L.COMPARE_NO_DATA:format(name))
		end
	end
	-- The sharpest one (profile order) that reaches its cap.
	local best
	for _, id in ipairs(P.ORDER) do
		local result = byProfile[id]
		if not best and result and result.stats.fps >= result.cap then
			best = id
		end
	end
	-- Drift: the first profile measured again at the end.
	local drift
	if first and again and again.stats and again.profile == first.profile and first.stats.median > 0 then
		drift = (again.stats.median - first.stats.median) / first.stats.median
		local percent = math.floor(math.abs(drift) * 100 + 0.5)
		ns.Detail(L.COMPARE_AGAIN:format(P.Name(first.profile), again.stats.median, first.stats.median,
			drift < 0 and "-" or "+", percent))
		if #again.warnings > 0 then
			ns.Detail(L.COMPARE_AGAIN_WARNING:format(P.Name(again.profile), table.concat(again.warnings, ", ")))
		end
		if math.abs(drift) > DRIFT_LIMIT then
			if drift > 0 then
				ns.Detail(L.COMPARE_HEATED:format(percent))
			else
				ns.Detail(L.COMPARE_SCENE:format(percent))
			end
		end
	end
	if best and not (drift and math.abs(drift) > DRIFT_LIMIT) then
		ns.Detail(L.COMPARE_SUGGEST:format(P.Name(best)))
	elseif fastest then
		ns.Detail(L.COMPARE_NONE_REACH:format(P.Name(fastest.profile), fastest.fps))
	end
	-- Did every profile sit at the refresh rate? Then the screen was the limit, and the line
	-- below would only be measuring that. (The comparison runs without an FPS cap.)
	local ceiling
	for _, row in ipairs(rows) do
		local kind, value = Bench.Ceiling(row.fps)
		if kind ~= "refresh" then
			ceiling = nil
			break
		end
		ceiling = { kind = kind, value = value }
	end
	-- Line of frame time against the megapixels of each profile.
	local screenMP = ScreenMP()
	local points = {}
	for _, row in ipairs(rows) do
		if screenMP and tonumber(row.scale) and tonumber(row.median) then
			points[#points + 1] = { mp = screenMP * row.scale * row.scale, ms = row.median }
		end
	end
	local db = ns.db
	local capId = db and (db.active or db.base) or "balanced"
	local fit = Bench.Diagnose(points, screenMP, P.Cap(capId), drift, ceiling)
	if fit then
		for _, line in ipairs(fit.lines) do
			ns.Detail(line)
		end
	elseif ceiling then
		ns.Detail(L.DIAG_REFRESH:format(ceiling.value))
	end
	ns.Detail(L.COMPARE_DONE)
	if db then
		db.lastCompare = {
			t = time and time() or 0, zone = Zone(), rows = rows, drift = drift,
			again = again and again.stats and { profile = again.profile, median = again.stats.median,
				effective = again.effective, warnings = again.warnings } or nil,
		}
		if fit then
			fit.t, fit.zone = db.lastCompare.t, db.lastCompare.zone
			db.fit = fit
		end
	end
end

local function Finish()
	local finished = run
	run = nil
	driver:SetScript("OnUpdate", nil)
	if not finished then
		return
	end
	if finished.mode == "compare" then
		FinishCompare(finished)
	else
		FinishMeasure(finished)
	end
	Refresh()
	if ns.Auto and ns.Auto.Schedule then
		ns.Auto.Schedule(1)
	end
end

local function Advance()
	run.index = run.index + 1
	run.t = 0
	run.frames = {}
	run.skip = SKIP_FRAMES
	run.effective = nil
end

local function Step(elapsed)
	local step = run.steps[run.index]
	if not step then
		return Finish()
	end
	if step.kind == "apply" then
		ns.Profiles.Apply(step.profile, { quiet = true, bench = true })
		Cvar.Write("useMaxFPS", 0) -- no cap, to see the real headroom of each profile
		Advance()
		return
	end
	elapsed = tonumber(elapsed) or 0
	if step.kind == "measure" and run.mode == "compare" and not run.effective then
		run.effective = Effective()
	end
	run.t = run.t + elapsed
	if step.kind == "measure" then
		if run.skip > 0 then
			run.skip = run.skip - 1
		elseif elapsed > 0 then
			run.frames[#run.frames + 1] = elapsed
		end
	end
	if run.t >= step.seconds then
		if step.kind == "measure" then
			local effective = run.effective or {}
			run.results[#run.results + 1] = {
				profile = step.profile,
				stats = Stats(run.frames),
				scale = CurrentScale(),
				cap = step.profile and ns.Profiles.Cap(step.profile) or nil,
				again = step.again,
				effective = effective,
				warnings = step.profile and Mismatches(step.profile, effective) or {},
			}
		end
		Advance()
	end
end

local function OnUpdate(_, elapsed)
	if not run then
		driver:SetScript("OnUpdate", nil)
		return
	end
	local ok, err = pcall(Step, elapsed)
	if not ok then
		ns.Print(L.BENCH_ERROR:format(tostring(err)))
		Bench.Stop("error")
	end
end

local function Start(newRun)
	run = newRun
	run.index, run.t, run.frames, run.skip, run.results = 1, 0, {}, SKIP_FRAMES, {}
	driver:SetScript("OnUpdate", OnUpdate)
	Refresh()
end

-- Seconds of the measurement in progress and seconds elapsed (nil when none is running).
function Bench.Progress()
	if run and run.mode == "measure" then
		return run.seconds, run.t
	end
	return nil
end

-- arg: seconds (text or number; 20 without it). onDone(entry): called when it ends, with
-- the result, or with nil when it was too short or was cancelled. hz: refresh rate to judge
-- the result against when it is not the saved one yet (the first setup). Returns true when
-- it started.
function Bench.Measure(arg, onDone, hz)
	if ns.Lab and ns.Lab.IsRunning() then
		ns.Print(L.LAB_IS_MEASURING)
		return false
	end
	if run then
		ns.Print(L.BENCH_ALREADY)
		return false
	end
	local seconds = DEFAULT_SECONDS
	if arg ~= nil and arg ~= "" then
		seconds = tonumber(arg)
		if not seconds then
			ns.Print(L.MEASURE_USAGE)
			return false
		end
	end
	seconds = math.max(MIN_SECONDS, math.min(MAX_SECONDS, math.floor(seconds + 0.5)))
	ns.Print(L.MEASURE_START:format(seconds))
	Start({ mode = "measure", seconds = seconds, onDone = onDone, hz = tonumber(hz),
		steps = { { kind = "measure", seconds = seconds } } })
	return true
end

function Bench.Compare()
	if ns.Lab and ns.Lab.IsRunning() then
		ns.Print(L.LAB_IS_MEASURING)
		return
	end
	if run then
		ns.Print(L.BENCH_ALREADY)
		return
	end
	if ns.InCombat() then
		ns.Print(L.COMPARE_IN_COMBAT)
		return
	end
	-- First the default profile, then the others and at the end the first one again: when
	-- the first and the last run disagree, the computer heated up or the scene changed.
	local P, db = ns.Profiles, ns.db
	local first = db and P.IsBase(db.base) and db.base or (db and P.IsBase(db.active) and db.active) or "balanced"
	local order = { first }
	for _, id in ipairs(P.ORDER) do
		if id ~= first then
			order[#order + 1] = id
		end
	end
	local steps = {}
	local function AddProfile(id, again)
		steps[#steps + 1] = { kind = "apply", profile = id }
		steps[#steps + 1] = { kind = "warmup", seconds = COMPARE_WARMUP, profile = id }
		steps[#steps + 1] = { kind = "measure", seconds = COMPARE_MEASURE, profile = id, again = again }
	end
	for _, id in ipairs(order) do
		AddProfile(id, false)
	end
	AddProfile(first, true)
	local total = (#order + 1) * (COMPARE_WARMUP + COMPARE_MEASURE)
	ns.Print(L.COMPARE_START:format(#order, P.Name(first), total))
	ns.Detail(L.COMPARE_START_DETAIL)
	Start({ mode = "compare", steps = steps, snapshot = P.Snapshot() })
end

local REASON_KEYS = {
	combat = "STOP_COMBAT",
	loading = "STOP_LOADING",
	restore = "STOP_RESTORE",
	error = "STOP_ERROR",
	user = "STOP_USER",
	setup = "STOP_SETUP",
}

function Bench.ReasonText(reason)
	local key = REASON_KEYS[reason]
	return key and L[key] or tostring(reason)
end

function Bench.Stop(reason)
	if not run and ns.Lab and ns.Lab.IsRunning() then
		return ns.Lab.Stop(reason)
	end
	if not run then
		if reason == "user" then
			ns.Print(L.BENCH_NOT_RUNNING)
		end
		return
	end
	local stopped = run
	run = nil
	driver:SetScript("OnUpdate", nil)
	ns.Print(L.BENCH_CANCELLED:format(Bench.ReasonText(reason)))
	if stopped.mode == "compare" then
		RestoreSnapshot(stopped.snapshot)
		ns.Detail(ns.InCombat() and L.BENCH_RESTORE_LATER or L.BENCH_RESTORED)
	end
	if stopped.onDone then
		stopped.onDone(nil)
	end
	Refresh()
	if ns.Auto and ns.Auto.Schedule then
		ns.Auto.Schedule(2)
	end
end

function Bench.PrintHistory()
	local list = ns.db and ns.db.history or {}
	if #list == 0 then
		ns.Print(L.HISTORY_EMPTY)
		return
	end
	ns.Print(L.HISTORY_HEADER)
	for _, entry in ipairs(list) do
		local when = (date and entry.t and entry.t > 0) and date(L.DATE_SHORT, entry.t) or "?"
		ns.Detail(L.HISTORY_ROW:format(when, ns.Profiles.Name(entry.profile), Percent(entry.scale),
			tostring(entry.zone or "?"), tonumber(entry.fps) or 0, tonumber(entry.low) or 0, tonumber(entry.stutter) or 0))
	end
end

ns.Listen("PLAYER_REGEN_DISABLED", function()
	if run and run.mode == "compare" then
		Bench.Stop("combat")
	end
end)
ns.Listen("PLAYER_LEAVING_WORLD", function()
	if run then
		Bench.Stop("loading")
	end
end)
ns.Listen("LOADING_SCREEN_ENABLED", function()
	if run then
		Bench.Stop("loading")
	end
end)

---------------------------------------------------------------------------
-- Addon memory (/ef memory). Read only: how much Lua memory each addon uses, to see which
-- one weighs most on a computer with little memory. Saved in db.memory (the first 30).
---------------------------------------------------------------------------

local MEMORY_SHOWN, MEMORY_SAVED = 10, 30

-- Game functions, checked when used (nil when missing). C_AddOns first; the old globals as
-- a fallback. Memory is a global (GetAddOnMemoryUsage).
local function MemoryAPI()
	local C = type(C_AddOns) == "table" and C_AddOns or {}
	local function Pick(primary, fallback)
		if type(primary) == "function" then
			return primary
		end
		if type(fallback) == "function" then
			return fallback
		end
		return nil
	end
	return {
		count = Pick(C.GetNumAddOns, _G.GetNumAddOns),
		info = Pick(C.GetAddOnInfo, _G.GetAddOnInfo),
		memory = Pick(_G.GetAddOnMemoryUsage, C.GetAddOnMemoryUsage),
		update = Pick(_G.UpdateAddOnMemoryUsage, C.UpdateAddOnMemoryUsage),
	}
end

local function MB(kb)
	return (tonumber(kb) or 0) / 1024
end

function Bench.Memory()
	if ns.InCombat() then
		ns.Print(L.MEMORY_IN_COMBAT)
		return
	end
	local api = MemoryAPI()
	if not (api.count and api.memory and api.update) then
		ns.Print(L.MEMORY_UNAVAILABLE)
		return
	end
	if not pcall(api.update) then
		ns.Print(L.MEMORY_UPDATE_FAILED)
		return
	end
	local okCount, count = pcall(api.count)
	count = okCount and tonumber(count) or 0
	local list, total = {}, 0
	for index = 1, count do
		local name
		if api.info then
			local okInfo, value = pcall(api.info, index)
			if okInfo and type(value) == "string" and value ~= "" then
				name = value
			end
		end
		local okMemory, kb = pcall(api.memory, name or index)
		kb = okMemory and tonumber(kb) or nil
		if not kb and name then
			okMemory, kb = pcall(api.memory, index)
			kb = okMemory and tonumber(kb) or nil
		end
		if kb and kb > 0 then
			total = total + kb
			list[#list + 1] = { name = name or ("#" .. index), kb = kb }
		end
	end
	table.sort(list, function(a, b)
		if a.kb ~= b.kb then
			return a.kb > b.kb
		end
		return a.name < b.name
	end)
	local okLua, lua = pcall(collectgarbage, "count")
	lua = okLua and tonumber(lua) or 0
	local zone = Zone()

	ns.Print(L.MEMORY_HEADER:format(zone, MB(total), #list, MB(lua)))
	for index = 1, math.min(MEMORY_SHOWN, #list) do
		ns.Detail(L.MEMORY_ROW:format(index, list[index].name, MB(list[index].kb)))
	end
	if #list == 0 then
		ns.Detail(L.MEMORY_NONE)
	end
	ns.Detail(L.MEMORY_SAVED_NOTE)

	local db = ns.db
	if db then
		local top = {}
		for index = 1, math.min(MEMORY_SAVED, #list) do
			top[index] = { name = list[index].name, kb = math.floor(list[index].kb * 10 + 0.5) / 10 }
		end
		db.memory = {
			t = time and time() or 0,
			date = date and date(L.DATE_LONG) or nil,
			zone = zone,
			total = math.floor(total * 10 + 0.5) / 10,
			lua = math.floor(lua * 10 + 0.5) / 10,
			n = #list,
			top = top,
		}
	end
	return list
end

---------------------------------------------------------------------------
-- FPS counter (movable; position saved)
---------------------------------------------------------------------------

local overlay

local function SavePosition(frame)
	local db = ns.db
	if not db then
		return
	end
	local point, _, relativePoint, x, y = frame:GetPoint(1)
	if point then
		db.overlay.point, db.overlay.relativePoint, db.overlay.x, db.overlay.y = point, relativePoint, x, y
	end
end

local function CreateOverlay()
	local template = BackdropTemplateMixin and "BackdropTemplate" or nil
	local frame = CreateFrame("Frame", nil, UIParent, template)
	frame:SetSize(140, 22)
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePosition(self)
	end)

	local background = frame:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0, 0, 0, 0.55)

	frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.text:SetPoint("CENTER")
	frame.text:SetText("-- fps")

	local db = ns.db
	local saved = db and db.overlay
	frame:ClearAllPoints()
	if saved and saved.point then
		frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, tonumber(saved.x) or 0, tonumber(saved.y) or 0)
	else
		frame:SetPoint("TOP", UIParent, "TOP", 0, -40)
	end

	-- The text changes twice a second at most.
	local accumulated, frames = 0, 0
	frame:SetScript("OnUpdate", function(self, elapsed)
		accumulated = accumulated + (tonumber(elapsed) or 0)
		frames = frames + 1
		if accumulated >= 0.5 then
			self.text:SetText(("%.0f fps  /  %.1f ms"):format(frames / accumulated, accumulated / frames * 1000))
			accumulated, frames = 0, 0
		end
	end)
	frame:Hide()
	return frame
end

function Bench.SetOverlay(shown)
	local db = ns.db
	if not db then
		return
	end
	db.overlay.shown = shown and true or false
	if shown then
		overlay = overlay or CreateOverlay()
		overlay:Show()
	elseif overlay then
		overlay:Hide()
	end
	Refresh()
end

function Bench.ToggleOverlay()
	local db = ns.db
	if not db then
		return
	end
	Bench.SetOverlay(not db.overlay.shown)
	ns.Print(db.overlay.shown and L.OVERLAY_SHOWN or L.OVERLAY_HIDDEN)
end

function Bench.OverlayShown()
	return ns.db ~= nil and ns.db.overlay.shown == true
end

ns.Listen("PLAYER_LOGIN", function()
	if Bench.OverlayShown() then
		Bench.SetOverlay(true)
	end
end)
