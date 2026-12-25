--- tests/unit/diagnostics/ui/healthcheck/test_report_opener_retirement.lua

--- ==============================================================================
--- MODULE: Desktop Opener Retirement (macOS)
--- DESCRIPTION:
--- A settled task releases its deadline and is never cancelled again, every
--- caller gets a request it can cancel, and a deadline that fires while it is
--- being armed leaves no timer behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.diagnostics_healthcheck.report_world")

helpers.describe("diagnostics desktop opener: retirement", function()
	World.case("releases the deadline once the task reports it settled", function(Report, world)
		World.reveal(Report, world)
		world.tasks[1].settled = true
		world.tasks[1].observer()
		helpers.assert_eq(world.timers[1].cancelled, 1)
	end)

	World.case("forgets a cancelled opener whose task had already settled", function(Report, world)
		local request = World.reveal(Report, world)
		world.tasks[1].settled = true
		request.cancel()
		World.reveal(Report, world)
		helpers.assert_eq(world.tasks[1].terminated, 1)
	end)

	World.case("claims no pending cleanup when no task was ever built", function(Report, world)
		world.spawn = { nothing = true }
		World.reveal(Report, world)
		helpers.assert_eq(world.outcomes, { { ok = false, error = "desktop opener construction refused" } })
	end)

	World.case("hands a superseded owner a request it can still cancel", function(Report, world)
		for _, supersede in ipairs({
			function() world.current = false end,
			function() world.spawn = { hook = function() world.current = false end } end,
			function() world.spawn = { timer_hook = function() world.current = false end } end,
		}) do
			world.current, world.spawn = true, {}
			supersede()
			local request = World.reveal(Report, world)
			helpers.assert_eq(type(request.cancel), "function")
		end
	end)

	World.case("leaves no timer when the deadline fires while it is armed", function(Report, world)
		world.spawn = { timer_hook = function() world.timers[1].callback() end }
		local request = World.reveal(Report, world)
		helpers.assert_eq(type(request.cancel), "function")
		helpers.assert_eq(world.timers[1].cancelled, 1)
		helpers.assert_eq(world.tasks[1].started, 0)
	end)
end)
