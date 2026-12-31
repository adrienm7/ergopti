--- common/hotstrings/engine/matcher/answers/typed_sum/text.lua

--- ==============================================================================
--- MODULE: Typed Sum Text (shared)
--- DESCRIPTION:
--- What each character before « = » is in a sum, what its letters are, and where the
--- sum begins (typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. A letter belongs to a sum only as the name of a function before its
---    parenthesis, as a constant, as the exponent of « 1e3 », or as an « x » between
---    two numbers: the end of « prix » is no times sign.
--- 2. Where the walk back stops says as much as what it read: right after a name or
---    a number, or on an unknown « x », there is no sum at all.
--- ==============================================================================

local M = {}

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

-- The signs of a sum, each look-alike under the one the parser knows.
local OPERATORS = {
	["+"] = "+", ["-"] = "-", ["−"] = "-", ["–"] = "-", ["*"] = "*", ["×"] = "*", ["/"] = "/", ["÷"] = "/", [":"] = "/",
	["^"] = "^", ["%"] = "%", ["("] = "(", [")"] = ")", ["√"] = "√", ["π"] = "π",
}

-- What each superscript raises to.
local SUPERSCRIPTS = {
	["⁰"] = "0", ["¹"] = "1", ["²"] = "2", ["³"] = "3", ["⁴"] = "4", ["⁵"] = "5", ["⁶"] = "6", ["⁷"] = "7", ["⁸"] = "8",
	["⁹"] = "9", ["⁻"] = "-",
}

-- What follows a value at once, never on its own: « 5! », « 30° », « 5² ».
local AFTER_VALUE = { ["!"] = true, ["°"] = true }
for char in pairs(SUPERSCRIPTS) do AFTER_VALUE[char] = true end

-- What a value may begin with, beside a digit and a letter.
local BEFORE_VALUE = { ["."] = true, [","] = true, ["("] = true, ["√"] = true, ["π"] = true, ["-"] = true, ["−"] = true, ["–"] = true }

-- What parts the decimals.
local MARKS = { ["."] = true, [","] = true }

-- The space characters (Java's Character.isSpaceChar), U+0020 and the no-break
-- and typographic spaces a French text holds, and the tab (the phones' Swift
-- rule, the more useful one where Sum.java and Sum.swift differ).
local SPACES = {
	[" "] = true, ["\t"] = true, ["\194\160"] = true, ["\225\154\128"] = true, ["\226\128\168"] = true,
	["\226\128\169"] = true, ["\226\128\175"] = true, ["\226\129\159"] = true, ["\227\128\128"] = true,
}
for byte = 0x80, 0x8A do SPACES["\226\128" .. string.char(byte)] = true end





-- =============================
-- =============================
-- ======= 1/ Characters =======
-- =============================
-- =============================

--- Splits a UTF-8 text into its code points.
--- @param text string
--- @return table chars
local function chars_of(text)
	local chars = {}
	for char in text:gmatch(CODEPOINT) do chars[#chars + 1] = char end
	return chars
end

local function is_digit(char)
	return char ~= nil and char:match("^%d$") ~= nil
end

--- Whether a letter: a code point past ASCII is one unless it is a sign or a space.
local function is_letter(char)
	if char == nil or SPACES[char] or OPERATORS[char] then return false end
	if #char == 1 then return char:match("^%a$") ~= nil end
	local lead = char:byte(1)
	-- U+2000 to U+2BFF and U+3000 to U+303F hold punctuation, arrows and symbols;
	-- U+0080 to U+00BF the Latin-1 signs, « » ° and their kind.
	return not (lead == 0xE2 or lead == 0xC2 or (lead == 0xE3 and char:byte(2) == 0x80))
end

--- Whether this character ends a value, so that a sign may follow it at once.
local function ends_value(char)
	return is_digit(char) or char == ")" or char == "π" or AFTER_VALUE[char] == true
end

--- The index of the next character that is no space, from `at` on, by `step`.
local function past_spaces(t, at, step)
	while SPACES[t[at]] do at = at + step end
	return at
end





-- ========================
-- ========================
-- ======= 2/ Words =======
-- ========================
-- ========================

--- Whether a constant written in letters ends at `at`: « pi x 2 ».
local function ends_constant(t, at)
	local first = at
	while is_letter(t[first]) do first = first - 1 end
	local word = table.concat(t, "", first + 1, at)
	return word == "e" or word:lower() == "pi"
end

--- Whether the « x » at `at` stands between two numbers.
local function is_times(t, at)
	local before, after = past_spaces(t, at - 1, -1), t[past_spaces(t, at + 1, 1)]
	if not (ends_value(t[before]) or ends_constant(t, before)) then return false end
	return is_digit(after) or is_letter(after) or BEFORE_VALUE[after] == true
end

--- Whether the « e » at `at` is the exponent of the number it touches: « 1e3 », « 1,5E-3 ».
local function is_exponent(t, at)
	if not is_digit(t[at - 1]) then return false end
	local sign = OPERATORS[t[at + 1]]
	return is_digit(t[(sign == "-" or sign == "+") and at + 2 or at + 1])
end

--- What the run of letters from `first` to `last` is in a sum.
--- @param names table Name in lower case -> function.
--- @return string|nil kind "exponent", "times", "function" or "constant"; nil for a word.
--- @return string|nil name The function or the constant.
local function word_kind(t, first, last, names)
	local word = table.concat(t, "", first, last)
	local lower = word:lower()
	if lower == "e" and is_exponent(t, first) then return "exponent" end
	if word == "x" then return is_times(t, first) and "times" or nil end
	local after = t[last + 1]
	if after == "(" then
		local name = names[lower] or names[word]
		if name then return "function", name end
		return nil
	end
	if is_digit(after) then return nil end
	if lower == "pi" then return "constant", "pi" end
	-- « 2e » is « second » in French, and « E » is any capital.
	if word == "e" and not ends_value(t[first - 1]) then return "constant", "e" end
	return nil
end





-- ========================
-- ========================
-- ======= 3/ Start =======
-- ========================
-- ========================

--- Whether this character may stand in a sum by itself, whatever its neighbors.
local function is_plain(char)
	return is_digit(char) or SPACES[char] or MARKS[char] or OPERATORS[char] ~= nil
end

--- Whether the walk back goes past the letters from `first` to `last`.
--- @return boolean goes, boolean none Whether the text ends with no sum at all.
local function pass_word(t, first, last, names)
	if word_kind(t, first, last, names) ~= nil then return true, false end
	-- An « x » that multiplies nothing is an unknown: « 2x + 3 = ».
	if first == last and t[first] == "x" then return false, true end
	-- « sin (3+4) » and « 5 min (3+4) » are no functions, and no sum either.
	local word = table.concat(t, "", first, last)
	local is_named = (names[word:lower()] or names[word]) ~= nil
	return false, is_named and t[past_spaces(t, last + 1, 1)] == "("
end

-- How each parenthesis changes the depth of a walk back.
local DEPTHS = { [")"] = 1, ["("] = -1 }

--- How far back from `finish` goes what a sum may hold.
--- @return number|nil at The last index before it; nil when the text ends with no sum.
local function reach(t, finish, names)
	local at, depth = finish, 0
	while at > 0 do
		local char = t[at]
		if is_letter(char) then
			local last = at
			while is_letter(t[at - 1]) do at = at - 1 end
			local goes, none = pass_word(t, at, last, names)
			if none then return nil end
			if not goes then return last end
		elseif char == ";" then
			if depth <= 0 then return at end
		elseif AFTER_VALUE[char] then
			if not ends_value(t[at - 1]) then return at end
		elseif not is_plain(char) then
			return at
		end
		depth = depth + (DEPTHS[char] or 0)
		at = at - 1
	end
	return at
end

--- Whether the character at `at` belongs to the text before the sum: « Total : 12 + 3 = »,
--- the dash of a list. A comma or a point at once before a digit is that number's:
--- « .5 + 1 = ».
local function opens(t, at)
	local char = t[at]
	if SPACES[char] or char == ":" or char == ")" then return true end
	return SPACES[t[at + 1]] == true and (MARKS[char] or OPERATORS[char] == "-") or false
end

--- Where the sum the text ends with begins, its « = » at finish + 1.
--- @param t table The code points.
--- @param finish number The last code point before « = ».
--- @param names table Name in lower case -> function.
--- @return number|nil from Nil when a name or a number stands right before it.
local function sum_start(t, finish, names)
	local at = reach(t, finish, names)
	if at == nil then return nil end
	local from = at + 1
	while from <= finish and opens(t, from) do from = from + 1 end
	local before = t[from - 1]
	if before == "_" or is_digit(before) or is_letter(before) or SUPERSCRIPTS[before] then return nil end
	-- A lone « e » after a word is a letter of the text, not 2.718…
	if t[from] == "e" and is_letter(t[past_spaces(t, from - 1, -1)]) then return nil end
	return from
end

M.OPERATORS = OPERATORS
M.SUPERSCRIPTS = SUPERSCRIPTS
M.MARKS = MARKS
M.SPACES = SPACES
M.chars_of = chars_of
M.is_digit = is_digit
M.is_letter = is_letter
M.is_exponent = is_exponent
M.word_kind = word_kind
M.start = sum_start

return M
