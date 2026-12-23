--- _shared/core/fs/engine/sqlite/literal.lua
--- ==============================================================================
--- MODULE: SQLite Literal Encoding (shared)
--- DESCRIPTION:
--- Preserves scalar text bytes inside caller-owned single-quoted SQL values.
--- Native C-string and CLI line boundaries cannot carry literal NUL/CRLF safely;
--- SQLite char expressions retain those bytes without changing stored content.
--- ==============================================================================

local M = {}

--- Encodes content embedded inside a single-quoted SQLite value.
--- @param value string Content between the caller's literal quotes.
--- @return string Escaped content with control bytes represented in SQL.
function M.escape(value)
	assert(type(value) == "string", "SQLite literal content must be a string")
	return (value:gsub("'", "''"):gsub("\r", "'||char(13)||'"):gsub("%z", "'||char(0)||'"))
end

--- Reads back a whole literal, quotes included, that escape() encoded.
--- @param literal string e.g. 'it''s' or 'a'||char(0)||'b'.
--- @return string|nil value nil for anything escape() does not write.
function M.decode(literal)
	if type(literal) ~= "string" then return nil end
	local out, at = {}, 1
	while true do
		if literal:byte(at) ~= 39 then return nil end
		local from, quote = at + 1, nil
		while true do
			quote = literal:find("'", from, true)
			if not quote then return nil end
			if literal:byte(quote + 1) ~= 39 then break end
			from = quote + 2
		end
		out[#out + 1] = (literal:sub(at + 1, quote - 1):gsub("''", "'"))
		if quote == #literal then return table.concat(out) end
		local code, next_at = literal:match("^||char%((%d+)%)||()", quote + 1)
		if code ~= "0" and code ~= "13" then return nil end
		out[#out + 1] = string.char(tonumber(code))
		at = next_at
	end
end

return M
