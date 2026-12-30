--- tests/unit/core/fs/adapters/test_file_readers_close.lua

--- ==============================================================================
--- MODULE: The File Readers Close What They Open
--- DESCRIPTION:
--- core/fs/adapters/file_head.lua and shared_file.lua each open one handle per
--- read and close it before they answer, so a reader called on every menu
--- build leaves no descriptor behind.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs a body with io.open answering a recording handle.
--- @param text string What the handle reads.
--- @param body function Called with the list of opened handles.
local function with_recorded_open(text, body)
	local real_open, opened = io.open, {}
	io.open = function()
		local handle = { closes = 0 }
		function handle.read(_, count)
			return type(count) == "number" and text:sub(1, count) or text
		end
		function handle.close(self) self.closes = self.closes + 1; return true end
		opened[#opened + 1] = handle
		return handle
	end
	local ok, err = pcall(body, opened)
	io.open = real_open
	if not ok then error(err, 0) end
end

helpers.describe("the file readers (macOS)", function()
	helpers.it("close the head they read", function()
		local reader = helpers.load_with_stubs("core.fs.adapters.file_head", {})
		with_recorded_open("SQLite format 3", function(opened)
			helpers.assert_eq(reader.read("/ledger.db", 6), "SQLite")
			helpers.assert_eq(#opened, 1)
			helpers.assert_eq(opened[1].closes, 1, "the handle must be closed once")
		end)
	end)

	helpers.it("close the shipped file they read", function()
		local reader = helpers.load_with_stubs("core.fs.adapters.shared_file", {})
		with_recorded_open("[tap_hold]\n", function(opened)
			helpers.assert_eq(reader.read("tap_hold/data/defaults.toml"), "[tap_hold]\n")
			helpers.assert_eq(#opened, 1)
			helpers.assert_eq(opened[1].closes, 1, "the handle must be closed once")
		end)
	end)
end)
