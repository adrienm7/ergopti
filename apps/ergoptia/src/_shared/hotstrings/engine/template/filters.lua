--- _shared/hotstrings/engine/template/filters.lua

--- ==============================================================================
--- MODULE: Hotstring Template Filters
--- DESCRIPTION:
--- The text filters of `{value|filter|filter:argument}`. This module holds the
--- short ones (case, trimming, line and word selection, URL encoding, slugs,
--- replacement, the portable regex, the `between` extraction, padding) and joins
--- the families of the sibling modules (casing, line_tools, encodings,
--- typography, numbers, number_words) into one table. Each filter takes the
--- current text and returns the new one; one that cannot finish (a regex over
--- its step budget, a text that is no number) returns a refusal reason instead.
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
local Casing = require("hotstrings.engine.template.casing")

local M = {}

local WORD_PATTERN = "[^ \t\r\n\f\v]+"





-- =============================================
-- =============================================
-- ======= 1/ Helpers ==========================
-- =============================================
-- =============================================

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

local function slug(registry, value)
	local text = Casing.unaccent(registry, Case.lower(value)):gsub("[^a-z0-9]+", "-")
	return (text:gsub("^%-+", ""):gsub("%-+$", ""))
end

local function between(value, first, last)
	-- An empty marker is found at the start and cuts nothing.
	local _, stop = value:find(first, 1, true)
	if not stop then return "" end
	local start = stop + 1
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
-- ======= 2/ Filter table =====================
-- =============================================
-- =============================================

--- The filters of this module: name -> fn(registry, filter, value) -> value, reason.
local OWN = {
	upper = function(_, _, value) return Case.upper(value) end,
	lower = function(_, _, value) return Case.lower(value) end,
	title = function(_, _, value) return title_case(value) end,
	capitalize = function(_, _, value)
		local characters = Util.chars(value)
		if #characters == 0 then return value end
		characters[1] = Case.upper(characters[1])
		return table.concat(characters)
	end,
	trim = function(_, _, value) return Util.trim(value) end,
	squash = function(_, _, value) return Util.squash(value) end,
	first_line = function(_, _, value) return Util.lines(value)[1] end,
	line = function(_, filter, value) return Util.lines(value)[filter.n] or "" end,
	lines = function(_, filter, value)
		local lines = Util.lines(value)
		return table.concat(lines, "\n", 1, math.min(filter.n, #lines))
	end,
	word = function(_, filter, value) return nth_word(value, filter.n) end,
	count_words = function(_, _, value)
		local _, count = value:gsub(WORD_PATTERN, "")
		return string.format("%d", count)
	end,
	urlencode = function(_, _, value) return UtilsCore.percent_encode(value) end,
	urldecode = function(_, _, value) return url_decode(value) end,
	slug = function(registry, _, value) return slug(registry, value) end,
	reverse = function(_, _, value)
		local characters = Util.chars(value)
		local out = {}
		for index = #characters, 1, -1 do out[#out + 1] = characters[index] end
		return table.concat(out)
	end,
	length = function(_, _, value) return string.format("%d", Util.length(value)) end,
	digits = function(_, _, value) return (value:gsub("%D", "")) end,
	replace = function(_, filter, value) return Util.replace_all(value, filter.first, filter.second) end,
	regex = function(registry, filter, value)
		return Regex.find(filter.program, value, registry.limits.regex_max_steps, registry.limits.regex_max_depth)
	end,
	between = function(_, filter, value) return between(value, filter.first, filter.second) end,
	truncate = function(_, filter, value)
		local characters = Util.chars(value)
		if #characters <= filter.n then return value end
		return table.concat(characters, "", 1, filter.n)
	end,
	pad = function(_, filter, value)
		return string.rep(filter.text, math.max(0, filter.n - Util.length(value))) .. value
	end,
	prefix = function(_, filter, value) return value ~= "" and filter.text .. value or value end,
	suffix = function(_, filter, value) return value ~= "" and value .. filter.text or value end,
}

--- Every filter that maps a text to a text, from its owning module.
local TABLE = {}
for _, filters in ipairs({
	OWN,
	Casing.FILTERS,
	require("hotstrings.engine.template.line_tools").FILTERS,
	require("hotstrings.engine.template.encodings").FILTERS,
	require("hotstrings.engine.template.typography").FILTERS,
	require("hotstrings.engine.template.numbers").FILTERS,
	require("hotstrings.engine.template.number_words").FILTERS,
}) do
	for name, apply in pairs(filters) do
		assert(TABLE[name] == nil, "template filter implemented twice: " .. name)
		TABLE[name] = apply
	end
end





-- =============================================
-- =============================================
-- ======= 3/ Public API =======================
-- =============================================
-- =============================================

--- Applies one filter to a text.
--- @param registry table From `registry.index`.
--- @param filter table A parsed filter node.
--- @param value string The current text.
--- @param context table { lang = the driver language, mark = "dot" when the value is a calculation's }.
--- @return string|nil value The new text.
--- @return string|nil reason A render refusal, when the filter could not finish.
function M.apply(registry, filter, value, context)
	local apply = TABLE[filter.name]
	if not apply then error("template filter without implementation: " .. tostring(filter.name), 0) end
	return apply(registry, filter, value, context)
end

return M
