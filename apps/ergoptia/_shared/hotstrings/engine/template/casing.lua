--- _shared/hotstrings/engine/template/casing.lua

--- ==============================================================================
--- MODULE: Hotstring Template Letter Case
--- DESCRIPTION:
--- The text functions that change letters: sentence case, swapped case, the
--- programming cases (`snake`, `kebab`, `camel`, `pascal`, `constant`) and the
--- removal of accents. Each takes the current text and returns the new one.
---
--- FEATURES & RATIONALE:
--- 1. One word rule for the five programming cases: a word ends at a character
---    of the registry's `word_separators`, before a capital that follows a
---    small letter or a digit (`fooBar`), and before the last capital of a run
---    that starts a word (`HTTPServer` is `http server`).
--- 2. A name is plain: the five fold the accents as `slug` does (`Été` is
---    `ete`), and a letter of another script stays.
--- 3. A decomposed letter (`e` plus a combining accent, as macOS file names
---    hold) counts as one letter.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Case = require("core.text.engine.unicode_case")

local M = {}

local COMBINING_FIRST, COMBINING_LAST = 0x0300, 0x036F
local SENTENCE_ENDS = { ["."] = true, ["!"] = true, ["?"] = true, ["…"] = true }




-- =============================================
-- =============================================
-- ======= 1/ Characters =======================
-- =============================================
-- =============================================

--- Whether a character is a combining accent.
local function is_combining(character)
	local code = Util.codepoint(character)
	return code >= COMBINING_FIRST and code <= COMBINING_LAST
end

--- Whether a character has an uppercase or a lowercase form.
--- @param character string One UTF-8 character.
--- @return boolean
function M.is_letter(character)
	return Case.lower(character) ~= character or Case.upper(character) ~= character
end

--- Whether a character separates words.
local function is_separator(registry, character)
	local code = Util.codepoint(character)
	for _, range in ipairs(registry.data.word_separators) do
		if code >= range[1] and code <= range[2] then return true end
	end
	return false
end

--- The accent fold table (`é` -> `e`, `œ` -> `oe`), built once per registry.
local function fold_table(registry)
	if registry.fold then return registry.fold end
	local fold = {}
	for target, group in pairs(registry.data.slug_fold) do
		for _, character in ipairs(Util.chars(group)) do fold[character] = target end
	end
	registry.fold = fold
	return fold
end

--- The plain form of one character; `following` decides `Œuvre` -> `Oeuvre`.
local function plain_letter(fold, character, following)
	if fold[character] then return fold[character] end
	local small = Case.lower(character)
	local target = small ~= character and fold[small] or nil
	if not target then return character end
	if following and Case.upper(following) ~= following then
		return Case.upper(target:sub(1, 1)) .. target:sub(2)
	end
	return Case.upper(target)
end

--- Removes the accents of a text: `Œuvre à Łódź` becomes `Oeuvre a Lodz`.
--- @param registry table
--- @param value string
--- @return string
function M.unaccent(registry, value)
	local fold = fold_table(registry)
	local characters, out = Util.chars(value), {}
	for index, character in ipairs(characters) do
		if not is_combining(character) then
			out[#out + 1] = plain_letter(fold, character, characters[index + 1])
		end
	end
	return table.concat(out)
end




-- =============================================
-- =============================================
-- ======= 2/ Words of a name ==================
-- =============================================
-- =============================================

--- The class of a character for the word rule: separator, upper or other.
local function class_of(registry, character)
	if is_separator(registry, character) then return "separator" end
	return Case.lower(character) ~= character and "upper" or "other"
end

--- Whether a new word starts at a capital.
local function starts_word(classes, index)
	if classes[index] ~= "upper" then return false end
	if classes[index - 1] ~= "upper" then return true end
	return classes[index + 1] == "other"
end

--- Splits a text into the words of the programming cases, accents folded.
local function words_of(registry, value)
	local characters, classes = Util.chars(M.unaccent(registry, value)), {}
	for index, character in ipairs(characters) do classes[index] = class_of(registry, character) end
	local words, current = {}, {}
	local function close()
		if #current > 0 then words[#words + 1] = table.concat(current) end
		current = {}
	end
	for index, character in ipairs(characters) do
		if classes[index] == "separator" then
			close()
		else
			if starts_word(classes, index) then close() end
			current[#current + 1] = character
		end
	end
	close()
	return words
end

--- One word with a capital first letter and small others.
local function capital_word(word)
	local characters = Util.chars(Case.lower(word))
	characters[1] = Case.upper(characters[1])
	return table.concat(characters)
end

--- Joins the words of a text, each through a transform.
local function joined(registry, value, separator, transform)
	local words = words_of(registry, value)
	for index, word in ipairs(words) do words[index] = transform(word, index) end
	return table.concat(words, separator)
end




-- =============================================
-- =============================================
-- ======= 3/ Functions ========================
-- =============================================
-- =============================================

--- Capitalises the start of each sentence; every other letter becomes small.
local function sentence(value)
	local out, at_start, pending = {}, true, false
	for _, character in ipairs(Util.chars(Case.lower(value))) do
		if character == "\n" or character == "\r" or (pending and character:match("^[ \t\f\v]$")) then
			at_start = true
		elseif SENTENCE_ENDS[character] then
			pending = true
		elseif M.is_letter(character) or character:match("^%d$") then
			if at_start then character = Case.upper(character) end
			at_start, pending = false, false
		end
		out[#out + 1] = character
	end
	return table.concat(out)
end

local function swap_case(value)
	local out = {}
	for index, character in ipairs(Util.chars(value)) do
		local small = Case.lower(character)
		out[index] = small ~= character and small or Case.upper(character)
	end
	return table.concat(out)
end

--- The filters of this module: name -> fn(registry, filter, value).
M.FILTERS = {
	sentence = function(_, _, value) return sentence(value) end,
	swap_case = function(_, _, value) return swap_case(value) end,
	unaccent = function(registry, _, value) return M.unaccent(registry, value) end,
	snake = function(registry, _, value) return joined(registry, value, "_", Case.lower) end,
	kebab = function(registry, _, value) return joined(registry, value, "-", Case.lower) end,
	constant = function(registry, _, value) return joined(registry, value, "_", Case.upper) end,
	pascal = function(registry, _, value) return joined(registry, value, "", capital_word) end,
	camel = function(registry, _, value)
		return joined(registry, value, "", function(word, index)
			return index == 1 and Case.lower(word) or capital_word(word)
		end)
	end,
}

return M
