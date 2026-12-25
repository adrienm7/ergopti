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
--- @return string|nil nil when the file cannot be opened or read; "" for an empty one.
function M.read(path, count)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	-- At the end of a file a counted read gives nil alone; a failure adds its reason
	local bytes, failure = handle:read(count or "*a")
	handle:close()
	if failure then return nil end
	return bytes or ""
end

return M
