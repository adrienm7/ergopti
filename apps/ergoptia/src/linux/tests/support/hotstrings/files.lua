--- tests/support/hotstrings/files.lua

--- ==============================================================================
--- MODULE: Hotstring Test Files (Linux suite)
--- DESCRIPTION:
--- Whole-file reading and writing for the hotstring worlds that keep their
--- inputs in a private folder.
--- ==============================================================================

local M = {}

--- Reads a whole file.
--- @param path string
--- @return string|nil content Nil when the file cannot be opened.
function M.read(path)
	local handle = io.open(path, "rb")
	local content = handle and handle:read("*a")
	if handle then handle:close() end
	return content
end

--- Writes a whole file.
--- @param path string
--- @param content string
function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

return M
