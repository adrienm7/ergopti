--- tests/unit/core/fs/adapters/ports/test_write_lock_suffix.lua

--- ==============================================================================
--- MODULE: Write Lock Suffix
--- DESCRIPTION:
--- Pins the end of every write lock's file name: hidden, and with its version.
---
--- WHY:
--- Two running versions of the app only exclude each other through the same file.
--- A lock renamed by an update lets both write one preference file at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local WriteLockPath = require("core.fs.adapters.write_lock_path")

helpers.describe("write lock: its file name", function()
	helpers.it("ends with the first version of the lock, behind a hidden prefix", function()
		helpers.assert_eq(WriteLockPath.SUFFIX:match("^%.%l+(%-write%-lock%-v1)$"), "-write-lock-v1")
	end)
end)

return true
