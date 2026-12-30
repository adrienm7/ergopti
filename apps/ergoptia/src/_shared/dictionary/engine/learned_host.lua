--- _shared/dictionary/engine/learned_host.lua

--- ==============================================================================
--- MODULE: Learned Words, What The Language Provides (Shared)
--- DESCRIPTION:
--- The few operations on texts and lists that learned.lua, learned_addresses.lua,
--- learned_share.lua and written.lua need and that Lua, AutoHotkey and Java each do their own way.
--- codegen-learned.cjs reads the annotations here to check them, then calls the
--- functions of the same names in windows/dictionary/engine/learned_host.ahk and
--- LearnedHost.java. A list counts from 1, and a text is measured in characters.
---
--- WHY NO string.lower:
--- the letters come from charset.txt on every system, so the three answer the
--- same. A letter outside it is kept as it is.
--- ==============================================================================

local Charset = require("dictionary.engine.charset")

local M = {}

local CURLY = "’"





-- ==============================
-- ==============================
-- ======= 1/ Texts =============
-- ==============================
-- ==============================

--- How many characters a text has.
--- @param text string
--- @return integer
function M.length(text)
	return #Charset.chars(text)
end

--- The first characters of a text.
--- @param text string
--- @param count integer
--- @return string
function M.first(text, count)
	return table.concat(Charset.chars(text), "", 1, math.min(count, M.length(text)))
end

--- What follows the first characters of a text.
--- @param text string
--- @param count integer
--- @return string
function M.rest(text, count)
	return table.concat(Charset.chars(text), "", count + 1)
end

local function each(letters, text, change)
	local chars = Charset.chars(text)
	for i = 1, #chars do chars[i] = change(letters, chars[i]) end
	return table.concat(chars)
end

local function lowered(letters, char)
	return letters.to_lower[char] or char
end

local function raised(letters, char)
	return letters.to_upper[char] or char
end

local function plain(letters, char)
	if char == "'" then return CURLY end
	return letters.base[lowered(letters, char)] or char
end

--- A text in lower case.
--- @param letters Letters
--- @param text string
--- @return string
function M.lower(letters, text)
	return each(letters, text, lowered)
end

--- A text in capitals.
--- @param letters Letters
--- @param text string
--- @return string
function M.upper(letters, text)
	return each(letters, text, raised)
end

--- A text in lower case, without accents, a straight apostrophe as a curly one.
--- @param letters Letters
--- @param text string
--- @return string
function M.fold(letters, text)
	return each(letters, text, plain)
end

--- Whether a text begins with another.
--- @param text string
--- @param start string
--- @return boolean
function M.starts(text, start)
	return text:sub(1, #start) == start
end

--- Where a text first appears in another, counted in characters; 0 when it does not.
--- @param text string
--- @param piece string
--- @return integer
function M.find(text, piece)
	local at = text:find(piece, 1, true)
	return at and M.length(text:sub(1, at)) or 0
end

--- Whether a text has at least one of the characters of another, all of them ASCII.
--- @param text string
--- @param chars string
--- @return boolean
function M.has_any(text, chars)
	for i = 1, #chars do
		if text:find(chars:sub(i, i), 1, true) then return true end
	end
	return false
end

--- A text without the characters it ends with that another has, all of them ASCII.
--- @param text string
--- @param chars string
--- @return string
function M.trim_end(text, chars)
	local last = #text
	while last > 0 and chars:find(text:sub(last, last), 1, true) do last = last - 1 end
	return text:sub(1, last)
end

--- The text of a file a person may have written: without the mark some programs put first nor carriage returns, and
--- with a plain space for any other one and for a character nobody types.
--- @param text string
--- @return string
function M.plain_text(text)
	local plain = text:gsub("^\239\187\191", ""):gsub("\r", ""):gsub("[%z\1-\8\11-\31\127]", " ")
	return (plain:gsub("\194\160", " "):gsub("\226\128[\128-\143\168\169\175]", " "))
end

--- The parts of a text around a separator.
--- @param text string
--- @param separator string
--- @return list<string>
function M.split(text, separator)
	local parts, from = {}, 1
	while true do
		local at, last = text:find(separator, from, true)
		parts[#parts + 1] = text:sub(from, (at or #text + 1) - 1)
		if not at then return parts end
		from = last + 1
	end
end

--- The parts of a list with a separator between them.
--- @param parts list<string>
--- @param separator string
--- @return string
function M.join(parts, separator)
	return table.concat(parts, separator)
end

--- A number as text.
--- @param number integer
--- @return string
function M.to_text(number)
	return ("%d"):format(number)
end

--- A quotient without its remainder, of two numbers that are not negative.
--- @param number integer
--- @param by integer
--- @return integer
function M.divide(number, by)
	return math.floor(number / by)
end

--- The number a text of one to nine digits stands for; -1 when it is none.
--- @param text string
--- @return integer
function M.to_number(text)
	return #text <= 9 and text:match("^%d+$") and tonumber(text) or -1
end





-- ==============================
-- ==============================
-- ======= 2/ Lists =============
-- ==============================
-- ==============================

--- @param list list<T>
--- @param at integer
--- @return T
function M.item(list, at)
	return assert(list[at], "learned words: no such place in a list")
end

--- @param list list<T>
--- @param item T
function M.add(list, item)
	list[#list + 1] = item
end

--- Adds a text to a list that does not have it.
--- @param list list<string>
--- @param text string
function M.add_new(list, text)
	for i = 1, #list do
		if list[i] == text then return end
	end
	list[#list + 1] = text
end

--- @param list list<T>
--- @param at integer
--- @param item T
function M.insert(list, at, item)
	table.insert(list, at, item)
end

--- @param list list<T>
--- @param at integer
function M.remove_at(list, at)
	table.remove(list, at)
end

--- What a map holds, in no order.
--- @param map map<string, T>
--- @return list<T>
function M.values(map)
	local out = {}
	for _, value in pairs(map) do out[#out + 1] = value end
	return out
end

local function is_before(a, b)
	if a.times ~= b.times then return a.times > b.times end
	if a.day ~= b.day then return a.day > b.day end
	if a.word ~= b.word then return a.word < b.word end
	return a.before < b.before
end

--- Sorts entries: the most typed first, then the latest, then by code point.
--- @param entries list<Entry>
function M.sort(entries)
	table.sort(entries, is_before)
end

return M
