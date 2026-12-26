--- tests/unit/gestures/engine/engine/test_lifecycle_timers.lua

--- ==============================================================================
--- MODULE: Gesture Discovery Timers
--- DESCRIPTION:
--- The startup watch for the first frame, its one safety recycle, the slow
--- health check that follows, and the recurring timers behind them: replaced,
--- refused, retried and made inert once superseded.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function started(overrides, scenario)
	H.run(overrides, function(gestures, ctx)
		helpers.assert_eq(gestures.start(), true)
		scenario(gestures, ctx)
	end)
end

local function to_health(ctx)
	_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
	ctx.timers[1].callback()
	return ctx.timers[2]
end





-- ================================
-- ================================
-- ======= 1/ Startup Watch =======
-- ================================
-- ================================

helpers.describe("watching for the first frame", function()
	helpers.it("polls at the probe interval and schedules one safety recycle", function()
		started({}, function(_, ctx)
			helpers.assert_eq(#ctx.timers, 1)
			helpers.assert_eq(ctx.timers[1].interval, 2)
			helpers.assert_eq(#ctx.delayed, 1)
			helpers.assert_eq(ctx.delayed[1].delay, 5)
			helpers.assert_eq(H.logged(ctx, "info",
				"ENTER startup phase — single safety probe scheduled at +5.0s"), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "Gesture startup probe recurring timer committed."), 1)
		end)
	end)

	helpers.it("keeps polling until the timeout is exceeded", function()
		started({}, function(_, ctx)
			ctx.clock = 1040
			ctx.timers[1].callback()
			helpers.assert_eq(#ctx.timers, 1)
			ctx.clock = 1040.5
			ctx.timers[1].callback()
			helpers.assert_eq(#ctx.timers, 2)
			helpers.assert_eq(H.logged(ctx, "info", "Startup phase timeout (40.5s)"), 1)
			helpers.assert_eq(H.logged(ctx, "success", "Startup phase EXIT"), 0)
		end)
	end)

	helpers.it("hands over to the health check on the first frame", function()
		started({}, function(_, ctx)
			ctx.clock = 1001.25
			local health = to_health(ctx)
			helpers.assert_eq(H.logged(ctx, "success",
				"Startup phase EXIT — first frame received after 1.25s."), 1)
			helpers.assert_eq(H.logged(ctx, "info", "Startup phase timeout"), 0)
			helpers.assert_eq(health.interval, 30)
			helpers.assert_eq(#ctx.timers, 2)
			helpers.assert_eq(ctx.timers[1].active, false)
			helpers.assert_eq(H.logged(ctx, "info", "ENTER slow health-check loop (cadence=30s)"), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "Gesture health check recurring timer committed."), 1)
		end)
	end)

	helpers.it("does nothing from a superseded, paused or earlier timer", function()
		started({}, function(gestures, ctx)
			local probe = ctx.timers[1]
			gestures.suspend()
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			probe.callback()
			helpers.assert_eq(#ctx.timers, 1)
			gestures.resume()
			gestures.stop()
			helpers.assert_eq(gestures.start(), true)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			probe.callback()
			helpers.assert_eq(#ctx.timers, 2, "the first start's timer stays stale after a restart")
		end)
	end)

	helpers.it("retries a refused timer release at every tick, even a stale one", function()
		started({}, function(gestures, ctx)
			ctx.ctl.cancel_timer = "refuse"
			helpers.assert_eq(gestures.stop(), false)
			helpers.assert_eq(H.logged(ctx, "error", "Gesture discovery timer stop failed during module stop."), 1)
			ctx.ctl.cancel_timer = nil
			ctx.timers[1].callback()
			helpers.assert_eq(ctx.timers[1].active, false)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Safety Recycle =======
-- =================================
-- =================================

helpers.describe("the one safety recycle", function()
	helpers.it("wakes the HID system and re-attaches when no frame came", function()
		started({}, function(_, ctx)
			ctx.mouse_moves, ctx.scroll_posts, ctx.focus_polls = {}, {}, 0
			ctx.delayed[1].fn()
			helpers.assert_eq(ctx.mouse_moves, { { x = 101, y = 201 }, { x = 100, y = 200 } })
			helpers.assert_eq(ctx.scroll_posts, { { offsets = { 0, 0 }, mods = {}, unit = "pixel" } })
			helpers.assert_eq(ctx.focus_polls, 1)
			helpers.assert_eq(#ctx.watchers, 2)
			helpers.assert_eq(H.logged(ctx, "info", "Safety-net recycle at +5.0s (no frame yet)"), 1)
			helpers.assert_eq(H.logged(ctx, "error", "Safety-net"), 0)
		end)
	end)

	helpers.it("says when the recycle leaves debt", function()
		started({}, function(_, ctx)
			ctx.ctl.watcher_stop = "stuck"
			ctx.delayed[1].fn()
			helpers.assert_eq(H.logged(ctx, "error",
				"Safety-net watcher recycle left cleanup or acquisition debt."), 1)
		end)
	end)

	local idle = {
		["a frame has arrived"] = function() _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true end,
		["gestures are paused"] = function(gestures) gestures.suspend() end,
		["gestures are off behind a kept timer"] = function(gestures, ctx)
			ctx.ctl.watcher_stop = "stuck"
			gestures.stop()
		end,
		["the health check took over"] = function(_, ctx) to_health(ctx)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = false
		end,
		["gestures restarted"] = function(gestures) gestures.stop() ; gestures.start() end,
	}
	for name, arrange in pairs(idle) do
		helpers.it("does nothing when " .. name, function()
			started({}, function(gestures, ctx)
				arrange(gestures, ctx)
				ctx.mouse_moves = {}
				local attached = #ctx.watchers
				ctx.delayed[1].fn()
				helpers.assert_eq(ctx.mouse_moves, {})
				helpers.assert_eq(#ctx.watchers, attached)
				helpers.assert_eq(H.logged(ctx, "info", "Safety-net recycle"), 0)
			end)
		end)
	end

	helpers.it("survives a HID wake that is refused", function()
		started({ kickstart = "throw" }, function(_, ctx)
			ctx.delayed[1].fn()
			helpers.assert_eq(#ctx.watchers, 2)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Health Check =======
-- ===============================
-- ===============================

helpers.describe("the health check reports changes only", function()
	helpers.it("reports the watcher count once per change and once per loop", function()
		started({}, function(gestures, ctx)
			local health = to_health(ctx)
			health.callback()
			health.callback()
			helpers.assert_eq(H.logged(ctx, "info",
				"Health-check: 1 watcher(s) attached (previously unreported)."), 1)
			ctx.ctl.devices = { 42, 43 }
			health.callback()
			health.callback()
			helpers.assert_eq(H.logged(ctx, "info", "Health-check: 2 watcher(s) attached (previously 1)."), 1)
			helpers.assert_eq(H.logged(ctx, "info", "watcher(s) attached"), 2)
			gestures.stop()
			helpers.assert_eq(gestures.start(), true)
			H.clear(ctx)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			ctx.timers[#ctx.timers].callback()
			ctx.timers[#ctx.timers].callback()
			helpers.assert_eq(H.logged(ctx, "info", "2 watcher(s) attached (previously unreported)."), 1)
		end)
	end)

	helpers.it("is inert while paused", function()
		started({}, function(gestures, ctx)
			local health = to_health(ctx)
			gestures.suspend()
			H.clear(ctx)
			health.callback()
			helpers.assert_eq(H.logged(ctx, "info", "watcher(s) attached"), 0)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Timer Transactions =======
-- =====================================
-- =====================================

helpers.describe("recurring discovery timers are transactions", function()
	for _, mode in ipairs({ "uncommitted", "no_handle" }) do
		helpers.it("aborts the start when the timer is refused (" .. mode .. ")", function()
			H.run({ every = mode }, function(gestures, ctx)
				helpers.assert_eq(gestures.start(), false)
				helpers.assert_eq(H.logged(ctx, "error", "Gesture startup probe timer acquisition failed."), 1)
				helpers.assert_eq(H.logged(ctx, "error", "cleanup retained"), 0)
				helpers.assert_eq(H.logged(ctx, "error",
					"Gesture startup aborted because the discovery timer could not be committed."), 1)
				helpers.assert_eq(#H.live_timers(ctx), 0)
				helpers.assert_eq(#ctx.delayed, 0)
				helpers.assert_eq(gestures.is_enabled(), false)
				helpers.assert_eq(#ctx.wakes, 0)
			end)
		end)
	end

	helpers.it("keeps a refused candidate it cannot cancel, and retries it", function()
		H.run({ every = "uncommitted", cancel_timer = "refuse" }, function(gestures, ctx)
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture startup probe timer acquisition failed; cleanup retained for retry."), 1)
			ctx.ctl.every, ctx.ctl.cancel_timer = nil, nil
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_eq(ctx.timers[1].active, false)
		end)
	end)

	helpers.it("refuses a new timer while an old one still resists", function()
		started({}, function(_, ctx)
			ctx.timers[1].refuse = true
			to_health(ctx)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture health check timer replaced its predecessor, whose cleanup remains retryable."), 1)
			helpers.assert_eq(#ctx.timers, 2)
			ctx.ctl.every = "uncommitted"
			local health = ctx.timers[2]
			health.callback()
			helpers.assert_eq(H.logged(ctx, "error", "Gesture discovery timer cleanup remains pending"), 1)
		end)
	end)

	helpers.it("starts no successor while the debt cannot be paid", function()
		started({}, function(gestures, ctx)
			ctx.ctl.cancel_timer = "refuse"
			gestures.stop()
			H.clear(ctx)
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(#ctx.timers, 1)
			helpers.assert_eq(H.logged(ctx, "error", "prior cleanup remains pending"), 1)
		end)
	end)

	helpers.it("ignores a tick delivered before the timer is committed", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.timer = function()
				_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
				ctx.timers[1].callback()
			end
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(#ctx.timers, 1)
		end)
	end)
end)
