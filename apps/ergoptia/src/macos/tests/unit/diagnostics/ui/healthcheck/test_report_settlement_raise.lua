--- tests/unit/diagnostics/ui/healthcheck/test_report_settlement_raise.lua

--- ==============================================================================
--- MODULE: Desktop Opener Settlement Probe Raising (macOS)
--- DESCRIPTION:
--- A task whose settlement probe raises at the deadline still gets its caller
--- an answer, flagged as not cleaned up; the exception once escaped instead.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.diagnostics_healthcheck.report_world")

helpers.describe("diagnostics desktop opener: a raising settlement probe", function()
	World.case("answers the deadline with the cleanup still pending", function(Report, world)
		World.reveal(Report, world)
		world.spawn.query_throws = true
		world.timers[1].callback()
		helpers.assert_eq(world.outcomes, { { ok = false, error = "desktop opener deadline", cleanup_pending = true } })
	end)
end)
