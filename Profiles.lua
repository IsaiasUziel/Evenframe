-- Evenframe: profiles, tiers, render scale, FPS caps, restore, renderer options and the Lab
-- layer.
--
-- Values as the game's own Graphics menu uses them:
--   ffxAntiAliasingMode   0 none, 1 low FXAA, 2 high FXAA, 3 CMAA, 4 CMAA 2 (3 and 4 are
--                         never written: CMAA 2 is far more expensive than FXAA)
--   ResampleQuality       0 point, 1 bilinear, 2 bicubic, 3 FSR
--   ResampleSharpness     0 = STRONGEST sharpening, 2 = weakest (the game ships 0.2)
--   graphicsShadowQuality 0 low, 1 fair, 2 good, 3 high... 1 (fair) is never written: on
--                         this client buildings and terrain stop casting shadows with it.
--   graphicsParticleDensity  with secondary lighting: 0 low..4 ultra;
--                         without it: 0 DISABLED (hides combat warnings), 1 low..5 ultra
--   graphicsViewDistance / EnvironmentDetail / GroundClutter: stored 0-9 (the menu shows 1-10)
--   graphicsSpellDensity  0 essential, 1 some, 2 everything
--   graphicsLiquidDetail  0 low, 1 fair, 2 good, 3 high (3 is never written: it turns on
--                         the most expensive water and reflection modes)
--   graphicsTextureResolution 0 low, 1 fair, 2 high
--   textureFilteringMode  4 = 8x anisotropic, 5 = 16x

local _, ns = ...
local L = ns.L
local Cvar = ns.Cvar

local P = {}
ns.Profiles = P

local AA_FXAA_HIGH = 2 -- cheap. Never MSAA, CMAA or CMAA 2
local FSR = 3
P.AA_DEFAULT, P.RESAMPLE_DEFAULT = AA_FXAA_HIGH, FSR
-- Sharpening (ResampleSharpness): the player's preference (db.sharpness). 0 = STRONGEST (a
-- hard, gritty image), 2 = weakest. 0.4 is moderate.
local SHARPNESS_DEFAULT, SHARPNESS_MIN, SHARPNESS_MAX = 0.4, 0, 2
P.SHARPNESS_DEFAULT, P.SHARPNESS_MIN, P.SHARPNESS_MAX = SHARPNESS_DEFAULT, SHARPNESS_MIN, SHARPNESS_MAX
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.75, 1.0, 0.05
local DYNAMIC_MIN = 0.8
local SHADOW_BROKEN = 1 -- graphicsShadowQuality value that is never written

-- FPS cap from the screen refresh rate: every frame should last a WHOLE number of refreshes,
-- or the pacing comes out uneven (50 fps on a 144 Hz screen is 2.88 refreshes per frame).
--   cap = floor(hz / max(1, round(hz / target)))
-- With targets 50 and 35:
--   144 Hz -> 48 / 36    100 Hz -> 50 / 33    60 Hz -> 60 / 30
--   120 Hz -> 60 / 40    165 Hz -> 55 / 33    240 Hz -> 48 / 34
-- The client does not report the refresh rate, so the player sets it in the first setup or
-- with /ef hz <n>.
local HZ_DEFAULT, HZ_MIN, HZ_MAX = 60, 48, 360
P.HZ_DEFAULT, P.HZ_MIN, P.HZ_MAX = HZ_DEFAULT, HZ_MIN, HZ_MAX
-- Refresh rates offered by the first setup (any other value can be typed).
P.HZ_CHOICES = { 60, 75, 120, 144, 165, 240, 360 }

-- Order in the interface and in /ef compare (sharpest first).
P.ORDER = { "sharp", "balanced", "performance", "city" }
-- Profiles that can be the "default" one (on login and when leaving a capital).
P.BASES = { "sharp", "balanced", "performance" }
-- The profile a new install starts on.
P.FIRST_PROFILE = "balanced"

