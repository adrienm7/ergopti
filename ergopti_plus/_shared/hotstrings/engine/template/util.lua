--- _shared/hotstrings/engine/template/util.lua

--- ==============================================================================
--- MODULE: Hotstring Template Text Helpers
--- DESCRIPTION:
--- The small text primitives of the template engine, written so the JavaScript
--- port (_shared/ui/hotstring_template.js) and the AutoHotkey port give the same
--- answer: characters are Unicode code points, whitespace is the six ASCII
--- characters, and the two escape layers of a tag argument are separated.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local M = {}

local CHARACTER = "[\1-\127\194-\244][\128-\191]*"
local WHITESPACE = "[ \t\r\n\f\v]"
-- Characters a backslash protects inside a tag: the tag delimiters, the pipeline
-- and argument separators, and the two condition operators.
local PROTECTED = "{}|,:=~"





-- =============================================
-- =============================================
-- ======= 1/ Code points ======================
-- =============================================
-- =============================================

--- Splits a text into its code points.
--- @param text string
--- @return table characters One UTF-8 string per code point.
function M.chars(text)
	local characters = {}
	for character in text:gmatch(CHARACTER) do characters[#characters + 1] = character end
	return characters
end

--- Counts the code points of a text.
--- @param text string
--- @return integer
function M.length(text)
	local count = 0
	for _ in text:gmatch(CHARACTER) do count = count + 1 end
	return count
end

--- The code point value of one UTF-8 character (as returned by `chars`).
--- @param character string
--- @return integer
function M.codepoint(character)
	local first = character:byte(1)
	if first < 128 then return first end
	local value, count
	if first >= 240 then value, count = first - 240, 3
	elseif first >= 224 then value, count = first - 224, 2
	else value, count = first - 192, 1 end
	for index = 2, count + 1 do value = value * 64 + ((character:byte(index) or 128) - 128) end
	return value
end

--- Counts the code points that precede a byte offset (1-based position).
--- @param text string
--- @param byte_offset integer
--- @return integer position 1-based code point position of that byte.
function M.position(text, byte_offset)
	local count = 0
	for index = 1, byte_offset - 1 do
		local byte = text:byte(index)
		if byte < 128 or byte >= 192 then count = count + 1 end
	end
	return count + 1
end





-- =============================================
-- =============================================
-- ======= 2/ Whitespace and lines =============
-- =============================================
-- =============================================

--- Removes the ASCII whitespace at both ends.
--- @param text string
--- @return string
function M.trim(text)
	return (text:match("^" .. WHITESPACE .. "*(.-)" .. WHITESPACE .. "*$"))
end

--- Splits a text into lines at LF, CRLF or CR; the last line may be empty.
--- @param text string
--- @return table lines
function M.lines(text)
	local normal = text:gsub("\r\n", "\n"):gsub("\r", "\n")
	local lines, start = {}, 1
	while true do
		local stop = normal:find("\n", start, true)
		if not stop then
			lines[#lines + 1] = normal:sub(start)
			return lines
		end
		lines[#lines + 1] = normal:sub(start, stop - 1)
		start = stop + 1
	end
end

--- Replaces every run of ASCII whitespace by one space.
--- @param text string
--- @return string
function M.squash(text)
	return (text:gsub(WHITESPACE .. "+", " "))
end

--- Plain (non-pattern) replacement of every occurrence of one text.
--- @param text string
--- @param from string Non-empty.
--- @param to string
--- @return string
function M.replace_all(text, from, to)
	local parts, start = {}, 1
	while true do
		local first, last = text:find(from, start, true)
		if not first then
			parts[#parts + 1] = text:sub(start)
			return table.concat(parts)
		end
		parts[#parts + 1] = text:sub(start, first - 1)
		parts[#parts + 1] = to
		start = last + 1
	end
end





-- =============================================
-- =============================================
-- ======= 3/ Tag escapes ======================
-- =============================================
-- =============================================

--- Splits a text at the separators a backslash does not protect.
--- @param text string
--- @param separator string One ASCII character.
--- @param limit integer|nil Stop splitting after this many pieces.
--- @return table pieces The raw pieces, backslashes intact.
function M.split(text, separator, limit)
	local pieces, start, index = {}, 1, 1
	while index <= #text do
		local character = text:sub(index, index)
		if character == "\\" then
			index = index + 2
		elseif character == separator and (not limit or #pieces < limit - 1) then
			pieces[#pieces + 1] = text:sub(start, index - 1)
			start = index + 1
			index = index + 1
		else
			index = index + 1
		end
	end
	pieces[#pieces + 1] = text:sub(start)
	return pieces
end

--- Finds the first separator no backslash protects.
--- @param text string
--- @param characters string A set of ASCII characters, any of which counts.
--- @return integer|nil index Byte index, or nil.
function M.find_unescaped(text, characters)
	local index = 1
	while index <= #text do
		local character = text:sub(index, index)
		if character == "\\" then
			index = index + 2
		elseif characters:find(character, 1, true) then
			return index
		else
			index = index + 1
		end
	end
	return nil
end

--- Removes the backslash in front of a tag delimiter or separator; every other
--- backslash pair stays for the consumer (a regex keeps `\d`, a text decodes `\n`).
--- @param text string
--- @return string
function M.unescape_tag(text)
	local out, index = {}, 1
	while index <= #text do
		local character = text:sub(index, index)
		local following = text:sub(index + 1, index + 1)
		if character == "\\" and following ~= "" and PROTECTED:find(following, 1, true) then
			out[#out + 1] = following
			index = index + 2
		elseif character == "\\" and following == "\\" then
			out[#out + 1] = "\\\\"
			index = index + 2
		else
			out[#out + 1] = character
			index = index + 1
		end
	end
	return table.concat(out)
end

--- Decodes the text escapes `\\`, `\n` and `\t`; any other backslash stays.
--- @param text string
--- @return string
function M.unescape_text(text)
	local out, index = {}, 1
	while index <= #text do
		local character = text:sub(index, index)
		local following = text:sub(index + 1, index + 1)
		if character == "\\" and following == "\\" then
			out[#out + 1] = "\\"
			index = index + 2
		elseif character == "\\" and following == "n" then
			out[#out + 1] = "\n"
			index = index + 2
		elseif character == "\\" and following == "t" then
			out[#out + 1] = "\t"
			index = index + 2
		else
			out[#out + 1] = character
			index = index + 1
		end
	end
	return table.concat(out)
end

--- The literal text of one raw argument piece (both escape layers).
--- @param text string
--- @return string
function M.literal(text)
	return M.unescape_text(M.unescape_tag(text))
end

return M
