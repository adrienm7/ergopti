--- tests/unit/diagnostics/engine/field_check/behaviour/test_session_passing_values.lua

--- ==============================================================================
--- MODULE: Field Check, Values of Passing FIFO Steps
--- DESCRIPTION:
--- A FIFO step that passes carries no failure value: a report must not say a
--- removed folder was « left_behind », nor repeat « present » for a kept pipe.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Session = require("diagnostics.engine.field_check.session")

--- Runs the FIFO check over a guarded adapter where every command succeeds.
--- @return table steps Keyed by id.
local function healthy_fifo()
	local report = Report.new_report("fifo_safety")
	Session.fifo_safety({
		fifo = function()
			return {
				dir = "/d",
				mode = function() return "present", "named pipe" end,
				exists = function() return true end,
				append = function() return false end,
				write = function() return false end,
			}
		end,
		after = function(_, callback) callback() end,
		exec = function(_, _, _, callback) callback(0, "") end,
	}, report, function() end)
	local steps = {}
	for _, step in ipairs(report.result().steps) do steps[step.id] = step end
	return steps
end

helpers.describe("field session: passing FIFO steps", function()
	helpers.it("names nothing left behind when the folder was removed", function()
		local step = healthy_fifo().fifo_cleanup
		helpers.assert_eq(step.state, "pass")
		helpers.assert_nil(step.value)
	end)

	helpers.it("adds no status to a pipe that was kept", function()
		local step = healthy_fifo().fifo_kept
		helpers.assert_eq(step.state, "pass")
		helpers.assert_nil(step.value)
	end)
end)
