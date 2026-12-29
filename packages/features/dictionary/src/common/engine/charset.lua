--- _shared/dictionary/engine/charset.lua

--- ==============================================================================
--- MODULE: Dictionary Charset (Shared)
--- DESCRIPTION:
--- The letters a word may hold, with their case and their base letter, read from
--- _shared/dictionary/data/charset.txt, the single source the build tool and
--- Windows (windows/dictionary/engine/dictionary.ahk) read too.
---
--- WHY NOT string.lower:
--- Lua's string functions work on bytes: `string.lower("É")` leaves the two
--- bytes of « É » alone, and LuaJIT has no utf8 library. The charset lists
--- every letter a dictionary word may hold, so a word with any other
--- character (a digit, an apostrophe, an emoji) is not a dictionary word and
--- the layer leaves it alone.
--- ==============================================================================

local M = {}




-- ============================================
-- ============================================
-- ======= 1/ Loading =========================
-- ============================================
-- ============================================

--- Splits a UTF-8 string into its characters (one code point each).
--- @param text string
--- @return table
function M.chars(text)
	local out = {}
	for ch in text:gmatch("[^\128-\191][\128-\191]*") do out[#out + 1] = ch end
	return out
end

--- Parses charset.txt.
--- @param path string Absolute path of charset.txt.
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return table The charset: lower, upper and base maps, and `order`.
function M.load(path, read_file)
	local text = assert(read_file(path), "dictionary charset missing: " .. tostring(path))
	local set = { to_lower = {}, to_upper = {}, base = {}, order = {} }
	for line in text:gmatch("[^\n]+") do
		if line:sub(1, 1) ~= "#" then
			local lower, upper, base = line:match("^(%S+) (%S+) (%S+)$")
			assert(lower, "dictionary charset: malformed line « " .. line .. " »")
			set.to_lower[lower] = lower
			set.to_lower[upper] = lower
			set.to_upper[lower] = upper
			set.base[lower] = base
			set.order[#set.order + 1] = lower
		end
	end
	assert(#set.order > 0, "dictionary charset is empty: " .. path)
	return set
end

--- The lower-case characters of a word (every character must be known).
--- @param set table Loaded charset.
--- @param chars table Characters.
--- @return table
function M.lower_chars(set, chars)
	local out = {}
	for i = 1, #chars do out[i] = set.to_lower[chars[i]] end
	return out
end

return M
