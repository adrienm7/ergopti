--- common/hotstrings/engine/matcher/answers/typed_sum/tokens.lua

--- ==============================================================================
--- MODULE: Typed Sum Tokens (shared)
--- DESCRIPTION:
--- Cuts the text of a sum into numbers, names and signs (typed_sum.lua), and tells a
--- date or a time from a sum.
---
--- FEATURES & RATIONALE:
--- 1. Each token knows whether a space stands before it: « 2(3+4) » is a product and
---    « 2 (3+4) » is not, « 12/05/2024 » is a date and « 12 / 5 / 2 » is not.
--- 2. A space inside a number parts thousands only: « En 2024 12+3 = » is no sum of
---    202412.
--- ==============================================================================

local M = {}

local Text = require("hotstrings.engine.matcher.answers.typed_sum.text")
local Functions = require("hotstrings.engine.matcher.answers.typed_sum.functions")

local OPERATORS, SUPERSCRIPTS, MARKS, SPACES = Text.OPERATORS, Text.SUPERSCRIPTS, Text.MARKS, Text.SPACES
local is_digit, is_letter, fail = Text.is_digit, Text.is_letter, Functions.fail

-- An exponent longer than this is past LARGEST, and past what tonumber reads.
local EXPONENT_DIGITS = 3

-- How many digits a year has.
local YEAR = 4





-- =========================
-- =========================
-- ======= 1/ Tokens =======
-- =========================
-- =========================

-- How many digits stand between two spaces of a number.
local THOUSANDS = 3

--- Whether exactly three digits begin at `at`.
local function is_thousands(t, at)
	for index = at, at + THOUSANDS - 1 do
		if not is_digit(t[index]) then return false end
	end
	return not is_digit(t[at + THOUSANDS])
end

