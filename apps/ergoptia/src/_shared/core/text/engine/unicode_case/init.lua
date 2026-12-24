--- _shared/core/text/engine/unicode_case/init.lua

--- ==============================================================================
--- MODULE: Unicode Case Conversion (shared)
--- DESCRIPTION:
--- Converts text with the complete Unicode default case mappings, generated
--- into core/text/engine/unicode_case/data.lua, and implements the selection case
--- actions' rules once for the macOS and Linux drivers. Lua's string.upper and
--- string.lower work on bytes and leave every non-ASCII letter unchanged, which
--- broke the selection transforms on both drivers.
---
--- FEATURES & RATIONALE:
--- 1. No locale, no subprocess: the table is pure data, so the result is the
---    same on every machine.
--- 2. One title-case rule, pinned by _shared/tests/corpus/text_case/vectors.json,
---    which the Windows suite replays against its own implementation too.
--- ==============================================================================

local M = {}

local Data = require("core.text.engine.unicode_case.data")
local Utf8 = require("core.lifecycle.engine.compat.utf8")

-- A lead byte and every continuation byte after it: one character on well-formed
-- text, a character followed by stray bytes (or a truncated one) otherwise.
local UTF8_RUN = "[%z\1-\127\194-\244][\128-\191]*"

--- Cuts a run to the length its lead byte announces, so the stray bytes of
--- malformed text do not hide the character before them.
--- @param run string One UTF8_RUN match.
--- @return string character
local function leading_character(run)
	local lead = run:byte(1)
	return run:sub(1, lead < 0xC2 and 1 or lead < 0xE0 and 2 or lead < 0xF0 and 3 or 4)
end

M.UNICODE_VERSION = Data.unicode_version

--- Whether text contains exactly one valid UTF-8 character.
--- @param text string
--- @return boolean
function M.is_single_character(text)
	-- The length is nil for malformed bytes and for a value that is not text.
	return Utf8.len(text) == 1
end

--- Whether a character ends a CapsWord word (Unicode whitespace or punctuation).
--- @param character string
--- @return boolean
function M.is_word_boundary(character)
	-- The table only holds whole characters, so no other check is needed.
	return Data.boundary[character] == true
end

--- Applies one generated mapping without changing invalid or uncased bytes.
--- @param text string
--- @param mapping table
--- @return string
local function apply(text, mapping)
	if type(text) ~= "string" then return "" end
	return (text:gsub(UTF8_RUN, function(run)
		local character = leading_character(run)
		local mapped = mapping[character]
		return mapped and mapped .. run:sub(#character + 1)
	end))
end

--- Converts text with Unicode default uppercase mappings.
--- @param text string
--- @return string
function M.upper(text)
	return apply(text, Data.upper)
end

--- Converts text with Unicode default lowercase mappings, including the
--- contextual Greek final sigma.
--- @param text string
--- @return string
function M.lower(text)
	if type(text) ~= "string" then return "" end
	local characters = {}
	for run in text:gmatch(UTF8_RUN) do
		characters[#characters + 1] = leading_character(run)
	end
	local function is_cased(character)
		return Data.cased[character] == true
	end
	local cased_before = {}
	local preceding_is_cased = false
	for index, character in ipairs(characters) do
		cased_before[index] = preceding_is_cased
		if not Data.case_ignorable[character] then
			preceding_is_cased = is_cased(character)
		end
	end
	local cased_after = {}
	local following_is_cased = false
	for index = #characters, 1, -1 do
		local character = characters[index]
		cased_after[index] = following_is_cased
		if not Data.case_ignorable[character] then
			following_is_cased = is_cased(character)
		end
	end
	local index = 0
	return (text:gsub(UTF8_RUN, function(run)
		index = index + 1
		local character = characters[index]
		local mapped = Data.lower[character]
		if character == "Σ" and cased_before[index] and not cased_after[index] then
			mapped = "ς"
		end
		return mapped and mapped .. run:sub(#character + 1)
	end))
end

--- Whether text contains a cased character that is not already uppercase.
--- @param text string
--- @return boolean
function M.has_lowercase(text)
	if type(text) ~= "string" then return false end
	for run in text:gmatch(UTF8_RUN) do
		if Data.upper[leading_character(run)] then return true end
	end
	return false
end

--- Converts text to title case. A word starts at the beginning of the text and
--- after whitespace or a dash, so "jean-pierre" becomes "Jean-Pierre". Other
--- punctuation before a word ("«", "(", a quote) is kept and does not consume
--- the capital; an apostrophe inside a word does not start a new one, so
--- "l'été" becomes "L'été". A digit or symbol that starts a word ends the word
--- start: "3e" stays "3e".
--- @param text string
--- @return string
function M.title(text)
	if type(text) ~= "string" then return "" end
	local at_word_start = true
	-- Returning nothing keeps the run as it is.
	return (M.lower(text):gsub(UTF8_RUN, function(run)
		local character = leading_character(run)
		if Data.word_separator[character] then
			at_word_start = true
			return
		end
		if not at_word_start or Data.boundary[character] then return end
		at_word_start = false
		local mapped = Data.title[character]
		return mapped and mapped .. run:sub(#character + 1)
	end))
end

--- The uppercase toggle: uppercase when any character can still be
--- uppercased, lowercase otherwise, so pressing the action twice undoes it.
--- @param text string
--- @return string
function M.toggle_upper(text)
	if M.has_lowercase(text) then return M.upper(text) end
	return M.lower(text)
end

--- The title-case toggle: lowercase when the text is already in title case,
--- title case otherwise.
--- @param text string
--- @return string
function M.toggle_title(text)
	local titled = M.title(text)
	if titled == text then return M.lower(text) end
	return titled
end

return M
