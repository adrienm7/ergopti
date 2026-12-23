--- _shared/hotstrings/engine/template/number_words.lua

--- ==============================================================================
--- MODULE: Hotstring Template Numbers in Words
--- DESCRIPTION:
--- Writes a number or an amount in euros in words: `{clipboard|number_words:fr}`,
--- `{clipboard|amount_words:fr-CH}`. French has its three regional counts
--- (soixante-dix, septante, huitante) and English its two (with or without `and`
--- after the hundreds).
---
--- FEATURES & RATIONALE:
--- 1. The words are data of the registry (`number_words`, `number_words_variants`);
---    this module holds only the two grammars.
--- 2. French follows the traditional spelling a cheque uses: hyphens below one
---    hundred except around `et`, an `s` on `cents` and `quatre-vingts` only when
---    nothing but a noun follows (`deux cents millions`, `deux cent mille`).
--- 3. A language without a grammar is refused (`unsupported_language`), never
---    written in another one.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Numbers = require("hotstrings.engine.template.numbers")
local Util = require("hotstrings.engine.template.util")

local M = {}

local CENT_DIGITS = 2
-- Decimals read as one number in French (« virgule quatorze »); more are read digit by digit.
local SPOKEN_DECIMALS = 3
local EURO_SIGN = "€"




-- =============================================
-- =============================================
-- ======= 1/ Languages ========================
-- =============================================
-- =============================================

--- The word table of a language tag, its regional differences applied.
--- @param registry table
--- @param tag string Such as "fr", "fr-BE", "en-GB".
--- @return table|nil words
function M.words_for(registry, tag)
	local data = registry.data
	local variant = data.number_words_variants[tag]
	local base = data.number_words[variant and variant.language or tag:match("^%a+")]
	if not base then return nil end
	local tens = {}
	for index, word in ipairs(base.tens) do tens[index - 1] = word end
	for digit, word in pairs(variant and variant.tens or {}) do tens[tonumber(digit)] = word end
	return setmetatable({ tens = tens, hundred_and = variant ~= nil and variant.hundred_and == true }, { __index = base })
end




-- =============================================
-- =============================================
-- ======= 2/ French ===========================
-- =============================================
-- =============================================

--- French below one hundred. `ends` is true when a noun or nothing follows.
local function french_tens(words, number, ends)
	if number < #words.units then return words.units[number + 1] end
	local ten, unit = math.floor(number / 10), number % 10
	local name = words.tens[ten]
	if name == "" and ten >= 8 then
		-- Four twenties: `quatre-vingts`, `quatre-vingt-un`, `quatre-vingt-dix`.
		local stem = words.units[5] .. "-" .. words.tens[2]
		local rest = number - 80
		return rest == 0 and stem .. (ends and "s" or "") or stem .. "-" .. french_tens(words, rest, ends)
	end
	local rest = unit
	if name == "" then name, rest = words.tens[ten - 1], unit + 10 end
	if rest == 0 then return name end
	-- `vingt et un`, `soixante et onze`, but `dix-sept`.
	if unit == 1 and ten > 1 then return name .. " " .. words["and"] .. " " .. french_tens(words, rest, ends) end
	return name .. "-" .. french_tens(words, rest, ends)
end

local function french_hundreds(words, number, ends)
	local hundreds, rest = math.floor(number / 100), number % 100
	if hundreds == 0 then return french_tens(words, rest, ends) end
	local text = hundreds == 1 and words.hundred or words.units[hundreds + 1] .. " " .. words.hundred
	if rest == 0 then return text .. (hundreds > 1 and ends and "s" or "") end
	return text .. " " .. french_tens(words, rest, ends)
end

--- One group of three digits with its scale (0 is the units).
local function french_group(words, number, scale)
	if scale == 0 then return french_hundreds(words, number, true) end
	local name = words.scales[scale]
	if scale == 1 then return number == 1 and name or french_hundreds(words, number, false) .. " " .. name end
	return french_hundreds(words, number, true) .. " " .. name .. (number > 1 and "s" or "")
end




-- =============================================
-- =============================================
-- ======= 3/ English ==========================
-- =============================================
-- =============================================

local function english_tens(words, number)
	if number < #words.units then return words.units[number + 1] end
	local name, unit = words.tens[math.floor(number / 10)], number % 10
	return unit == 0 and name or name .. "-" .. words.units[unit + 1]
end

