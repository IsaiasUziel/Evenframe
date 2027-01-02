local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar

local P = {}
ns.Profiles = P

local AA_FXAA_HIGH = 2
local FSR = 3
P.AA_DEFAULT, P.RESAMPLE_DEFAULT = AA_FXAA_HIGH, FSR
local SHARPNESS_DEFAULT, SHARPNESS_MIN, SHARPNESS_MAX = 0.4, 0, 2
P.SHARPNESS_DEFAULT, P.SHARPNESS_MIN, P.SHARPNESS_MAX = SHARPNESS_DEFAULT, SHARPNESS_MIN, SHARPNESS_MAX
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.75, 1.0, 0.05
local DYNAMIC_MIN = 0.8
local SHADOW_QUALITY_WITHOUT_WORLD_SHADOWS = 1

local HZ_DEFAULT, HZ_MIN, HZ_MAX = 60, 48, 360
P.HZ_DEFAULT, P.HZ_MIN, P.HZ_MAX = HZ_DEFAULT, HZ_MIN, HZ_MAX
P.HZ_CHOICES = { 60, 75, 120, 144, 165, 240, 360 }

P.ORDER = { "sharp", "balanced", "performance", "city" }
P.BASES = { "sharp", "balanced", "performance" }
P.FIRST_PROFILE = "balanced"

P.DEF = {
	sharp = {
		nameKey = "PROFILE_SHARP", descKey = "PROFILE_SHARP_DESC", tipKey = "PROFILE_SHARP_TIP",
		fixedScale = 1.0,
	},
	balanced = {
		nameKey = "PROFILE_BALANCED", descKey = "PROFILE_BALANCED_DESC", tipKey = "PROFILE_BALANCED_TIP",
		targetMP = 4.0,
	},
	performance = {
		nameKey = "PROFILE_PERFORMANCE", descKey = "PROFILE_PERFORMANCE_DESC", tipKey = "PROFILE_PERFORMANCE_TIP",
		targetMP = 2.8, relief = true,
	},
	city = {
		nameKey = "PROFILE_CITY", descKey = "PROFILE_CITY_DESC", tipKey = "PROFILE_CITY_TIP",
		targetMP = 3.6, crowd = true,
	},
}

function P.IsBase(id)
	for _, base in ipairs(P.BASES) do
		if base == id then
			return true
		end
	end
	return false
end

function P.IsProfile(id)
	return type(id) == "string" and P.DEF[id] ~= nil
end
ns.IsProfile = P.IsProfile

function P.Name(id)
	local def = id and P.DEF[id]
	return def and L[def.nameKey] or L.PROFILE_NONE
end

local ALIASES = {
	sharp = "sharp", s = "sharp",
	balanced = "balanced", b = "balanced", bal = "balanced",
	performance = "performance", p = "performance", perf = "performance",
	city = "city", c = "city",
}
function P.FromInput(text)
	local word = ns.Plain(text)
	return ALIASES[word] or ns.Alias("profiles", word)
end

local TIER = {
	light = {
		nameKey = "TIER_LIGHT", descKey = "TIER_LIGHT_DESC",
		textures = 2, shadows = 0, flatShadows = true, ssao = 0, depth = 0, compute = 1,
		filtering = 4, backgroundFps = 15, characterTexture = 1,
		megapixelScale = true, raidAlways = true,
		targets = { sharp = 50, balanced = 50, performance = 35, city = 35 },
		world = {
			sharp = { view = 5, environment = 5, clutter = 4, particles = 2, liquid = 2, spells = 2, glow = 1 },
			balanced = { view = 4, environment = 4, clutter = 3, particles = 1, liquid = 1, spells = 1, glow = 1 },
			performance = { view = 3, environment = 2, clutter = 1, particles = 0, liquid = 1, spells = 0, glow = 0 },
			city = { view = 2, environment = 2, clutter = 1, particles = 0, liquid = 1, spells = 0, glow = 0 },
		},
	},
	medium = {
		nameKey = "TIER_MEDIUM", descKey = "TIER_MEDIUM_DESC",
		textures = 2, shadows = 2, ssao = 1, depth = 1, compute = 1,
		filtering = 5, backgroundFps = 30,
		fit = true, fallbackTarget = 60,
		world = {
			sharp = { view = 6, environment = 6, clutter = 5, particles = 2, liquid = 2, spells = 2, glow = 1 },
			balanced = { view = 5, environment = 5, clutter = 4, particles = 2, liquid = 2, spells = 1, glow = 1 },
			performance = { view = 4, environment = 3, clutter = 2, particles = 1, liquid = 1, spells = 1, glow = 1 },
			city = { view = 3, environment = 3, clutter = 2, particles = 0, liquid = 1, spells = 1, glow = 0 },
		},
	},
	high = {
		nameKey = "TIER_HIGH", descKey = "TIER_HIGH_DESC",
		textures = 2, shadows = 3, ssao = 3, depth = 3, compute = 2,
		filtering = 5, backgroundFps = 30,
		fit = true, fallbackTarget = 120,
		world = {
			sharp = { view = 7, environment = 7, clutter = 6, particles = 3, liquid = 2, spells = 2, glow = 1 },
			balanced = { view = 6, environment = 6, clutter = 5, particles = 2, liquid = 2, spells = 2, glow = 1 },
			performance = { view = 5, environment = 4, clutter = 3, particles = 1, liquid = 2, spells = 1, glow = 1 },
			city = { view = 4, environment = 4, clutter = 3, particles = 1, liquid = 1, spells = 1, glow = 1 },
		},
	},
}
P.TIERS = { "light", "medium", "high" }
P.TIER_DEFAULT = "light"
P.TIER_DEF = TIER
local TARGET_MIN, CITY_SHARE = 30, 0.7

function P.IsTier(id)
	return type(id) == "string" and TIER[id] ~= nil
end

function P.Tier()
	local id = ns.db and ns.db.tier
	return P.IsTier(id) and id or P.TIER_DEFAULT
end

function P.TierName(id)
	local tier = TIER[id or P.Tier()]
	return tier and L[tier.nameKey] or "?"
end

function P.TierDescription(id)
	local tier = TIER[id or P.Tier()]
	return tier and L[tier.descKey] or ""
end

local TIER_ALIASES = {
	light = "light", l = "light", low = "light", medium = "medium", m = "medium", mid = "medium",
	high = "high", h = "high",
}
function P.TierFromInput(text)
	local word = ns.Plain(text)
	return TIER_ALIASES[word] or ns.Alias("tiers", word)
end

function P.RaidPreset()
	if TIER[P.Tier()].raidAlways then
		return true
	end
	return ns.db ~= nil and ns.db.raidPreset == true
end

function P.RaidPresetForced()
	return TIER[P.Tier()].raidAlways == true
end

function P.Sharpness()
	local value = ns.db and tonumber(ns.db.sharpness)
	if not value or value < SHARPNESS_MIN or value > SHARPNESS_MAX then
		return SHARPNESS_DEFAULT
	end
	return math.floor(value * 10 + 0.5) / 10
