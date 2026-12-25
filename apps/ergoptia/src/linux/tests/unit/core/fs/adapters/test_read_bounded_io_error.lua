--- tests/unit/core/fs/adapters/test_read_bounded_io_error.lua

--- ==============================================================================
--- MODULE: Bounded Read That The Kernel Refuses
--- DESCRIPTION:
--- A read error was reported as an empty file, so a caller could take a failing
--- disk for an empty document. /proc/self/mem is a regular file whose first byte
--- cannot be read: read(n) answers nil and the system's input/output error.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = helpers.fresh_module("core.fs.adapters.file_system")

helpers.describe("file system: a bounded read that fails", function()
	helpers.it("is an error, as M.read answers nil for the same file", function()
		helpers.assert_nil(Files.read("/proc/self/mem"))
		local content, status, detail = Files.read_bounded("/proc/self/mem", 10)
		helpers.assert_nil(content)
		helpers.assert_eq(status, "error")
		-- The C library words the error: musl says "I/O error".
		local file = assert(io.open("/proc/self/mem", "rb"))
		local _, worded = file:read(1)
		file:close()
		helpers.assert_contains(detail, worded)
	end)
end)
