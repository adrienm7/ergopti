--- _shared/hotstrings/engine/template/numbers.lua

--- ==============================================================================
--- MODULE: Hotstring Template Numbers
--- DESCRIPTION:
--- Reads one number written by a person and writes it back for a language:
--- `{clipboard|number:fr,2}` turns `1234.5` into `1 234,50`. The words of a number
--- are in number_words.lua, over the same reading.
---
--- FEATURES & RATIONALE:
--- 1. Never a guess: `1,234` is one thousand in English and a decimal in French,
---    so it is refused as `ambiguous_number` until the pipeline says which mark
---    writes the decimals (`dot` or `comma`). Everything two readings agree on
---    (`1 234,5`, `1,234.56`, `1234.5`, `1.234.567`) is read without a hint.
--- 2. Text arithmetic: digits are kept as text, so no binary rounding can change
---    an amount and the three engines agree on fifteen digits.
--- 3. The separators of a language come from the registry's `locales`.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")

local M = {}

-- Spaces and apostrophes that only ever separate groups of digits.
local GROUP_SPACES = { [" "] = true, ["\194\160"] = true, ["\226\128\175"] = true, ["\226\128\137"] = true,
	["'"] = true, ["’"] = true }
local MINUS_SIGNS = { ["-"] = true, ["−"] = true }
local MARKS = { dot = ".", comma = "," }
local GROUP_DIGITS = 3




-- =============================================
-- =============================================
-- ======= 1/ Reading ==========================
-- =============================================
-- =============================================

