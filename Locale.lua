local _, ns = ...

ns.Locales = ns.Locales or {}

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

function ns.SetLanguage(code)
	local language = Find(code) or Find(DEFAULT_CODE)
	chosenCode = language.code
	chosen = ns.Locales[language.locale] or english
	return chosenCode
end

ns.DEFAULT_LANGUAGE = DEFAULT_CODE
