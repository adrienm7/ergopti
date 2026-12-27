--- tests/unit/gestures/engine/engine/test_lifecycle_reentrancy.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Re-entrancy
--- DESCRIPTION:
--- The lifecycle guards against a second call made while a step is still running:
--- a start made while a stop releases, a resume or a removed permission while a
--- start runs. Each leaves a runtime that the next switch can rebuild.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

--- Runs a start while the stop releases the first watcher: the stop then takes the
--- new owners down, so the module counts as live while it owns nothing.
local function live_without_owners(scenario)
	H.run({}, function(gestures, ctx)
		helpers.assert_eq(gestures.enable_all(), true)
		local watcher = ctx.watchers[1]
		local stop = watcher.stop
		watcher.stop = function(self)
			watcher.stop = stop
			ctx.ctl.devices = {}
			helpers.assert_eq(gestures.start(), true)
			return stop(self)
		end
		helpers.assert_eq(gestures.stop(), true)
		ctx.ctl.devices = { 42 }
		helpers.assert_eq(_G.ERGOPTI_GESTURE_PRIMER, nil)
		helpers.assert_eq(_G.ERGOPTI_SLEEP_WATCHER, nil)
		scenario(gestures, ctx)
	end)
end





-- =====================================
-- =====================================
-- ======= 1/ Overtaken Calls ==========
-- =====================================
-- =====================================

helpers.describe("a gesture lifecycle call made inside another", function()
	helpers.it("lets a switch-off settle a runtime that lost its owners, then rebuilds", function()
		live_without_owners(function(gestures, ctx)
			helpers.assert_eq(gestures.disable_all(), true)
			local built = #ctx.primers
			helpers.assert_eq(gestures.enable_all(), true)
			helpers.assert_eq(#ctx.primers, built + 1)
			helpers.assert_true(ctx.primers[#ctx.primers].running)
		end)
	end)

	helpers.it("abandons a start during which the permission is removed", function()
		live_without_owners(function(gestures, ctx)
			ctx.ctl.hooks.engine_init = function() ctx.listeners.gestures(false) end
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(_G.ERGOPTI_GESTURE_PRIMER, nil)
			helpers.assert_eq(#H.live_timers(ctx), 0)
		end)
	end)

	helpers.it("abandons a start that a refused resume paused, and accepts the next one", function()
		H.run({}, function(gestures, ctx)
			gestures.suspend()
			helpers.assert_eq(gestures.set_enabled_under_suspension(true), true)
			local nested
			ctx.ctl.hooks.engine_init = function() nested = gestures.resume() end
			helpers.assert_eq(gestures.resume(), false)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(gestures.is_suspended(), true)
			helpers.assert_eq(_G.ERGOPTI_GESTURE_PRIMER, nil)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_true(_G.ERGOPTI_GESTURE_PRIMER:isEnabled())
		end)
	end)
end)
