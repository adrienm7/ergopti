--- common/hotstrings/engine/matcher/answers/typed_sum/functions.lua

--- ==============================================================================
--- MODULE: Typed Sum Functions (shared)
--- DESCRIPTION:
--- The numbers a typed sum may reach, and its functions, powers and factorials
--- (typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. Computed in doubles: what a subtraction leaves past their precision is taken
---    away (`settled`), and a sine that should be zero is zero.
--- 2. What has no value raises NO_SUM, which the caller reads as « no sum ».
--- ==============================================================================

local M = {}

-- More digits than anyone reads at a glance.
local DIGITS = 12

-- The decimal digits a double holds for certain.
local PRECISION = 15

-- The largest magnitude a number or a step of the sum may reach, Swift Decimal's
-- 38 digits: beyond, the phones give nothing, so the computers do too.
local LARGEST = 1e38

-- Below this, a sine or a cosine is the zero its angle stands for.
local NEAR_ZERO = 1e-14

--- A failure the sum gives nothing for: a sign out of place, a division by zero.
local NO_SUM = {}

local function fail() error(NO_SUM, 0) end

--- The value, or a failure past LARGEST or where there is none.
local function bounded(value)
	if value ~= value or math.abs(value) >= LARGEST then fail() end
	return value
end

--- The value with the digits a double holds for certain.
local function certain(value)
	return tonumber(string.format("%." .. (PRECISION - 1) .. "e", value))
end

--- The sum of two terms, without what is left past the precision of the larger
--- one: « 0.1 + 0.2 - 0.3 » is 0 and « 1000000.1 - 1000000 » is 0.1.
local function settled(value, other)
	local total = value + other
	local largest = math.max(math.abs(value), math.abs(other))
	if largest == 0 then return total end
	local decimals = PRECISION - 1 - math.floor(math.log(largest) / math.log(10))
	if decimals <= 0 then return total end
	return tonumber(string.format("%." .. math.min(decimals, 2 * DIGITS + PRECISION) .. "f", total))
end

local function power(base, exponent)
	-- 0^0 has no value, a root of a negative number none here.
	if base == 0 and exponent <= 0 then fail() end
	if base < 0 and exponent ~= math.floor(exponent) then fail() end
	local value = bounded(base ^ exponent)
	-- Too small for a double.
	if value == 0 and base ~= 0 then fail() end
	return value
end

local function factorial(value)
	if value < 0 or value ~= math.floor(value) or value > 2 * PRECISION + 3 then fail() end
	local product = 1.0
	for factor = 2, value do product = product * factor end
	return bounded(product)
end

--- A sine or a cosine, its zeros exact.
local function wave(value)
	return math.abs(value) < NEAR_ZERO and 0.0 or value
end

--- The value rounded to `places` decimals, a half away from zero.
local function rounded(value, places)
	if places < 0 or places > DIGITS or places ~= math.floor(places) then fail() end
	local scale = 10.0 ^ places
	local size = math.floor(certain(math.abs(value) * scale) + 0.5) / scale
	return value < 0 and -size or size
end

local FUNCTIONS = {
	exp = function(a) return math.exp(a[1]) end,
	ln = function(a) return a[1] > 0 and math.log(a[1]) or fail() end,
	log = function(a) return a[1] > 0 and math.log(a[1]) / math.log(10) or fail() end,
	sqrt = function(a) return a[1] >= 0 and math.sqrt(a[1]) or fail() end,
	sin = function(a) return wave(math.sin(a[1])) end,
	cos = function(a) return wave(math.cos(a[1])) end,
	tan = function(a)
		local cosine = wave(math.cos(a[1]))
		return cosine ~= 0 and wave(math.sin(a[1])) / cosine or fail()
	end,
	abs = function(a) return math.abs(a[1]) end,
	round = function(a) return rounded(a[1], a[2] or 0) end,
	min = function(a)
		local least = a[1]
		for index = 2, #a do least = math.min(least, a[index]) end
		return least
	end,
	max = function(a)
		local most = a[1]
		for index = 2, #a do most = math.max(most, a[index]) end
		return most
	end,
}

-- The functions that take several arguments, which a comma can part.
local SEVERAL = { min = true, max = true, round = true }

-- How many arguments each takes, one when it is not here. « 5 min(3) » is no minimum.
local ARGUMENTS = { round = { 1, 2 }, min = { 2, math.huge }, max = { 2, math.huge } }

-- The functions of an angle, in radians unless « ° » is written.
local ANGLES = { sin = true, cos = true, tan = true }

--- The value of a function for its arguments.
--- @param name string A key of M.NAMES.
--- @param arguments table Its numbers.
--- @return number value Raises NO_SUM when there is none.
local function call(name, arguments)
	local bounds = ARGUMENTS[name] or { 1, 1 }
	if #arguments < bounds[1] or #arguments > bounds[2] then fail() end
	return bounded(FUNCTIONS[name](arguments))
end

M.DIGITS = DIGITS
M.PRECISION = PRECISION
M.LARGEST = LARGEST
M.NO_SUM = NO_SUM
M.NAMES = FUNCTIONS
M.SEVERAL = SEVERAL
M.ANGLES = ANGLES
M.fail = fail
M.bounded = bounded
M.settled = settled
M.power = power
M.factorial = factorial
M.call = call

return M
