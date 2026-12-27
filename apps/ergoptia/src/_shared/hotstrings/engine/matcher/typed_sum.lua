--- _shared/hotstrings/engine/matcher/typed_sum.lua

--- ==============================================================================
--- MODULE: Typed Sum (shared)
--- DESCRIPTION:
--- The result of the sum a text ends with, « = » included: « 12 + 30 = » gives
--- « 42 » (hotstrings.typed_sums_enabled). The macOS expander and the Linux daemon
--- call it; the AutoHotkey port (windows/hotstrings/engine/expander/typed_sum.ahk)
--- and the phone keyboards (Sum.java, Sum.swift) replay the same vectors,
--- _shared/tests/corpus/hotstrings/typed_sum_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Numbers, + − × ÷ and their look-alikes, parentheses and percents, in their
---    usual order: « 80 + 10 % » is 88, as on a pocket calculator.
--- 2. What only looks like a sum gives nothing: a date, a version, « f(2) = »,
---    a lone number, a division by zero, both a comma and a point (one of them
---    parts the thousands, and nothing says which).
--- 3. Twelve significant digits, more than anyone reads at a glance; a result
---    longer than twice that is not written.
--- 4. A comma parts the decimals when the sum has one, or when it has neither
---    and the caller's language writes one.
--- 5. Which languages write a decimal comma is data, typed_sum.json, read by
---    every driver.
--- 6. Pure and Lua 5.1 compatible (LuaJIT on Linux): no utf8 library, no bitwise
---    operator; the result is computed in doubles, then rounded to twelve
---    significant digits, which hides their binary error.
--- ==============================================================================

local M = {}

-- The languages that write a decimal comma, below _shared/.
local DATA_PATH = "hotstrings/data/typed_sum.json"

-- The languages read from DATA_PATH, once.
local _comma_languages = nil

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

-- More digits than anyone reads at a glance.
local DIGITS = 12

-- The signs of a sum. « x » is a times sign only between numbers, which the walk
-- back below ensures: what follows a letter is no sum.
local PLUS = { ["+"] = true }
local MINUS = { ["-"] = true, ["−"] = true, ["–"] = true }
local TIMES = { ["*"] = true, ["×"] = true, ["x"] = true }
local DIVIDE = { ["/"] = true, ["÷"] = true, [":"] = true }

-- The other characters a sum may hold.
local PARTS = { ["."] = true, [","] = true, ["("] = true, [")"] = true, ["%"] = true }

