--- _shared/core/text/engine/toml_codec/damaged_line.lua

--- ==============================================================================
--- MODULE: Whether a Line That Gave Nothing Is Damaged (Shared)
--- DESCRIPTION:
--- The hotstring reader passes over a line it can make nothing of. Some hold data
--- no reader asks for; the others are damaged, and the user has to be told which.
--- ==============================================================================

local M = {}
local KeyPath = require("core.text.engine.toml_codec.key_path")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")

--- Whether a value written without quotes or brackets is one TOML knows: a
--- number, a date, a time or a truth value.
local function is_bare_value(text)
	return text == "true" or text == "false" or text:match("^[+-]?inf$") ~= nil or text:match("^[+-]?nan$") ~= nil
		or text:match("^[+-]?%d[%w_%.:+-]*$") ~= nil or text:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d[%d%.:Zz+-]*$") ~= nil
end

--- Whether a line that gave nothing is damaged rather than data nobody reads:
--- no assignment, no name, or a value TOML does not know. It is skipped alone, and
--- its number reaches the caller so that the user can be told.
function M.is(line)
	local key, value = RecordScanner.split_assignment(line)
	if not key or not KeyPath.parse(key, true) then return true end
	value = RecordScanner.without_comment(value)
	return not value:find("^[%[{\"']") and not is_bare_value(value)
end

--- Whether what follows a text of an entry may follow it: a comma, the closing
--- brace, the end or the next member. A text cut short by a stray quote would
--- otherwise be kept, its flags dropped.
--- @param line string
--- @param at number Position after the closing quote.
--- @return boolean
function M.ends_value(line, at)
	return (line:find("^%s*[,}]", at) or line:find("^%s*$", at) or line:find("^%s*[%w_]+%s*=", at)) ~= nil
end

--- Keeps the number of a line the reader skipped alone.
--- @param document table The document being read.
--- @param number number Its first line, for a value written over several.
function M.note(document, number)
	document.refused_lines = document.refused_lines or {}
	document.refused_lines[#document.refused_lines + 1] = number
end

return M