end

local FOG_DEFAULT = "full"
P.FOG_DEFAULT = FOG_DEFAULT
local FOG_KEYS = {
	full = { name = "FOG_FULL", what = "FOG_FULL_WHAT", undo = "UNDO_FOG_FULL" },
	minimal = { name = "FOG_MINIMAL", what = "FOG_MINIMAL_WHAT", undo = "UNDO_FOG_MINIMAL" },
	stable = { name = "FOG_STABLE", what = "FOG_STABLE_WHAT", undo = "UNDO_FOG_STABLE" },
}
local FOG_LEVEL_STABLE, FOG_LEVEL_MINIMAL = 2, 0
local FOG_LEVEL_NAMES = { world = "volumeFogLevel", raid = "RAIDVolumeFogLevel" }
P.FOG_LEVEL_STABLE = FOG_LEVEL_STABLE

function P.IsFog(value)
	return type(value) == "string" and FOG_KEYS[value] ~= nil
end

function P.FogName(value)
	return L[(FOG_KEYS[value] or FOG_KEYS[FOG_DEFAULT]).name]
end

function P.AdoptFog(delay)
	local db = ns.db
	if not db or db.fogAdopted ~= nil then
		return false
	end
	local value = Cvar.Read("graphicsComputeEffects")
	if value == nil then
		return false
	end
	db.fogAdopted = true
	if db.fog ~= nil or not Cvar.Equal(value, "0") then
		return false
	end
	db.fog = "minimal"
	local function Notice()
		ns.Print(L.FOG_ADOPTED_NOTICE)
	end
	if delay and delay > 0 then
		ns.After(delay, Notice)
	else
		Notice()
	end
	return true
end

function P.Fog()
	local db = ns.db
	if db and db.fogAdopted == nil then
		P.AdoptFog()
	end
	if db and P.IsFog(db.fog) then
		return db.fog
	end
	return FOG_DEFAULT
end

function P.ComputeEffects()
	if P.Fog() ~= "full" then
		return 0
	end
	return TIER[P.Tier()].compute
end

function P.FogLevel()
	local fog = P.Fog()
	if fog == "stable" then
		return FOG_LEVEL_STABLE
	elseif fog == "minimal" and ns.db and ns.db.fogLevelHeld then
		return FOG_LEVEL_MINIMAL
	end
	return nil
end

local SLIDERS = {
	"graphicsTextureResolution", "graphicsViewDistance", "graphicsEnvironmentDetail",
	"graphicsGroundClutter", "graphicsParticleDensity", "graphicsShadowQuality",
	"graphicsLiquidDetail", "graphicsPBRLiquidDetail", "graphicsSpellDensity",
	"graphicsComputeEffects", "graphicsSSAO", "graphicsDepthEffects", "graphicsProjectedTextures",
}

