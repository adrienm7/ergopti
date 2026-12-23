--- _shared/hotstrings/engine/catalogue/caret_word.lua

--- ==============================================================================
--- MODULE: Word at the Caret (shared by macOS and Linux)
--- DESCRIPTION:
--- The word the caret is inside, or touches at its start or its end, from the
--- text on both sides of it. A new hotstring starts with it when nothing is
--- selected. The Windows driver mirrors the rule in
--- hotstrings/engine/expander/caret_word.ahk; one corpus holds the three
--- (_shared/tests/corpus/hotstrings/caret_word_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. A character is part of a word by the hotstrings' own rule, minus the
---    Unicode punctuation and spaces that rule lets through.
--- 2. An apostrophe or a hyphen between two such characters belongs to the word
---    (« aujourd’hui », « c’est-à-dire »); at its edge it is punctuation.
--- 3. A word cut by the end of the text that was read is no word: half a word
---    would be proposed as if it were whole.
--- 4. The last word typed (typed_word.lua) is found by this same rule.
--- ==============================================================================

local M = {}

local TextUtils = require("core.text.engine.utils_core")
local UnicodeCase = require("core.text.engine.unicode_case")

local CHARACTER = "[%z\1-\127\194-\244][\128-\191]*"

-- What stays inside a word: the apostrophes, the hyphens and the Catalan middle dot.
local JOINERS = {
	["'"] = true, ["\226\128\153"] = true, -- U+2019
	["-"] = true, ["\226\128\144"] = true, ["\226\128\145"] = true, -- U+2010, U+2011
	["\194\183"] = true, -- U+00B7
}

-- What accessibility puts in place of an image or a link (U+FFFC).
local EMBEDDED_OBJECT = "\239\191\188"

--- Whether a character is part of a word on its own.
--- @param character string|nil
--- @return boolean
local function is_word(character)
	if character == nil or character == EMBEDDED_OBJECT then return false end
	if character == "_" then return true end
	return TextUtils.is_hotstring_word_char(character) and not UnicodeCase.is_word_boundary(character)
end

--- Splits a text into characters.
--- @param text string
--- @param characters table|nil An array to append to.
--- @return table characters
local function split(text, characters)
	characters = characters or {}
	for character in text:gmatch(CHARACTER) do characters[#characters + 1] = character end
	return characters
end

--- The bounds of the word a position is inside or touches.
--- @param characters table
--- @param caret number How many characters precede the position.
--- @return number first
--- @return number last Under `first` when there is none.
local function bounds(characters, caret)
	local function belongs(at)
		return is_word(characters[at])
			or (JOINERS[characters[at]] == true and is_word(characters[at - 1]) and is_word(characters[at + 1]))
	end
	local first, last = caret + 1, caret
	while first > 1 and belongs(first - 1) do first = first - 1 end
	while last < #characters and belongs(last + 1) do last = last + 1 end
	return first, last
end

--- Finds the word at the caret.
--- @param around table { before = string, after = string (the text on each side of the
---   caret), cut_before = boolean, cut_after = boolean (more text exists beyond it) }
--- @return string|nil word
function M.find(around)
	local characters = split(around.before)
	local caret = #characters
	split(around.after, characters)
	local first, last = bounds(characters, caret)
	if last < first then return nil end
	if (first == 1 and around.cut_before) or (last == #characters and around.cut_after) then return nil end
	return table.concat(characters, "", first, last)
end

--- Finds the last word of a text, by the same rule.
--- @param text string
--- @param cut_before boolean Whether more text exists before it.
--- @return string|nil word
--- @return string|nil before The text before that word.
--- @return string|nil after What follows it, no word in it.
--- @return number|nil length The word's characters.
function M.last(text, cut_before)
	local characters = split(text)
	local caret = #characters
	while caret > 0 and not is_word(characters[caret]) do caret = caret - 1 end
	if caret == 0 then return nil end
	local first, last = bounds(characters, caret)
	if first == 1 and cut_before then return nil end
	return table.concat(characters, "", first, last), table.concat(characters, "", 1, first - 1),
		table.concat(characters, "", last + 1), last - first + 1
end

return M
