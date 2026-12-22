--- _shared/hotstrings/engine/template/typography.lua

--- ==============================================================================
--- MODULE: Hotstring Template Typography
--- DESCRIPTION:
--- Quotation marks (`quote`) and French typography (`french_typography`): the
--- curly apostrophe, the ellipsis, « guillemets » and the no-break spaces
--- before `; : ! ?` and the units.
---
--- FEATURES & RATIONALE:
--- 1. A mark is touched only where it is punctuation: a colon inside `12:30` or
---    an address, a question mark inside a query and an unpaired straight quote
---    stay as written.
--- 2. Applying it twice changes nothing more.
--- 3. The spaces are data of the registry (`french_spaces`): a narrow no-break
---    space before `; ! ?`, a full one before `:`, inside « » and before a unit.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Casing = require("hotstrings.engine.template.casing")

local M = {}

local SPACES = { [" "] = true, ["\194\160"] = true, ["\226\128\175"] = true, ["\226\128\137"] = true }
local BREAKS = { ["\n"] = true, ["\r"] = true }
local HIGH_MARKS = { [";"] = "high", ["!"] = "high", ["?"] = "high", [":"] = "colon" }
local DOUBLED_MARKS = { ["!"] = true, ["?"] = true }
local OPENERS = { ["("] = true, ["["] = true, ["¿"] = true, ["¡"] = true }
local CLOSERS = { ["»"] = true, [")"] = true, ["]"] = true, ["”"] = true, ['"'] = true, ["’"] = true, ["'"] = true, ["…"] = true }
local UNITS = { ["%"] = true, ["€"] = true, ["$"] = true, ["£"] = true, ["¥"] = true, ["‰"] = true, ["°"] = true }




-- =============================================
-- =============================================
-- ======= 1/ French typography ================
-- =============================================
-- =============================================

--- Pairs the straight double quotes of one line into guillemets; an odd count is left alone.
local function pair_quotes(characters)
	local start = 1
	while start <= #characters do
		local stop, places = start, {}
		while stop <= #characters and not BREAKS[characters[stop]] do
			if characters[stop] == '"' then places[#places + 1] = stop end
			stop = stop + 1
		end
		if #places % 2 == 0 then
			for order, place in ipairs(places) do characters[place] = order % 2 == 1 and "«" or "»" end
		end
		start = stop + 1
	end
end

--- Curls the apostrophe between two letters (or before a guillemet).
local function curl_apostrophes(characters)
	for index = 2, #characters - 1 do
		local following = characters[index + 1]
		if characters[index] == "'" and Casing.is_letter(characters[index - 1])
			and (Casing.is_letter(following) or following == "«") then characters[index] = "’" end
	end
end

--- Whether a high mark at an index ends a word, so it takes a space before it.
local function is_punctuation(characters, index)
	local mark, following = characters[index], characters[index + 1]
	if following == nil or SPACES[following] or BREAKS[following] or following == "\t" then return true end
	return DOUBLED_MARKS[mark] == true and (DOUBLED_MARKS[following] or CLOSERS[following]) == true
end

--- Removes the spaces at the end of the output.
local function drop_spaces(out)
	while SPACES[out[#out]] do out[#out] = nil end
end

--- Puts the space a high mark needs before it.
local function space_mark(out, mark, spaces)
	local kept = #out
	while kept > 0 and SPACES[out[kept]] do kept = kept - 1 end
	local before = out[kept]
	if before == nil or BREAKS[before] or before == "\t" then return end
	drop_spaces(out)
	if not OPENERS[before] and not DOUBLED_MARKS[before] then out[#out + 1] = spaces[HIGH_MARKS[mark]] end
end

local function french_typography(registry, value)
	local spaces = registry.data.french_spaces
	local characters = Util.chars(Util.replace_all(value, "...", "…"))
	pair_quotes(characters)
	curl_apostrophes(characters)
	local out, index = {}, 1
	while index <= #characters do
		local character = characters[index]
		if HIGH_MARKS[character] and is_punctuation(characters, index) then
			space_mark(out, character, spaces)
		elseif character == "»" then
			drop_spaces(out)
			out[#out + 1] = spaces.quotes
		elseif UNITS[character] and SPACES[out[#out]] and (out[#out - 1] or ""):match("^%d$") then
			out[#out] = spaces.units
		end
		out[#out + 1] = character
		if character == "«" then
			while SPACES[characters[index + 1]] do index = index + 1 end
			out[#out + 1] = spaces.quotes
		end
		index = index + 1
	end
	return table.concat(out)
end




-- =============================================
-- =============================================
-- ======= 2/ Functions ========================
-- =============================================
-- =============================================

--- The filters of this module: name -> fn(registry, filter, value).
M.FILTERS = {
	quote = function(registry, filter, value)
		local marks = registry.data.quote_styles[filter.text]
		return marks[1] .. value .. marks[2]
	end,
	french_typography = function(registry, _, value) return french_typography(registry, value) end,
}

return M