local RAID = { "RAIDsettingsEnabled" }
for _, name in ipairs(SLIDERS) do
	RAID[#RAID + 1] = "raidG" .. name:sub(2)
end

local OVERRIDES = { "shadowSoft", "RAIDshadowSoft", "ffxGlow", "ResampleAlwaysSharpen", "ResampleSharpness" }

local DISPLAY = {
	"ffxAntiAliasingMode", "textureFilteringMode", "RenderScale", "ResampleQuality",
	"DynamicRenderScaleMin", "targetFPS", "useTargetFPS", "DynamicRenderScale",
	"maxFPS", "useMaxFPS", "maxFPSBk", "useMaxFPSBk",
}

local PICTURE_NAMES = { "Brightness", "Contrast", "Gamma" }
P.PICTURE_NAMES = PICTURE_NAMES

local EXPERIMENTAL = {
	"GxCompatOptionalGpuFeatures", "GxCompatWorkSubmitOptimizations",
	"GxCompatAsyncShaderCompilation", "GxCompatCommandListMultiThreading",
}
P.EXPERIMENTAL = EXPERIMENTAL

local DERIVED = {
	"farclip", "horizonStart", "horizonClip", "terrainLodDist", "TerrainLodDiv", "wmoLodDist",
	"wmoDoodadDist", "doodadLodScale", "entityLodDist", "lodObjectCullSize", "lodObjectCullDist",
	"lodObjectMinSize", "lodObjectFadeScale", "groundEffectDensity", "groundEffectDist",
	"groundEffectFade", "shadowMode", "shadowTextureSize", "shadowNumCascades", "shadowSoft",
	"shadowBlendCascades", "entityShadowFadeScale", "sunShafts", "volumeFog", "volumeFogLevel",
	"reflectionMode", "refraction", "waterDetail", "rippleDetail", "weatherDensity",
	"particleDensity", "particleMTDensity", "particulatesEnabled", "DepthBasedOpacity",
	"clusteredShading",
	"RAIDfarclip", "RAIDhorizonStart", "RAIDhorizonClip", "RAIDterrainLodDist", "RAIDTerrainLodDiv",
	"RAIDwmoLodDist", "RAIDdoodadLodScale", "RAIDentityLodDist", "RAIDlodObjectCullSize",
	"RAIDlodObjectCullDist", "RAIDlodObjectMinSize", "RAIDlodObjectFadeScale",
	"RAIDgroundEffectDensity", "RAIDgroundEffectDist", "RAIDgroundEffectFade", "RAIDshadowMode",
	"RAIDshadowTextureSize", "RAIDshadowNumCascades", "RAIDshadowSoft", "RAIDshadowBlendCascades",
	"RAIDentityShadowFadeScale", "RAIDsunShafts", "RAIDVolumeFog", "RAIDVolumeFogLevel",
	"RAIDreflectionMode", "RAIDrefraction", "RAIDWaterDetail", "RAIDrippleDetail",
	"RAIDweatherDensity", "RAIDparticleDensity", "RAIDparticleMTDensity", "RAIDParticulatesEnabled",
	"RAIDDepthBasedOpacity", "RAIDclusteredShading",
}

local PINNED_NAMES = { "componentTextureLevel", "RAIDcomponentTextureLevel" }
local PINNED_LOWER = {}
for _, name in ipairs(PINNED_NAMES) do
	PINNED_LOWER[name:lower()] = true
end
P.PINNED_NAMES = PINNED_NAMES

local CROWD_VALUES = { animFrameSkipLOD = 1 }
local CROWD_ORDER = { "animFrameSkipLOD" }
local CROWD = { "componentTextureLevel", "RAIDcomponentTextureLevel", "animFrameSkipLOD" }
local GREY = { "ffxDeath", "ffxNether" }
P.CROWD = CROWD
P.CROWD_VALUES = CROWD_VALUES
P.GREY = GREY
P.NO_APPEND_BACKUP = {}
for _, name in ipairs(CROWD) do
	P.NO_APPEND_BACKUP[name:lower()] = true
end

local EFFECTS = { "bloomUserMult", "ffxDeath", "ffxNether", "cameraDistanceMaxZoomFactor" }
local EFFECTS_LOWER = {}
for _, name in ipairs(EFFECTS) do
	EFFECTS_LOWER[name:lower()] = true
	P.NO_APPEND_BACKUP[name:lower()] = true
end
P.EFFECT_NAMES = EFFECTS

local LAB_EXTRA = { "maxLightDist", "bloomEnable" }

function P.ManagedNames(includeExperimental)
	local names, seen = {}, {}
	local groups = { SLIDERS, RAID, DERIVED, CROWD, LAB_EXTRA, OVERRIDES, EFFECTS, DISPLAY, PICTURE_NAMES }
	if includeExperimental then
		groups[#groups + 1] = EXPERIMENTAL
	end
	for _, group in ipairs(groups) do
		for _, name in ipairs(group) do
			local key = name:lower()
			if not seen[key] then
				seen[key] = true
				names[#names + 1] = name
			end
		end
	end
	return names
end

local function Lookup(map, name)
	if type(map) ~= "table" then
		return nil
	end
	if map[name] ~= nil then
		return map[name]
	end
	local key = name:lower()
	for other, value in pairs(map) do
		if type(other) == "string" and other:lower() == key then
			return value
		end
	end
	return nil
end
P.Lookup = Lookup

function P.IsExtra(name)
	return type(name) == "string" and EFFECTS_LOWER[name:lower()] == true
end

function P.ExtraManaged(name)
	return Lookup(ns.db and ns.db.previous, name) ~= nil
end

local function Remember(names)
	local db = ns.db
	if not db then
		return
	end
	for _, name in ipairs(names) do
		if EFFECTS_LOWER[name:lower()] and Cvar.Has(name) then
			if type(db.previous) ~= "table" then
				db.previous = {}
			end
			if Lookup(db.previous, name) == nil then
				local value = Cvar.Read(name)
				if value ~= nil then
					db.previous[name] = tostring(value)
				end
			end
		end
	end
end
P.Remember = Remember

function P.RuntimeDefault(name)
	if C_CVar and type(C_CVar.GetCVarDefault) == "function" then
		local ok, value = pcall(C_CVar.GetCVarDefault, name)
		if ok and value ~= nil then
			return tostring(value)
		end
	end
	return nil
end

function P.CrowdDefault(name)
	local value = P.RuntimeDefault(name)
	if value ~= nil then
		return value
	end
	local backup = Lookup(ns.db and ns.db.backup, name)
	if backup ~= nil then
		return tostring(backup)
	end
	return nil
end

function P.PinnedTexture()
	local pinned = TIER[P.Tier()].characterTexture
	if pinned ~= nil then
		return pinned
	end
	local original = tonumber(Lookup(ns.db and ns.db.backup, "componentTextureLevel"))
		or tonumber(P.RuntimeDefault("componentTextureLevel"))
	if original and original >= 0 and original <= 2 then
		return original
	end
	return 0
end

function P.FillCrowd(values)
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	for _, name in ipairs(CROWD) do
		if Lookup(out, name) == nil and Cvar.Has(name) then
			local value = P.CrowdDefault(name)
			if value ~= nil then
				out[name] = value
			end
		end
	end
	return out
end

function P.FillBackup(values)
	local out = P.FillCrowd(values)
	local previous = ns.db and ns.db.previous
	for _, name in ipairs(EFFECTS) do
		if P.ExtraManaged(name) and Lookup(out, name) == nil and Cvar.Has(name) then
			local value = Lookup(previous, name)
			if value == nil then
				value = P.RuntimeDefault(name)
			end
			if value ~= nil then
				out[name] = tostring(value)
			end
		end
	end
	return out
end

function P.PinValues(values)
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		if type(name) ~= "string" or not PINNED_LOWER[name:lower()] then
			out[name] = value
		end
	end
	local pinned = Cvar.Text(P.PinnedTexture())
	for _, name in ipairs(PINNED_NAMES) do
		if Cvar.Has(name) then
			out[name] = pinned
		end
	end
	return out
end

function P.CaptureValues(values)
	return P.PinValues(P.FillCrowd(values))
end

function P.FogValues(values)
	local out = {}
	for name, value in pairs(type(values) == "table" and values or {}) do
		out[name] = value
	end
	local compute = Cvar.Text(P.ComputeEffects())
	if out.graphicsComputeEffects ~= nil then
		out.graphicsComputeEffects = compute
	end
	if out.raidGraphicsComputeEffects ~= nil then
		out.raidGraphicsComputeEffects = compute
	end
	local level = P.FogLevel()
	for _, name in pairs(FOG_LEVEL_NAMES) do
		if level and out[name] ~= nil then
			out[name] = Cvar.Text(level)
		end
	end
	return out
end

function P.RaidAvailable()
	return Cvar.Has("RAIDsettingsEnabled") and Cvar.Has("raidGraphicsViewDistance")
end

function P.DynamicAvailable()
	return Cvar.Has("DynamicRenderScale") and Cvar.Has("DynamicRenderScaleMin")
end

function P.InInstance()
	if IsInInstance then
		local ok, inside = pcall(IsInInstance)
		return ok and inside and true or false
	end
	return false
end

function P.SecondaryLighting()
	if C_VideoOptions and C_VideoOptions.IsSecondaryLightingSupported then
		local ok, supported = pcall(C_VideoOptions.IsSecondaryLightingSupported)
		if ok then
			return supported and true or false
		end
	end
	return nil
end

local PARTICLES_LOW_WITH_SECONDARY_LIGHTING = 0
local PARTICLES_LOW_WITHOUT_SECONDARY_LIGHTING = 1
P.PARTICLES_OFF_WITHOUT_SECONDARY_LIGHTING = 0

function P.ParticleLow()
	if P.SecondaryLighting() == true then
		return PARTICLES_LOW_WITH_SECONDARY_LIGHTING
	end
	return PARTICLES_LOW_WITHOUT_SECONDARY_LIGHTING
end

local function ReadVector(size)
	if size == nil then
		return nil
	end
	local ok, x, y = pcall(function()
		return tonumber(size.x), tonumber(size.y)
	end)
	if ok and x and y and x > 0 and y > 0 then
		return x, y
	end
	return nil
end

function P.WindowSize()
	if C_VideoOptions and C_VideoOptions.GetCurrentGameWindowSize then
		local ok, size = pcall(C_VideoOptions.GetCurrentGameWindowSize)
		if ok then
			local x, y = ReadVector(size)
			if x then
				return x, y, "GetCurrentGameWindowSize"
			end
		end
	end
	if GetPhysicalScreenSize then
		local ok, w, h = pcall(GetPhysicalScreenSize)
		w, h = tonumber(w), tonumber(h)
		if ok and w and h and w > 0 and h > 0 then
			return w, h, "GetPhysicalScreenSize"
		end
	end
	return nil
end

function P.RenderScaleLimits()
	local minScale, maxScale
	local getMin, getMax = ns.GameFunction("GetMinRenderScale"), ns.GameFunction("GetMaxRenderScale")
	if getMin then
		local ok, value = pcall(getMin)
		minScale = ok and tonumber(value) or nil
	end
	if getMax then
		local ok, value = pcall(getMax)
		maxScale = ok and tonumber(value) or nil
	end
	return minScale, maxScale
end

function P.ScaleRelief()
	local relief = ns.db and tonumber(ns.db.scaleRelief)
	if relief and relief >= 0.5 and relief < 1 then
		return relief
	end
	return nil
end

function P.Scale(id)
	local def = P.DEF[id]
	if not def then
		return 1
	end
	local scale = def.fixedScale or 1
	if not def.fixedScale and TIER[P.Tier()].megapixelScale then
		local w, h = P.WindowSize()
		if w and h and def.targetMP then
			local mp = w * h / 1000000
			scale = math.sqrt(def.targetMP / mp)
			scale = math.max(SCALE_MIN, math.min(SCALE_MAX, scale))
			scale = math.floor(scale / SCALE_STEP + 0.5) * SCALE_STEP
			if scale >= 0.95 then
				scale = 1
			end
		end
	end
	local relief = def.relief and P.ScaleRelief()
	if relief and relief < scale then
		scale = relief
	end
	local minScale, maxScale = P.RenderScaleLimits()
	if minScale and scale < minScale then
		scale = minScale
	end
	if maxScale and scale > maxScale then
		scale = maxScale
	end
	return math.floor(scale * 100 + 0.5) / 100
end

function P.Hz()
	local hz = ns.db and tonumber(ns.db.hz)
	if not hz or hz < HZ_MIN or hz > HZ_MAX then
		return HZ_DEFAULT
	end
	return hz
end

function P.CapForHz(hz, target)
	hz, target = tonumber(hz) or HZ_DEFAULT, tonumber(target) or 50
	local refreshes = math.max(1, math.floor(hz / target + 0.5))
	return math.floor(hz / refreshes)
end

function P.TargetFps(id, hz)
	local tier = TIER[P.Tier()]
	if tier.targets then
		return tier.targets[id] or 50
	end
	hz = tonumber(hz) or P.Hz()
	local target = ns.db and tonumber(ns.db.fpsTarget) or tier.fallbackTarget
	target = math.max(TARGET_MIN, math.min(hz, target))
	if id == "city" then
		target = math.max(TARGET_MIN, target * CITY_SHARE)
	end
	return target
end

function P.ComputedCap(id)
	return P.CapForHz(P.Hz(), P.TargetFps(id))
end

function P.Cap(id)
	local db = ns.db
	local custom = db and db.caps and db.caps[id]
	if type(custom) == "number" then
		return custom
	end
	return P.ComputedCap(id)
end

function P.DetectedHz()
	if Cvar.Has("gxRefresh") then
		local value = tonumber(Cvar.Read("gxRefresh"))
		if value and value > 0 then
			return value
		end
	end
	return nil
end

function P.CapsText()
	local db = ns.db
	local parts = {}
	for _, id in ipairs(P.ORDER) do
		local custom = db and db.caps and type(db.caps[id]) == "number"
		parts[#parts + 1] = ("%s %d%s"):format(P.Name(id), P.Cap(id), custom and "*" or "")
	end
	return table.concat(parts, ", ")
end

function P.CapsTextAt(hz)
	local parts = {}
	for _, id in ipairs(P.ORDER) do
		parts[#parts + 1] = ("%s %d"):format(P.Name(id), P.CapForHz(hz, P.TargetFps(id, hz)))
	end
	return table.concat(parts, ", ")
end

local function Add(list, name, value, pref, period)
	list[#list + 1] = { name, value, pref = pref or nil, period = period or nil }
end

function P.FogLevelChanges(raid)
	local level, changes = P.FogLevel(), {}
	if level and Cvar.Has(FOG_LEVEL_NAMES.world) then
		changes[#changes + 1] = { FOG_LEVEL_NAMES.world, level }
	end
	if level and raid and Cvar.Has(FOG_LEVEL_NAMES.raid) then
		changes[#changes + 1] = { FOG_LEVEL_NAMES.raid, level }
	end
	return changes
end

local function NoteFogLevel()
	if P.Fog() == "stable" then
		ns.db.fogLevelHeld = true
	elseif not P.InInstance() then
		ns.db.fogLevelHeld = nil
	end
end

function P.HoldFogLevel()
	local db = ns.db
	if not db or not db.active or P.Fog() ~= "stable" then
		return
	end
	ns.WhenSafe("fog", function()
		if db.active and P.Fog() == "stable" and not (ns.Bench and ns.Bench.IsRunning()) then
			local raid = P.RaidAvailable() and not P.InInstance() and P.RaidPreset()
			ns.ApplyChanges(P.FogLevelChanges(raid), nil, L.FOG_STABLE)
			NoteFogLevel()
		end
	end)
end

local function Fit(name, value)
	while value > 0 and not Cvar.Allowed(name, value) do
		value = value - 1
		if value == SHADOW_QUALITY_WITHOUT_WORLD_SHADOWS and name:lower():find("shadowquality", 1, true) then
			value = value - 1
		end
	end
	return value
end

function P.Build(id)
	local def = P.DEF[id]
	if not def then
		return {}, 1, 50
	end
	local db = ns.db or {}
	local tier = TIER[P.Tier()]
	local world, cityWorld = tier.world[id], tier.world.city
	local low = P.ParticleLow()
	local scale = P.Scale(id)
	local cap = P.Cap(id)
	local compute = P.ComputeEffects()
	local list = {}

	local function Control(name, value)
		Add(list, name, tier.fit and Fit(name, value) or value)
	end

	Control("graphicsTextureResolution", tier.textures)
	Control("graphicsViewDistance", world.view)
	Control("graphicsEnvironmentDetail", world.environment)
	Control("graphicsGroundClutter", world.clutter)
	Control("graphicsParticleDensity", low + world.particles)
	Control("graphicsShadowQuality", tier.shadows)
	Control("graphicsLiquidDetail", world.liquid)
	Control("graphicsPBRLiquidDetail", 0)
	Control("graphicsSpellDensity", world.spells)
	Control("graphicsComputeEffects", compute)
	Control("graphicsSSAO", tier.ssao)
	Control("graphicsDepthEffects", tier.depth)
	Control("graphicsProjectedTextures", 1)

	local raidOpen = P.RaidAvailable() and not P.InInstance()
	local raid = raidOpen and P.RaidPreset()
	if raid then
		Add(list, "RAIDsettingsEnabled", 1)
		Control("raidGraphicsTextureResolution", tier.textures)
		Control("raidGraphicsViewDistance", cityWorld.view)
		Control("raidGraphicsEnvironmentDetail", cityWorld.environment)
		Control("raidGraphicsGroundClutter", cityWorld.clutter)
		Control("raidGraphicsParticleDensity", low + cityWorld.particles)
		Control("raidGraphicsShadowQuality", tier.shadows)
		Control("raidGraphicsLiquidDetail", cityWorld.liquid)
		Control("raidGraphicsPBRLiquidDetail", 0)
		Control("raidGraphicsSpellDensity", cityWorld.spells)
		Control("raidGraphicsComputeEffects", compute)
		Control("raidGraphicsSSAO", tier.ssao)
		Control("raidGraphicsDepthEffects", tier.depth)
		Control("raidGraphicsProjectedTextures", 1)
	end
	for _, change in ipairs(P.FogLevelChanges(raid)) do
		Add(list, change[1], change[2])
	end

	local sun = P.SunShadowMode and P.SunShadowMode(id) or nil
	if sun and not tier.flatShadows then
		Add(list, "shadowMode", sun, true, true)
	end
	if tier.flatShadows then
		Add(list, "shadowMode", sun or 0, sun ~= nil, sun ~= nil)
		Add(list, "shadowSoft", 0)
		if raid then
			if Cvar.Has("RAIDshadowMode") then
				Add(list, "RAIDshadowMode", 0)
			end
			if Cvar.Has("RAIDshadowSoft") then
				Add(list, "RAIDshadowSoft", 0)
			end
		end
	end
	local pinned = P.PinnedTexture()
	if Cvar.Has("componentTextureLevel") then
		Add(list, "componentTextureLevel", pinned)
	end
	for _, name in ipairs(CROWD_ORDER) do
		local value
		if def.crowd then
			value = CROWD_VALUES[name]
		elseif Cvar.Has(name) then
			value = P.CrowdDefault(name)
		end
		if value ~= nil then
			Add(list, name, value)
		end
	end
	if raidOpen and Cvar.Has("RAIDcomponentTextureLevel") then
		Add(list, "RAIDcomponentTextureLevel", pinned)
	end
	Add(list, "ffxGlow", world.glow)
	local always = P.AlwaysSharpen()
	Add(list, "ResampleAlwaysSharpen", always and 1 or 0, always)
	Add(list, "ResampleSharpness", P.Sharpness())
	local bloom, weather, camera = P.BloomInForce(), P.Weather(), P.Camera()
	if bloom ~= nil and Cvar.Has("bloomUserMult") then
		Add(list, "bloomUserMult", bloom, true)
	end
	if weather ~= nil then
		if Cvar.Has("weatherDensity") then
			Add(list, "weatherDensity", weather, true)
		end
		if raid and Cvar.Has("RAIDweatherDensity") then
			Add(list, "RAIDweatherDensity", weather, true)
		end
	end
	if P.NoGrey() then
		for _, name in ipairs(GREY) do
			if Cvar.Has(name) then
				Add(list, name, 0, true)
			end
		end
	end
	if camera ~= nil and Cvar.Has("cameraDistanceMaxZoomFactor") then
		Add(list, "cameraDistanceMaxZoomFactor", camera, true)
	end

	local antialias, resample = P.AntiAlias(), P.Resample()
	Add(list, "ffxAntiAliasingMode", antialias, antialias ~= AA_FXAA_HIGH)
	Control("textureFilteringMode", tier.filtering)
	Add(list, "RenderScale", scale)
	local dynamicOn = db.dynamic == true and P.DynamicAvailable()
	if scale < 1 or dynamicOn then
		Add(list, "ResampleQuality", resample, resample ~= FSR)
	end
	if P.DynamicAvailable() then
		if dynamicOn then
			local minScale = math.min(DYNAMIC_MIN, scale)
			local clientMin = P.RenderScaleLimits()
			if clientMin and minScale < clientMin then
				minScale = clientMin
			end
			Add(list, "DynamicRenderScaleMin", minScale)
			Add(list, "targetFPS", cap)
			Add(list, "useTargetFPS", 1)
			Add(list, "DynamicRenderScale", 1)
		else
			Add(list, "DynamicRenderScale", 0)
			Add(list, "useTargetFPS", 0)
		end
	end
	Add(list, "maxFPS", cap)
	Add(list, "useMaxFPS", 1)
	Add(list, "maxFPSBk", tier.backgroundFps)
	Add(list, "useMaxFPSBk", 1)
	return list, scale, cap
end

local function Refresh()
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
end
P.Refresh = Refresh

local function Percent(scale)
	return math.floor((tonumber(scale) or 1) * 100 + 0.5)
end
P.Percent = Percent

local function LayerOverrides(changes, updateBase)
	local db = ns.db
	if type(db.overrides) ~= "table" or next(db.overrides) == nil then
		return
	end
	local byLower = {}
	for name in pairs(db.overrides) do
		byLower[name:lower()] = name
	end
	for _, change in ipairs(changes) do
		local name = not change.period and byLower[change[1]:lower()] or nil
		if name then
			if updateBase then
				db.overrideBase[name] = Cvar.Text(change[2])
			end
			change[2] = db.overrides[name]
		end
	end
end

function P.Apply(id, opts)
	opts = opts or {}
	if not P.DEF[id] or not ns.db then
		return
	end
	if not opts.bench and ns.Bench and ns.Bench.IsRunning() then
		ns.Print(L.BENCH_BUSY)
		return
	end
	local function Run()
		local changes, scale, cap = P.Build(id)
		for _, change in ipairs(changes) do
			if change.pref and P.IsExtra(change[1]) then
				Remember({ change[1] })
			end
		end
		LayerOverrides(changes, not opts.bench)
		local action = opts.bench and L.ACTION_COMPARE:format(P.Name(id)) or P.Name(id)
		local summary = ns.ApplyChanges(changes, nil, action)
		local layer = P.ApplyOverrides(not opts.bench, action, id)
		summary.changed = summary.changed + layer.changed
		summary.failed = summary.failed + layer.failed
		if not opts.bench then
			ns.db.active = id
			NoteFogLevel()
		end
		if not opts.quiet then
			if summary.changed == 0 then
				ns.Print(L.PROFILE_ALREADY:format(P.Name(id)))
			else
				ns.Print(L.PROFILE_APPLIED:format(P.Name(id), Percent(scale), cap, ns.Changes(summary.changed)))
			end
			if summary.failed > 0 then
				ns.Detail(L.SOME_FAILED)
			end
		end
		Refresh()
		return summary
	end
	if opts.bench then
		return Run()
	end
	return ns.WhenSafe("settings", function()
		ns.Guard(Run)
	end, L.COMBAT_APPLY:format(P.Name(id)))
end

local function PushUndo(label)
	if ns.State and ns.State.Push then
		ns.State.Push(label)
	end
end
P.PushUndo = PushUndo

local function Busy()
	if ns.Bench and ns.Bench.IsRunning() then
		ns.Print(L.BENCH_BUSY)
		return true
	end
	return false
end
P.Busy = Busy

function P.Snapshot()
	local values = {}
	for _, name in ipairs(P.ManagedNames(false)) do
		if (not P.IsExtra(name) or P.ExtraManaged(name)) and Cvar.Has(name) then
			local value = Cvar.Read(name)
			if value ~= nil then
				values[name] = tostring(value)
			end
		end
	end
	return values
end

function P.WriteValues(values, action)
	local changes = {}
	for _, name in ipairs(P.ManagedNames(false)) do
		local value = values[name]
		if value ~= nil and (not P.IsExtra(name) or P.ExtraManaged(name)) then
			changes[#changes + 1] = { name, value }
		end
	end
	return ns.ApplyChanges(changes, nil, action)
end

function P.ExpectedValues(id)
	local list = P.Build(id)
	LayerOverrides(list, false)
	local values = {}
	for _, change in ipairs(list) do
		values[change[1]] = Cvar.Text(change[2])
	end
	local db = ns.db
	for name, value in pairs(db and type(db.overrides) == "table" and db.overrides or {}) do
		values[name] = Cvar.Text(value)
	end
	return values
end

local function WriteExperimental(values, onDone)
	local changes = {}
	for _, name in ipairs(EXPERIMENTAL) do
		if values[name] ~= nil then
			changes[#changes + 1] = { name, values[name] }
		end
	end
	if #changes == 0 then
		if onDone then
			onDone(0)
		end
		return
	end
	ns.After(0.2, function()
		if ns.InCombat() then
			return
		end
		local summary = ns.ApplyChanges(changes, true)
		if onDone then
			onDone(summary.changed)
		end
	end)
end
P.WriteExperimental = WriteExperimental

function P.QuitHint()
	return ns.IsMac() and L.QUIT_FULLY_MAC or L.QUIT_FULLY
end

function P.Restore()
	local db = ns.db
	if not db or type(db.backup) ~= "table" or next(db.backup) == nil then
		ns.Print(L.RESTORE_NO_BACKUP)
		return
	end
	if ns.Bench and ns.Bench.IsRunning() then
		ns.Bench.Stop("restore")
	end
	P.PushUndoLook(L.UNDO_RESTORE)
	return ns.WhenSafe("settings", function()
		ns.Guard(function()
			local values = P.FillBackup(db.backup)
			local summary = P.WriteValues(values, L.UNDO_RESTORE)
			db.base, db.active = nil, nil
			P.AdoptLookFrom(values)
			P.SettlePeriod()
			if ns.Auto and ns.Auto.ClearOverride then
				ns.Auto.ClearOverride()
			end
			WriteExperimental(db.backup, function(count)
				if count > 0 then
					ns.Detail(L.RESTORE_RENDERER_RESTART:format(P.QuitHint()))
				end
			end)
			db.experimental = nil
			ns.Print(L.RESTORE_DONE:format(ns.Changes(summary.changed)))
			Refresh()
		end)
	end, L.COMBAT_RESTORE)
end

local function Reapply()
	local db = ns.db
	if db.active then
		P.Apply(db.active, { quiet = true })
	else
		ns.Detail(L.PAUSED_WILL_APPLY)
	end
	Refresh()
end
P.Reapply = Reapply

function P.SetFog(value)
	local db = ns.db
	if not db or Busy() then
		return
	end
	local current = P.Fog()
	if value == nil then
		value = current == "minimal" and "full" or "minimal"
	end
	if not P.IsFog(value) then
		return
	end
	db.fogAdopted = true
	if value ~= current then
		PushUndo(L[FOG_KEYS[value].undo])
	end
	db.fog = value
	local what = L[FOG_KEYS[value].what]
	if value ~= current then
		ns.Print(L.FOG_SET:format(P.FogName(value), what))
	else
		ns.Print(L.FOG_ALREADY:format(P.FogName(value), what))
	end
	if db.active then
		P.Apply(db.active, { quiet = true })
	else
		ns.Detail(L.PAUSED_WILL_APPLY)
	end
	Refresh()
	return value
end

function P.ToggleFog()
	return P.SetFog(nil)
end

local function ReleaseRaid()
	local db = ns.db
	local values = {}
	for name, value in pairs(type(db.backup) == "table" and db.backup or {}) do
		local key = type(name) == "string" and name:lower() or ""
		if key:find("^raid") and not PINNED_LOWER[key]
			and not (key == "raidweatherdensity" and P.Weather() ~= nil) then
			values[name] = value
		end
	end
	if next(values) == nil then
		return
	end
	return ns.WhenSafe("raid", function()
		ns.Guard(function()
			P.WriteValues(values, L.ACTION_RAID_RELEASE)
		end)
	end)
end

local FLAT_SHADOW_NAMES = { "shadowMode", "shadowSoft", "RAIDshadowMode", "RAIDshadowSoft" }

local function ReleaseShadows()
	local db = ns.db
	local values = {}
	for _, name in ipairs(FLAT_SHADOW_NAMES) do
		local original = Lookup(db.backup, name) or P.RuntimeDefault(name)
		if original ~= nil and Cvar.Has(name) then
			if type(db.overrides) == "table" and db.overrides[name] ~= nil then
				db.overrideBase = db.overrideBase or {}
				db.overrideBase[name] = original
			else
				values[name] = original
			end
		end
	end
	if next(values) == nil then
		return
	end
	return ns.WhenSafe("shadows", function()
		ns.Guard(function()
			P.WriteValues(values, L.ACTION_SHADOWS_RELEASE)
		end)
	end)
end

local function FlatShadows(tier)
	return TIER[tier] ~= nil and TIER[tier].flatShadows == true
end

local function InsideNotice()
	if P.InInstance() then
		ns.Print(L.TIER_NOT_IN_INSTANCE)
		return true
	end
	return false
end

function P.SetTier(id)
	local db = ns.db
	if not db or not P.IsTier(id) or Busy() then
		return
	end
	if id == P.Tier() then
		Refresh()
		return id
	end
	if InsideNotice() then
		return
	end
	PushUndo(L.UNDO_TIER:format(P.TierName(id)))
	local hadRaid, wasFlat = P.RaidPreset(), FlatShadows(P.Tier())
	db.tier = id
	ns.Print(L.TIER_SET:format(P.TierName(id), P.TierDescription(id)))
	if hadRaid and not P.RaidPreset() then
		ReleaseRaid()
	end
	if wasFlat and not FlatShadows(id) then
		ReleaseShadows()
	end
	Reapply()
	return id
end

function P.SetRaidPreset(state)
	local db = ns.db
	if not db or Busy() then
		return
	end
	if P.RaidPresetForced() then
		ns.Print(L.RAID_PRESET_FORCED:format(P.TierName()))
		Refresh()
		return true
	end
	state = state and true or false
	if state == P.RaidPreset() then
		Refresh()
		return state
	end
	if InsideNotice() then
		return
	end
	PushUndo(state and L.UNDO_RAID_ON or L.UNDO_RAID_OFF)
	db.raidPreset = state or nil
	if state then
		ns.Print(L.RAID_PRESET_ON)
	else
		ns.Print(L.RAID_PRESET_OFF)
		ReleaseRaid()
	end
	Reapply()
	return state
end

function P.ApplySetup(answers)
	local db = ns.db
	if not db or type(answers) ~= "table" or not P.IsTier(answers.tier) or Busy() then
		return nil
	end
	local hadRaid, wasFlat = P.RaidPreset(), FlatShadows(P.Tier())
	local hz = tonumber(answers.hz)
	if hz and hz >= HZ_MIN and hz <= HZ_MAX then
		db.hz = math.floor(hz + 0.5)
	end
	db.tier = answers.tier
	db.fpsTarget = tonumber(answers.fpsTarget)
	local relief = tonumber(answers.scaleRelief)
	db.scaleRelief = relief and relief >= 0.5 and relief < 1 and relief or nil
	db.setupDone = true
	if hadRaid and not P.RaidPreset() then
		ReleaseRaid()
	end
	if wasFlat and not FlatShadows(answers.tier) and db.active then
		ReleaseShadows()
	end
	local id = db.active
	if not id then
		if not P.IsBase(db.base) then
			db.base = P.FIRST_PROFILE
		end
		id = db.base
		local auto = ns.Auto
		if auto then
			auto.ClearOverride()
			if db.auto and auto.InCapital() then
				id = "city"
			end
		end
	end
	P.Apply(id, { quiet = true })
	return id
end

function P.SetDefault(id)
	local db = ns.db
	if not db or not P.IsBase(id) or Busy() then
		return
	end
	if db.base == id and db.active == id then
		Refresh()
		return
	end
	PushUndo(L.UNDO_DEFAULT_PROFILE:format(P.Name(id)))
	db.base = id
	db.setupDone = true
	local auto = ns.Auto
	if db.auto and auto and auto.InCapital() then
		ns.Print(L.DEFAULT_PROFILE_IN_CAPITAL:format(P.Name(id)))
		Refresh()
		return
	end
	if auto then
		auto.ClearOverride()
	end
	ns.Print(L.DEFAULT_PROFILE_SET:format(P.Name(id)))
	P.Apply(id)
end

function P.EvenCapsText()
	local hz, list, seen = P.Hz(), {}, {}
	for refreshes = 1, 18 do
		local cap = math.floor(hz / refreshes)
		if cap >= 20 and cap <= 200 and not seen[cap] then
			seen[cap] = true
			list[#list + 1] = tostring(cap)
		end
	end
	return table.concat(list, ", ")
end

function P.SetCap(arg)
	local db = ns.db
	if not db then
		return
	end
	local id = db.active or db.base
	if not id then
		ns.Print(L.CAP_NEEDS_PROFILE)
		return
	end
	arg = ns.Plain(arg or "")
	if arg == "" then
		ns.Print(L.CAP_STATUS:format(P.Name(id), P.Cap(id), db.caps[id] and L.CAP_IS_CUSTOM or L.CAP_IS_COMPUTED))
		ns.Detail(L.CAP_EVEN_LIST:format(P.Hz(), P.EvenCapsText()))
		return
	end
	if arg == "auto" or arg == "0" or arg == "reset" then
		PushUndo(L.UNDO_CAP_AUTO:format(P.Name(id)))
		db.caps[id] = nil
		ns.Print(L.CAP_AUTO_SET:format(P.Name(id), P.Cap(id), P.Hz()))
	else
		local value = tonumber(arg)
		if not value or value < 20 or value > 200 then
			ns.Print(L.CAP_BAD_NUMBER)
			return
		end
		PushUndo(L.UNDO_CAP:format(P.Name(id), math.floor(value + 0.5)))
		db.caps[id] = math.floor(value + 0.5)
		ns.Print(L.CAP_CUSTOM_SET:format(P.Name(id), P.Cap(id)))
	end
	if db.active then
		P.Apply(db.active, { quiet = true })
	end
	Refresh()
end

function P.SetHz(arg)
	local db = ns.db
	if not db then
		return
	end
	arg = ns.Plain(tostring(arg or "")):gsub("hz$", ""):gsub("%s+", "")
	if arg == "" then
		ns.Print(L.HZ_STATUS:format(P.Hz(), P.CapsText(), HZ_MIN, HZ_MAX))
		return
	end
	local value = tonumber((arg:gsub(",", ".")))
	if not value or value < HZ_MIN or value > HZ_MAX then
		ns.Print(L.HZ_BAD_NUMBER:format(arg, HZ_MIN, HZ_MAX))
		return
	end
	value = math.floor(value + 0.5)
	if value == db.hz then
		ns.Print(L.HZ_UNCHANGED:format(value, P.CapsText()))
		Refresh()
		return
	end
	PushUndo(L.UNDO_HZ:format(value))
	db.hz = value
	ns.Print(L.HZ_SET:format(db.hz, P.CapsText()))
	local custom = {}
	for _, id in ipairs(P.ORDER) do
		if type(db.caps[id]) == "number" then
			custom[#custom + 1] = P.Name(id)
		end
	end
	if #custom > 0 then
		ns.Detail(L.HZ_CUSTOM_CAPS:format(table.concat(custom, ", ")))
	end
	if db.active then
		P.Apply(db.active, { quiet = true })
	end
	Refresh()
end

function P.SetDynamic(state)
	local db = ns.db
	if not db then
		return
	end
	if not P.DynamicAvailable() then
		ns.Print(L.DYNAMIC_UNAVAILABLE)
		Refresh()
		return
	end
	state = state and true or false
	if db.dynamic == state then
		Refresh()
		return
	end
	PushUndo(state and L.UNDO_DYNAMIC_ON or L.UNDO_DYNAMIC_OFF)
	db.dynamic = state
	if db.dynamic then
		ns.Print(L.DYNAMIC_ON)
		ns.Detail(L.DYNAMIC_ON_DETAIL)
	else
		ns.Print(L.DYNAMIC_OFF)
	end
	if db.active then
		P.Apply(db.active, { quiet = true })
	end
	Refresh()
end

function P.ToggleDynamic()
	return P.SetDynamic(not (ns.db and ns.db.dynamic))
end

local EXPERIMENTAL_KEYS = {
	GxCompatOptionalGpuFeatures = "RENDERER_OPTIONAL_GPU",
	GxCompatWorkSubmitOptimizations = "RENDERER_WORK_SUBMIT",
	GxCompatAsyncShaderCompilation = "RENDERER_ASYNC_SHADERS",
	GxCompatCommandListMultiThreading = "RENDERER_MULTITHREAD",
}

function P.ExperimentalLabel(name)
	local key = EXPERIMENTAL_KEYS[name]
	return key and L[key] or name
end

function P.ExperimentalStatus()
	local rows, any, allOn, restart = {}, false, true, false
	for _, name in ipairs(EXPERIMENTAL) do
		if Cvar.Has(name) then
			local value = Cvar.Read(name)
			value = value ~= nil and tostring(value) or "?"
			local start = ns.sessionStart and ns.sessionStart[name]
			any = true
			if not Cvar.Equal(value, "1") then
				allOn = false
			end
			if start ~= nil and not Cvar.Equal(start, value) then
				restart = true
			end
			rows[#rows + 1] = { name = name, label = P.ExperimentalLabel(name), value = value, start = start }
		end
	end
	return rows, any and allOn, restart
end

function P.Experimental(arg)
	local db = ns.db
	if not db then
		return
	end
	arg = ns.Plain(arg or "")
	if arg == "off" or arg == "no" or ns.Alias("words", arg) == "off" then
		local values = {}
		for _, name in ipairs(EXPERIMENTAL) do
			if db.backup and db.backup[name] ~= nil then
				values[name] = db.backup[name]
			end
		end
		PushUndo(L.UNDO_RENDERER_OFF)
		return ns.WhenSafe("experimental", function()
			db.experimental = nil
			WriteExperimental(values, function(count)
				if count > 0 then
					ns.Print(L.RENDERER_OFF_DONE:format(P.QuitHint()))
				else
					ns.Print(L.RENDERER_ALREADY_OFF)
				end
				Refresh()
			end)
		end, L.COMBAT_RENDERER_OFF)
	end

	local changes = {}
	for _, name in ipairs(EXPERIMENTAL) do
		if Cvar.Writable(name) and Cvar.Equal(Cvar.Read(name), "0") then
			changes[#changes + 1] = { name, 1 }
		end
	end
	if #changes == 0 then
		ns.Print(L.RENDERER_NOTHING)
		Refresh()
		return
	end
	ns.Print(L.RENDERER_INTRO)
	ns.Detail(L.RENDERER_INTRO_DETAIL)
	PushUndo(L.UNDO_RENDERER_ON)
	return ns.WhenSafe("experimental", function()
		db.experimental = true
		ns.After(0.2, function()
			if ns.InCombat() then
				return
			end
			local summary = ns.ApplyChanges(changes, true)
			ns.Print(L.RENDERER_ON_DONE:format(summary.changed, P.QuitHint()))
			Refresh()
		end)
	end, L.COMBAT_RENDERER_ON)
end

local function OverrideNames()
	local db = ns.db
	local names = {}
	for name in pairs(db and type(db.overrides) == "table" and db.overrides or {}) do
		names[#names + 1] = name
	end
	local order = ns.Lab and ns.Lab.ORDER or {}
	table.sort(names, function(a, b)
		local x, y = order[a] or 99, order[b] or 99
		if x ~= y then
			return x < y
		end
		return a < b
	end)
	return names
end
P.OverrideNames = OverrideNames

function P.OverrideCount()
	return #OverrideNames()
end

function P.OverridesText()
	local db = ns.db
	local parts = {}
	for _, name in ipairs(OverrideNames()) do
		local label = ns.Lab and ns.Lab.Label(name) or name
		parts[#parts + 1] = ("%s (%s)"):format(label, Cvar.Text(db.overrides[name]))
	end
	return #parts > 0 and table.concat(parts, ", ") or L.OVERRIDES_NONE
end

function P.ShadowBase()
	local saving = tonumber(Lookup(ns.db and ns.db.overrides, "shadowMode"))
	if saving then
		return saving, true
	end
	if TIER[P.Tier()].flatShadows then
		return 0, false
	end
	return nil
end

function P.ApplyOverrides(updateBase, action, id)
	local db = ns.db
	if not db or type(db.overrides) ~= "table" or next(db.overrides) == nil then
		return { changed = 0, same = 0, failed = 0 }
	end
	local sun = P.SunShadowMode and P.SunShadowMode(id or db.active) or nil
	local changes = {}
	for _, name in ipairs(OverrideNames()) do
		local value = db.overrides[name]
		if sun and name:lower() == "shadowmode" then
			changes[#changes + 1] = { name, sun }
		else
			if updateBase then
				local current = Cvar.Read(name)
				if current ~= nil and not Cvar.Equal(current, value) then
					db.overrideBase[name] = tostring(current)
				end
			end
			changes[#changes + 1] = { name, value }
		end
	end
	return ns.ApplyChanges(changes, nil, action or L.ACTION_LAB_SAVINGS)
end

function P.SetOverrides(selected, managed)
	local db = ns.db
	if not db or Busy() then
		return
	end
	PushUndo(L.ACTION_LAB_SAVINGS)
	return ns.WhenSafe("overrides", function()
		ns.Guard(function()
			local restore, removed = {}, 0
			for _, name in ipairs(managed or {}) do
				if selected[name] == nil and db.overrides[name] ~= nil then
					if db.overrideBase[name] ~= nil then
						restore[#restore + 1] = { name, db.overrideBase[name] }
					end
					db.overrides[name], db.overrideBase[name] = nil, nil
					removed = removed + 1
				end
			end
			local count = 0
			for name, value in pairs(selected) do
				if not Cvar.Forbidden(name) and (not ns.Lab or ns.Lab.IsCandidate(name)) then
					if db.overrides[name] == nil then
						local current = Cvar.Read(name)
						if name:lower() == "shadowmode" and P.SunShadowMode(db.active) ~= nil then
							current = (P.ShadowBase())
						end
						if current ~= nil then
							db.overrideBase[name] = tostring(current)
						end
					end
					db.overrides[name] = value
					count = count + 1
				end
			end
			ns.ApplyChanges(restore, nil, L.ACTION_LAB_SAVINGS)
			local summary = P.ApplyOverrides(false)
			ns.Print(L.LAB_SAVINGS_SET:format(P.OverrideCount(), ns.Changes(summary.changed + #restore)))
			if removed > 0 then
				ns.Detail(L.LAB_SAVINGS_REMOVED:format(removed))
			end
			Refresh()
		end)
	end, L.COMBAT_LAB_SAVINGS)
end

function P.ClearOverrides()
	local db = ns.db
	if not db or Busy() then
		return
	end
	if type(db.overrides) ~= "table" or next(db.overrides) == nil then
		ns.Print(L.LAB_SAVINGS_NONE)
		Refresh()
		return
	end
	PushUndo(L.UNDO_LAB_CLEAR)
	return ns.WhenSafe("overrides", function()
		ns.Guard(function()
			local restore = {}
			for _, name in ipairs(OverrideNames()) do
				if db.overrideBase[name] ~= nil then
					restore[#restore + 1] = { name, db.overrideBase[name] }
				end
			end
			db.overrides, db.overrideBase = {}, {}
			local summary = ns.ApplyChanges(restore, nil, L.ACTION_LAB_CLEAR)
			if db.active then
				P.Apply(db.active, { quiet = true })
			end
			ns.Print(L.LAB_SAVINGS_CLEARED:format(ns.Changes(summary.changed)))
			Refresh()
		end)
	end, L.COMBAT_LAB_CLEAR)
end
