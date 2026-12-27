--- _shared/core/fs/engine/file_head.lua

--- ==============================================================================
--- MODULE: File Head Reader (Shared)
--- DESCRIPTION:
--- Reads a small file, or the first bytes of a large one, on macOS and Linux.
--- ==============================================================================

local M = {}

-- ENOENT, the same number on macOS and Linux
local NO_SUCH_FILE = 2

--- The first bytes of a file, or all of them.
--- @param path string
--- @param count integer|nil
--- @return string|nil text nil when the file cannot be opened or read; "" for an empty one.
--- @return string|nil failure With nil: "absent" when there is no such file, else "unreadable".
function M.read(path, count)
	local handle, _, code = io.open(path, "rb")
	if not handle then return nil, code == NO_SUCH_FILE and "absent" or "unreadable" end
	-- At the end of a file a counted read gives nil alone; a failure adds its reason
	local bytes, failure = handle:read(count or "*a")
	handle:close()
	if failure then return nil, "unreadable" end
	return bytes or ""
end

return M
