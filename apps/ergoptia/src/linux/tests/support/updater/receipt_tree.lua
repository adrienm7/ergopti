--- tests/support/updater/receipt_tree.lua

--- ==============================================================================
--- MODULE: Receipt Tree Fixture
--- DESCRIPTION:
--- A real scratch folder holding an installed tree and the schema of the current
--- installation, for the tests of the installation receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local M = {}

function M.read(path)
	local handle = assert(io.open(path, "rb"))
	local bytes = handle:read("*a")
	handle:close()
	return bytes
end

M.SCHEMA_TEXT = M.read(helpers.driver_root() .. "/install/ownership_schema.sh")

function M.write(path, bytes)
	local handle = assert(io.open(path, "wb"))
	handle:write(bytes)
	handle:close()
end

function M.mkdirs(base, relative)
	local path = base
	for part in relative:gmatch("[^/]+") do
		path = path .. "/" .. part
		uv.fs_mkdir(path, 448)
	end
end

local function remove(path)
	local stat = uv.fs_lstat(path)
	if not stat then return end
	if stat.type ~= "directory" then return assert(uv.fs_unlink(path)) end
	local request = assert(uv.fs_scandir(path))
	while true do
		local name = uv.fs_scandir_next(request)
		if not name then break end
		remove(path .. "/" .. name)
	end
	assert(uv.fs_rmdir(path))
end

--- Calls body(base) in a new scratch folder and removes it afterwards.
function M.scratch(body)
	local base = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/receipt.XXXXXX"))
	local ok, failure = pcall(body, base)
	remove(base)
	if not ok then error(failure, 0) end
end

return M