-- fixedScale: always this render scale. targetMP: on the light tier, the render scale aims at
-- this many megapixels. relief: takes the extra scale reduction a slow measurement asked for.
-- crowd: also simplifies the animation of far-away characters (see CROWD_VALUES).
-- descKey: one line for the panel card. tipKey: the trade-off, for the tooltip.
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

---------------------------------------------------------------------------
-- Tiers: how much the computer can afford. A tier is orthogonal to the profile: the profile
-- says what to favour (sharpness, balance, frame rate, crowds) and the tier how far the
-- quality goes.
--
--   light   the leanest set: flat shadows, no ambient occlusion, 8x filtering, a render scale
--           that follows the pixel count of the screen, and fixed frame-rate targets.
--   medium  good shadows, light ambient occlusion and depth effects, 16x filtering, more
--           detail at a distance, full render scale.
--   high    the game's own defaults for shadows, ambient occlusion, depth effects and
--           filtering, and the most detail.
--
-- Medium and high never leave the list of values known to be safe: shadow quality is never
-- 1, antialiasing never CMAA, liquid detail never 3, and nothing on the never-write list is
-- touched. Their values step down to what the game reports as supported on this computer.
--
-- world[profile]: view distance, environment detail, ground clutter, particle steps above
-- "low", liquid detail, spell density and glow.
-- targets: fixed frame-rate targets per profile. Without them the target is the measured
-- frame rate (db.fpsTarget) or fallbackTarget, and the City profile aims at CITY_SHARE of it.
-- flatShadows: also pin the hidden shadow settings to their cheapest value.
-- megapixelScale: lower the render scale on screens with many pixels.
-- raidAlways: the raid and battleground settings are always set to the City values.
-- fit: step every value down to one the game supports here.
---------------------------------------------------------------------------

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

-- Are the raid and battleground settings set to the City values? Always on the light tier;
-- on the others only when the player asked for it.
function P.RaidPreset()
	if TIER[P.Tier()].raidAlways then
		return true
	end
	return ns.db ~= nil and ns.db.raidPreset == true
end

function P.RaidPresetForced()
	return TIER[P.Tier()].raidAlways == true
end

-- Sharpening chosen by the player (used by every profile).
function P.Sharpness()
	local value = ns.db and tonumber(ns.db.sharpness)
	if not value or value < SHARPNESS_MIN or value > SHARPNESS_MAX then
		return SHARPNESS_DEFAULT
	end
	return math.floor(value * 10 + 0.5) / 10
end

---------------------------------------------------------------------------
-- Fog: the player's preference (db.fog), the same for every profile.
--   "full"     compute effects as the tier says: fog with volume. Prettier, but with a low
--              sun it can wash out the view.
--   "minimal"  compute effects at 0, in raids too: simpler fog, less glare.
-- nil or anything else counts as "full".
---------------------------------------------------------------------------

local FOG_DEFAULT = "full"
P.FOG_DEFAULT = FOG_DEFAULT
local FOG_KEYS = { full = "FOG_FULL", minimal = "FOG_MINIMAL" }

function P.IsFog(value)
	return value == "full" or value == "minimal"
end

function P.FogName(value)
	return L[FOG_KEYS[value] or FOG_KEYS[FOG_DEFAULT]]
end

-- Adoption, once: when compute effects were already at 0 before the addon ever wrote them,
-- that becomes the preference instead of the first profile turning them back on.
-- db.fogAdopted stops it from running again (after that the player's choice rules, even when
-- the CVar reads 0). The order is guaranteed twice: Core calls this on PLAYER_LOGIN before
-- anything else, and P.Fog (which everything that writes graphicsComputeEffects goes
-- through) tries it before answering. So the CVar is always read BEFORE the addon writes it.
-- delay: seconds the chat notice waits (on login).
function P.AdoptFog(delay)
	local db = ns.db
	if not db or db.fogAdopted ~= nil then
		return false
	end
	local value = Cvar.Read("graphicsComputeEffects")
	if value == nil then
		return false -- cannot be read yet (or missing here): tried again next time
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