-- The space characters (Java's Character.isSpaceChar), U+0020 and the no-break
-- and typographic spaces a French text holds, and the tab (the phones' Swift
-- rule, the more useful one where Sum.java and Sum.swift differ).
local SPACES = {
	[" "] = true, ["\t"] = true, ["\194\160"] = true, ["\225\154\128"] = true, ["\226\128\168"] = true,
	["\226\128\169"] = true, ["\226\128\175"] = true, ["\226\129\159"] = true, ["\227\128\128"] = true,
}
for byte = 0x80, 0x8A do SPACES["\226\128" .. string.char(byte)] = true end

-- What opens the text before a sum: « Total : 12 + 3 = », a list's dash.
local OPENERS = { [":"] = true, [","] = true, ["."] = true, [")"] = true }

-- What Java's String.trim takes away at both ends: the controls and the space.
local TRIMMED = "[%z\1- ]"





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

--- Whether this character belongs to the text of a sum.
local function belongs(char)
	return is_digit(char) or PARTS[char] or PLUS[char] or MINUS[char] or TIMES[char]
		or DIVIDE[char] or SPACES[char] or false
end

--- Whether a letter or a digit: what stands before a sum makes it a name, « f(2) ».
--- A code point past ASCII counts as a letter unless it is a sign or a space.
local function is_letter_or_digit(char)
	if #char == 1 then return char:match("^%w$") ~= nil end
	if SPACES[char] or MINUS[char] or TIMES[char] or DIVIDE[char] then return false end
	local lead = char:byte(1)
	-- U+2000 to U+2BFF and U+3000 to U+303F hold punctuation, arrows and symbols.
	if lead == 0xE2 then return false end
	if lead == 0xE3 and char:byte(2) == 0x80 then return false end
	-- U+0080 to U+00BF: Latin-1 signs, « » ° and their kind.
	if lead == 0xC2 then return false end
	return true
end





-- ========================
-- ========================
-- ======= 2/ Parse =======
-- ========================
-- ========================

local Parser = {}
Parser.__index = Parser

--- A failure the sum gives nothing for: a sign out of place, a division by zero.
local NO_SUM = {}

local function fail() error(NO_SUM, 0) end

-- The largest magnitude a number or a step of the sum may reach, Swift Decimal's
-- 38 digits: beyond, the phones give nothing, so the computers do too.
local LARGEST = 1e38

--- The value, or a failure past LARGEST.
local function bounded(value)
	if value ~= value or math.abs(value) >= LARGEST then fail() end
	return value
end

function Parser:sign()
	return self.s[self.at]
end

function Parser:one()
	local sign = self:sign()
	if MINUS[sign] then
		self.at = self.at + 1
		return -self:one()
	end
	if sign == "(" then
		self.at = self.at + 1
		local value = self:terms()
		if self:sign() ~= ")" then fail() end
		self.at = self.at + 1
		return value
	end
	local digits, points = {}, 0
	while is_digit(self:sign()) or self:sign() == "." do
		if self:sign() == "." then points = points + 1 end
		digits[#digits + 1] = self:sign()
		self.at = self.at + 1
	end
	local number = table.concat(digits)
	if points > 1 or not number:find("%d") then fail() end
	-- A float on Lua 5.4 too, whose integers wrap around instead of growing.
	return bounded(tonumber(number) + 0.0)
end

--- @param value number
--- @param of number|nil What a percent alone is taken from: « 80 + 10 % » is 88.
function Parser:percent(value, of)
	if self:sign() ~= "%" then return value end
	self.at = self.at + 1
	self.worked = true
	local part = value / 100
	if of == nil then return part end
	return bounded(of * part)
end

function Parser:factors(of)
	local value = self:one()
	local alone = true
	local sign = self:sign()
	while TIMES[sign] or DIVIDE[sign] do
		self.at = self.at + 1
		self.worked = true
		alone = false
		local other = self:percent(self:one(), nil)
		if DIVIDE[sign] then
			if other == 0 then fail() end
			value = bounded(value / other)
		else
			value = bounded(value * other)
		end
		sign = self:sign()
	end
	return self:percent(value, alone and of or nil)
end

function Parser:terms()
	local value = self:factors(nil)
	local sign = self:sign()
	while PLUS[sign] or MINUS[sign] do
		self.at = self.at + 1
		self.worked = true
		local other = self:factors(value)
		if PLUS[sign] then value = bounded(value + other) else value = bounded(value - other) end
		sign = self:sign()
	end
	return value
end





-- =========================
-- =========================
-- ======= 3/ Result =======
-- =========================
-- =========================

--- The value rounded to DIGITS significant digits, written without an exponent
--- and without trailing zeros, as Java's BigDecimal.toPlainString.
--- @param value number A finite number.
--- @return string
local function plain(value)
	if value == 0 then return "0" end
	local negative = value < 0
	local mantissa, exponent = string.format("%." .. (DIGITS - 1) .. "e", math.abs(value)):match("^(%d%.?%d*)e([-+]%d+)$")
	local digits = mantissa:gsub("%.", "")
	local point = tonumber(exponent) + 1
	local text
	if point <= 0 then
		text = "0." .. string.rep("0", -point) .. digits
	elseif point >= #digits then
		text = digits .. string.rep("0", point - #digits)
	else
		text = digits:sub(1, point) .. "." .. digits:sub(point + 1)
	end
	if text:find("%.") then text = text:gsub("0+$", ""):gsub("%.$", "") end
	return (negative and "-" or "") .. text
end

--- Where the sum the text ends with begins, its « = » at finish + 1.
--- @param t table The code points.
--- @param finish number The last code point before « = ».
--- @return number|nil from Nil when a name or a number stands right before it.
local function sum_start(t, finish)
	local from = finish + 1
	while from > 1 and belongs(t[from - 1]) do from = from - 1 end
	-- « Total : 12 + 3 = », or a list whose lines begin with a dash.
	while from <= finish do
		local char = t[from]
		local apart = SPACES[t[from + 1]] and from + 1 <= finish
		if not (SPACES[char] or OPENERS[char] or (MINUS[char] and apart)) then break end
		from = from + 1
	end
	if from > 1 and is_letter_or_digit(t[from - 1]) then return nil end
	return from
end

--- The signs of the sum without its spaces, its commas read as points.
--- @return table signs, boolean comma, boolean point
local function sum_signs(t, from, finish)
	local s, comma, point = {}, false, false
	for index = from, finish do
		local char = t[index]
		if not SPACES[char] then
			if char == "," then comma = true; char = "." elseif char == "." then point = true end
			s[#s + 1] = char
		end
	end
	return s, comma, point
end

--- The value of the signs, or nil when they are no sum.
local function evaluate(s)
	local parser = setmetatable({ s = s, at = 1, worked = false }, Parser)
	local ok, value = pcall(parser.terms, parser)
	if not ok then
		if value == NO_SUM then return nil end
		error(value, 0)
	end
	if parser.at <= #s or not parser.worked then return nil end
	if value ~= value or value == math.huge or value == -math.huge then return nil end
	return value
end

--- The result of the sum this text ends with, « = » included.
--- @param before string The text up to the cursor.
--- @param decimal_comma boolean Whether the user's language parts decimals with a
---   comma, used when the sum holds neither a comma nor a point.
--- @return string|nil result Nil when the text ends with no sum.
function M.of(before, decimal_comma)
	if type(before) ~= "string" then error("typed_sum: the text must be a string", 2) end
	if type(decimal_comma) ~= "boolean" then error("typed_sum: decimal_comma must be a boolean", 2) end
	local t = chars_of((before:gsub("^" .. TRIMMED .. "+", ""):gsub(TRIMMED .. "+$", "")))
	if t[#t] ~= "=" then return nil end
	local from = sum_start(t, #t - 1)
	if from == nil then return nil end
	local s, comma, point = sum_signs(t, from, #t - 1)
	-- Both: one of them parts the thousands, and nothing says which.
	if comma and point then return nil end
	local value = evaluate(s)
	if value == nil then return nil end
	local result = plain(value)
	if #result > 2 * DIGITS then return nil end
	if comma or (not point and decimal_comma) then result = result:gsub("%.", ",") end
	return result
end

--- The languages that write a decimal comma, from the decoded typed_sum.json.
--- @param data table Decoded _shared/hotstrings/data/typed_sum.json.
--- @return table languages Set of hotstrings.typography.language values.
local function comma_languages(data)
	if type(data) ~= "table" or data.schema_version ~= 1 or type(data.decimal_comma_languages) ~= "table" then
		error("typed_sum: decimal_comma_languages is missing", 2)
	end
	local languages = {}
	for _, language in ipairs(data.decimal_comma_languages) do
		if type(language) ~= "string" or language == "" then error("typed_sum: a language must be a code", 2) end
		languages[language] = true
	end
	return languages
end

--- Whether this language writes a decimal comma: the shipped list, read once.
--- @param language string hotstrings.typography.language, the language the user
---   writes in; the interface language only says what the menus speak.
--- @param read_json function (path below _shared/) -> decoded document.
--- @return boolean
function M.decimal_comma(language, read_json)
	if _comma_languages == nil then _comma_languages = comma_languages(read_json(DATA_PATH)) end
	return _comma_languages[language] == true
end

--- What a computer types right after « = »: the result, after the same space as
--- stands before « = », so « 12 + 30 = » reads « 12 + 30 = 42 » and « 12+30= »
--- reads « 12+30=42 ». A phone offers the result instead, and the user has typed
--- the space already.
--- @param before string The text up to the cursor, « = » included.
--- @param decimal_comma boolean As in M.of.
--- @return string|nil written Nil when the text ends with no sum.
function M.written(before, decimal_comma)
	local result = M.of(before, decimal_comma)
	if result == nil then return nil end
	local chars = chars_of(before)
	local equals = #chars
	while equals > 0 and chars[equals] ~= "=" do equals = equals - 1 end
	local space = chars[equals - 1]
	return (SPACES[space] and space or "") .. result
end

return M
