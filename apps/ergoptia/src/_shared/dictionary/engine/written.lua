--- _shared/dictionary/engine/written.lua

--- ==============================================================================
--- MODULE: What Is Written (Shared)
--- DESCRIPTION:
--- The rules on a written text that every computer applies: where the word judged at an
--- end of word stops, which words are no words to keep, which files hold the words of a
--- language. macOS and Linux run this file; Windows runs the AutoHotkey that
--- codegen-learned.cjs writes from it, so it stays within the small Lua of learned.lua.
--- ==============================================================================

local Host = require("dictionary.engine.learned_host")

local M = {}

local DIGITS = "0123456789"
local HEXADECIMAL = "0123456789abcdefABCDEF"
local SPACES = " \t\r\n"
local WAITING = ".:"

--- The text whose last word is judged at an end of word: the dots and colons that waited there are left out, since the
--- word before them is judged only now (service.lua correct()).
--- @param before string
--- @return string
function M.judged(before)
	local kept = Host.trim_end(before, WAITING)
	if kept == "" or Host.trim_end(kept, SPACES) ~= kept then return before end
	return kept
end

--- Whether a word has a digit: the user's words have none.
--- @param word string
--- @return boolean
function M.has_digit(word)
	return Host.has_any(word, DIGITS)
end

--- How the name of every file of words of a language begins; the digest of the file follows.
--- @param code string
--- @return string
function M.words_file_start(code)
	return "words-" .. code .. "-"
end

--- Whether a file holds words of a language, of any version.
--- @param name string
--- @param code string
--- @param ending string
--- @return boolean
function M.is_words_file(name, code, ending)
	local start = M.words_file_start(code)
	local digits = Host.length(name) - Host.length(start) - Host.length(ending)
	if digits < 1 or not Host.starts(name, start) then return false end
	local rest = Host.rest(name, Host.length(start))
	return Host.rest(rest, digits) == ending and Host.trim_end(Host.first(rest, digits), HEXADECIMAL) == ""
end

return M
