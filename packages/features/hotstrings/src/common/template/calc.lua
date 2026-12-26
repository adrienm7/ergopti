--- _shared/hotstrings/engine/template/calc.lua

--- ==============================================================================
--- MODULE: Hotstring Template Calculator
--- DESCRIPTION:
--- The `calc` template variable: a safe arithmetic evaluator, parsed into a tree
--- and walked, never handed to a host `eval` or `load`. Numbers, `+ - * / % ^`,
--- unary signs, parentheses and the functions round, floor, ceil, abs, min, max
--- and sqrt.
---
--- FEATURES & RATIONALE:
--- 1. The syntax is checked when the template loads; division by zero, a root of
---    a negative number or a non-finite result is the `calc_error` refusal when
---    it runs.
--- 2. The result is rounded to ten decimals and printed without trailing zeros,
---    the same text in Lua, JavaScript and AutoHotkey.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local M = {}

local FUNCTIONS = { round = 1, floor = 1, ceil = 1, abs = 1, sqrt = 1, min = 0, max = 0 }
local DECIMALS = 10
-- A double holds this many digits faithfully: past them the decimals are noise
-- (1234567.89 printed with ten decimals reads 1234567.8899999999).
local SIGNIFICANT_DIGITS = 15
-- From this magnitude on, a double holds no half to round with.
local ROUNDING_CEILING = 2 ^ 52





-- =============================================
-- =============================================
-- ======= 1/ Parser ===========================
-- =============================================
-- =============================================

--- Parses an expression into a tree.
--- @param source string
--- @return table|nil tree
function M.parse(source)
	local text = source:gsub("%s+", "")
	local index = 1
	local parse_sum

	local function peek() return text:sub(index, index) end

	local function parse_atom()
		local character = peek()
		if character == "(" then
			index = index + 1
			local inner = parse_sum()
			if not inner or peek() ~= ")" then return nil end
			index = index + 1
			return inner
		end
		local number = text:match("^%d+%.?%d*", index) or text:match("^%.%d+", index)
		if number and number:sub(-1) ~= "." then
			index = index + #number
			return { t = "number", value = tonumber(number) + 0.0 }
		end
		local name = text:match("^%a+", index)
		if name and FUNCTIONS[name] and text:sub(index + #name, index + #name) == "(" then
			index = index + #name + 1
			local arguments = {}
			repeat
				local argument = parse_sum()
				if not argument then return nil end
				arguments[#arguments + 1] = argument
				local separator = peek()
				index = index + 1
				if separator ~= "," and separator ~= ")" then return nil end
			until separator == ")"
			if FUNCTIONS[name] > 0 and #arguments ~= FUNCTIONS[name] then return nil end
			return { t = "call", name = name, arguments = arguments }
		end
		return nil
	end

	local parse_unary

	local function parse_power()
		local base = parse_atom()
		if not base then return nil end
		if peek() == "^" then
			index = index + 1
			local exponent = parse_unary()
			if not exponent then return nil end
			return { t = "binary", op = "^", left = base, right = exponent }
		end
		return base
	end

	parse_unary = function()
		local character = peek()
		if character == "-" or character == "+" then
			index = index + 1
			local operand = parse_unary()
			if not operand then return nil end
			if character == "+" then return operand end
			return { t = "negate", operand = operand }
		end
		return parse_power()
	end

	local function parse_product()
		local left = parse_unary()
		while left and (peek() == "*" or peek() == "/" or peek() == "%") do
			local op = peek()
			index = index + 1
			local right = parse_unary()
			if not right then return nil end
			left = { t = "binary", op = op, left = left, right = right }
		end
		return left
	end

	parse_sum = function()
		local left = parse_product()
		while left and (peek() == "+" or peek() == "-") do
			local op = peek()
			index = index + 1
			local right = parse_product()
			if not right then return nil end
			left = { t = "binary", op = op, left = left, right = right }
		end
		return left
	end

	local tree = parse_sum()
	if not tree or index <= #text then return nil end
	return tree
end





-- =============================================
-- =============================================
-- ======= 2/ Evaluation =======================
-- =============================================
-- =============================================

--- Evaluates a tree to a number; nil on an arithmetic error.
local function evaluate(node)
	local kind = node.t
	if kind == "number" then return node.value end
	if kind == "negate" then
		local value = evaluate(node.operand)
		return value and -value
	end
	if kind == "call" then
		local values = {}
		for position, argument in ipairs(node.arguments) do
			values[position] = evaluate(argument)
			if values[position] == nil then return nil end
		end
		local name = node.name
		-- « + 0.0 »: Lua 5.4 rounds to a 64-bit integer, whose products wrap round.
		if name == "round" then return math.floor(values[1] + 0.5) + 0.0 end
		if name == "floor" then return math.floor(values[1]) + 0.0 end
		if name == "ceil" then return math.ceil(values[1]) + 0.0 end
		if name == "abs" then return math.abs(values[1]) end
		if name == "sqrt" then return values[1] >= 0 and math.sqrt(values[1]) or nil end
		local best = values[1]
		for position = 2, #values do
			if name == "min" and values[position] < best then best = values[position] end
			if name == "max" and values[position] > best then best = values[position] end
		end
		return best
	end
	local left, right = evaluate(node.left), evaluate(node.right)
	if left == nil or right == nil then return nil end
	local op = node.op
	if op == "+" then return left + right end
	if op == "-" then return left - right end
	if op == "*" then return left * right end
	if op == "^" then return left ^ right end
	if right == 0 then return nil end
	if op == "/" then return left / right end
	return math.fmod(left, right)
end

--- Prints a number: ten decimals and fifteen significant digits at most, no
--- trailing zeros, no exponent.
--- @param value number
--- @param integer_max number Below it an integral result prints without decimals (registry limits.calc_integer_max).
--- @return string
local function format(value, integer_max)
	local integer_digits = #string.format("%.0f", math.floor(math.abs(value)))
	local decimals = math.max(0, math.min(DECIMALS, SIGNIFICANT_DIGITS - integer_digits))
	-- Rounded here and never by the printing, whose exact halves differ between Lua
	-- 5.4 and LuaJIT: half up at a decimal, half away from zero on the whole number,
	-- the same text as AutoHotkey and JavaScript.
	local scale, rounded = 10 ^ decimals, value
	if math.abs(value) < ROUNDING_CEILING then
		if decimals > 0 then
			rounded = math.floor(value * scale + 0.5) / scale
		else
			rounded = math.floor(math.abs(value) + 0.5) * (value < 0 and -1 or 1)
		end
	end
	if rounded == 0 then return "0" end
	if rounded == math.floor(rounded) and math.abs(rounded) < integer_max then
		return string.format("%.0f", rounded)
	end
	local text = string.format("%." .. decimals .. "f", rounded)
	if decimals == 0 then return text end
	return (text:gsub("0+$", ""):gsub("%.$", ""))
end

--- Evaluates a parsed expression to its printed result.
--- @param tree table From `parse`.
--- @param integer_max number The registry's limits.calc_integer_max.
--- @return string|nil result
function M.run(tree, integer_max)
	local value = evaluate(tree)
	if value == nil or value ~= value or value == math.huge or value == -math.huge then return nil end
	return format(value, integer_max)
end

return M
