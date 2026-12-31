--- tests/unit/core/fs/adapters/test_shared_file_read.lua

--- ==============================================================================
--- MODULE: A Shipped File Is Read Whole Or Stops The Caller
--- DESCRIPTION:
--- core/fs/adapters/shared_file.lua gives a shipped data file as it is on disk,
--- and raises with the file's own path when the installation lacks it.
--- ==============================================================================

local helpers = require("tests.helpers")

local SHIPPED = "tap_hold/data/defaults.toml"

helpers.describe("the reader of shipped files (macOS)", function()
	helpers.it("returns a shipped file whole", function()
		local reader = helpers.load_with_stubs("core.fs.adapters.shared_file", {})
		local handle = assert(io.open(helpers.shared(SHIPPED), "r"))
		local expected = handle:read("*a")
		handle:close()
		helpers.assert_true(#expected > 0, "the fixture file is not empty")
		helpers.assert_eq(reader.read(SHIPPED), expected)
	end)

	helpers.it("raises and names the file a broken installation lacks", function()
		local reader = helpers.load_with_stubs("core.fs.adapters.shared_file", {})
		local ok, err = pcall(reader.read, "tap_hold/data/absent.toml")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("the shared file tap_hold/data/absent.toml is unreadable", 1, true) ~= nil,
			tostring(err))
	end)
end)
