--- dictionary/engine/typed_word.lua

--- ==============================================================================
--- MODULE: Typed Word (Linux)
--- DESCRIPTION:
--- The word a text ends with, read by code point: LuaJIT has no utf8 library.
--- ==============================================================================

local M = {}

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- The code points of a text.
local function split(text)
	local cps = {}
	for cp in text:gmatch(CODEPOINT) do cps[#cps + 1] = cp end
	return cps
end

--- Counts code points.
function M.count(text) return #split(text) end

--- A text without its last code points.
--- @param text string
--- @param count number How many leave.
--- @return string
function M.without_last(text, count)
	local cps = split(text)
	return table.concat(cps, "", 1, #cps - count)
end

--- The letters typed since the last end character, when their start was seen.
--- @param buffer string The hotstring engine's buffer.
--- @param at_boundary boolean Whether that buffer began at a word start.
--- @param is_terminator function(ch) -> boolean
--- @param ends_with_terminator boolean True when the buffer's last character is the end character just typed.
--- @return string|nil word, string|nil reason
function M.before(buffer, at_boundary, is_terminator, ends_with_terminator)
	local cps = split(buffer)
	local last = ends_with_terminator and #cps - 1 or #cps
	local first = last
	while first >= 1 and not is_terminator(cps[first]) do first = first - 1 end
	if first == 0 and not at_boundary then return nil, "word_start_unseen" end
	if first == last then return nil, "empty" end
	return table.concat(cps, "", first + 1, last)
end

return M
