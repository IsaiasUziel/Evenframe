-- Evenframe panel, Profiles page: the four profile cards, the default profile, the quality
-- tier, the raid option, the automatic modes and a status summary.
-- Layout (y from the top of the page): 0 heading - -20 and -94 cards - -176 default profile
-- -232 tier - -312 raid option - -338 automatic City - -364 dynamic scale - -408 status.

local _, ns = ...
local W, L, Panel = ns.W, ns.L, ns.Panel

local GOLD, GREY = W.HEX_GOLD, W.HEX_GREY
local INNER = Panel.INNER

local function Build(page)
	local P = ns.Profiles
	local ui = {}

	W.Label(page, L.PRO_HEADING, 0, 0)
	local hint = W.Text(page, W.FONT_MUTED, L.PRO_CLICK_HINT, nil, "RIGHT")
	hint:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -2)

	ui.cards = {}
	for index, id in ipairs(P.ORDER) do
		local def = P.DEF[id]
		local column, row = (index - 1) % 2, math.floor((index - 1) / 2)
		local card = W.Card(page, 250, 66, function()
			ns.UI.PickProfile(id)
		end)
		W.Place(card, page, column * 258, -20 - row * 74)
		card.id = id
		card.title:SetText(L[def.nameKey])
		card.desc:SetText(L[def.descKey])
		Panel.OneLine(card.desc)
		Panel.OneLine(card.info)
		W.Tooltip(card, L[def.nameKey], L[def.tipKey] .. (P.IsBase(id) and L.PRO_TIP_BASE or L.PRO_TIP_CITY))
		ui.cards[#ui.cards + 1] = card
	end

	local defaultLabel = W.Label(page, L.PRO_DEFAULT, 0, -176)
	local defaultHelp = W.Text(page, W.FONT_MUTED, L.PRO_DEFAULT_HELP)
	defaultHelp:SetPoint("LEFT", defaultLabel, "RIGHT", 8, 0)
	local options = {}
	for _, id in ipairs(P.BASES) do
		options[#options + 1] = { value = id, text = P.Name(id), tip = L[P.DEF[id].tipKey] .. L.PRO_DEFAULT_TIP }
	end
	ui.default = W.Choice(page, options, 120, 22, 6, function(id)
		P.SetDefault(id)
	end)
	ui.default:Place(0, -196)

	local tierLabel = W.Label(page, L.PRO_TIER, 0, -232)
	local tierHelp = W.Text(page, W.FONT_MUTED, L.PRO_TIER_HELP)
	tierHelp:SetPoint("LEFT", tierLabel, "RIGHT", 8, 0)
	local tiers = {}
	for _, id in ipairs(P.TIERS) do
		tiers[#tiers + 1] = { value = id, text = P.TierName(id), tip = function()
			return P.TierDescription(id) .. L.PRO_TIER_TIP
		end }
	end
	ui.tier = W.Choice(page, tiers, 120, 22, 6, function(id)
		P.SetTier(id)
	end)
	ui.tier:Place(0, -252)
	ui.tierText = W.Text(page, W.FONT_MUTED, nil, INNER)
	ui.tierText:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -280)

	ui.raid = W.Check(page, L.PRO_RAID, function(checked)
		P.SetRaidPreset(checked)
	end)
	W.Place(ui.raid, page, -2, -312)
	W.Tooltip(ui.raid, L.PRO_RAID_TITLE, L.PRO_RAID_TIP)

	ui.auto = W.Check(page, L.PRO_AUTO, function(checked)
		ns.Auto.Toggle(checked)
	end)
	W.Place(ui.auto, page, -2, -338)
	W.Tooltip(ui.auto, L.PRO_AUTO, L.PRO_AUTO_TIP)

	ui.dynamic = W.Check(page, L.PRO_DYNAMIC, function(checked)
		P.SetDynamic(checked)
	end)
	W.Place(ui.dynamic, page, -2, -364)
	W.Tooltip(ui.dynamic, L.PRO_DYNAMIC_TITLE, L.PRO_DYNAMIC_TIP)

	W.Separator(page, -398, INNER)
	ui.status = W.Text(page, W.FONT_SMALL, nil, INNER)
	ui.status:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -408)
	return ui
end

local function Refresh(ui)
	local db, P = ns.db, ns.Profiles
	for _, card in ipairs(ui.cards) do
		card:SetActive(card.id == db.active)
		local text = L.PRO_CARD_INFO:format(Panel.Percent(P.Scale(card.id)), P.Cap(card.id))
		if type(db.caps[card.id]) == "number" then
			text = text .. L.PRO_CARD_CUSTOM
		end
		if card.id == db.base then
			text = text .. L.PRO_CARD_DEFAULT
		end
		card.info:SetText(text)
	end
	ui.default:Set(db.base)
	ui.tier:Set(P.Tier())
	ui.tierText:SetText(P.TierDescription())
	ui.raid:SetChecked(P.RaidPreset())
	ui.raid:SetUsable(not P.RaidPresetForced())
	ui.auto:SetChecked(db.auto and true or false)
	ui.dynamic:SetChecked(db.dynamic and true or false)
	ui.dynamic:SetUsable(P.DynamicAvailable())

	local lines = {}
	if not db.setupDone then
		lines[#lines + 1] = GOLD .. L.PRO_SETUP_PENDING .. "|r"
	end
	if ns.Bench.IsRunning() then
		lines[#lines + 1] = GOLD .. L.PRO_MEASURING .. "|r"
	end
	if db.active then
		lines[#lines + 1] = L.PRO_ACTIVE:format(GOLD, P.Name(db.active), P.TierName(),
			Panel.Percent(ns.Cvar.Read("RenderScale")), P.Cap(db.active))
	else
		lines[#lines + 1] = GREY .. L.PRO_PAUSED .. "|r"
	end
	local current = db.currentSnapshot and ns.State.Find(db.currentSnapshot)
	local overrides = P.OverrideCount()
	lines[#lines + 1] = L.PRO_STATUS_DEFAULT:format(P.Name(db.base))
		.. (current and L.PRO_STATUS_SNAPSHOT:format(current.name) or "")
		.. (overrides > 0 and (overrides == 1 and L.PRO_STATUS_LAB_ONE or L.PRO_STATUS_LAB_MANY):format(overrides) or "")
	local last = db.last
	if type(last) == "table" and tonumber(last.fps) then
		lines[#lines + 1] = L.PRO_STATUS_LAST:format(tonumber(last.fps) or 0, tonumber(last.low) or 0,
			tonumber(last.stutter) or 0, P.Name(last.profile), Panel.When(last.t))
	end
	ui.status:SetText(table.concat(lines, "\n"))
end

Panel.Register({ id = "profiles", nameKey = "TAB_PROFILES", tipKey = "TAB_PROFILES_TIP", build = Build, refresh = Refresh })
