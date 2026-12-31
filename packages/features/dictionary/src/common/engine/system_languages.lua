--- common/dictionary/engine/system_languages.lua

--- ==============================================================================
--- MODULE: Languages Of The Computer (Shared)
--- DESCRIPTION:
--- The languages words are offered in when the user chose none: those the computer
--- itself is set to, as far as a release has words for them. macOS and Linux run this
--- file; Windows runs the AutoHotkey that codegen-learned.cjs writes from it, so it
--- stays within the small Lua of learned.lua.
---
--- FEATURES & RATIONALE:
--- 1. SYSTEM is a value of the setting and its default, so an empty list says « none »
---    and stays so.
--- 2. A choice made by hand wins: the languages of the computer are read only where
---    SYSTEM stands in the list.
--- 3. A computer in a language without words gets none: correcting its user in another
---    language would be worse than saying nothing.
--- ==============================================================================

local Host = require("dictionary.engine.learned_host")

local M = {}

local SYSTEM = "system"

--- The choice that follows the computer.
--- @return list<string>
function M.of_the_system()
	local chosen = {} --- @type list<string>
	Host.add(chosen, SYSTEM)
	return chosen
end

--- Whether a list has a text.
--- @param list list<string>
--- @param text string
--- @return boolean
function M.has(list, text)
	for i = 1, #list do
		if Host.item(list, i) == text then return true end
	end
	return false
end

--- Whether a choice follows the computer.
--- @param chosen list<string>
--- @return boolean
function M.follows(chosen)
	return M.has(chosen, SYSTEM)
end

--- What stands before a separator, or the whole text.
--- @param text string
--- @param separator string
--- @return string
function M.before(text, separator)
	return Host.item(Host.split(text, separator), 1)
end

--- The language of a locale name, whichever system wrote it: « fr_FR.UTF-8 », « pt-BR », « de@euro », « es ».
--- @param locale string
--- @return string
function M.language(locale)
	return M.before(M.before(M.before(M.before(locale, "-"), "_"), "."), "@")
end

--- The languages a choice means on this computer, each once, those of the computer in its own order.
--- @param chosen list<string>
--- @param locales list<string>
--- @param with_words list<string>
--- @return list<string>
function M.resolved(chosen, locales, with_words)
	local out = {} --- @type list<string>
	for i = 1, #chosen do
		local code = Host.item(chosen, i)
		if code ~= SYSTEM then
			Host.add_new(out, code)
		else
			for j = 1, #locales do
				local own = M.language(Host.item(locales, j))
				if M.has(with_words, own) then Host.add_new(out, own) end
			end
		end
	end
	return out
end

return M
