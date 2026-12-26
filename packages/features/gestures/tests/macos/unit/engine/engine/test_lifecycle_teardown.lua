--- tests/unit/gestures/engine/engine/test_lifecycle_teardown.lua

--- ==============================================================================
--- MODULE: Gesture Teardown, Wake, Permission and Diagnosis
--- DESCRIPTION:
--- Stop releases each native owner and keeps the ones that refuse; wake events
--- re-attach the trackpads; the Accessibility permission releases and restores
--- the runtime; diagnose writes what the runtime holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function started(scenario)
	H.run({}, function(gestures, ctx)
		helpers.assert_eq(gestures.start(), true)
		H.clear(ctx)
		scenario(gestures, ctx)
	end)
end

local function gate(ctx, open) ctx.listeners.gestures(open) end





-- =======================
-- =======================
-- ======= 1/ Stop =======
-- =======================
-- =======================

helpers.describe("stopping gestures", function()
	helpers.it("releases every owner, once", function()
		started(function(gestures, ctx)
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(ctx.watchers[1].running_state, false)
			helpers.assert_eq(ctx.primers[1].running, false)
			helpers.assert_eq(ctx.wakes[1].running, false)
			helpers.assert_eq(#H.live_timers(ctx), 0)
			helpers.assert_eq(_G.ERGOPTI_GESTURE_PRIMER, nil)
			helpers.assert_eq(_G.ERGOPTI_SLEEP_WATCHER, nil)
			helpers.assert_eq(H.logged(ctx, "start", "Stopping gestures module…"), 1)
			helpers.assert_eq(H.logged(ctx, "success", "Gestures module stopped."), 1)
			helpers.assert_eq(H.logged(ctx, "error", ""), 0)
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_eq(H.traced(ctx, "primer.stop"), 1)
			helpers.assert_eq(H.traced(ctx, "wake.stop"), 1)
		end)
	end)

	for _, mode in ipairs({ "throw", "false", "nil" }) do
		helpers.it("keeps a primer that answers " .. mode, function()
			started(function(gestures, ctx)
				ctx.ctl.primer_stop = mode
				helpers.assert_eq(gestures.stop(), false)
				helpers.assert_true(_G.ERGOPTI_GESTURE_PRIMER == ctx.primers[1])
				helpers.assert_eq(H.logged(ctx, "error", "Gesture primer stop failed; exact cleanup remains owned: "), 1)
				helpers.assert_eq(H.logged(ctx, "error", "native runtime release incomplete"), 1)
				helpers.assert_eq(H.logged(ctx, "success", "Gestures module stopped."), 0)
				H.clear(ctx)
				helpers.assert_eq(ctx.primers[1].callback({ getType = function() return 29 end }), false)
				helpers.assert_eq(#ctx.logs, 0, "a primer being released is fenced")
			end)
		end)

		helpers.it("keeps a wake watcher that answers " .. mode, function()
			started(function(gestures, ctx)
				ctx.ctl.wake_stop = mode
				helpers.assert_eq(gestures.stop(), false)
				helpers.assert_true(_G.ERGOPTI_SLEEP_WATCHER == ctx.wakes[1])
				helpers.assert_eq(H.logged(ctx, "error",
					"Gesture wake watcher stop failed; exact cleanup remains owned: "), 1)
				H.clear(ctx)
				ctx.wakes[1].callback(11)
				helpers.assert_eq(#ctx.logs, 0, "a wake watcher being released is fenced")
			end)
		end)
	end

	for _, mode in ipairs({ "refuse", "throw" }) do
		helpers.it("reports an engine that answers " .. mode, function()
			started(function(gestures, ctx)
				ctx.ctl.engine_stop = mode
				helpers.assert_eq(gestures.stop(), false)
				helpers.assert_eq(H.logged(ctx, "error", "Gesture engine stop failed: "), 1)
				helpers.assert_eq(H.logged(ctx, "error", "native runtime release incomplete"), 1)
			end)
		end)

		helpers.it("reports an action cleanup that answers " .. mode, function()
			started(function(gestures, ctx)
				ctx.ctl.cleanup = mode
				helpers.assert_eq(gestures.stop(), false)
				helpers.assert_eq(gestures.is_enabled(), false)
				helpers.assert_eq(ctx.primers[1].running, false, "native owners are still released")
				helpers.assert_eq(H.logged(ctx, "error",
					"Gestures runtime teardown incomplete; native cleanup is retryable."), 1)
				helpers.assert_eq(H.logged(ctx, "error", "native runtime release incomplete"), 0)
			end)
		end)
	end
end)

helpers.describe("stopping gestures, further cases", function()
	for _, key in ipairs({ "cancel_timer", "watcher_stop" }) do
		helpers.it("is incomplete when " .. key .. " refuses", function()
			started(function(gestures, ctx)
				ctx.ctl[key] = key == "cancel_timer" and "refuse" or "stuck"
				helpers.assert_eq(gestures.stop(), false)
				helpers.assert_eq(H.logged(ctx, "error", "native runtime release incomplete"), 1)
			end)
		end)
	end

	helpers.it("forgets a pending start", function()
		H.run({}, function(gestures, ctx)
			gestures.suspend()
			gestures.set_enabled_under_suspension(true)
			helpers.assert_eq(gestures.stop(), true)
			H.clear(ctx)
			helpers.assert_eq(gestures.disable_all(), true)
			helpers.assert_eq(H.traced(ctx, "engine.cancel"), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Wake From Sleep =======
-- ==================================
-- ==================================

helpers.describe("waking the computer", function()
	for _, event in ipairs({ 11, 12 }) do
		helpers.it("re-attaches the trackpads on wake event " .. event, function()
			started(function(_, ctx)
				ctx.mouse_moves = {}
				ctx.wakes[1].callback(event)
				helpers.assert_eq(#ctx.watchers, 2)
				helpers.assert_eq(#ctx.mouse_moves, 2)
				helpers.assert_eq(H.logged(ctx, "info",
					"Wake-from-sleep detected (event=" .. event .. ") — recycling watchers"), 1)
				helpers.assert_eq(H.logged(ctx, "error", "Wake watcher recycle"), 0)
				helpers.assert_eq(H.logged(ctx, "debug", "deferred"), 0)
			end)
		end)
	end

	helpers.it("ignores any other event", function()
		started(function(_, ctx)
			ctx.wakes[1].callback(13)
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_eq(#ctx.logs, 0)
		end)
	end)

	helpers.it("needs no rebuild after a wake seen while running", function()
		started(function(gestures, ctx)
			ctx.wakes[1].callback(11)
			gestures.suspend()
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(#ctx.primers, 1)
		end)
	end)

	helpers.it("defers the recovery of a wake seen during a pause", function()
		started(function(gestures, ctx)
			gestures.suspend()
			H.clear(ctx)
			ctx.wakes[1].callback(12)
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_eq(H.logged(ctx, "debug", "Wake recovery deferred until gestures resume."), 1)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(#ctx.primers, 2)
		end)
	end)

	helpers.it("is inert from the watcher of an earlier start", function()
		started(function(gestures, ctx)
			gestures.start()
			local attached = #ctx.watchers
			ctx.wakes[1].callback(11)
			helpers.assert_eq(#ctx.watchers, attached)
		end)
	end)

	helpers.it("is inert until its own start has committed", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.wake_start = function() ctx.wakes[1].callback(11) end
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(#ctx.watchers, 1)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Accessibility Gate =======
-- =====================================
-- =====================================

helpers.describe("the Accessibility permission listener", function()
	helpers.it("does nothing while the feature is off", function()
		H.run({}, function(_, ctx)
			gate(ctx, false)
			gate(ctx, true)
			helpers.assert_eq(#ctx.trace, 0)
		end)
	end)

	helpers.it("releases on removal and starts again on the grant, silently", function()
		started(function(gestures, ctx)
			gate(ctx, false)
			helpers.assert_eq(ctx.primers[1].running, false)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(H.logged(ctx, "error", "without the Accessibility permission"), 0)
			H.clear(ctx)
			gate(ctx, false)
			helpers.assert_eq(#ctx.trace, 0, "nothing left to release")
			gate(ctx, true)
			helpers.assert_true(ctx.primers[2].running)
			helpers.assert_eq(H.logged(ctx, "error", "did not start after the Accessibility grant"), 0)
		end)
	end)

	helpers.it("says when the release is refused", function()
		started(function(_, ctx)
			ctx.ctl.primer_stop = "false"
			gate(ctx, false)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gestures could not release their runtime without the Accessibility permission."), 1)
		end)
	end)

	helpers.it("ignores a grant when no start was waiting", function()
		started(function(_, ctx)
			gate(ctx, true)
			helpers.assert_eq(#ctx.trace, 0)
		end)
	end)

	helpers.it("leaves a paused feature to the resume", function()
		H.run({}, function(gestures, ctx)
			gestures.suspend()
			gestures.set_enabled_under_suspension(true)
			H.clear(ctx)
			gate(ctx, true)
			helpers.assert_eq(#ctx.trace, 0)
			helpers.assert_eq(#ctx.primers, 0)
		end)
	end)

	helpers.it("keeps the switch on when the granted start fails", function()
		started(function(gestures, ctx)
			gate(ctx, false)
			ctx.ctl.primer_start = "false"
			gate(ctx, true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(H.logged(ctx, "error", "Gestures did not start after the Accessibility grant."), 1)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 4/ Diagnosis =======
-- ============================
-- ============================

helpers.describe("the diagnostic snapshot", function()
	local function has(ctx, line)
		helpers.assert_eq(H.logged(ctx, "info", line), 1, line)
	end

	helpers.it("writes the runtime, each watcher and each visible device", function()
		started(function(gestures, ctx)
			H.frame(ctx, 42, { {} }, 1)
			H.frame(ctx, 42, {}, 2)
			H.clear(ctx)
			ctx.ctl.devices = { 42, 43 }
			gestures.diagnose()
			has(ctx, "============== M.diagnose() snapshot ==============")
			has(ctx, "first_frame_received: true")
			has(ctx, "CoreState.enabled:    true")
			has(ctx, "primer alive:         true")
			has(ctx, "primer event count:   0")
			has(ctx, "watchers count:       1")
			has(ctx, "device=42 running=true alive=false frame_count=2")
			has(ctx, "currently visible devices (2):")
			has(ctx, "device #1: id=42, watched=true")
			has(ctx, "device #2: id=43, watched=false")
			has(ctx, "============== end diagnose ==============")
		end)
	end)

	helpers.it("says err for a watcher that cannot answer, and no primer once stopped", function()
		started(function(gestures, ctx)
			ctx.ctl.watcher_running, ctx.ctl.watcher_alive = "throw", "throw"
			gestures.diagnose()
			has(ctx, "device=42 running=err alive=err frame_count=0")
			ctx.ctl.watcher_running, ctx.ctl.watcher_alive = nil, nil
			gestures.stop()
			H.clear(ctx)
			gestures.diagnose()
			has(ctx, "primer alive:         false")
			has(ctx, "watchers count:       0")
		end)
	end)

	helpers.it("shows no device where there is no touch library", function()
		H.run({ touch = "none" }, function(gestures, ctx)
			gestures.diagnose()
			has(ctx, "currently visible devices (0):")
			has(ctx, "primer event count:   0")
		end)
	end)
end)
