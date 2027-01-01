--- common/hotstrings/engine/matcher/answers/quick_answers/number_forms.lua

--- ==============================================================================
--- MODULE: How a Number Is Written (shared)
--- DESCRIPTION:
--- Answers « 255 en hexa = », « 0xFF = », « XIV romain = » and « #ff8800 en rgb = »
--- (quick_answers/numbers.lua).
---
--- FEATURES & RATIONALE:
--- 1. A number whose base is not named shows it, « 1010₂ ».
--- 2. « DC en décimal » is 600 and 220: it gives nothing.
--- ==============================================================================

local M = {}

local Codes = require("hotstrings.engine.matcher.answers.quick_answers.codes")
local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local Parts = require("hotstrings.engine.matcher.answers.quick_answers.number_parts")

local LINK = Lexicon.KIND.LINK
local DECIMAL, HEX, BINARY = 10, 16, 2

-- A larger whole number has digits a computer does not keep.
local LARGEST = 2 ^ 53

local PERCENT = 100
local LARGEST_LEVEL, DEGREES_A_SIDE = 255, 60

local OF_NUMBER = Parts.shape({ numbers = 1, bases = 2 }, "roman", "of")
local OF_CODE = Parts.shape({ codes = 1, bases = 2 }, "roman", "of")
local OF_ROMAN = Parts.shape({ codes = 1, bases = 1 }, "roman")
local OF_COLOR = Parts.shape({ codes = 1, bases = 1 }, "rgb", "hsl", "of", "from", "to")

local SUBSCRIPTS = { ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["6"] = "₆", ["8"] = "₈" }

--- « 1010₂ »
local function with_base(digits, base)
	return digits .. tostring(base):gsub("%d", SUBSCRIPTS)
end

local function is_whole(value) return value ~= nil and value % 1 == 0 and value >= 0 and value <= LARGEST end

--- The base a number is typed in and the one it is asked in, where two are named.
local function two_bases(asked, source)
	local one, other = asked.bases[1], asked.bases[2]
	local is_one_asked, is_other_asked = one.before == LINK, other.before == LINK
	if is_one_asked == is_other_asked then
		-- « convert binary 1010 decimal »: the one that touches the number is its own.
		is_one_asked, is_other_asked = math.abs(one.at - source.at) > 1, math.abs(other.at - source.at) > 1
		if is_one_asked == is_other_asked then is_one_asked = false end
	end
	if is_one_asked then return other.base, one.base end
	return one.base, other.base
end

--- The base digits are typed in, and the one they are asked in.
local function bases_of(asked, source, digits)
	local has_letters, named = digits:find("%a") ~= nil, asked.bases[1]
	if #asked.bases == 2 then return two_bases(asked, source) end
	if asked.has.roman then return named and named.base or has_letters and HEX or DECIMAL, nil end
	if named == nil then return nil end
	if has_letters then return HEX, named.base == HEX and DECIMAL or named.base end
	-- « 1010 binaire »: the number is binary; « 255 hexa »: it is asked in base sixteen.
	if named.base == BINARY and named.before ~= LINK and named.after ~= LINK and not digits:find("[^01]") then return BINARY, DECIMAL end
	return DECIMAL, named.base
end

--- The digits a question holds, nil when they may be no digits.
local function digits_of(asked, source)
	local code = source.code
	if code == nil then return source.typed end
	-- « DC en décimal » is 600 and 220.
	if code.roman and (asked.has.roman or #asked.bases < 2) then return nil end
	return code.digits
end

--- The number of a question about the way it is written: its value, its base and the base asked.
local function source_of(asked)
	local source = asked.numbers[1] or asked.codes[1]
	local code = source.code
	if code and code.value then
		local named = asked.bases[1]
		if #asked.bases > 1 then return nil end
		return code.value, code.base, named and named.base or DECIMAL, string.upper(Codes.to_base(code.value, code.base))
	end
	local digits = digits_of(asked, source)
	if digits == nil or not digits:find("^%x+$") then return nil end
	local from, to = bases_of(asked, source, digits)
	if from == nil then return nil end
	return tonumber(digits, from), from, to, digits:upper()
end

--- « 255 en hexa », « 0xFF », « 2027 en chiffres romains ».
function M.spelling(asked, prepared)
	local rule = prepared.rule
	if not (Parts.fits(asked, OF_NUMBER) or Parts.fits(asked, OF_CODE)) then return nil end
	local value, from, to, digits = source_of(asked)
	if not is_whole(value) or from == to then return nil end
	local shown = from ~= DECIMAL and with_base(digits, from) or nil
	if asked.has.roman then
		if value == 0 or value > rule.largest_roman then return nil end
		return Codes.to_roman(value, rule.roman), shown
	end
	return (rule.prefixes[tostring(to)] or "") .. Codes.to_base(value, to), shown
end

--- « XIV romain en chiffres », « MMXXVII en nombre ».
function M.roman(asked)
	if not Parts.fits(asked, OF_ROMAN) then return nil end
	local value, named = asked.codes[1].code.roman, asked.bases[1]
	if value == nil or named and named.base ~= DECIMAL or not (named or asked.has.roman) then return nil end
	if not asked.has.roman and asked.codes[1].code.digits then return nil end
	return tostring(value)
end

--- The hue, the saturation and the lightness of a color.
local function hsl_of(levels)
	local red, green, blue = levels[1] / LARGEST_LEVEL, levels[2] / LARGEST_LEVEL, levels[3] / LARGEST_LEVEL
	local most, least = math.max(red, green, blue), math.min(red, green, blue)
	local light, range = (most + least) / 2, most - least
	if range == 0 then return 0, 0, light end
	local hue = most == red and ((green - blue) / range) % 6 or most == green and (blue - red) / range + 2 or (red - green) / range + 4
	return hue * DEGREES_A_SIDE, range / (1 - math.abs(2 * light - 1)), light
end

--- « #ff8800 en rgb », « rgb(255, 136, 0) en hexa ».
function M.color(asked)
	if not Parts.fits(asked, OF_COLOR) then return nil end
	local code, named = asked.codes[1].code, asked.bases[1]
	if code.color == nil or named and named.base ~= HEX then return nil end
	if asked.has.hsl then
		local hue, saturation, light = hsl_of(code.color)
		return string.format("hsl(%.0f, %.0f%%, %.0f%%)", hue, saturation * PERCENT, light * PERCENT)
	end
	-- « couleur de fond : #F5F5F5 » asks for nothing.
	if not named and not asked.has.rgb then return nil end
	local red, green, blue = code.color[1], code.color[2], code.color[3]
	if code.is_levels then return string.format("#%02X%02X%02X", red, green, blue) end
	if named then return nil end
	return string.format("rgb(%d, %d, %d)", red, green, blue)
end

return M
