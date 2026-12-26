--- tests/unit/gestures/engine/engine/test_lifecycle_primer.lua

--- ==============================================================================
--- MODULE: Gesture Primer and Emergency Recycle
--- DESCRIPTION:
--- The primer tap sees gesture events before any touch frame: it never consumes
--- them, and while no frame has arrived it re-attaches the watchers, at most
--- once per cooldown and never after a stop or a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local EVENT = { getType = function() return 29 end }

local function started(scenario)
	H.run({}, function(gestures, ctx)
		helpers.assert_eq(gestures.start(), true)
		scenario(gestures, ctx)
	end)
end

--- Delivers one gesture event and returns what the tap answered.
local function prime(ctx, index)
	return ctx.primers[index or #ctx.primers].callback(EVENT)
end

local function scheduled(ctx) return #ctx.delayed - 1 end





-- =================================
-- =================================
-- ======= 1/ The Primer Tap =======
-- =================================
-- =================================

helpers.describe("the gesture primer tap", function()
	helpers.it("subscribes to every gesture-class event", function()
		started(function(_, ctx)
			helpers.assert_eq(ctx.primer_types, { 29, 22, 61, 62, 31, 30, 18, 37, 32 })
			helpers.assert_eq(H.logged(ctx, "info", "primer subscribing to 9 types: gesture, scrollWheel, "
				.. "beginGesture, endGesture, swipe, magnify, rotate, directTouch, smartMagnify"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "primer eventtap committed"), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "is unavailable"), 0)
		end)
	end)

	helpers.it("skips an event type this Hammerspoon does not have", function()
		H.run({ event_types = { gesture = 29, scrollWheel = 22, magnify = 30 } }, function(gestures, ctx)
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(ctx.primer_types, { 29, 22, 30 })
			helpers.assert_eq(H.logged(ctx, "info", "3 types: gesture, scrollWheel, magnify"), 1)
			helpers.assert_eq(H.logged(ctx, "debug",
				"primer event type 'swipe' is unavailable in this Hammerspoon version"), 1)
		end)
	end)

	helpers.it("never consumes an event, before or after frames flow", function()
		started(function(_, ctx)
			helpers.assert_eq(prime(ctx), false)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			H.clear(ctx)
			ctx.clock = 1010
			helpers.assert_eq(prime(ctx), false)
			helpers.assert_eq(scheduled(ctx), 1, "frames flow: nothing more to recycle")
			helpers.assert_eq(H.logged(ctx, "debug", "PRIMER caught"), 0)
		end)
	end)

	helpers.it("stays silent once it is no longer the live tap", function()
		started(function(gestures, ctx)
			gestures.stop()
			H.clear(ctx)
			helpers.assert_eq(prime(ctx, 1), false)
			helpers.assert_eq(#ctx.logs, 0)
			helpers.assert_eq(scheduled(ctx), 0)
			helpers.assert_eq(gestures.start(), true)
			H.clear(ctx)
			helpers.assert_eq(prime(ctx, 1), false)
			helpers.assert_eq(#ctx.logs, 0)
		end)
	end)

	helpers.it("throttles its diagnosis to one line per 0.2 s and numbers the events", function()
		started(function(gestures, ctx)
			ctx.clock = 0.2
			prime(ctx)
			helpers.assert_eq(H.logged(ctx, "debug", "PRIMER caught"), 0, "not more than 0.2 s after zero")
			ctx.clock = 0.25
			prime(ctx)
			helpers.assert_eq(H.logged(ctx, "debug",
				"PRIMER caught event#2 type=29 BEFORE any touchdevice frame"), 1)
			ctx.clock = 0.4
			prime(ctx)
			helpers.assert_eq(H.logged(ctx, "debug", "PRIMER caught"), 1)
			ctx.clock = 0.5
			prime(ctx)
			helpers.assert_eq(H.logged(ctx, "debug", "PRIMER caught event#4 "), 1)
			gestures.diagnose()
			helpers.assert_eq(H.logged(ctx, "info", "primer event count:   4"), 1)
		end)
	end)
end)

helpers.describe("the gesture primer tap, further cases", function()
	helpers.it("counts events again from zero after a restart", function()
		started(function(gestures, ctx)
			prime(ctx)
			gestures.stop()
			H.clear(ctx)
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(H.logged(ctx, "success", "primer events so far: 0"), 1)
			prime(ctx)
			helpers.assert_eq(H.logged(ctx, "debug", "PRIMER caught event#1 "), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "SCHEDULED"), 1, "a restart resets the cooldown")
		end)
	end)

	helpers.it("recycles for the first gesture event after a start, whatever the clock says", function()
		started(function(_, ctx)
			ctx.clock = 1.5
			prime(ctx)
			helpers.assert_eq(scheduled(ctx), 1)
		end)
	end)

	helpers.it("ignores an event delivered before the tap is committed", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.primer_start = function() prime(ctx) end
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(H.logged(ctx, "success", "primer events so far: 0"), 1)
			helpers.assert_eq(scheduled(ctx), 0)
		end)
	end)

	helpers.it("counts the events delivered while the start still runs", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.wake_start = function() prime(ctx) end
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(H.logged(ctx, "success",
				"gestures module startup COMPLETE — primer events so far: 1"), 1)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Emergency Recycle =======
-- ====================================
-- ====================================

helpers.describe("the emergency recycle", function()
	helpers.it("is deferred, then wakes the HID system and re-attaches", function()
		started(function(_, ctx)
			prime(ctx)
			helpers.assert_eq(scheduled(ctx), 1)
			helpers.assert_eq(ctx.delayed[2].delay, 0.02)
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_eq(H.logged(ctx, "debug", "SCHEDULED in 20ms (first_frame=false, watchers=1)"), 1)
			ctx.mouse_moves = {}
			ctx.delayed[2].fn()
			helpers.assert_eq(#ctx.mouse_moves, 2)
			helpers.assert_eq(#ctx.watchers, 2)
			helpers.assert_eq(H.logged(ctx, "debug", "EMERGENCY RECYCLE executing now"), 1)
			helpers.assert_eq(H.logged(ctx, "error", "Emergency"), 0)
		end)
	end)

	helpers.it("waits out one whole second before the next one", function()
		started(function(_, ctx)
			prime(ctx)
			ctx.clock = 1000.75
			prime(ctx)
			helpers.assert_eq(scheduled(ctx), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "DEBOUNCED (last fire was 0.75s ago)"), 1)
			ctx.clock = 1001
			prime(ctx)
			helpers.assert_eq(scheduled(ctx), 2)
		end)
	end)

	helpers.it("says when the recycle leaves debt", function()
		started(function(_, ctx)
			prime(ctx)
			ctx.ctl.watcher_stop = "stuck"
			ctx.delayed[2].fn()
			helpers.assert_eq(H.logged(ctx, "error",
				"Emergency watcher recycle left cleanup or acquisition debt."), 1)
		end)
	end)

	helpers.it("is abandoned when the first frame arrives in the meantime", function()
		started(function(_, ctx)
			prime(ctx)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			ctx.delayed[2].fn()
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_eq(H.logged(ctx, "done",
				"Emergency recycle ABORTED — first frame arrived in the meantime."), 1)
		end)
	end)

	local idle = {
		["gestures are paused"] = function(gestures) gestures.suspend() end,
		["gestures stopped"] = function(gestures) gestures.stop() end,
		["gestures restarted"] = function(gestures) gestures.stop() ; gestures.start() end,
		["gestures are off behind a kept timer"] = function(gestures, ctx)
			ctx.ctl.watcher_stop = "stuck"
			gestures.stop()
		end,
	}
	for name, arrange in pairs(idle) do
		helpers.it("does nothing when " .. name, function()
			started(function(gestures, ctx)
				prime(ctx)
				arrange(gestures, ctx)
				ctx.mouse_moves = {}
				local attached = #ctx.watchers
				ctx.delayed[2].fn()
				helpers.assert_eq(ctx.mouse_moves, {})
				helpers.assert_eq(#ctx.watchers, attached)
				helpers.assert_eq(H.logged(ctx, "debug", "EMERGENCY RECYCLE"), 0)
			end)
		end)
	end
end)
