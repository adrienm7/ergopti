--- tests/unit/diagnostics/ui/healthcheck/test_report_effect_edges.lua

--- ==============================================================================
--- MODULE: Diagnostics Report Effects Edges (macOS)
--- DESCRIPTION:
--- An exit delivered while the opener is being stopped is no success, a report
--- name without an extension is saved as it is, a successful reveal warns of
--- nothing and a Mac whose home is unknown reports no bug.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.diagnostics_healthcheck.report_world")

helpers.describe("diagnostics report effects: edges", function()
	World.case("counts no success for an exit delivered while the deadline stops it", function(Report, world)
		World.reveal(Report, world)
		local task = world.tasks[1]
		task.terminate = function()
			task.finish(0)
			return true
		end
		world.timers[1].callback()
		helpers.assert_eq(world.outcomes, { { ok = false, code = 0, error = "desktop opener deadline" } })
	end)

	World.case("warns of nothing when the report was revealed", function(Report, world)
		world.clipboard_answer, world.url_answer = true, true
		Report.report_bug(nil, nil, function() end)
		helpers.assert_eq(#world.tasks, 1)
		world.tasks[1].finish(0)
		helpers.assert_eq(world.warns, {})
	end)

	World.case("reports no bug from a Mac whose home is unknown", function(Report, world)
		local outcomes = {}
		Report.report_bug(nil, {
			identity = function() return {} end,
			copy = function(text) world.copied[#world.copied + 1] = text return true end,
			notify = function() return true end,
		}, function(ok) outcomes[#outcomes + 1] = ok end)
		helpers.assert_eq(outcomes, { false })
		helpers.assert_eq(world.copied, {})
	end)
end)
