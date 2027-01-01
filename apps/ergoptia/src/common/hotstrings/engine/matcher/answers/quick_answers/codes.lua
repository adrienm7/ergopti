--- common/hotstrings/engine/matcher/answers/quick_answers/codes.lua

--- ==============================================================================
--- MODULE: Typed Codes (shared)
--- DESCRIPTION:
--- What a number in another base, a color, a throw of dice and a Roman numeral are,
--- as they are typed: « 0xFF », « #ff8800 », « rgb(255, 136, 0) », « 2d6 », « XIV »
--- (quick_answers/numbers.lua).
---
--- FEATURES & RATIONALE:
--- 1. A code is one part of a question: cut in two, « 1F » would be 1 and a letter.
--- 2. A numeral is Roman when it is the one that writes its number: « IIII » is none.
--- ==============================================================================

local M = {}

-- The longest one, « rgb(255, 255, 255) », and the character after it.
local LONGEST = 24

local LARGEST_LEVEL = 255

-- The digits of each base that has a prefix, by it.
local PREFIXED = { { "^0x(%x+)()", 16 }, { "^0b([01]+)()", 2 }, { "^0o([0-7]+)()", 8 } }

local HEX = 16

--- The color of three levels, nil when one is too large.
local function color(red, green, blue)
	if red > LARGEST_LEVEL or green > LARGEST_LEVEL or blue > LARGEST_LEVEL then return nil end
	return { color = { red, green, blue } }
end

--- « ff8800 », « f80 ».
local function hex_color(digits)
	if #digits == 3 then digits = digits:gsub("%x", "%0%0") end
	local red, green, blue = digits:match("^(%x%x)(%x%x)(%x%x)$")
	return red and color(tonumber(red, HEX), tonumber(green, HEX), tonumber(blue, HEX))
end

--- Each way to read a code at the start of a text, with where it ends.
local READERS = {
	function(text)
		for _, one in ipairs(PREFIXED) do
			local digits, past = text:match(one[1])
			if digits then return { value = tonumber(digits, one[2]), base = one[2] }, past end
		end
	end,
	function(text)
		local digits, past = text:match("^#(%x+)()")
		if digits then return hex_color(digits), past end
	end,
	function(text)
		local red, green, blue, past = text:match("^rgb%( *(%d+) *[, ] *(%d+) *[, ] *(%d+) *%)()")
		if red then
			local code = color(tonumber(red), tonumber(green), tonumber(blue))
			if code then code.is_levels = true end
			return code, past
		end
	end,
	function(text)
		local count, sides, past = text:match("^(%d*)d(%d+)()")
		if sides then
			return { dice = { tonumber(count) or 1, tonumber(sides) }, digits = count ~= "" and count .. "d" .. sides or nil }, past
		end
	end,
	function(text)
		local digits, past = text:match("^(%x+)()")
		if digits and digits:find("%d") and digits:find("%a") then return { digits = digits }, past end
	end,
}

--- The code typed at `at`.
--- @param t table The characters of the text.
--- @return table|nil code { value, base } | { color, is_levels } | { dice, digits } |
---   { digits }, which are of base sixteen.
--- @return number|nil at Past it.
function M.read(t, at, finish)
	local window = {}
	for index = at, math.min(finish, at + LONGEST) do
		window[#window + 1] = #t[index] == 1 and t[index]:lower() or "?"
	end
	local text = table.concat(window)
	for _, read in ipairs(READERS) do
		local code, past = read(text)
		if code and not text:find("^%w", past) then return code, at + past - 1 end
	end
	return nil
end

--- Writes a number in Roman numerals.
--- @param numerals table { { numeral, value } }, the largest first.
function M.to_roman(number, numerals)
	local written = {}
	for _, one in ipairs(numerals) do
		while number >= one[2] do
			written[#written + 1], number = one[1], number - one[2]
		end
	end
	return table.concat(written)
end

--- The number a word writes in Roman numerals.
--- @param largest number The largest one they write.
--- @return number|nil
local function from_roman(word, numerals, largest)
	word = word:upper()
	local number, at = 0, 1
	for _, one in ipairs(numerals) do
		while word:sub(at, at + #one[1] - 1) == one[1] do number, at = number + one[2], at + #one[1] end
	end
	if at <= #word or number == 0 or number > largest or M.to_roman(number, numerals) ~= word then return nil end
	return number
end

--- What a word without a digit may be: a Roman numeral, a number of base sixteen, or both.
--- @return table|nil code { roman, digits }
function M.of_word(word, numerals, largest)
	if not word:find("^%a+$") or word ~= word:upper() and word ~= word:lower() then return nil end
	local roman, digits = from_roman(word, numerals, largest), word:match("^%x+$")
	return (roman or digits) and { roman = roman, digits = digits } or nil
end

--- Writes a whole number in a base.
function M.to_base(number, base)
	local digits = {}
	repeat
		table.insert(digits, 1, ("0123456789ABCDEF"):sub(number % base + 1, number % base + 1))
		number = math.floor(number / base)
	until number == 0
	return table.concat(digits)
end

return M
