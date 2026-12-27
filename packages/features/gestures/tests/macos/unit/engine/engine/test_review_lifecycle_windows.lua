--- tests/unit/gestures/engine/engine/test_review_lifecycle_windows.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Narrow Windows
--- DESCRIPTION:
--- Host callbacks delivered inside a step that is still acquiring: a timer tick
--- or a lifecycle call during a timer acquisition, a wake during a watcher
--- registration, and globals a previous instance left behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local WAKE = 11





-- =====================================
-- =====================================
-- ======= 1/ Timer Acquisitions =======
-- =====================================
-- =====================================

helpers.describe("a call delivered while a discovery timer is acquired", function()
	helpers.it("keeps the safety probe of a replaced start silent through later restarts", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.timer = function()
				helpers.assert_eq(gestures.disable_all(), true)
				helpers.assert_eq(gestures.stop(), true)
				helpers.assert_eq(gestures.stop(), true)
				helpers.assert_eq(gestures.start(), true)
			end
			helpers.assert_eq(gestures.enable_all(), false)
			local stale_probe = ctx.delayed[1].fn
			for _ = 1, 2 do
				helpers.assert_eq(gestures.start(), true)
				local moves = #ctx.mouse_moves
				stale_probe()
				helpers.assert_eq(#ctx.mouse_moves, moves)
				helpers.assert_eq(gestures.stop(), true)
			end
		end)
	end)

	helpers.it("ignores a tick of a timer that is not committed yet", function()
		H.run({}, function(gestures, ctx)
			local health_timers
			ctx.ctl.hooks.timer = function()
				ctx.ctl.primer_stop = "false"
				helpers.assert_eq(gestures.disable_all(), false)
				ctx.ctl.primer_stop = nil
				_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
				ctx.timers[#ctx.timers].callback()
				health_timers = H.traced(ctx, "timer.every:30")
			end
			gestures.start()
			helpers.assert_eq(health_timers, 0)
		end)
	end)

	helpers.it("aborts a start whose timer cannot be acquired over unsettled debt", function()
		H.run({}, function(gestures, ctx)
			local clock = _G.hs.timer.secondsSinceEpoch
			ctx.ctl.hooks.watcher_start = function()
				_G.hs.timer.secondsSinceEpoch = function()
					_G.hs.timer.secondsSinceEpoch = clock
					gestures.stop()
					helpers.assert_eq(gestures.start(), true)
					ctx.ctl.cancel_timer = "refuse"
					helpers.assert_eq(gestures.stop(), false)
					return clock()
				end
			end
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error", "discovery timer could not be committed"), 1)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Watchers And Reload =======
-- ======================================
-- ======================================

helpers.describe("what a new watcher and a reload start from", function()
	helpers.it("counts from zero a watcher published over one that a wake published meanwhile", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.enable_all(), true)
			ctx.ctl.hooks.frame_callback = function()
				ctx.wakes[1].callback(WAKE)
				H.frame(ctx, 42, { {} }, 1)
			end
			ctx.wakes[1].callback(WAKE)
			gestures.diagnose()
			helpers.assert_eq(H.logged(ctx, "info", "frame_count=0"), 1)
		end)
	end)

	for _, name in ipairs({ "ERGOPTI_SLEEP_WATCHER", "ERGOPTI_GESTURE_PRIMER" }) do
		helpers.it("owns nothing when " .. name .. " was left false", function()
			H.run({ globals = { [name] = false } }, function(gestures, ctx)
				helpers.assert_eq(_G[name], nil)
				helpers.assert_eq(gestures.disable_all(), true)
				helpers.assert_eq(H.traced(ctx, "engine.stop"), 0)
			end)
		end)
	end
end)
