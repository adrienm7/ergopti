--- _shared/core/text/engine/toml_codec/line_breaks.lua

--- ==============================================================================
--- MODULE: TOML Line Breaks (shared)
--- DESCRIPTION:
--- The one rule every TOML reader and writer uses for line breaks: a line feed, a
--- carriage return followed by a line feed, and a carriage return alone each end a
--- line.
---
--- FEATURES & RATIONALE:
--- 1. A carriage return alone is not standard TOML, but an old editor or a cut
---    CRLF leaves one in a file. Reading it as part of its line lost the setting
---    before it without a word, and the next save could make that loss final.
--- 2. The writer splits its physical lines the same way (record_scanner.lua), so a
---    line it can edit is a line the readers see.
--- ==============================================================================

local M = {}

--- Spells every line break of a text as a line feed.
--- @param text string TOML source.
--- @return string text
function M.unify(text)
	-- Most files hold no carriage return: they are returned as they are.
	if not text:find("\r", 1, true) then return text end
	return (text:gsub("\r\n", "\n"):gsub("\r", "\n"))
end

--- Gives the line break a writer ends its added lines with.
--- @param source string The file's text.
--- @return string eol A carriage return and line feed when the file holds one, else a line feed.
function M.added(source)
	return source:find("\r\n", 1, true) and "\r\n" or "\n"
end

--- Reads the physical lines of a stream that only splits at line feeds.
--- @param next_line function Iterator giving the text before each line feed.
--- @return function iterator Gives each physical line, without its line break.
function M.lines(next_line)
	local held, position = {}, 0
	return function()
		position = position + 1
		if held[position] then return held[position] end
		held, position = {}, 1
		local text = next_line()
		if not text or not text:find("\r", 1, true) then return text end
		-- The stream already took the line feed of a carriage return pair.
		for line in (M.unify((text:gsub("\r$", ""))) .. "\n"):gmatch("([^\n]*)\n") do held[#held + 1] = line end
		return held[1]
	end
end

return M
