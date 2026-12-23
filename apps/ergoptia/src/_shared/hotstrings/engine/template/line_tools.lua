--- _shared/hotstrings/engine/template/line_tools.lua

--- ==============================================================================
--- MODULE: Hotstring Template Line Functions
--- DESCRIPTION:
--- The text functions that work line by line: joining, sorting, removing
--- duplicates, numbering, bullets, quoting and counting.
---
--- FEATURES & RATIONALE:
--- 1. One rule for the end of a text: a final line break is not an extra line, and
---    the functions that keep the lines keep it.
--- 2. One order everywhere: lines are sorted without accents and case first, then
---    by code point, never by the machine's locale, so the three drivers and
---    the editor preview agree.
--- 3. A blank line is not numbered and takes no bullet.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Casing = require("hotstrings.engine.template.casing")
local Case = require("core.text.engine.unicode_case")

local M = {}




-- =============================================
-- =============================================
-- ======= 1/ Helpers ==========================
-- =============================================
-- =============================================

--- The lines of a text and its final line break, if any.
--- @param value string
--- @return table lines
--- @return string ending "\n" or "".
local function body_lines(value)
	local lines = Util.lines(value)
	if #lines > 1 and lines[#lines] == "" then
		lines[#lines] = nil
		return lines, "\n"
	end
	return lines, ""
end

local function is_blank(line) return Util.trim(line) == "" end

--- Byte order, which is code point order in UTF-8; `<` on Lua strings follows the locale.
local function precedes(left, right)
	local shared = math.min(#left, #right)
	for index = 1, shared do
		local a, b = left:byte(index), right:byte(index)
		if a ~= b then return a < b end
	end
	return #left < #right
end

--- Rewrites each line that holds text; a blank line is kept.
local function map_filled(value, transform)
	local lines, ending = body_lines(value)
	local count = 0
	for index, line in ipairs(lines) do
		if not is_blank(line) then
			count = count + 1
			lines[index] = transform(line, count)
		end
	end
	return table.concat(lines, "\n") .. ending
end




-- =============================================
-- =============================================
-- ======= 2/ Functions ========================
-- =============================================
-- =============================================

local function join_lines(value, separator)
	local kept = {}
	for _, line in ipairs(Util.lines(value)) do
		if not is_blank(line) then kept[#kept + 1] = line end
	end
	return table.concat(kept, separator)
end

local function sort_lines(registry, value, descending)
	local lines, ending = body_lines(value)
	local keys = {}
	for _, line in ipairs(lines) do keys[line] = keys[line] or Case.lower(Casing.unaccent(registry, line)) end
	table.sort(lines, function(left, right)
		if descending then left, right = right, left end
		if keys[left] ~= keys[right] then return precedes(keys[left], keys[right]) end
		return precedes(left, right)
	end)
	return table.concat(lines, "\n") .. ending
end

local function unique_lines(value)
	local lines, ending = body_lines(value)
	local seen, kept = {}, {}
	for _, line in ipairs(lines) do
		if not seen[line] then
			seen[line] = true
			kept[#kept + 1] = line
		end
	end
	return table.concat(kept, "\n") .. ending
end

local function quote_lines(value)
	local lines, ending = body_lines(value)
	for index, line in ipairs(lines) do lines[index] = is_blank(line) and ">" or "> " .. line end
	return table.concat(lines, "\n") .. ending
end

--- The filters of this module: name -> fn(registry, filter, value).
M.FILTERS = {
	join_lines = function(_, filter, value) return join_lines(value, filter.text) end,
	sort_lines = function(registry, filter, value) return sort_lines(registry, value, filter.text == "desc") end,
	unique_lines = function(_, _, value) return unique_lines(value) end,
	number_lines = function(_, filter, value)
		return map_filled(value, function(line, count) return string.format("%d. ", filter.n + count - 1) .. line end)
	end,
	bullet_lines = function(_, filter, value)
		return map_filled(value, function(line) return filter.text .. " " .. line end)
	end,
	quote_lines = function(_, _, value) return quote_lines(value) end,
	count_lines = function(_, _, value)
		if value == "" then return "0" end
		return string.format("%d", #(body_lines(value)))
	end,
}

return M