local function english_hundreds(words, number)
	local hundreds, rest = math.floor(number / 100), number % 100
	if hundreds == 0 then return english_tens(words, rest) end
	local text = words.units[hundreds + 1] .. " " .. words.hundred
	if rest == 0 then return text end
	return text .. (words.hundred_and and " " .. words["and"] or "") .. " " .. english_tens(words, rest)
end

local function english_group(words, number, scale, follows)
	local text = english_hundreds(words, number)
	if scale > 0 then return text .. " " .. words.scales[scale] end
	-- British `one thousand and five`.
	if follows and words.hundred_and and number < 100 then return words["and"] .. " " .. text end
	return text
end

local GROUP_RULES = { fr = french_group, en = english_group }




-- =============================================
-- =============================================
-- ======= 4/ Numbers and amounts ==============
-- =============================================
-- =============================================

--- A whole number (digits as text) in words.
--- @return string text
--- @return boolean scale_ends True when the last word is a noun such as `million`.
local function whole_words(words, digits)
	if digits == "0" then return words.units[1], false end
	local rule = GROUP_RULES[words.rules]
	local parts, scale_ends = {}, false
	local groups = math.ceil(#digits / 3)
	for scale = groups - 1, 0, -1 do
		local last = #digits - 3 * scale
		local number = tonumber(digits:sub(math.max(1, last - 2), last))
		if number > 0 then
			parts[#parts + 1] = rule(words, number, scale, #parts > 0)
			scale_ends = scale > 1
		end
	end
	return table.concat(parts, " "), scale_ends
end

--- The decimals in words, after the word for the mark.
local function decimal_words(words, decimals)
	local out = {}
	if words.rules == "fr" and #decimals <= SPOKEN_DECIMALS then
		local zeros, rest = decimals:match("^(0*)(%d*)$")
		for _ = 1, #zeros do out[#out + 1] = words.units[1] end
		if rest ~= "" then out[#out + 1] = (whole_words(words, rest)) end
	else
		for digit in decimals:gmatch("%d") do out[#out + 1] = words.units[tonumber(digit) + 1] end
	end
	return table.concat(out, " ")
end

--- The singular or plural of a currency word: French counts zero as singular.
local function noun(words, forms, digits)
	local singular = digits == "1" or (words.rules == "fr" and digits == "0")
	return singular and forms[1] or forms[2]
end

local function number_in_words(words, number)
	local text = (whole_words(words, number.whole))
	if number.decimals ~= "" then text = text .. " " .. words.point .. " " .. decimal_words(words, number.decimals) end
	return (number.negative and words.minus .. " " or "") .. text
end

local function amount_in_words(words, number)
	local cents = number.decimals:gsub("^0+", "")
	if cents == "" then cents = "0" end
	local parts = {}
	if number.whole ~= "0" or cents == "0" then
		local text, scale_ends = whole_words(words, number.whole)
		local unit = scale_ends and words.currency.unit_after_scale or noun(words, words.currency.unit, number.whole)
		parts[1] = text .. " " .. unit
	end
	if cents ~= "0" then parts[#parts + 1] = whole_words(words, cents) .. " " .. noun(words, words.currency.cent, cents) end
	return (number.negative and words.minus .. " " or "") .. table.concat(parts, " " .. words["and"] .. " ")
end

--- The amount without its euro sign or `EUR`; another currency stays and is refused.
local function without_euro(value)
	local text = Util.trim(value)
	for _, name in ipairs({ EURO_SIGN, "EUR" }) do
		if text:sub(1, #name) == name then return text:sub(#name + 1) end
		if text:sub(-#name) == name then return text:sub(1, -#name - 1) end
	end
	return text
end

--- Reads the number and the words of its language.
local function prepared(registry, filter, value, context)
	local words = M.words_for(registry, filter.language or context.lang)
	if not words then return nil, "unsupported_language" end
	local number, reason = Numbers.read(value, registry.limits, filter.mark or context.mark)
	if not number then return nil, reason end
	return number, nil, words
end

--- The filters of this module: name -> fn(registry, filter, value, context) -> value, reason.
M.FILTERS = {
	number_words = function(registry, filter, value, context)
		local number, reason, words = prepared(registry, filter, value, context)
		if not number then return nil, reason end
		return number_in_words(words, number)
	end,
	amount_words = function(registry, filter, value, context)
		local number, reason, words = prepared(registry, filter, without_euro(value), context)
		if not number then return nil, reason end
		if number.decimals:sub(CENT_DIGITS + 1):find("[1-9]") then return nil, "number_out_of_range" end
		return amount_in_words(words, Numbers.round(number, CENT_DIGITS))
	end,
}

return M
