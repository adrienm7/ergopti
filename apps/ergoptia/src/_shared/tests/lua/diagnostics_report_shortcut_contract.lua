--- _shared/tests/lua/diagnostics_report_shortcut_contract.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut Contract
--- DESCRIPTION:
--- One report per press on both Lua drivers: a held key repeats and every report
--- opens a form (diagnostics/engine/report_shortcut.lua). The Windows twin is
--- test_report_shortcut.ahk.
--- ==============================================================================

return function(helpers)
	helpers.describe("shared bug report shortcut (report-shortcut)", function()
		helpers.it("reports once per press, and again after the repeat window", function()
			local clock, reports = 0, 0
			local press = require("diagnostics.engine.report_shortcut").new({
				now = function() return clock end, repeat_ms = 2000,
				report = function() reports = reports + 1 end,
			})
			helpers.assert_true(press())
			clock = 500
			helpers.assert_eq(press(), false, "a held key opens no second form")
			helpers.assert_eq(reports, 1)
			clock = 2500
			helpers.assert_true(press())
			helpers.assert_eq(reports, 2)
		end)

		helpers.it("survives a report that raises", function()
			local press = require("diagnostics.engine.report_shortcut").new({
				now = function() return 0 end, repeat_ms = 1, report = function() error("no browser") end,
			})
			helpers.assert_eq(press(), false, "the key press ends normally")
		end)
	end)
end
