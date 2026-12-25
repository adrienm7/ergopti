--- core/fs/adapters/shared_file.lua

--- ==============================================================================
--- MODULE: Shipped File Reader (macOS)
--- DESCRIPTION:
--- Reads a data file the application ships. The user's own files go through
--- file_system.lua beside it, which reports what it could not read; a shipped
--- file that is missing is a broken installation, and stops the caller.
--- ==============================================================================

local Paths = require("core.fs.engine.paths")

local M = {}

--- Reads a shipped file whole.
--- @param path string Its path under the shared folder.
--- @return string text
function M.read(path)
	local handle = assert(io.open(Paths.shared(path), "r"), "the shared file " .. path .. " is unreadable")
	local text = handle:read("*a")
	handle:close()
	return text
end

return M
