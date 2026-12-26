--- tests/unit/diagnostics/ui/test_log_export_refusal_reason.lua

--- ==============================================================================
--- MODULE: Refused Log Export Names Its Cause (Linux)
--- DESCRIPTION:
--- An export without a redactor writes nothing and logs why, so a field log
--- tells a missing redactor from an unreadable file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local MODULE = "diagnostics.ui.log_export"

helpers.describe("log export without a redactor (linux)", function()
	helpers.it("logs the missing redactor as the cause", function()
		local logger, lines = Doubles.logger()
		Doubles.with({
			["core.logger.engine.shim"] = logger,
			["core.fs.engine.native_directory"] = { entries = function(dir)
				if dir == "/l" then return { { name = "bootstrap.log", kind = "file" } } end
				return {}
			end },
		}, { MODULE }, function()
			local Export = require(MODULE)
			Export._set_services({
				logs_dir = function() return "/l" end,
				default_dir = function() return "/l" end,
				redactor = function() return nil end,
				translate = function(key) return key end,
				notify = function() end,
			})
			helpers.assert_eq(Export.run(), false)
			Export._set_services(nil)
		end)
		helpers.assert_eq(lines[#lines], "error: The logs could not be exported: the log redactor is unavailable.")
	end)
end)
