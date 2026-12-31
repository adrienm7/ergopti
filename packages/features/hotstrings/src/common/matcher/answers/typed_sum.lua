--- common/hotstrings/engine/matcher/answers/typed_sum.lua

--- ==============================================================================
--- MODULE: Typed Sum (shared)
--- DESCRIPTION:
--- The result of the sum a text ends with, « = » included: « 12 + 30 = » gives
--- « 42 » (hotstrings.typed_sums). The macOS expander and the Linux daemon call it;
--- the AutoHotkey port (windows/hotstrings/engine/expander/typed_sum.ahk) and the
--- phone keyboards (Sum.java, Sum.swift) replay the same vectors,
--- common/tests/corpus/hotstrings/typed_sum.cases.json.
---
--- FEATURES & RATIONALE:
--- 1. Numbers, + − × ÷ and their look-alikes, powers (« 2^10 », « 5² », « 2**3 »),
---    factorials, parentheses, percents, functions and π, in their usual order:
---    « 80 + 10 % » is 88, as on a pocket calculator.
--- 2. What only looks like a sum gives nothing: a date, a time, a version,
---    « f(2) = », « 5 != », a lone number, a division by zero, both a comma and a
---    point (one of them parts the thousands, and nothing says which),
---    « 6/2(1+2) », which people read in two ways. A result nobody asked for costs
---    more than one that does not come.
--- 3. The text before « = » is cut into tokens, then read by descent: where a sum
---    begins is typed_sum/text.lua, its tokens typed_sum/tokens.lua, and its
---    functions typed_sum/functions.lua.
--- 4. Twelve significant digits, more than anyone reads at a glance; a result
---    longer than twice that is not written.
--- 5. A comma parts the decimals when the sum has one, or when it has neither
---    and the caller's language writes one.
--- 6. Which languages write a decimal comma, and the names of the functions, are
---    data, typed_sum.json, read by every driver.
--- 7. Pure and Lua 5.1 compatible (LuaJIT on Linux): no utf8 library, no bitwise
---    operator. The sum is computed in doubles, then twelve digits are kept.
--- ==============================================================================

local M = {}

local Text = require("hotstrings.engine.matcher.answers.typed_sum.text")
local Tokens = require("hotstrings.engine.matcher.answers.typed_sum.tokens")
local Functions = require("hotstrings.engine.matcher.answers.typed_sum.functions")

local DIGITS, NO_SUM = Functions.DIGITS, Functions.NO_SUM
local SPACES, chars_of = Text.SPACES, Text.chars_of
local fail, bounded = Functions.fail, Functions.bounded

-- The languages that write a decimal comma and the names of the functions, below common/.
local DATA_PATH = "hotstrings/data/typed_sum.json"

-- What DATA_PATH holds, once checked.
local _data = nil

-- What Java's String.trim takes away at both ends: the controls and the space.
local TRIMMED = "[%z\1- ]"

-- What « = » after a sum does (hotstrings.typed_sums): the result is offered until
-- a key takes it, it writes itself, or nothing happens.
M.MODE = { OFFER = "offer", WRITE = "write", OFF = "off" }

local CONSTANTS = { pi = 3.14159265358979323846, e = 2.71828182845904523536 }





-- ========================
-- ========================
-- ======= 1/ Parse =======
-- ========================
-- ========================

local Parser = {}
Parser.__index = Parser

--- The kind of the next token.
function Parser:kind()
	local token = self.tokens[self.at]
	return token and token.kind
end

--- Goes past the next token when it is of this kind.
function Parser:take(kind)
	if self:kind() ~= kind then return false end
	self.at = self.at + 1
	return true
end

