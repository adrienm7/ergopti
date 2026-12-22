--- _shared/core/fs/engine/file_head.lua

--- ==============================================================================
--- MODULE: File Head Reader (Shared)
--- DESCRIPTION:
--- Reads a small file, or the first bytes of a large one, on macOS and Linux.
--- ==============================================================================

local M = {}

--- The first bytes of a file, or all of them.
--- @param path string
--- @param count integer|nil
--- @return string|nil nil when the file cannot be opened.
function M.read(path, count)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local bytes = handle:read(count or "*a")
	handle:close()
	return bytes or ""
end

return M