--- Appends a run of digits from `at`, with the thousands a space parts: a group
--- after a space holds three digits, the ones before it three at most.
--- @return number at Past the run.
local function read_digits(t, at, digits)
	local group = 0
	while true do
		if is_digit(t[at]) then
			digits[#digits + 1] = t[at]
			group, at = group + 1, at + 1
		elseif SPACES[t[at]] and group > 0 and group <= THOUSANDS and is_thousands(t, at + 1) then
			group, at = 0, at + 1
		else
			return at
		end
	end
end

--- Reads the decimals of the number at `at`, when it has some.
--- @return number at, boolean read Whether a decimal mark was read.
local function read_decimals(t, at, digits, seen)
	local mark, after = t[at], t[at + 1]
	if not MARKS[mark] or SPACES[after] then return at, false end
	seen[mark] = true
	if not is_digit(after) then return at + 1, true end
	digits[#digits + 1] = "."
	return read_digits(t, at + 1, digits), true
end

--- Reads the exponent at `at`, « e3 » or « E-3 ».
--- @return number at
local function read_exponent(t, at, digits)
	digits[#digits + 1] = "e"
	at = at + 1
	if not is_digit(t[at]) then
		digits[#digits + 1] = OPERATORS[t[at]]
		at = at + 1
	end
	local first = at
	while is_digit(t[at]) do
		digits[#digits + 1] = t[at]
		at = at + 1
	end
	if at - first > EXPONENT_DIGITS then fail() end
	return at
end

--- Reads the number at `at`.
--- @param is_part function (index) -> whether the comma there parts two arguments.
--- @return table token { kind, value, digits = its count when whole }, number at
local function read_number(t, at, seen, is_part)
	local digits = {}
	at = read_digits(t, at, digits)
	local whole = #digits
	local has_decimals, has_exponent = false, false
	if not is_part(at) then at, has_decimals = read_decimals(t, at, digits, seen) end
	if (t[at] == "e" or t[at] == "E") and Text.is_exponent(t, at) then
		at, has_exponent = read_exponent(t, at, digits), true
	end
	local written = table.concat(digits)
	-- A float on Lua 5.4 too, whose integers wrap around instead of growing.
	local value = tonumber(written) + 0.0
	-- « 1e-400 » is too small for a double, and no zero.
	if value >= Functions.LARGEST or (value == 0 and written:match("^[^e]*[1-9]")) then fail() end
	return { kind = "number", value = value, digits = not (has_decimals or has_exponent) and whole or 0 }, at
end

--- Reads the superscripts at `at` as one exponent.
local function read_superscript(t, at)
	local digits = {}
	while SUPERSCRIPTS[t[at]] do digits[#digits + 1] = SUPERSCRIPTS[t[at]]; at = at + 1 end
	local value = tonumber(table.concat(digits))
	if value == nil then fail() end
	return { kind = "superscript", value = value + 0.0 }, at
end

--- Reads the letters at `at`.
local function read_word(t, at, names)
	local last = at
	while is_letter(t[last + 1]) do last = last + 1 end
	local kind, name = Text.word_kind(t, at, last, names)
	if kind == "times" then return { kind = "*" }, last + 1 end
	if kind ~= "function" and kind ~= "constant" then fail() end
	return { kind = kind, name = name }, last + 1
end

--- Reads the sign at `at`.
local function read_sign(t, at, finish)
	local char = t[at]
	if char == "*" and t[at + 1] == "*" then return { kind = "^" }, at + 2 end
	-- « 5 != » compares, in every programming language.
	if char == "!" and at == finish then fail() end
	local kind = (char == "!" or char == "°" or char == ";") and char or OPERATORS[char] or fail()
	return { kind = kind, colon = char == ":" }, at + 1
end

--- What says whether the comma at an index parts two arguments: inside min, max and
--- round, when a space follows it or where the language writes a point; with a
--- semicolon it never does.
--- @param calls table For each open parenthesis, whether it is one of these functions'.
local function argument_commas(t, from, finish, decimal_comma, calls)
	for index = from, finish do
		if t[index] == ";" then return function() return false end end
	end
	return function(index)
		return t[index] == "," and calls[#calls] == true and (not decimal_comma or SPACES[t[index + 1]] == true)
	end
end

--- Follows the parentheses: which function each one belongs to.
local function follow_calls(calls, tokens, token)
	if token.kind == "(" then
		local before = tokens[#tokens]
		calls[#calls + 1] = before ~= nil and before.kind == "function" and Functions.SEVERAL[before.name] == true
	elseif token.kind == ")" then
		calls[#calls] = nil
	end
end

--- The tokens of the sum. `tight` says that no space stands before a token.
--- @param t table The code points; `from` and `finish` bound the sum.
--- @param decimal_comma boolean As typed_sum.lua's M.of.
--- @param names table Name in lower case -> function.
--- @return table tokens, table seen The decimal marks it holds: seen[","], seen["."].
function M.read(t, from, finish, decimal_comma, names)
	local tokens, seen, calls = {}, {}, {}
	local is_part = argument_commas(t, from, finish, decimal_comma, calls)

	local function next_token(at)
		local char = t[at]
		if is_part(at) then return { kind = ";" }, at + 1 end
		if is_digit(char) or (MARKS[char] and is_digit(t[at + 1])) then return read_number(t, at, seen, is_part) end
		if SUPERSCRIPTS[char] then return read_superscript(t, at) end
		if is_letter(char) then return read_word(t, at, names) end
		return read_sign(t, at, finish)
	end

	local at, tight = from, true
	while at <= finish do
		if SPACES[t[at]] then
			at, tight = at + 1, false
		else
			local token
			token, at = next_token(at)
			follow_calls(calls, tokens, token)
			token.tight, tight = tight, true
			tokens[#tokens + 1] = token
		end
	end
	return tokens, seen
end





-- ========================
-- ========================
-- ======= 2/ Dates =======
-- ========================
-- ========================

--- Whether the token at `at` and the `count` - 1 after it are written without a space.
local function are_tight(tokens, at, count)
	for index = at + 1, at + count - 1 do
		if not (tokens[index] and tokens[index].tight) then return false end
	end
	return true
end

--- Whether three numbers of these lengths are a date.
local function are_date(first, second, third, sign)
	if second > 2 then return false end
	if first == YEAR then return third <= 2 end
	if first > 2 then return false end
	-- « 12/05/24 » is one, « 12-5-24 » a subtraction.
	return third == YEAR or (sign == "/" and third == 2)
end

--- Whether a date or a time begins at this token: « 31/12/2026 », « 2026-12-31 »,
--- « 12:30 ». Three numbers parted by dashes are one only when one is a year.
local function is_moment(tokens, at)
	local function digits(index)
		return tokens[index] and tokens[index].digits or 0
	end
	local first, sign, second, third = digits(at), tokens[at + 1], digits(at + 2), digits(at + 4)
	if first == 0 or second == 0 or not are_tight(tokens, at, 3) then return false end
	if sign.colon then return first <= 2 and second == 2 end
	if sign.kind ~= "/" and sign.kind ~= "-" then return false end
	return third > 0 and tokens[at + 3].kind == sign.kind and are_tight(tokens, at, 5) and are_date(first, second, third, sign.kind)
end

--- Whether the sum holds a date or a time, which nobody wants divided.
function M.has_moment(tokens)
	for index = 1, #tokens do
		if is_moment(tokens, index) then return true end
	end
	return false
end

M.EXPONENT_DIGITS = EXPONENT_DIGITS

return M
