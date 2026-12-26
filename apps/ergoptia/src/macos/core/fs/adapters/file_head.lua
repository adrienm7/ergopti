--- core/fs/adapters/file_head.lua

--- ==============================================================================
--- MODULE: File Head Reader
--- DESCRIPTION:
--- Reads the first bytes of a file, for an owner that must know what a file is
--- before it touches it. FileSystem reads whole files only, and a metrics ledger
--- holds hundreds of megabytes.
--- ==============================================================================

local M = {}

--- Reads the first bytes of a file.
--- @param path string Absolute path.
--- @param count integer Most bytes to read.
--- @return string|nil head The whole file when it is shorter; nil when it is empty
--- or cannot be read, which its owner reports when it opens it.
function M.read(path, count)
	local file = io.open(path, "rb")
	if not file then return nil end
	local head = file:read(count)
	file:close()
	return head
end

return M
