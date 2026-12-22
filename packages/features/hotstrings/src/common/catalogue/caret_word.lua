--- _shared/hotstrings/engine/catalogue/caret_word.lua

--- ==============================================================================
--- MODULE: Word at the Caret (shared by macOS and Linux)
--- DESCRIPTION:
--- The word the caret is inside, or touches at its start or its end, from the
--- text on both sides of it. A new hotstring starts with it when nothing is
--- selected. The Windows driver mirrors the rule in
--- hotstrings/engine/catalogue/caret_word.ahk; one corpus holds the three
--- (_shared/tests/corpus/hotstrings/caret_word_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. A character is part of a word by the hotstrings' own rule, minus the
---    Unicode punctuation and spaces that rule lets through.
--- 2. An apostrophe or a hyphen between two such characters belongs to the word
---    (« aujourd’hui », « c’est-à-dire »); at its edge it is punctuation.
--- 3. A word cut by the end of the text that was read is no word: half a word
---    would be proposed as if it were whole.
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

--- Finds the word at the caret.
--- @param around table { before = string, after = string (the text on each side of the
---   caret), cut_before = boolean, cut_after = boolean (more text exists beyond it) }
--- @return string|nil word
function M.find(around)
	local characters = {}
	for character in around.before:gmatch(CHARACTER) do characters[#characters + 1] = character end
	local caret = #characters
	for character in around.after:gmatch(CHARACTER) do characters[#characters + 1] = character end

	local function belongs(at)
		return is_word(characters[at])
			or (JOINERS[characters[at]] == true and is_word(characters[at - 1]) and is_word(characters[at + 1]))
	end
	local first, last = caret + 1, caret
	while first > 1 and belongs(first - 1) do first = first - 1 end
	while last < #characters and belongs(last + 1) do last = last + 1 end
	if last < first then return nil end
	if (first == 1 and around.cut_before) or (last == #characters and around.cut_after) then return nil end
	return table.concat(characters, "", first, last)
end

return M
