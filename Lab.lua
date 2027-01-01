local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar

local Lab = {}
ns.Lab = Lab

local WARMUP, MEASURE = 2, 6
local MOVE_LIMIT = 20
local SKIP_FRAMES = 2
local PHASES = { "A", "B", "A" }
local PHASE_KEYS = { "LAB_PHASE_CURRENT", "LAB_PHASE_CHEAP", "LAB_PHASE_AGAIN" }
Lab.WARMUP, Lab.MEASURE, Lab.MOVE_LIMIT = WARMUP, MEASURE, MOVE_LIMIT

local VOLUME_FOG_CANDIDATE = {
	cvar = "volumeFog", labelKey = "LAB_VOLUME_FOG", visualKey = "LAB_VOLUME_FOG_VISUAL", b = 0, mild = true,
}

local CANDIDATES = {
	{ cvar = "ResampleSharpness", labelKey = "LAB_SHARPEN_PASS", visualKey = "LAB_SHARPEN_PASS_VISUAL", b = -1,
		resample = true, mild = true },
	{ cvar = "ResampleQuality", labelKey = "LAB_FSR", visualKey = "LAB_FSR_VISUAL", b = 1, resample = true },
	{ cvar = "shadowSoft", labelKey = "LAB_SOFT_SHADOWS", visualKey = "LAB_SOFT_SHADOWS_VISUAL", b = 0, mild = true },
	{ cvar = "shadowBlendCascades", labelKey = "LAB_SHADOW_BLEND", visualKey = "LAB_SHADOW_BLEND_VISUAL", b = 0,
		mild = true },
	{ cvar = "shadowMode", labelKey = "LAB_SHADOW_MODE", visualKey = "LAB_SHADOW_MODE_VISUAL", b = 0 },
	{ cvar = "textureFilteringMode", labelKey = "LAB_TEXTURE_FILTERING", visualKey = "LAB_TEXTURE_FILTERING_VISUAL", b = 2 },
	{ cvar = "ffxAntiAliasingMode", labelKey = "LAB_ANTIALIASING", visualKey = "LAB_ANTIALIASING_VISUAL", b = 1 },
	{ cvar = "bloomEnable", labelKey = "LAB_BLOOM", visualKey = "LAB_BLOOM_VISUAL", b = 0 },
	VOLUME_FOG_CANDIDATE,
	{ cvar = "maxLightDist", labelKey = "LAB_LIGHT_DISTANCE", visualKey = "LAB_LIGHT_DISTANCE_VISUAL", mild = true,
		b = function(current)
			return math.max(512, math.floor(current / 2))
		end },
	{ cvar = "reflectionMode", labelKey = "LAB_REFLECTIONS", visualKey = "LAB_REFLECTIONS_VISUAL", b = 0, mild = true },
}
Lab.CANDIDATES = CANDIDATES

local byName, byLower = {}, {}
Lab.ORDER = {}
for index, def in ipairs(CANDIDATES) do
	byName[def.cvar] = def
	byLower[def.cvar:lower()] = def
	Lab.ORDER[def.cvar] = index
end

function Lab.IsCandidate(name)
	return type(name) == "string" and byLower[name:lower()] ~= nil
end

function Lab.Label(name)
	local def = byName[name] or (type(name) == "string" and byLower[name:lower()])
	return def and L[def.labelKey] or tostring(name)
end

function Lab.Visual(name)
	local def = byName[name]
	return def and L[def.visualKey] or ""
end

function Lab.SkipReason(entry)
	if type(entry) ~= "table" then
		return "?"
	end
	if entry.reasonKey then
		if entry.reasonArg ~= nil then
			return L[entry.reasonKey]:format(tostring(entry.reasonArg))
		end
		return L[entry.reasonKey]
	end
	return tostring(entry.reason or "?")
end

local driver = CreateFrame("Frame")
local run = nil

local function Refresh()
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
end

function Lab.IsRunning()
	return run ~= nil
end

function Lab.SavedValues()
	return run and run.capture and run.capture.cvars or nil
end

local REFERENCE_MS = 40
local WORTH_MS = 1.0

function Lab.Worth(base)
	base = tonumber(base)
	if not base or base <= 0 then
		return WORTH_MS
	end
	return WORTH_MS * math.min(1, base / REFERENCE_MS)
end

function Lab.Evaluate(a1, b, a2, mild)
	if not a1 or not b or not a2 then
		return nil, nil, false
	end
	local base = (a1 + a2) / 2
	local saving = base - b
	local noise = math.abs(a1 - a2)
	local auto = (mild and saving > 0 and saving >= math.max(Lab.Worth(base), 2 * noise)) and true or false
	return saving, noise, auto
