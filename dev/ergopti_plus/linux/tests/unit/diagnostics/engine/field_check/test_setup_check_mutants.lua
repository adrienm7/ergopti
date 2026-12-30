--- tests/unit/diagnostics/engine/field_check/test_setup_check_mutants.lua

--- ==============================================================================
--- MODULE: Session Setup Check Deferred Commands (Linux)
--- DESCRIPTION:
--- A started command decides its step when it answers, not when it starts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("diagnostics.engine.field_check.setup_check")
local Report = require("diagnostics.engine.field_check.report")

helpers.describe("session setup check deferred commands", function()
	helpers.it("records each command step only once its answer arrives", function()
		local report = Report.new_report("setup")
		local pending, finished = {}, 0
		Check.run({
			access = function() return true end,
			list_dir = function() return { "event0" } end,
			focus_status = function() return "ready" end,
			run = function(_, done)
				pending[#pending + 1] = done
				return {}
			end,
		}, report, function() finished = finished + 1 end)
		helpers.assert_eq(report.has("unit_enabled"), false)
		helpers.assert_eq(#pending, 1, "the second command waits for the first")
		pending[1](0)
		helpers.assert_eq(report.has("unit_enabled"), true)
		helpers.assert_eq(report.has("polkit_agent"), false)
		pending[2](0)
		helpers.assert_eq(finished, 1)
		helpers.assert_eq(report.result().passed, true)
	end)
end)
