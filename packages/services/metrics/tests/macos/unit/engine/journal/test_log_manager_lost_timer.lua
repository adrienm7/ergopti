--- tests/unit/metrics/engine/journal/test_log_manager_lost_timer.lua

--- ==============================================================================
--- MODULE: A Write Timer Armed While Another One Is Refused
--- DESCRIPTION:
--- The line saying a timer was refused can queue a row, whose own timer is
--- accepted. A stop must give that timer back: it would otherwise ring, and
--- write, with the metrics off.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

helpers.describe("a write timer armed from the line that reports a refused one", function()
	helpers.it("is given back by the stop", function()
		World.with(nil, function(manager, world)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local arm, refused = scheduler.after, false
			scheduler.after = function(...)
				if refused then return arm(...) end
				refused = true
				-- As the real scheduler: it reports the refusal, then answers a handle without a timer
				manager.log_shortcut("b", "B")
				return { committed = false }, false
			end
			manager.log_shortcut("a", "A")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_nil(world.timers[1].timer, "the timer still rings after the stop")
		end)
	end)
end)