function Parser:call(name)
	self.worked = true
	if not self:take("(") then fail() end
	self.angles = self.angles + (Functions.ANGLES[name] and 1 or 0)
	local arguments = { self:terms() }
	while self:take(";") do arguments[#arguments + 1] = self:terms() end
	if not self:take(")") then fail() end
	self.angles = self.angles - (Functions.ANGLES[name] and 1 or 0)
	return Functions.call(name, arguments)
end

function Parser:root()
	self.worked = true
	local value = self:one()
	-- « √9! » is read in two ways.
	if self:kind() == "!" then fail() end
	return Functions.call("sqrt", { value })
end

function Parser:one()
	local token = self.tokens[self.at]
	if token == nil then fail() end
	self.at = self.at + 1
	if token.kind == "number" then return token.value end
	if token.kind == "π" then return CONSTANTS.pi end
	if token.kind == "constant" then return CONSTANTS[token.name] end
	if token.kind == "function" then return self:call(token.name) end
	if token.kind == "√" then return self:root() end
	if token.kind ~= "(" then fail() end
	local value = self:terms()
	if not self:take(")") then fail() end
	return value
end

--- One value and what touches it: « 5² », « 5! », « 30° ».
function Parser:raised()
	local value = self:one()
	local token = self.tokens[self.at]
	if self:take("superscript") then
		self.worked = true
		value = Functions.power(value, token.value)
	elseif self:take("!") then
		self.worked = true
		value = Functions.factorial(value)
	elseif self:take("°") then
		-- Outside a sine, « 20° » is a temperature.
		if self.angles == 0 then fail() end
		value = value * CONSTANTS.pi / 180
	end
	if not self:take("^") then return value end
	self.worked = true
	return Functions.power(value, self:signed())
end

function Parser:signed()
	if self:take("-") then return -self:signed() end
	return self:raised()
end

--- @param value number
--- @param of number|nil What a percent alone is taken from: « 80 + 10 % » is 88.
function Parser:percent(value, of)
	if not self:take("%") then return value end
	self.worked = true
	local part = value / 100
	if of == nil then return part end
	return bounded(of * part)
end

-- What a number multiplies without a sign when it touches it: « 2(3+4) », « 2π ».
local IMPLICIT = { ["("] = true, ["π"] = true, ["√"] = true, constant = true, ["function"] = true }

--- Whether a product without its sign comes next.
function Parser:is_implicit(divided)
	local token = self.tokens[self.at]
	if token == nil or not IMPLICIT[token.kind] then return false end
	-- « 6/2(1+2) » is 9 for some and 1 for others.
	if not token.tight or divided or self.tokens[self.at - 1].kind == "%" then fail() end
	return true
end

function Parser:factors(of)
	local value, alone, divided = self:signed(), true, false
	while true do
		if self:take("*") then
			value = bounded(value * self:percent(self:signed(), nil))
		elseif self:take("/") then
			divided = true
			local other = self:percent(self:signed(), nil)
			if other == 0 then fail() end
			value = bounded(value / other)
		elseif self:is_implicit(divided) then
			value = bounded(value * self:raised())
		else
			break
		end
		self.worked, alone = true, false
	end
	return self:percent(value, alone and of or nil)
end

function Parser:terms()
	local value = self:factors(nil)
	while self:kind() == "+" or self:kind() == "-" do
		local is_plus = self:take("+") or not self:take("-")
		self.worked = true
		local other = self:factors(value)
		value = bounded(Functions.settled(value, is_plus and other or -other))
	end
	return value
end





-- =========================
-- =========================
-- ======= 2/ Result =======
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

--- The value of the sum between two characters.
--- @return number value, table seen The decimal marks it holds; raises NO_SUM when it is none.
local function evaluate(t, from, finish, decimal_comma, names)
	local tokens, seen = Tokens.read(t, from, finish, decimal_comma, names)
	-- Both: one of them parts the thousands, and nothing says which.
	if (seen[","] and seen["."]) or Tokens.has_moment(tokens) then fail() end
	local parser = setmetatable({ tokens = tokens, at = 1, angles = 0, worked = false }, Parser)
	local value = parser:terms()
	if parser.at <= #tokens or not parser.worked then fail() end
	return value, seen
end

--- The result of the sum this text ends with, « = » included.
--- @param before string The text up to the cursor.
--- @param decimal_comma boolean Whether the user's language parts decimals with a
---   comma, used when the sum holds neither a comma nor a point.
--- @param names table M.names(read_json): name of a function in lower case -> function.
--- @return string|nil result Nil when the text ends with no sum.
function M.of(before, decimal_comma, names)
	if type(before) ~= "string" then error("typed_sum: the text must be a string", 2) end
	if type(decimal_comma) ~= "boolean" then error("typed_sum: decimal_comma must be a boolean", 2) end
	if type(names) ~= "table" then error("typed_sum: the names of the functions are missing", 2) end
	local t = chars_of((before:gsub("^" .. TRIMMED .. "+", ""):gsub(TRIMMED .. "+$", "")))
	if t[#t] ~= "=" then return nil end
	local from = Text.start(t, #t - 1, names)
	if from == nil then return nil end
	local ok, value, seen = pcall(evaluate, t, from, #t - 1, decimal_comma, names)
	if not ok then
		if value == NO_SUM then return nil end
		error(value, 0)
	end
	local result = plain(value)
	if #result > 2 * DIGITS then return nil end
	if seen[","] or (not seen["."] and decimal_comma) then result = result:gsub("%.", ",") end
	return result
end

--- The languages of the data, as a set.
local function languages_of(data)
	local languages = {}
	for _, language in ipairs(data.decimal_comma_languages) do
		if type(language) ~= "string" or language == "" then error("typed_sum: a language must be a code", 0) end
		languages[language] = true
	end
	return languages
end

--- The functions of the data by each of their names, in every language.
local function names_of(functions)
	local names = {}
	local function add(spelling, name)
		if (names[spelling] or name) ~= name then error("typed_sum: " .. spelling .. " names two functions", 0) end
		names[spelling] = name
	end
	for name in pairs(Functions.NAMES) do
		if type(functions[name]) ~= "table" then error("typed_sum: the function " .. name .. " has no name", 0) end
	end
	for name, by_language in pairs(functions) do
		if Functions.NAMES[name] == nil then error("typed_sum: no function is called " .. tostring(name), 0) end
		for _, spellings in pairs(by_language) do
			for _, spelling in ipairs(spellings) do add(spelling, name) end
		end
	end
	return names
end

--- The checked content of typed_sum.json: { languages = set, names = name -> function }.
--- @param data table Decoded common/hotstrings/data/typed_sum.json.
local function checked(data)
	if type(data) ~= "table" or data.schema_version ~= 1 or type(data.decimal_comma_languages) ~= "table" then
		error("typed_sum: decimal_comma_languages is missing", 0)
	end
	local languages = languages_of(data)
	if type(data.functions) ~= "table" then error("typed_sum: functions is missing", 0) end
	return { languages = languages, names = names_of(data.functions) }
end

--- The shipped data, read once.
local function shipped(read_json)
	if _data == nil then _data = checked(read_json(DATA_PATH)) end
	return _data
end

--- Whether this language writes a decimal comma: the shipped list, read once.
--- @param language string hotstrings.typography.language, the language the user
---   writes in; the interface language only says what the menus speak.
--- @param read_json function (path below common/) -> decoded document.
--- @return boolean
function M.decimal_comma(language, read_json)
	return shipped(read_json).languages[language] == true
end

--- The names of the functions in every language: « racine » and « sqrt » are one.
--- All are read whatever the user's language: people type the names they learned.
--- @param read_json function As in M.decimal_comma.
--- @return table names Name in lower case -> function, for M.of and M.written.
function M.names(read_json)
	return shipped(read_json).names
end

--- What a computer types right after « = »: the result, after the same space as
--- stands before « = », so « 12 + 30 = » reads « 12 + 30 = 42 » and « 12+30= »
--- reads « 12+30=42 ». A phone offers the result instead, and the user has typed
--- the space already.
--- @param before string The text up to the cursor, « = » included.
--- @param decimal_comma boolean As in M.of.
--- @param names table As in M.of.
--- @return string|nil written Nil when the text ends with no sum.
function M.written(before, decimal_comma, names)
	local result = M.of(before, decimal_comma, names)
	if result == nil then return nil end
	local chars = chars_of(before)
	local equals = #chars
	while equals > 0 and chars[equals] ~= "=" do equals = equals - 1 end
	local space = chars[equals - 1]
	return (SPACES[space] and space or "") .. result
end

--- The result alone, without the space written before it.
--- @param written string What M.written gave.
--- @return string
function M.result_of(written)
	local chars = chars_of(written)
	return SPACES[chars[1]] and written:sub(#chars[1] + 1) or written
end

--- Whether a value is one hotstrings.typed_sums accepts.
--- @param value any
--- @return boolean
function M.is_mode(value)
	return value == M.MODE.OFFER or value == M.MODE.WRITE or value == M.MODE.OFF
end

return M
