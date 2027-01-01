-- Evenframe: language selection.
-- English is the default on every client locale. Spanish ships with the addon and the player
-- chooses it in the panel or with /ef lang. A text missing in the chosen language falls back
-- to English; a key missing everywhere shows its own name instead of raising an error.

local _, ns = ...

ns.Locales = ns.Locales or {}

-- code: what the player types and what is saved. locale: the table in Locales/<locale>.lua.
local LANGUAGES = {
	{ code = "en", locale = "enUS" },
	{ code = "es", locale = "esES" },
}
local DEFAULT_CODE = "en"

local english = ns.Locales.enUS or {}
local chosen = english
local chosenCode = DEFAULT_CODE

ns.L = setmetatable({}, {
	__index = function(_, key)
		local text = chosen[key]
		if text == nil then
			text = english[key]
		end
		if text == nil then
			-- Tests hook this to fail on a key that no language defines.
			if ns.OnMissingText then
				ns.OnMissingText(key)
			end
			return tostring(key)
		end
		return text
	end,
	__newindex = function()
		error("ns.L is read-only", 2)
	end,
})

local function Find(code)
	for _, language in ipairs(LANGUAGES) do
		if language.code == code then
			return language
		end
	end
	return nil
end

function ns.IsLanguage(code)
	return Find(code) ~= nil
end

-- { { code = "en", name = "English" }, ... } in menu order. Each language names itself.
function ns.Languages()
	local list = {}
	for _, language in ipairs(LANGUAGES) do
		local texts = ns.Locales[language.locale] or {}
		list[#list + 1] = { code = language.code, name = texts.LANGUAGE_NAME or language.code }
	end
	return list
end

function ns.Language()
	return chosenCode
end

-- Switches the language of every text read from now on. Texts already placed on widgets
-- keep their language until the interface is reloaded.
function ns.SetLanguage(code)
	local language = Find(code) or Find(DEFAULT_CODE)
	chosenCode = language.code
	chosen = ns.Locales[language.locale] or english
	return chosenCode
end

ns.DEFAULT_LANGUAGE = DEFAULT_CODE