end

function Lab.Reliable(saving, noise)
	saving, noise = tonumber(saving), tonumber(noise) or 0
	return saving ~= nil and saving >= 2 * noise and saving > 0
end

function Lab.FpsGain(baseMs, saving)
	baseMs, saving = tonumber(baseMs), tonumber(saving)
	if not baseMs or not saving or baseMs <= 0 or baseMs - saving <= 0 then
		return nil
	end
	return 1000 / (baseMs - saving) - 1000 / baseMs
end

local function Unavailable(def)
	if Cvar.Forbidden(def.cvar) then
		return "LAB_SKIP_PROTECTED"
	end
	if not Cvar.Has(def.cvar) then
		return "LAB_SKIP_MISSING"
	end
	if Cvar.Locked(def.cvar) then
		return "LAB_SKIP_READONLY"
	end
	return nil
end

function Lab.Plan()
	local list, skipped = {}, {}
	local scale = tonumber(Cvar.Read("RenderScale")) or 1
	local fullScale = scale >= 0.999
	for _, def in ipairs(CANDIDATES) do
		local reason, current, cheap
		if Cvar.Forbidden(def.cvar) then
			reason = "LAB_SKIP_PROTECTED"
		elseif ns.db and type(ns.db.overrides) == "table" and ns.db.overrides[def.cvar] ~= nil then
			reason = "LAB_SKIP_ALREADY"
		elseif def.cvar == "shadowMode" and ns.db and ns.Profiles.SunShadowMode(ns.db.active) ~= nil then
			reason = "LAB_SKIP_LOWSUN"
		else
			reason = Unavailable(def)
			if not reason then
				if def.resample and fullScale then
					reason = "LAB_SKIP_FULL_SCALE"
				else
					current = tonumber(Cvar.Read(def.cvar))
					if not current then
						reason = "LAB_SKIP_UNKNOWN"
					else
						cheap = type(def.b) == "function" and def.b(current) or def.b
						if current <= cheap then
							reason = "LAB_SKIP_CHEAP"
						end
					end
				end
			end
		end
		if reason then
			skipped[#skipped + 1] = { cvar = def.cvar, reasonKey = reason }
		else
			list[#list + 1] = { def = def, a = current, b = cheap, medians = {} }
		end
	end
	return list, skipped
end

function Lab.EstimateSeconds(count)
	return count * #PHASES * (WARMUP + MEASURE)
end

local function RestoreCapture(finished)
	ns.WhenSafe("lab", function()
		ns.Guard(function()
			ns.Profiles.WriteValues(finished.capture.cvars, L.ACTION_LAB_RESTORE)
			local changes = {}
			for _, item in ipairs(finished.list) do
				changes[#changes + 1] = { item.def.cvar, finished.originals[item.def.cvar] }
			end
			ns.ApplyChanges(changes, nil, L.ACTION_LAB_RESTORE)
			Refresh()
		end)
	end)
end

local function ResetPhase()
	run.stage, run.t, run.frames, run.skip = "warmup", 0, {}, SKIP_FRAMES
end

local function EnterPhase()
	local item = run.list[run.index]
	local value = PHASES[run.phase] == "B" and item.b or item.a
	local outcome = Cvar.Write(item.def.cvar, value)
	local failed = outcome ~= "written" and outcome ~= "kept" and outcome ~= "clamped"
	if not failed and outcome == "clamped" then
		local actual = tonumber(Cvar.Read(item.def.cvar))
		if PHASES[run.phase] == "B" and actual and actual < item.a then
			item.b = actual
		elseif PHASES[run.phase] == "B" or not actual or actual ~= item.a then
			failed = true
		end
	end
	if failed then
		Cvar.Write(item.def.cvar, item.a)
		item.failed = { reasonKey = "LAB_SKIP_REFUSED", reasonArg = Cvar.Text(value) }
		run.phase = #PHASES + 1
		return false
	end
	if run.phase == 1 then
		ns.Print(L.LAB_TESTING:format(run.index, #run.list, L[item.def.labelKey]))
	end
	run.resets = 0
	ResetPhase()
	Refresh()
	return true
end

local function Results(finished)
	local results = {}
	local total, count = 0, 0
	for _, item in ipairs(finished.list) do
		if item.saving then
			local base = (item.medians[1] + item.medians[3]) / 2
			total, count = total + base, count + 1
			results[#results + 1] = {
				cvar = item.def.cvar, a = item.a, b = item.b,
				a1 = item.medians[1], bms = item.medians[2], a2 = item.medians[3],
				base = base, saving = item.saving, noise = item.noise,
				auto = item.auto and true or false, use = item.auto and true or false,
			}
		end
	end
	table.sort(results, function(x, y)
		return x.saving > y.saving
	end)
	local skipped = {}
	for _, entry in ipairs(finished.skipped) do
		skipped[#skipped + 1] = entry
	end
	for _, item in ipairs(finished.list) do
		if item.failed then
			skipped[#skipped + 1] = { cvar = item.def.cvar, reasonKey = item.failed.reasonKey, reasonArg = item.failed.reasonArg }
		end
	end
	return results, skipped, count > 0 and total / count or nil
end

function Lab.ResultLine(row)
	local gain = Lab.FpsGain(row.base, row.saving)
	local note = ""
	if row.auto then
		note = L.LAB_NOTE_RECOMMENDED
	elseif not Lab.Reliable(row.saving, row.noise) then
		note = L.LAB_NOTE_UNRELIABLE
	end
	return L.LAB_RESULT_LINE:format(Lab.Label(row.cvar), Cvar.Text(row.a), Cvar.Text(row.b), row.saving,
		gain and ((" (~%+.1f fps)"):format(gain)) or "", row.noise, note)
end

function Lab.AtRefresh(baseMs)
	baseMs = tonumber(baseMs)
	if not baseMs or baseMs <= 0 or not (ns.Bench and ns.Bench.Ceiling) then
		return nil
	end
	local kind, value = ns.Bench.Ceiling(1000 / baseMs)
	return kind == "refresh" and value or nil
end

local function MergeRepeat(finished)
	local db = ns.db
	local item = finished.list[1]
	if not (db and db.lab and item and item.saving) then
		ns.Print(L.LAB_REPEAT_FAILED:format(item and item.failed and Lab.SkipReason(item.failed) or L.LAB_NO_MEASURES))
		return
	end
	for _, row in ipairs(db.lab.results) do
		if row.cvar == item.def.cvar then
			local userChoice = (row.use and true or false) ~= (row.auto and true or false)
			row.a1, row.bms, row.a2 = item.medians[1], item.medians[2], item.medians[3]
			row.base = (item.medians[1] + item.medians[3]) / 2
			row.saving, row.noise, row.auto = item.saving, item.noise, item.auto and true or false
			row.repeated = time and time() or 0
			if not userChoice then
				row.use = row.auto
			end
			ns.Print(L.LAB_REPEATED:format(Lab.ResultLine(row)))
		end
	end
	table.sort(db.lab.results, function(x, y)
		return x.saving > y.saving
	end)
end

local function Report(finished, reason)
	local db = ns.db
	local results, skipped, baseMs = Results(finished)
	local refresh = Lab.AtRefresh(baseMs)
	if #results > 0 and db then
		db.lab = {
			t = time and time() or 0, zone = finished.zone, profile = finished.profile, scale = finished.scale,
			baseMs = baseMs, results = results, skipped = skipped, partial = reason, atRefresh = refresh,
		}
	end
	if #results == 0 then
		return
	end
	ns.Print(L.LAB_REPORT_HEADER:format(reason and L.LAB_PARTIAL or "", finished.zone, ns.Profiles.Name(finished.profile),
		math.floor((tonumber(finished.scale) or 1) * 100 + 0.5), baseMs or 0))
	for _, row in ipairs(results) do
		ns.Detail(Lab.ResultLine(row))
	end
	if refresh then
		ns.Detail(L.LAB_AT_REFRESH:format(refresh))
	end
	ns.Detail(L.LAB_CHOOSE_IN_PANEL)
end

local function Finish()
	local finished = run
	run = nil
	driver:SetScript("OnUpdate", nil)
	if not finished then
		return
	end
	RestoreCapture(finished)
	if finished.repeatCvar then
		MergeRepeat(finished)
	else
		Report(finished, nil)
	end
	ns.Detail(L.BENCH_RESTORED)
	Refresh()
	if ns.Auto and ns.Auto.Schedule then
		ns.Auto.Schedule(1)
	end
end

local REASON_KEYS = {
	combat = "STOP_COMBAT",
	loading = "STOP_LOADING",
	moving = "LAB_STOP_MOVING",
	restore = "STOP_RESTORE",
	error = "STOP_ERROR",
	user = "STOP_USER",
	setup = "STOP_SETUP",
}

function Lab.Stop(reason)
	if not run then
		if reason == "user" then
			ns.Print(L.LAB_NOT_RUNNING)
		end
		return
	end
	local stopped = run
	run = nil
	driver:SetScript("OnUpdate", nil)
	ns.Print(L.LAB_CANCELLED:format(REASON_KEYS[reason] and L[REASON_KEYS[reason]] or tostring(reason)))
	RestoreCapture(stopped)
	ns.Detail(ns.InCombat() and L.BENCH_RESTORE_LATER or L.BENCH_RESTORED)
	if not stopped.repeatCvar then
		Report(stopped, reason or "cancelled")
	end
	Refresh()
	if ns.Auto and ns.Auto.Schedule then
		ns.Auto.Schedule(2)
	end
end

local function PlayerSpeed()
	if not GetUnitSpeed then
		return 0
	end
	local ok, speed = pcall(GetUnitSpeed, "player")
	return ok and tonumber(speed) or 0
end

local function Continue()
	while run.index <= #run.list do
		local item = run.list[run.index]
		if run.phase > #PHASES then
			if not item.failed then
				item.saving, item.noise, item.auto = Lab.Evaluate(item.medians[1], item.medians[2], item.medians[3], item.def.mild)
			end
			run.index, run.phase = run.index + 1, 1
		elseif EnterPhase() then
			return
		end
	end
	Finish()
end

local function Step(elapsed)
	elapsed = tonumber(elapsed) or 0
	if PlayerSpeed() > 0 then
		if not run.paused then
			run.paused = true
			ns.Print(L.LAB_PAUSED_MOVING:format(MOVE_LIMIT))
			Refresh()
		end
		run.moving = run.moving + elapsed
		if run.moving > MOVE_LIMIT then
			Lab.Stop("moving")
		end
		return
	end
	if run.paused then
		run.paused, run.moving = false, 0
		ns.Print(L.LAB_RESUMED)
		ResetPhase()
		Refresh()
		return
	end
	run.t = run.t + elapsed
	run.tick = (run.tick or 0) + elapsed
	if run.tick >= 1 then
		run.tick = 0
		Refresh()
	end
	if run.stage == "warmup" then
		if run.t >= WARMUP then
			local item = run.list[run.index]
			local want = PHASES[run.phase] == "B" and item.b or item.a
			local now = Cvar.Read(item.def.cvar)
			if not Cvar.Equal(now, Cvar.Text(want)) then
				run.resets = (run.resets or 0) + 1
				ns.LogDrift(item.def.cvar, Cvar.Text(want), now, L.LAB_TITLE)
				if run.resets > 2 then
					item.failed = { reasonKey = "LAB_SKIP_SELF_CHANGING" }
					Cvar.Write(item.def.cvar, item.a)
					run.phase = #PHASES + 1
					return Continue()
				end
				Cvar.Write(item.def.cvar, want)
				ResetPhase()
				return
			end
			run.stage, run.t, run.frames, run.skip = "measure", 0, {}, SKIP_FRAMES
		end
		return
	end
	if run.skip > 0 then
		run.skip = run.skip - 1
	elseif elapsed > 0 then
		run.frames[#run.frames + 1] = elapsed
	end
	if run.t < MEASURE then
		return
	end
	local item = run.list[run.index]
	local stats = ns.Bench.Stats(run.frames)
	item.medians[run.phase] = stats and stats.median or nil
	run.phase = run.phase + 1
	return Continue()
end

local function OnUpdate(_, elapsed)
	if not run then
		driver:SetScript("OnUpdate", nil)
		return
	end
	local ok, err = pcall(Step, elapsed)
	if not ok then
		ns.Print(L.LAB_ERROR:format(tostring(err)))
		Lab.Stop("error")
	end
end

local function RepeatPlan(cvar)
	local lab = ns.db and ns.db.lab
	local row
	for _, entry in ipairs(lab and lab.results or {}) do
		if entry.cvar == cvar then
			row = entry
		end
	end
	local def = row and byName[row.cvar]
	if not def then
		return nil, "LAB_SKIP_NO_RESULT"
	end
	local reason = Unavailable(def)
	if reason then
		return nil, reason
	end
	if def.resample and (tonumber(Cvar.Read("RenderScale")) or 1) >= 0.999 then
		return nil, "LAB_SKIP_FULL_SCALE"
	end
	local a, b = tonumber(row.a), tonumber(row.b)
	if not a or not b then
		return nil, "LAB_SKIP_UNKNOWN_VALUES"
	end
	return { { def = def, a = a, b = b, medians = {} } }
end

function Lab.Start(repeatCvar)
	local db = ns.db
	if not db then
		return
	end
	if run then
		ns.Print(L.LAB_ALREADY)
		return
	end
	if ns.Bench and ns.Bench.IsRunning() then
		ns.Print(L.BENCH_BUSY)
		return
	end
	if ns.InCombat() then
		ns.Print(L.LAB_IN_COMBAT)
		return
	end
	local list, skipped
	if repeatCvar then
		local reason
		list, reason = RepeatPlan(repeatCvar)
		if not list then
			ns.Print(L.LAB_CANNOT_REPEAT:format(Lab.Label(repeatCvar), L[reason]))
			return
		end
		skipped = {}
	else
		list, skipped = Lab.Plan()
	end
	if #list == 0 then
		ns.Print(L.LAB_NOTHING)
		return
	end
	ns.CancelReassert()
	local capture = ns.State.Capture(L.LAB_TITLE)
	local originals = {}
	for _, item in ipairs(list) do
		originals[item.def.cvar] = tostring(Cvar.Read(item.def.cvar))
	end
	run = {
		list = list, skipped = skipped, capture = capture, originals = originals,
		index = 1, phase = 1, moving = 0, paused = false, repeatCvar = repeatCvar,
		zone = ns.Bench.Zone(), profile = db.active, scale = tonumber(Cvar.Read("RenderScale")) or 1,
	}
	if repeatCvar then
		ns.Print(L.LAB_REPEAT_START:format(L[list[1].def.labelKey], Lab.EstimateSeconds(1)))
	else
		ns.Print(L.LAB_START:format(#list, Lab.EstimateSeconds(#list)))
	end
	ns.Detail(L.LAB_START_DETAIL)
	if #skipped > 0 then
		local parts = {}
		for _, entry in ipairs(skipped) do
			parts[#parts + 1] = ("%s (%s)"):format(Lab.Label(entry.cvar), Lab.SkipReason(entry))
		end
		ns.Detail(L.LAB_SKIPPED_LIST:format(table.concat(parts, ", ")))
	end
	Cvar.Write("useMaxFPS", 0)
	Cvar.Write("DynamicRenderScale", 0)
	while run.index <= #run.list do
		if EnterPhase() then
			break
		end
		run.index, run.phase = run.index + 1, 1
	end
	if run.index > #run.list then
		Finish()
		return
	end
	driver:SetScript("OnUpdate", OnUpdate)
	Refresh()
end

function Lab.Repeat(cvar)
	return Lab.Start(cvar)
end

function Lab.Repeating()
	return run and run.repeatCvar or nil
end

function Lab.Progress()
	if not run then
		return nil
	end
	local item = run.list[run.index]
	if not item then
		return nil
	end
	if run.paused then
		return L.LAB_PROGRESS_PAUSED:format(math.floor(run.moving), MOVE_LIMIT)
	end
	local detail
	if run.stage == "warmup" then
		detail = L.LAB_PROGRESS_WARMUP
	else
		detail = L.LAB_PROGRESS_MEASURING:format(math.min(MEASURE, math.floor(run.t)), MEASURE)
	end
	return L.LAB_PROGRESS:format(run.index, #run.list, L[item.def.labelKey],
		PHASE_KEYS[run.phase] and L[PHASE_KEYS[run.phase]] or "?", run.phase, #PHASES, detail)
end

function Lab.SetUse(cvar, use)
	local lab = ns.db and ns.db.lab
	if not lab then
		return
	end
	for _, row in ipairs(lab.results) do
		if row.cvar == cvar then
			row.use = use and true or false
		end
	end
	Refresh()
end

function Lab.ApplySelected()
	local lab = ns.db and ns.db.lab
	if not lab or #lab.results == 0 then
		ns.Print(L.LAB_NO_RESULTS)
		return
	end
	local selected, managed = {}, {}
	for _, row in ipairs(lab.results) do
		managed[#managed + 1] = row.cvar
		if row.use then
			selected[row.cvar] = row.b
		end
	end
	return ns.Profiles.SetOverrides(selected, managed)
end

ns.Listen("PLAYER_REGEN_DISABLED", function()
	if run then
		Lab.Stop("combat")
	end
end)
ns.Listen("PLAYER_LEAVING_WORLD", function()
	if run then
		Lab.Stop("loading")
	end
end)
ns.Listen("LOADING_SCREEN_ENABLED", function()
	if run then
		Lab.Stop("loading")
	end
end)