-- Preference in force: "full" or "minimal".
function P.Fog()
	local db = ns.db
	if db and db.fogAdopted == nil then
		P.AdoptFog()
	end
	if db and db.fog == "minimal" then
		return "minimal"
	end
	return FOG_DEFAULT
end

-- graphicsComputeEffects written by every profile under the current fog preference.
-- 0 leaves the volumetric fog in blocks, 1 fixes that, and higher values cost a lot.
function P.ComputeEffects()
	if P.Fog() == "minimal" then
		return 0
	end
	return TIER[P.Tier()].compute
end

---------------------------------------------------------------------------
-- CVar lists (list order is write order)
---------------------------------------------------------------------------

-- (a) Quality controls. They go first: writing one makes the game derive its hidden CVars
-- again, so everything else is written on top afterwards.
local SLIDERS = {
	"graphicsTextureResolution", "graphicsViewDistance", "graphicsEnvironmentDetail",
	"graphicsGroundClutter", "graphicsParticleDensity", "graphicsShadowQuality",
	"graphicsLiquidDetail", "graphicsPBRLiquidDetail", "graphicsSpellDensity",
	"graphicsComputeEffects", "graphicsSSAO", "graphicsDepthEffects", "graphicsProjectedTextures",
}

local RAID = { "RAIDsettingsEnabled" }
for _, name in ipairs(SLIDERS) do
	RAID[#RAID + 1] = "raidG" .. name:sub(2) -- graphicsX -> raidGraphicsX
end

-- (b) Hidden settings pinned on top of what the controls derive.
local OVERRIDES = { "shadowSoft", "RAIDshadowSoft", "ffxGlow", "ResampleAlwaysSharpen", "ResampleSharpness" }

-- (c) Display and FPS.
local DISPLAY = {
	"ffxAntiAliasingMode", "textureFilteringMode", "RenderScale", "ResampleQuality",
	"DynamicRenderScaleMin", "targetFPS", "useTargetFPS", "DynamicRenderScale",
	"maxFPS", "useMaxFPS", "maxFPSBk", "useMaxFPSBk",
}

local PICTURE_NAMES = { "Brightness", "Contrast", "Gamma" }
P.PICTURE_NAMES = PICTURE_NAMES

-- Renderer options: only /ef experimental writes them.
local EXPERIMENTAL = {
	"GxCompatOptionalGpuFeatures", "GxCompatWorkSubmitOptimizations",
	"GxCompatAsyncShaderCompilation", "GxCompatCommandListMultiThreading",
}
P.EXPERIMENTAL = EXPERIMENTAL

-- Hidden CVars the controls derive. Profiles only write the shadow ones (shadowMode and
-- shadowSoft, see P.Build); the rest is only kept in the backup and put back on restore
-- (after the controls), so /ef restore leaves everything exactly as it was.
-- componentTextureLevel (and RAIDcomponentTextureLevel) are not here: no control derives
-- them. They are independent hidden settings written by the profiles (see "Character
-- textures" below).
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

-- Crowd settings: independent hidden CVars (no control derives them). A full capital can
-- exhaust a computer with little memory even with particles and spells at their lowest.
--   componentTextureLevel  the "baked" armour texture of every character: 0 full, 1 half,
--                          2 a quarter
--   animFrameSkipLOD       far-away models skip animation frames
--
-- Character textures: componentTextureLevel is PINNED, the same value in the four profiles
-- (and in its raid variant, RAIDcomponentTextureLevel). Whenever it changes, the game bakes
-- the textures of EVERY character again and the player's own character can stay invisible
-- from a few seconds to a minute. If profiles disagreed about it, every profile switch (the
-- automatic City profile on entering or leaving a capital) would cause that. Pinned, it is
-- written once at most; after that "write only when different" leaves it alone.
-- The light tier pins it to half resolution. The other tiers pin it to the value the player
-- had before the addon (the backup), or to the game default when there is no such value, so
-- it only ever changes when the tier changes.
local PINNED_NAMES = { "componentTextureLevel", "RAIDcomponentTextureLevel" }
local PINNED_LOWER = {}
for _, name in ipairs(PINNED_NAMES) do
	PINNED_LOWER[name:lower()] = true
end
P.PINNED_NAMES = PINNED_NAMES

-- animFrameSkipLOD does depend on the profile: City sets it to 1 and the others write the
-- game default (C_CVar.GetCVarDefault; failing that the backup value; failing that it is
-- left alone). It has no raid variant on this client.
local CROWD_VALUES = { animFrameSkipLOD = 1 }
local CROWD_ORDER = { "animFrameSkipLOD" }
local CROWD = { "componentTextureLevel", "RAIDcomponentTextureLevel", "animFrameSkipLOD" }
-- Grey filter on death: full-screen desaturation (dead and in spirit form).
local GREY = { "ffxDeath", "ffxNether" }
P.CROWD = CROWD
P.CROWD_VALUES = CROWD_VALUES
P.GREY = GREY
-- Names that go into a NEW backup (first install) but are never appended to a backup that
-- already exists. On restore, when the backup lacks them, they go back to their default.
P.NO_APPEND_BACKUP = {}
for _, name in ipairs(CROWD) do
	P.NO_APPEND_BACKUP[name:lower()] = true
end

-- Effects the player can choose in Image (bloom, grey filter on death, camera distance).
-- RULE: until the player touches its control, the addon neither writes one of these, nor
-- stores it in captures, nor puts it back on restore. One becomes "managed" the first time a
-- preference writes it: at that moment db.previous records the value it had (name -> text).
-- Like the crowd settings, they go into a NEW backup but are never appended to an existing one.
local EFFECTS = { "bloomUserMult", "ffxDeath", "ffxNether", "cameraDistanceMaxZoomFactor" }
local EFFECTS_LOWER = {}
for _, name in ipairs(EFFECTS) do
	EFFECTS_LOWER[name:lower()] = true
	P.NO_APPEND_BACKUP[name:lower()] = true
end
P.EFFECT_NAMES = EFFECTS

-- Hidden CVars only the Lab touches (as a saving the player picked). They are backed up and
-- stored in captures like the rest.
local LAB_EXTRA = { "maxLightDist", "bloomEnable" }

-- Ordered union of everything the addon might touch (backup and restore).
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

-- Value from a name -> value map, ignoring case (CVar names are case-insensitive).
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

-- Is it one of the effects that start unmanaged?
function P.IsExtra(name)
	return type(name) == "string" and EFFECTS_LOWER[name:lower()] == true
end

-- Does the addon manage it yet? Only since a preference first wrote it.
function P.ExtraManaged(name)
	return Lookup(ns.db and ns.db.previous, name) ~= nil
end

-- Records (once) the value each effect holds right before the addon writes it for the first
-- time. That is what Restore brings back when the backup does not have it.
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

-- The game's default value (C_CVar.GetCVarDefault). nil when it cannot be read.
function P.RuntimeDefault(name)
	if C_CVar and type(C_CVar.GetCVarDefault) == "function" then
		local ok, value = pcall(C_CVar.GetCVarDefault, name)
		if ok and value ~= nil then
			return tostring(value)
		end
	end
	return nil
end

-- What the profiles other than City write to animFrameSkipLOD (and what Restore puts in a
-- crowd setting the backup lacks): the game default; failing that the backup value (read
-- only); failing that nil (left alone).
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

-- The value componentTextureLevel (and its raid variant) is pinned to on the current tier.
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

-- Copy of values (name -> value) with the crowd settings it lacks: old captures and backups
-- that do not have them. Never modifies values (it may be db.backup).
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

-- What /ef restore puts back: the backup, plus the crowd settings it lacks and, of the
-- optional effects, ONLY the ones the addon came to manage: the backup value when it has one
-- (new installs); otherwise the value from before the player's first change (db.previous);
-- otherwise the game default. An effect the player never touched is not written. Never
-- modifies values.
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

-- Copy of values with the pinned CVars (componentTextureLevel and its raid variant) at their
-- pinned value, whatever the capture holds (or nothing). A capture can hold another value,
-- and applying it as is would bake the character textures again. Never modifies values.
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

-- Values of a capture (undo step or saved setup) ready to be written: with the crowd
-- settings it lacks and the pinned ones at their pinned value. /ef restore does NOT go
-- through here: it puts back exactly what the backup holds (see P.Restore).
function P.CaptureValues(values)
	return P.PinValues(P.FillCrowd(values))
end

-- Copy of values with compute effects (and the raid variant) under the fog preference in
-- force, as a profile would write them. For applying captures with a profile active: an old
-- capture did not store the preference and, applied as is, undoing or loading an old setup
-- would quietly bring the full fog back. Only changes what the capture already holds. Never
-- modifies values.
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
	return out
end

---------------------------------------------------------------------------
-- What this client can do
---------------------------------------------------------------------------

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

-- The value of "Low" in Particle density depends on secondary lighting.
function P.SecondaryLighting()
	if C_VideoOptions and C_VideoOptions.IsSecondaryLightingSupported then
		local ok, supported = pcall(C_VideoOptions.IsSecondaryLightingSupported)
		if ok then
			return supported and true or false
		end
	end
	return nil
end

function P.ParticleLow()
	return P.SecondaryLighting() == true and 0 or 1
end

-- Size in pixels of what the game draws (the game window).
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

-- Extra scale reduction for the Performance profile, set by the first setup only when its
-- measurement came out slow. nil when there is none.
function P.ScaleRelief()
	local relief = ns.db and tonumber(ns.db.scaleRelief)
	if relief and relief >= 0.5 and relief < 1 then
		return relief
	end
	return nil
end

-- Render scale of a profile. On the light tier it aims at drawing about targetMP megapixels,
-- so a screen with many pixels gets a lower scale and a small one stays at 100%. The other
-- tiers draw at 100%: the pixel count alone never lowers the scale there.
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
				scale = 1 -- an FSR pass is not worth it for 5%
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

-- The cap that makes every frame last a whole number of refreshes.
function P.CapForHz(hz, target)
	hz, target = tonumber(hz) or HZ_DEFAULT, tonumber(target) or 50
	local refreshes = math.max(1, math.floor(hz / target + 0.5))
	return math.floor(hz / refreshes)
end

-- Frame rate a profile aims at. The light tier has fixed targets. The other tiers aim at the
-- frame rate the first setup measured (never above the refresh rate), the same for Sharp,
-- Balanced and Performance, so Performance never caps lower than Sharp; City aims lower
-- because a crowd is limited by the processor whatever the settings.
-- hz: refresh rate to compute for (the chosen one when omitted).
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

-- Cap in force: the custom one (/ef cap <n>) when there is one; otherwise the computed one.
function P.Cap(id)
	local db = ns.db
	local custom = db and db.caps and db.caps[id]
	if type(custom) == "number" then
		return custom
	end
	return P.ComputedCap(id)
end

-- Informative only: this client does not report the refresh rate. If gxRefresh ever exists it
-- is shown in /ef diag, but nothing is computed from it.
function P.DetectedHz()
	if Cvar.Has("gxRefresh") then
		local value = tonumber(Cvar.Read("gxRefresh"))
		if value and value > 0 then
			return value
		end
	end
	return nil
end

-- "Sharp 48, Balanced 48, Performance 36, City 36" (* = custom).
function P.CapsText()
	local db = ns.db
	local parts = {}
	for _, id in ipairs(P.ORDER) do
		local custom = db and db.caps and type(db.caps[id]) == "number"
		parts[#parts + 1] = ("%s %d%s"):format(P.Name(id), P.Cap(id), custom and "*" or "")
	end
	return table.concat(parts, ", ")
end

-- The computed caps at another refresh rate, for the tooltips of the Hz choices.
function P.CapsTextAt(hz)
	local parts = {}
	for _, id in ipairs(P.ORDER) do
		parts[#parts + 1] = ("%s %d"):format(P.Name(id), P.CapForHz(hz, P.TargetFps(id, hz)))
	end
	return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Building a profile
---------------------------------------------------------------------------

-- pref: the entry comes from a preference the player set by hand (not from a default). When
-- a capture is applied with a profile active, those are the ones that rule.
local function Add(list, name, value, pref)
	list[#list + 1] = { name, value, pref = pref or nil }
end

-- Highest value, at or under the wanted one, that the game supports on this computer.
local function Fit(name, value)
	while value > 0 and not Cvar.Allowed(name, value) do
		value = value - 1
		if value == SHADOW_BROKEN and name:lower():find("shadowquality", 1, true) then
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

	-- (a) World quality controls. Never graphicsQuality (the master preset) nor
	-- graphicsLightMode. Each one is only written when it changes (Cvar.Write).
	Control("graphicsTextureResolution", tier.textures)
	Control("graphicsViewDistance", world.view)
	Control("graphicsEnvironmentDetail", world.environment)
	Control("graphicsGroundClutter", world.clutter)
	Control("graphicsParticleDensity", low + world.particles)
	Control("graphicsShadowQuality", tier.shadows) -- never 1
	Control("graphicsLiquidDetail", world.liquid)
	Control("graphicsPBRLiquidDetail", 0)
	Control("graphicsSpellDensity", world.spells)
	Control("graphicsComputeEffects", compute) -- under the fog preference
	Control("graphicsSSAO", tier.ssao)
	Control("graphicsDepthEffects", tier.depth)
	Control("graphicsProjectedTextures", 1) -- 0 would hide combat warnings on the ground

	-- Raids and battlegrounds: the game switches to these values by itself (the City ones).
	-- Left out inside an instance, so the active rendering does not change mid-raid.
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

	-- (b) Hidden settings on top of the derived ones (re-asserted if the game changes them
	-- back). Flat shadows: mode 0 ("Low") and no soft edges, the most expensive part per
	-- pixel on integrated graphics. shadowBlendCascades stays as the game leaves it. The
	-- other tiers keep what the shadow quality control derives.
	if tier.flatShadows then
		Add(list, "shadowMode", 0)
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
	-- Character textures: the SAME value in every profile, in raids too, so a profile switch
	-- never touches it (see "Character textures" above). After the controls (none derives
	-- it, but this way it is re-asserted like the rest should the game change it).
	local pinned = P.PinnedTexture()
	if Cvar.Has("componentTextureLevel") then
		Add(list, "componentTextureLevel", pinned)
	end
	-- Crowd: City simplifies far-away animation; the others go back to the game default.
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
	-- "Sharpen at 100% too": 0, unless the player ticked it.
	local always = P.AlwaysSharpen()
	Add(list, "ResampleAlwaysSharpen", always and 1 or 0, always)
	Add(list, "ResampleSharpness", P.Sharpness()) -- the player's preference (Image tab)
	-- Effects chosen by the player, the same in every profile. Not chosen (nil) means not
	-- written: the game, or whoever set them, keeps deciding. They go here, after the
	-- controls (particle density derives weatherDensity again), and are re-asserted.
	local bloom, weather, camera = P.Bloom(), P.Weather(), P.Camera()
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

	-- (c) Display and FPS. Never vsync, the window mode or the frame latency.
	-- Antialiasing and resampling are preferences; not chosen, high FXAA and FSR.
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
	Add(list, "maxFPSBk", tier.backgroundFps) -- in the background: less heat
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

-- Puts the values of the Lab layer into the profile list, so the same CVar is not written
-- twice (profile, then layer). updateBase: what the profile asked for becomes the value
-- "underneath", which comes back when the saving is removed.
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
		local name = byLower[change[1]:lower()]
		if name then
			if updateBase then
				db.overrideBase[name] = Cvar.Text(change[2])
			end
			change[2] = db.overrides[name]
		end
	end
end

-- opts.quiet: no message. opts.bench: used by /ef compare (no combat queue, and the profile
-- is not marked as the active one).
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
		-- An effect about to be written for the first time: how it was is recorded first.
		for _, change in ipairs(changes) do
			if change.pref and P.IsExtra(change[1]) then
				Remember({ change[1] })
			end
		end
		LayerOverrides(changes, not opts.bench)
		local action = opts.bench and L.ACTION_COMPARE:format(P.Name(id)) or P.Name(id)
		local summary = ns.ApplyChanges(changes, nil, action)
		-- Lab layer: always after the profile, so it wins.
		local layer = P.ApplyOverrides(not opts.bench, action)
		summary.changed = summary.changed + layer.changed
		summary.failed = summary.failed + layer.failed
		if not opts.bench then
			ns.db.active = id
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

---------------------------------------------------------------------------
-- Snapshot / restore
---------------------------------------------------------------------------

-- Stores the current state on the undo stack. Only for changes the player asks for; never
-- from the automatic city mode or from measurements.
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
		-- The optional effects only go in once the addon manages them.
		if (not P.IsExtra(name) or P.ExtraManaged(name)) and Cvar.Has(name) then
			local value = Cvar.Read(name)
			if value ~= nil then
				values[name] = tostring(value)
			end
		end
	end
	return values
end

-- Writes values (name -> value) in the safe order: controls, raid, hidden, display, picture.
-- The renderer options go separately and later. Only what differs is written.
-- action: for the re-assert log.
function P.WriteValues(values, action)
	local changes = {}
	for _, name in ipairs(P.ManagedNames(false)) do
		local value = values[name]
		-- An optional effect the player never managed is not written, wherever it comes from.
		if value ~= nil and (not P.IsExtra(name) or P.ExtraManaged(name)) then
			changes[#changes + 1] = { name, value }
		end
	end
	return ns.ApplyChanges(changes, nil, action)
end

-- What a profile (with the Lab savings on top) wants in each CVar it writes: name -> value
-- (text). Used to warn when a measurement did not have it.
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
	-- A moment after the rest and on their own: renderer options are not mixed with dozens
	-- of other changes in the same instant.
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

-- "quit the game completely", with the keyboard shortcut where there is a usual one.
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
	P.PushUndoLook(L.UNDO_RESTORE) -- (a look on trial, if any, is dropped)
	return ns.WhenSafe("settings", function()
		ns.Guard(function()
			-- Crowd settings missing from the backup go back to their default (on a copy: the
			-- backup is never modified). This is the only write that does NOT pin
			-- componentTextureLevel (P.PinValues): Restore puts back exactly what the backup
			-- holds. So do the optional effects the addon came to manage (see P.FillBackup).
			local values = P.FillBackup(db.backup)
			local summary = P.WriteValues(values, L.UNDO_RESTORE)
			-- The backup's brightness, contrast and gamma become the Custom look.
			P.AdoptLookFrom(values)
			db.base, db.active = nil, nil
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

-- Re-applies the active profile so that a preference that just changed is written through
-- the usual path. While paused it is only saved.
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

---------------------------------------------------------------------------
-- Fog: full or minimal (Image tab and /ef fog)
---------------------------------------------------------------------------

-- value: "minimal", "full" or nil (toggles). Saved and applied at once by re-applying the
-- active profile through the usual path: controls first, hidden settings and Lab savings on
-- top, re-assert after 0.3 s and 1.5 s; in combat, when it ends. Can be undone.
function P.SetFog(value)
	local db = ns.db
	if not db or Busy() then
		return
	end
	local current = P.Fog() -- (adopts first, if that had not happened yet)
	if value == nil then
		value = current == "minimal" and "full" or "minimal"
	end
	if not P.IsFog(value) then
		return
	end
	db.fogAdopted = true -- the player's choice rules: nothing left to adopt
	if value ~= current then
		PushUndo(value == "minimal" and L.UNDO_FOG_MINIMAL or L.UNDO_FOG_FULL)
	end
	db.fog = value
	local what = value == "minimal" and L.FOG_MINIMAL_WHAT or L.FOG_FULL_WHAT
	if value ~= current then
		ns.Print(L.FOG_SET:format(P.FogName(value), what))
	else
		ns.Print(L.FOG_ALREADY:format(P.FogName(value), what))
	end
	if db.active then
		-- Also when nothing changed: puts the value back if something moved it from outside.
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

---------------------------------------------------------------------------
-- Tier and raid values
---------------------------------------------------------------------------

-- Gives the raid and battleground settings back: the values from the backup, in the safe
-- order. Used when the City values stop being forced there.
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

-- Leaving a tier with flat shadows: the hidden shadow settings it pinned go back to the
-- values from the backup (the game default for one the backup lacks). They are written
-- BEFORE the controls of the new tier: if the game derives them again from the shadow
-- quality control, its values are the ones that stay; if it does not, the player's own are
-- in place rather than the flat ones. A Lab saving on one of them keeps ruling, and only
-- the value underneath it changes.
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

-- Raid settings are the active rendering inside an instance, and the profiles leave them
-- alone there. A change that rewrites or releases them waits until the player is outside.
local function InsideNotice()
	if P.InInstance() then
		ns.Print(L.TIER_NOT_IN_INSTANCE)
		return true
	end
	return false
end

-- /ef tier <light|medium|high> and the panel. Saved and applied at once by re-applying the
-- active profile. Can be undone.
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

-- "Use the City values in raids and battlegrounds" (medium and high; always on for light).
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

-- The first setup hands its answers over in one go: refresh rate, tier, frame-rate target
-- and scale relief (answers.hz, tier, fpsTarget, scaleRelief). The caller has stored the
-- undo step. The profile in use stays; a first run starts on the first profile (City inside
-- a capital when the automatic mode is on). Returns the profile applied.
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
	-- Only when a profile had written the flat values: on a first run they are the player's own.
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

---------------------------------------------------------------------------
-- Default profile, FPS cap, Hz and dynamic scale
---------------------------------------------------------------------------

-- Default profile: the one used on login and when leaving a capital.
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
	-- Choosing a profile by hand is as good as finishing the first setup.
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

-- Caps that last a whole number of refreshes at the current refresh rate (20 to 200).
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
	-- Re-apply the active profile: maxFPS and, with dynamic scale, targetFPS follow the cap.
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

---------------------------------------------------------------------------
-- Renderer options (never automatic)
---------------------------------------------------------------------------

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

-- Returns rows { name, label, value, start }, whether all of them are on, and whether a
-- restart is needed (some value differs from the one this session started with).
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

---------------------------------------------------------------------------
-- Lab savings layer (db.overrides)
-- Applied AFTER every profile (also when switching to City automatically, when loading a
-- saved setup and when undoing), so it wins over the profile values. db.overrideBase keeps
-- what was underneath, to give it back when the saving is removed.
---------------------------------------------------------------------------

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

-- "Soft shadows (0), Volumetric fog (0)" (or "none").
function P.OverridesText()
	local db = ns.db
	local parts = {}
	for _, name in ipairs(OverrideNames()) do
		local label = ns.Lab and ns.Lab.Label(name) or name
		parts[#parts + 1] = ("%s (%s)"):format(label, Cvar.Text(db.overrides[name]))
	end
	return #parts > 0 and table.concat(parts, ", ") or L.OVERRIDES_NONE
end

-- updateBase: records what the profile or the game left in each setting before the layer.
function P.ApplyOverrides(updateBase, action)
	local db = ns.db
	if not db or type(db.overrides) ~= "table" or next(db.overrides) == nil then
		return { changed = 0, same = 0, failed = 0 }
	end
	local changes = {}
	for _, name in ipairs(OverrideNames()) do
		local value = db.overrides[name]
		if updateBase then
			local current = Cvar.Read(name)
			if current ~= nil and not Cvar.Equal(current, value) then
				db.overrideBase[name] = tostring(current)
			end
		end
		changes[#changes + 1] = { name, value }
	end
	return ns.ApplyChanges(changes, nil, action or L.ACTION_LAB_SAVINGS)
end

-- selected: name -> cheap value chosen. managed: the settings this call decides (the ones
-- from the last Lab run); those missing from selected stop being overridden.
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