--- Splits a text into digit runs and the separators between them.
--- @return table|nil runs
--- @return table|nil separators separators[i] stands after runs[i]; every space reads as " ".
local function tokens_of(text)
	local runs, separators, current = {}, {}, ""
	for _, character in ipairs(Util.chars(text)) do
		if character:match("^%d$") then
			current = current .. character
		else
			local separator = GROUP_SPACES[character] and " " or ((character == "." or character == ",") and character)
			if not separator then return nil end
			runs[#runs + 1] = current
			separators[#separators + 1] = separator
			current = ""
		end
	end
	runs[#runs + 1] = current
	return runs, separators
end

--- Whether digit runs are groups: by three, or the Indian two-two-three.
local function are_groups(runs, last)
	if #runs[1] < 1 or #runs[1] > GROUP_DIGITS or #runs[last] ~= GROUP_DIGITS then return false end
	local width = #runs[2]
	if width ~= GROUP_DIGITS and width ~= GROUP_DIGITS - 1 then return false end
	for index = 2, last - 1 do if #runs[index] ~= width then return false end end
	return last > 2 or width == GROUP_DIGITS
end

--- The decimal mark of a number, "" when it has none, or nil and the refusal.
local function decimal_mark(runs, separators, hint)
	local last = separators[#separators]
	if #separators == 0 then return "" end
	if hint then return last == hint and last or "" end
	if last == " " then return "" end
	-- Several separators: one repeated mark groups, a second kind is the decimal mark.
	if #separators > 1 then return separators[1] == last and "" or last end
	local leading = runs[1]
	if #runs[2] == GROUP_DIGITS and leading:match("^[1-9]%d?%d?$") then return nil, "ambiguous_number" end
	return last
end

--- Checks the group separators: one kind, regular groups.
local function whole_part(runs, separators, last)
	if last == 1 then return runs[1] end
	for index = 2, last - 1 do if separators[index] ~= separators[1] then return nil end end
	if not are_groups(runs, last) then return nil end
	return table.concat(runs, "", 1, last)
end

--- The digits on both sides of the decimal mark, or nil when they are no number.
local function parts_of(runs, separators, decimal)
	if decimal == "" then
		local whole = whole_part(runs, separators, #runs)
		return whole ~= "" and whole or nil, ""
	end
	local decimals, last = runs[#runs], #runs - 1
	-- The same mark cannot group the digits and write the decimals.
	if decimals == "" or separators[last - 1] == decimal then return nil end
	return whole_part(runs, separators, last), decimals
end

--- Splits the sign from the digits.
local function sign_of(text)
	local first = Util.chars(text)[1]
	if not first or not (MINUS_SIGNS[first] or first == "+") then return false, text end
	return first ~= "+", Util.trim(text:sub(#first + 1))
end

--- Reads a number.
--- @param value string The text, which must hold the number and nothing else.
--- @param limits table The registry limits.
--- @param mark string|nil "dot" or "comma": the mark that writes the decimals.
--- @return table|nil number { negative, whole, decimals } with digits as text, no leading zero.
--- @return string|nil reason A render refusal.
function M.read(value, limits, mark)
	local negative, text = sign_of(Util.trim(value))
	local runs, separators = tokens_of(text)
	if not runs then return nil, "bad_number" end
	local decimal, reason = decimal_mark(runs, separators, MARKS[mark])
	if not decimal then return nil, reason end
	local whole, decimals = parts_of(runs, separators, decimal)
	if not whole then return nil, "bad_number" end
	whole = whole:gsub("^0+", "")
	if whole == "" then whole = "0" end
	if #whole > limits.number_max_digits or #decimals > limits.number_max_decimals then
		return nil, "number_out_of_range"
	end
	return { negative = negative and (whole .. decimals):find("[1-9]") ~= nil, whole = whole, decimals = decimals }
end




-- =============================================
-- =============================================
-- ======= 2/ Writing ==========================
-- =============================================
-- =============================================

--- Adds one to a digit text: "199" -> "200".
local function increment(digits)
	local head, tail = digits:match("^(.-)(9*)$")
	local zeros = string.rep("0", #tail)
	if head == "" then return "1" .. zeros end
	return head:sub(1, -2) .. string.format("%d", tonumber(head:sub(-1)) + 1) .. zeros
end

--- Rounds half away from zero to a number of decimals; pads with zeros.
--- @param number table From `read`.
--- @param count integer
--- @return table number
function M.round(number, count)
	local missing = count - #number.decimals
	if missing >= 0 then
		return { negative = number.negative, whole = number.whole, decimals = number.decimals .. string.rep("0", missing) }
	end
	local kept = number.whole .. number.decimals:sub(1, count)
	if number.decimals:byte(count + 1) >= ("5"):byte() then kept = increment(kept) end
	local whole, decimals = kept:sub(1, #kept - count), kept:sub(#kept - count + 1)
	return { negative = number.negative and kept:find("[1-9]") ~= nil, whole = whole, decimals = decimals }
end

--- Groups the digits of a whole number.
local function grouped(whole, format)
	if #whole < GROUP_DIGITS + format.min_leading then return whole end
	local out = { whole:sub(-GROUP_DIGITS) }
	local rest = whole:sub(1, -GROUP_DIGITS - 1)
	while rest ~= "" do
		table.insert(out, 1, rest:sub(-format.secondary))
		rest = rest:sub(1, -format.secondary - 1)
	end
	return table.concat(out, format.group)
end

--- Writes a number with the separators of a language.
--- @param number table From `read` or `round`.
--- @param format table The `number` record of a locale.
--- @return string
function M.write(number, format)
	local text = grouped(number.whole, format)
	if number.decimals ~= "" then text = text .. format.decimal .. number.decimals end
	return (number.negative and "-" or "") .. text
end

--- The locale record of a language tag: the tag itself, else its language.
--- @param registry table
--- @param language string Such as "fr" or "fr-CH".
--- @return table|nil locale
function M.locale(registry, language)
	return registry.data.locales[language] or registry.data.locales[language:match("^%a+")]
end

--- The filters of this module: name -> fn(registry, filter, value, context) -> value, reason.
M.FILTERS = {
	number = function(registry, filter, value, context)
		local number, reason = M.read(value, registry.limits, filter.mark or context.mark)
		if not number then return nil, reason end
		if filter.decimals then number = M.round(number, filter.decimals) end
		return M.write(number, M.locale(registry, filter.language or context.lang).number)
	end,
}

return M
