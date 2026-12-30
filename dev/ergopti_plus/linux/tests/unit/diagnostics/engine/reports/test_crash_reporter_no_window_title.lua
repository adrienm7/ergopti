--- tests/unit/diagnostics/engine/reports/test_crash_reporter_no_window_title.lua

--- ==============================================================================
--- MODULE: A Crash Report Holds No Window Title (Linux)
--- DESCRIPTION:
--- A title names a document or a person: the report on disk holds none, not even
--- one a caller puts in its context (maintainer decision).
--- ==============================================================================

local helpers = require("tests.helpers")
local dumped = require("tests.support.diagnostics.crash_dump_world")

local TITLE = "Invoice for quimby"

helpers.describe("crash report: no window title (linux)", function()
	helpers.it("writes none, though the caller names one", function()
		local written = dumped(function() return { warn_count = 0, err_count = 0 } end,
			{ active_title = TITLE, window_title = TITLE, active_app = TITLE })
		helpers.assert_contains(written, "boom")
		helpers.assert_eq(written:find("quimby", 1, true), nil, written)
	end)
end)
