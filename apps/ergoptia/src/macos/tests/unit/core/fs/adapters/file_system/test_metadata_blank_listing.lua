--- tests/unit/core/fs/adapters/file_system/test_metadata_blank_listing.lua

--- ==============================================================================
--- MODULE: FileSystem Metadata Of A Blank Listing
--- DESCRIPTION:
--- The first line of an ACL listing names the file and is dropped whole, even an
--- empty one: the first entry after it belongs to the file's rights.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

helpers.describe("FileSystem.write metadata of a blank listing", function()
	helpers.it("compares the same entries before and after the copy", function()
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			world.file("/w/a", "old")
			world.before.ls = World.refuse("\n 0: user:me allow read\n", 0)
			helpers.assert_eq(table.pack(fs.write("/w/a", "new"))[1], true)
			helpers.assert_eq(world.bytes("/w/a"), "new")
		end)
	end)
end)

return true
