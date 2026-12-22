--- _shared/hotstrings/engine/template/filters.lua

--- ==============================================================================
--- MODULE: Hotstring Template Filters
--- DESCRIPTION:
--- The text filters of `{value|filter|filter:argument}`: case, trimming, line and
--- word selection, URL encoding, slugs, replacement, the portable regex, the
--- `between` extraction, defaults and padding. Each filter takes the current
--- text and returns the new one; a filter that cannot finish (a regex over its
--- step budget) returns a refusal reason instead.
---
--- FEATURES & RATIONALE:
--- 1. Character-based: length, reverse, truncate and pad count Unicode code
---    points, never bytes.
--- 2. No silent failure: a `between` whose start marker is absent yields the
---    empty text, which the renderer turns into the `empty_value` refusal unless
---    the entry says `default` or `or_raw`.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Regex = require("hotstrings.engine.template.regex")
local Case = require("core.text.engine.unicode_case")
local UtilsCore = require("core.text.engine.utils_core")

local M = {}

local WORD_PATTERN = "[^ \t\r\n\f\v]+"





-- =============================================
-- =============================================
-- ======= 1/ Helpers ==========================
-- =============================================
-- =============================================

--- The accent fold table of the slug filter, built once per registry.
local function fold_table(registry)
	if registry.fold then return registry.fold end
	local fold = {}
	for target, group in pairs(registry.data.slug_fold) do
		for _, character in ipairs(Util.chars(group)) do fold[character] = target end
	end
	registry.fold = fold
	return fold
end

local function title_case(value)
	local out, at_start = {}, true
	for _, character in ipairs(Util.chars(value)) do
		if character:match("^[ \t\r\n\f\v%-]$") then
			out[#out + 1] = character
			at_start = true
		elseif at_start then
			out[#out + 1] = Case.upper(character)
			at_start = false
		else
			out[#out + 1] = Case.lower(character)
		end
	end
	return table.concat(out)
end

local function url_decode(value)
	return (value:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

--- Folds accents, lowers the case and joins the runs of letters and digits.
--- @param separator string "-" for slug, "_" for snake.
local function joined(registry, value, separator)
	local fold = fold_table(registry)
	local out = {}
	for _, character in ipairs(Util.chars(Case.lower(value))) do out[#out + 1] = fold[character] or character end
	local text = table.concat(out):gsub("[^a-z0-9]+", separator)
	local edge = separator == "-" and "%-" or separator
	return (text:gsub("^" .. edge .. "+", ""):gsub(edge .. "+$", ""))
end

local function slug(registry, value) return joined(registry, value, "-") end

--- Lowers the text, then capitalises its first letter and the first letter
--- after each « . », « ! » or « ? »: a text typed in capitals reads as prose.
local function sentence_case(value)
	local out, start = {}, true
	for _, character in ipairs(Util.chars(Case.lower(value))) do
		local cased = Case.upper(character) ~= character
		if start and cased then
			character = Case.upper(character)
			start = false
		elseif character == "." or character == "!" or character == "?" then
			start = true
		elseif cased or character:match("^%d$") then
			start = false
		end
		out[#out + 1] = character
	end
	return table.concat(out)
end

local function between(value, first, last)
	local start = 1
	if first ~= "" then
		local _, stop = value:find(first, 1, true)
		if not stop then return "" end
		start = stop + 1
	end
	local rest = value:sub(start)
	if last ~= "" then
		local at = rest:find(last, 1, true)
		if at then rest = rest:sub(1, at - 1) end
	end
	return rest
end

local function nth_word(value, n)
	local count = 0
	for word in value:gmatch(WORD_PATTERN) do
		count = count + 1
		if count == n then return word end
	end
	return ""
end





-- =============================================
-- =============================================
-- ======= 2/ Public API =======================
-- =============================================
-- =============================================

--- Applies one filter to a text.
--- @param registry table From `registry.index`.
--- @param filter table A parsed filter node.
--- @param value string The current text.
--- @return string|nil value The new text.
--- @return string|nil reason A render refusal, when the filter could not finish.
function M.apply(registry, filter, value)
	local name = filter.name
	if name == "upper" then return Case.upper(value) end
	if name == "lower" then return Case.lower(value) end
	if name == "title" then return title_case(value) end
	if name == "capitalize" then
		local characters = Util.chars(value)
		if #characters == 0 then return value end
		characters[1] = Case.upper(characters[1])
		return table.concat(characters)
	end
	if name == "trim" then return Util.trim(value) end
	if name == "squash" then return Util.squash(value) end
	if name == "first_line" then return Util.lines(value)[1] end
	if name == "line" then return Util.lines(value)[filter.n] or "" end
	if name == "lines" then
		local lines = Util.lines(value)
		local kept = {}
		for index = 1, math.min(filter.n, #lines) do kept[index] = lines[index] end
		return table.concat(kept, "\n")
	end
	if name == "word" then return nth_word(value, filter.n) end
	if name == "urlencode" then return UtilsCore.percent_encode(value) end
	if name == "urldecode" then return url_decode(value) end
	if name == "slug" then return slug(registry, value) end
	if name == "snake" then return joined(registry, value, "_") end
	if name == "sentence" then return sentence_case(value) end
	if name == "reverse" then
		local characters = Util.chars(value)
		local out = {}
		for index = #characters, 1, -1 do out[#out + 1] = characters[index] end
		return table.concat(out)
	end
	if name == "length" then return string.format("%d", Util.length(value)) end
	if name == "replace" then return Util.replace_all(value, filter.first, filter.second) end
	if name == "regex" then return Regex.find(filter.program, value, registry.limits.regex_max_steps, registry.limits.regex_max_depth) end
	if name == "between" then return between(value, filter.first, filter.second) end
	if name == "truncate" then
		local characters = Util.chars(value)
		if #characters <= filter.n then return value end
		return table.concat(characters, "", 1, filter.n)
	end
	if name == "pad" then
		local missing = filter.n - Util.length(value)
		if missing > 0 then return string.rep(filter.text, missing) .. value end
		return value
	end
	if name == "prefix" then return value ~= "" and filter.text .. value or value end
	if name == "suffix" then return value ~= "" and value .. filter.text or value end
	error("template filter without implementation: " .. tostring(name), 0)
end

return M
