--- tests/unit/core/lifecycle/startup/test_deleted_folder_start.lua

--- ==============================================================================
--- MODULE: Start From A Deleted Folder
--- DESCRIPTION:
--- The entry point resolves a relative script path against the working folder.
--- When that folder is gone getcwd answers NULL, which is a true value in LuaJIT:
--- the refusal never ran and the process died reading a NULL string.
--- ==============================================================================

local helpers = require("tests.helpers")
if not pcall(require, "ffi") then return end
local uv = require("luv")
local quote = require("core.text.engine.utils_core").shell_quote

--- Starts the entry point by a relative path from a folder deleted under it.
--- @param folder string Name of the folder the driver is linked from.
--- @return integer status, string output
local function start_from_deleted(folder)
	local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-gone-XXXXXX"))
	assert(uv.fs_symlink((helpers.driver_root():gsub("/$", "")), root .. "/" .. folder))
	assert(uv.fs_mkdir(root .. "/gone", 448))
	local pipe = assert(io.popen(table.concat({ "cd", quote(root .. "/gone"), "&& rmdir", quote(root .. "/gone"),
		"&&", quote(assert(arg[-1])), quote("../" .. folder .. "/ergopti_hotstrings.lua"), "--version 2>&1; echo \"status $?\"" }, " ")))
	local output = pipe:read("*a")
	pipe:close()
	uv.fs_unlink(root .. "/" .. folder)
	uv.fs_rmdir(root)
	return tonumber(output:match("status (%d+)%s*$")), output
end

helpers.describe("entry point: a working folder that no longer exists", function()
	for name, folder in pairs({ ["a plain path"] = "driver", ["a path with a template delimiter"] = "dri;ver" }) do
		helpers.it("(deleted-folder-start) is refused in words: " .. name, function()
			local status, output = start_from_deleted(folder)
			helpers.assert_eq(status, 1, "a refusal, not a crash: " .. output)
			helpers.assert_contains(output, "working folder")
		end)
	end
end)
