--- _shared/hotstrings/engine/matcher/app_gate.lua

--- ==============================================================================
--- MODULE: Hotstring Application Gate
--- DESCRIPTION:
--- Which loaded hotstrings are out in the application in front: those of a
--- language typed there (hotstrings/engine/language_conflicts.lua), where only the user's
--- own run every other one (catalogue/app_scope.lua), and what the magic key does
--- not end while the text is left alone (matcher/quiet_typing.lua). The matcher, its preview and the hotstring reminder ask the same question.
--- ==============================================================================

local AppScope = require("hotstrings.engine.catalogue.app_scope")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
local SentenceLanguage = require("hotstrings.engine.matcher.sentence_language")

local M = {}

-- « Je tape aussi en » (_shared/hotstrings/engine/language_conflicts.lua): the
-- set of languages in force for the application in front, nil while none is
-- typed. Module state, set by the one engine owner (the Linux daemon follows the
-- focus); macOS decides through its own would_fire and never sets it.
local _blocked_languages = nil

--- Sets the languages in force; nil or an empty set blocks nothing.
--- @param set table|nil language code -> true
function M.set_blocked_languages(set)
	_blocked_languages = (type(set) == "table" and next(set) ~= nil) and set or nil
end

--- Whether a mapping's `conflicts` tag meets the languages in force. An untagged
--- mapping or no typed language answers on the first test.
--- @param mapping table
--- @return boolean
local function language_blocked(mapping)
	local conflicts = mapping.conflicts
	if conflicts == nil or _blocked_languages == nil then return false end
	for i = 1, #conflicts do
		if _blocked_languages[conflicts[i]] then return true end
	end
	return false
end

-- hotstrings.personal_only_apps (hotstrings/engine/catalogue/app_scope.lua): whether only the
-- user's own mappings run in the application in front. Set with the languages above.
local _personal_only = false

--- Lets only the user's own mappings run, or every mapping again.
--- @param on boolean
function M.set_personal_only(on)
	_personal_only = on == true
end

--- Whether a mapping is out in the application in front: its languages are typed
--- there, the text is left alone, or it is not the user's own where only those run.
--- @param mapping table A mapping, or an entry of engine:opportunity_entries.
--- @return boolean
function M.blocks(mapping)
	if QuietTyping.silences(mapping) then return true end
	if _personal_only and not AppScope.is_personal(mapping) then return true end
	return language_blocked(mapping)
end

--- Whether a mapping that matched may act on this text. Every candidate of firing,
--- cascade and preview passes here (mapping_fires), so a blocked mapping is absent
--- there and a lower one can still win. One kept out for its languages alone acts
--- where the sentence is in another one (matcher/sentence_language.lua).
--- @param mapping table A loaded mapping.
--- @param buf_cps table Array of UTF-8 codepoint strings.
--- @param before_len number How many of them stand before the trigger.
--- @return boolean
function M.allows(mapping, buf_cps, before_len)
	if QuietTyping.silences(mapping) then return false end
	if _personal_only and not AppScope.is_personal(mapping) then return false end
	if not language_blocked(mapping) then return true end
	return SentenceLanguage.releases(table.concat(buf_cps, "", 1, before_len), mapping.conflicts)
end

return M
