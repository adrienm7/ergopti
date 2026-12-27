--- tests/unit/gestures/engine/engine/test_lifecycle_guards.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Identity Guards
--- DESCRIPTION:
--- The guards that keep one owner from being taken for another: a reload that
--- finds published owners, a watcher not yet or no longer committed, a successor
--- published while its predecessor is still being released, and what a failed or
--- re-entered switch leaves of the user's choice.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function running(scenario)
	H.run({}, function(gestures, ctx)
		helpers.assert_eq(gestures.enable_all(), true)
		H.clear(ctx)
		scenario(gestures, ctx)
	end)
end





-- =================================
-- =================================
-- ======= 1/ After a Reload =======
-- =================================
-- =================================

helpers.describe("owners published by the previous instance", function()
	for _, name in ipairs({ "ERGOPTI_GESTURE_PRIMER", "ERGOPTI_SLEEP_WATCHER" }) do
		helpers.it("releases the left-over " .. name .. " before starting", function()
			local old = { stopped = 0 }
			function old:stop() self.stopped = self.stopped + 1 ; return self end
			H.run({ globals = { [name] = old } }, function(gestures, ctx)
				helpers.assert_eq(gestures.start(), true)
				helpers.assert_eq(old.stopped, 1)
				helpers.assert_true(_G[name] ~= old)
				helpers.assert_eq(H.traced(ctx, "engine.stop"), 1)
			end)
		end)
	end

	helpers.it("lists, then releases, a left-over watcher that has no token", function()
		local old = { live = true }
		function old:stop() self.live = false ; return self end
		function old:running() return self.live end
		H.run({ globals = { ERGOPTI_TOUCH_WATCHERS = { [42] = old } } }, function(gestures, ctx)
			gestures.diagnose()
			helpers.assert_eq(H.logged(ctx, "info", "device=42 running=true alive=err frame_count=0"), 1)
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(old.live, false)
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[42] == ctx.watchers[1])
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Watcher Identity =======
-- ===================================
-- ===================================

helpers.describe("a touch watcher counts only while it is committed", function()
	helpers.it("pins the device next to the watcher", function()
		running(function(_, ctx)
			helpers.assert_true(_G.ERGOPTI_TOUCH_DEVICES[42] == ctx.devices_of[42])
		end)
	end)

	helpers.it("drops frames delivered while it is still starting", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.watcher_start = function() H.frame(ctx, 42, { {} }, 1) end
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(#ctx.frames, 0)
		end)
	end)

	helpers.it("hands a frame of the committed watcher to the recognizer", function()
		running(function(_, ctx)
			H.frame(ctx, 42, { {} }, 1)
			helpers.assert_eq(#ctx.frames, 1)
		end)
	end)

	helpers.it("drops frames of a replacement that failed and could not be released", function()
		running(function(_, ctx)
			ctx.ctl.hooks.watcher_start = function()
				ctx.watchers[2].watcher_start = "false"
				ctx.watchers[2].watcher_stop = "stuck"
			end
			ctx.wakes[1].callback(11)
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[42] == ctx.watchers[2])
			H.frame(ctx, 42, { {} }, 1)
			helpers.assert_eq(#ctx.frames, 0)
		end)
	end)

	helpers.it("drops frames of a watcher whose release was refused", function()
		running(function(gestures, ctx)
			ctx.ctl.watcher_stop = "stuck"
			helpers.assert_eq(gestures.disable_all(), false)
			H.frame(ctx, 42, { {} }, 1)
			helpers.assert_eq(#ctx.frames, 0)
		end)
	end)

	helpers.it("leaves a successor published while the old watcher stops", function()
		running(function(gestures, ctx)
			local successor = { stop = function() end, running = function() return false end }
			local old = ctx.watchers[1]
			old.stop = function()
				_G.ERGOPTI_TOUCH_WATCHERS[42] = successor
				old.running_state = false
				return old
			end
			gestures.stop()
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[42] == successor)
		end)
	end)

	helpers.it("leaves a newer token published while the watcher stops", function()
		running(function(gestures, ctx)
			local token = { committed = true }
			local old = ctx.watchers[1]
			old.stop = function()
				_G.ERGOPTI_TOUCH_WATCHER_TOKENS[42] = token
				old.running_state = false
				return old
			end
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHER_TOKENS[42] == token)
		end)
	end)

	helpers.it("says that a watcher which lost its state reader was not observed", function()
		running(function(gestures, ctx)
			ctx.watchers[1].running = false
			helpers.assert_eq(gestures.stop(), false)
			helpers.assert_eq(H.logged(ctx, "error", "state_observed=false, running=nil)"), 1)
		end)
	end)
end)

helpers.describe("a touch watcher counts only while it is committed, further cases", function()
	helpers.it("accepts the native userdata watcher", function()
		H.run({}, function(gestures, ctx)
			local native = assert(io.tmpfile())
			local file_metatable = debug.getmetatable(native)
			local live = false
			debug.setmetatable(native, { __index = {
				start = function(self) live = true ; return self end,
				stop = function(self) live = false ; return self end,
				running = function() return live end,
				alive = function() return false end,
			} })
			ctx.touchdevice.forDeviceID = function()
				return { frameCallback = function() return native end }
			end
			local ok, err = pcall(function()
				helpers.assert_eq(gestures.start(), true)
				helpers.assert_true(live)
				helpers.assert_eq(gestures.stop(), true)
				helpers.assert_eq(live, false)
			end)
			debug.setmetatable(native, file_metatable)
			native:close()
			assert(ok, err)
		end)
	end)

	helpers.it("refuses the second attachment of a device listed twice", function()
		H.run({ devices = { 42, 42 } }, function(gestures, ctx)
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error", "device=42 still owns cleanup debt; successor refused"), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Released Owners =======
-- ==================================
-- ==================================

helpers.describe("released timers and watchers stay released", function()
	helpers.it("cancels a timer debt no more once it is paid", function()
		running(function(gestures, ctx)
			ctx.ctl.cancel_timer = "refuse"
			gestures.stop()
			ctx.ctl.cancel_timer = nil
			helpers.assert_eq(gestures.stop(), true)
			H.clear(ctx)
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_eq(H.traced(ctx, "timer.cancel"), 0)
		end)
	end)

	helpers.it("silences a canceled startup timer while the feature is still on", function()
		running(function(gestures, ctx)
			ctx.ctl.primer_stop = "false"
			helpers.assert_eq(gestures.disable_all(), false)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			ctx.timers[1].callback()
			helpers.assert_eq(#ctx.timers, 1)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = false
			ctx.delayed[1].fn()
			helpers.assert_eq(#ctx.watchers, 1)
		end)
	end)

	helpers.it("creates no health timer while a refused one is still owed", function()
		running(function(_, ctx)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			ctx.ctl.every, ctx.ctl.cancel_timer = "uncommitted", "refuse"
			ctx.timers[1].callback()
			ctx.ctl.every = nil
			ctx.timers[1].callback()
			helpers.assert_eq(#ctx.timers, 2)
		end)
	end)

	helpers.it("silences a wake watcher whose release was refused", function()
		running(function(gestures, ctx)
			ctx.ctl.wake_stop = "false"
			helpers.assert_eq(gestures.disable_all(), false)
			local attached = #ctx.watchers
			ctx.wakes[1].callback(11)
			helpers.assert_eq(#ctx.watchers, attached)
		end)
	end)

	for _, case in ipairs({ { "primer", "primers", "ERGOPTI_GESTURE_PRIMER" },
		{ "wake watcher", "wakes", "ERGOPTI_SLEEP_WATCHER" } }) do
		helpers.it("keeps the successor " .. case[1] .. " started during the old one's release", function()
			running(function(gestures, ctx)
				local old = ctx[case[2]][1]
				local stop = old.stop
				old.stop = function(self)
					old.stop = stop
					helpers.assert_eq(gestures.start(), true)
					return stop(self)
				end
				gestures.stop()
				helpers.assert_true(_G[case[3]] == ctx[case[2]][2])
			end)
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 4/ The User's Choice =======
-- ====================================
-- ====================================

helpers.describe("a refused or re-entered switch keeps the right choice", function()
	local function held_primer(scenario)
		running(function(gestures, ctx)
			ctx.ctl.primer_stop = "false"
			helpers.assert_eq(gestures.disable_all(), false)
			scenario(gestures, ctx)
		end)
	end

	helpers.it("stays on when a rebuild is refused by owners still held", function()
		held_primer(function(gestures)
			helpers.assert_eq(gestures.enable_all(), false)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(gestures.is_enabled(), true)
		end)
	end)

	helpers.it("stays on when a switch-off of a waiting start is refused", function()
		H.run({}, function(gestures, ctx)
			gestures.suspend()
			gestures.set_enabled_under_suspension(true)
			ctx.ctl.engine_stop = "refuse"
			helpers.assert_eq(gestures.disable_all(), false)
			helpers.assert_eq(gestures.is_enabled(), true)
		end)
	end)

	helpers.it("is off after a switch-on made inside a running start", function()
		H.run({}, function(gestures, ctx)
			local answer, state
			ctx.ctl.hooks.engine_init = function()
				answer = gestures.enable_all()
				state = gestures.is_enabled()
			end
			gestures.start()
			helpers.assert_eq(answer, false)
			helpers.assert_eq(state, false)
		end)
	end)

	for _, how in ipairs({ "disable_all", "suspend" }) do
		helpers.it("abandons the running attempt on " .. how .. ", so a new start is heard", function()
			H.run({}, function(gestures, ctx)
				ctx.ctl.hooks.engine_init = function()
					ctx.ctl.cleanup = "refuse"
					gestures[how]()
					ctx.ctl.cleanup = nil
					if how == "suspend" then helpers.assert_eq(gestures.resume(), true) end
					gestures.start()
				end
				gestures.start()
				helpers.assert_eq(H.logged(ctx, "warn", "another start attempt is active"), 0)
			end)
		end)
	end

	helpers.it("stays off when the permission returns after a failed start", function()
		H.run({ primer_start = "false" }, function(gestures, ctx)
			helpers.assert_eq(gestures.enable_all(), false)
			ctx.ctl.primer_start = nil
			ctx.listeners.gestures(true)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(#ctx.primers, 1)
		end)
	end)
end)
