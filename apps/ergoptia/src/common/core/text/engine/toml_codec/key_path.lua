--- common/core/text/engine/toml_codec/key_path.lua

--- ==============================================================================
--- MODULE: TOML Table Paths (shared)
--- DESCRIPTION:
--- Decodes table segments once so codecs and byte-preserving writers agree on
--- identity. Batch paths additionally allow unquoted colons used by extension
--- owners; rendering always converts those semantic segments to valid TOML.
--- ==============================================================================

local BasicString = require("core.text.engine.toml_codec.basic_string")
local M = {}

--- Parses a table path without brackets, rejecting partial or malformed paths.
--- @param text string Table path.
--- @param canonical boolean|nil Allow colons in owner-provided bare segments.
--- @return table|nil segments Decoded identity, or nil for invalid input.
function M.parse(text, canonical)
	if type(text) ~= "string" then return nil end
	local segments, index = {}, 1
	local function space()
		index = text:find("[^ \t]", index) or (#text + 1)
	end
	while true do
		space()
		local char, value = text:sub(index, index), nil
		if char == '"' or char == "'" then
			local start, quote = index + 1, char
			index = start
			local stops = quote == '"' and '[\\"]' or "'"
			while index <= #text do
				index = text:find(stops, index)
				if index == nil then return nil end
				if text:sub(index, index) == quote then break end
				index = index + 2 -- a backslash escapes the next character
			end
			if index > #text then return nil end
			value = text:sub(start, index - 1)
			if quote == '"' then value = BasicString.unescape_body(value)
			elseif value:find("[%z\1-\8\10-\31\127]") then return nil end
			if value == nil then return nil end
			index = index + 1
		else
			local start = index
			index = text:find(canonical and "[^A-Za-z0-9_:%-]" or "[^A-Za-z0-9_%-]", index) or (#text + 1)
			if start == index then return nil end
			value = text:sub(start, index - 1)
		end
		segments[#segments + 1] = value
		space()
		if index > #text then return segments end
		if text:sub(index, index) ~= "." then return nil end
		index = index + 1
	end
end

--- Renders decoded segments with unambiguous TOML quoting.
--- @param segments table Decoded table identity.
--- @return string path Canonical TOML table path.
function M.render(segments)
	local out = {}
	for index, segment in ipairs(segments) do
		out[index] = segment:match("^[A-Za-z0-9_%-]+$") and segment
			or ('"' .. BasicString.escape_body(segment) .. '"')
	end
	return table.concat(out, ".")
end

--- Finds a table header terminator outside quoted segments and validates it.
--- @param text string Trimmed physical header line, optionally with a comment.
--- @param literal_array boolean|nil Preserve the hotstring reader's comment-stripped literal array identity.
--- @return table header Array flag and decoded segments when valid.
function M.header(text, literal_array)
	local array = text:sub(1, 2) == "[["
	if literal_array and array then
		-- Hotstring names predate TOML paths: quotes, dots and even an empty
		-- name are literal identity bytes, not key-path grammar.
		local name = text:match("^%[%[(.-)%]%]$")
		return { array = true, segments = name ~= nil and { name } or nil }
	end
	local start = array and 3 or 2
	local index, quote = start, nil
	while index <= #text do
		-- Characters no state reacts to are skipped in one jump.
		if quote == '"' then index = text:find('[\\"]', index)
		elseif quote == "'" then index = text:find("'", index)
		else index = text:find("[%]\"']", index) end
		if index == nil then break end
		local char = text:sub(index, index)
		if quote then
			if quote == '"' and char == "\\" then index = index + 1
			else quote = nil end
		elseif char == '"' or char == "'" then quote = char
		else
			local finish = array and index + 1 or index
			if array and text:sub(finish, finish) ~= "]" then break end
			local rest = text:sub(finish + 1):match("^[ \t]*(.-)[ \t]*$")
			if rest ~= "" and rest:sub(1, 1) ~= "#" then break end
			return { array = array, segments = M.parse(text:sub(start, index - 1)) }
		end
		index = index + 1
	end
	return { array = array }
end

--- Drops the comment after a historical array header whose raw name holds an
--- unmatched quote. A line with two places where the header could end is kept whole.
--- @param line string Trimmed line that opens with two brackets.
--- @return string line
function M.before_header_comment(line)
	local boundary, cursor = nil, 3
	while true do
		local closing = line:find("%]%][ \t]*#", cursor)
		if not closing then break end
		if boundary then boundary = nil; break end
		boundary, cursor = closing, closing + 1
	end
	if boundary then line = line:sub(1, boundary + 1) end
	return line
end

return M
