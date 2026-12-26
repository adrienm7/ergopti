--- tests/unit/gestures/engine/engine/test_lifecycle_start.lua

--- ==============================================================================
--- MODULE: Gesture Startup
--- DESCRIPTION:
--- A start either commits every native owner or rolls back and says which
--- boundary failed: a refused or raising dependency, a start superseded while it
--- ran, a pause, or owners an earlier run could not release.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function rejected(ctx, gestures, reason)
	helpers.assert_eq(H.logged(ctx, "error", "Gesture startup rejected: " .. reason), 1, reason)
	helpers.assert_eq(gestures.is_enabled(), false)
	helpers.assert_eq(#H.live_timers(ctx), 0)
	helpers.assert_eq(_G.ERGOPTI_GESTURE_PRIMER, nil)
	helpers.assert_eq(_G.ERGOPTI_SLEEP_WATCHER, nil)
	helpers.assert_eq(_G.ERGOPTI_TOUCH_WATCHERS[42], nil)
end





-- ====================================
-- ====================================
-- ======= 1/ A Committed Start =======
-- ====================================
-- ====================================

helpers.describe("a gesture start that commits", function()
	helpers.it("acquires every owner and narrates each step", function()
		H.run({}, function(gestures, ctx)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME, false)
			helpers.assert_true(_G.ERGOPTI_GESTURE_PRIMER == ctx.primers[1])
			helpers.assert_true(_G.ERGOPTI_SLEEP_WATCHER == ctx.wakes[1])
			helpers.assert_eq(H.traced(ctx, "actions.resume:gestures"), 1)
			helpers.assert_eq(H.traced(ctx, "engine.stop"), 0, "a clean first start tears nothing down")
			helpers.assert_true(ctx.engine_init_args[1] == ctx.core)
			helpers.assert_true(ctx.engine_init_args[2] == ctx.actions)
			for _, name in ipairs({ "hs.window", "hs.spaces", "hs.eventtap", "hs.mouse",
				"hs.asapplescript", "hs.layout", "hs.timer", "hs.canvas" }) do
				helpers.assert_eq(ctx.required[name], true, name .. " is pre-warmed")
			end
			helpers.assert_eq(#ctx.mouse_moves, 2)
		end)
	end)

	helpers.it("writes its diagnostic header and its numbered steps", function()
		H.run({}, function(gestures, ctx)
			gestures.start()
			helpers.assert_eq(H.logged(ctx, "start", "Starting gestures module…"), 1)
			for _, line in ipairs({
				"============== GESTURES STARTUP DIAGNOSTIC ==============",
				"Hammerspoon timestamp: 1000.000",
				"touchdevice module available: true",
				"touchdevice top-level keys (2): devices, forDeviceID",
				"touchdevice.devices() returned 1 device(s) at startup",
				"pre-init device #1: id=42",
				"STEP 1/4: pre-warming Hammerspoon dependencies…",
				"STEP 2/4: configuring gesture primer eventtap…",
				"STEP 3/4: kickstart HID + first watcher recycle…",
				"STEP 4/5: starting first-frame watcher…",
				"STEP 5/5: arming wake-from-sleep watcher…",
				"wake-from-sleep watcher committed",
			}) do
				helpers.assert_eq(H.logged(ctx, "info", line), 1, line)
			end
			helpers.assert_eq(H.logged(ctx, "debug", "Pre-warming gesture dependencies…"), 1)
			helpers.assert_eq(H.logged(ctx, "success", "startup COMPLETE — primer events so far: 0"), 1)
			for _, line in ipairs(ctx.logs) do helpers.assert_eq(line.tag, "gestures", line.text) end
		end)
	end)

	helpers.it("accepts a tap that cannot say whether it is enabled", function()
		H.run({ primer_new = "no_enabled" }, function(gestures)
			helpers.assert_eq(gestures.start(), true)
		end)
	end)

	helpers.it("initializes the engine again only after it stopped", function()
		H.run({}, function(gestures, ctx)
			gestures.start()
			gestures.stop()
			gestures.start()
			helpers.assert_eq(H.traced(ctx, "engine.init"), 2)
			ctx.ctl.engine_stop = "refuse"
			helpers.assert_eq(gestures.stop(), false)
			ctx.ctl.engine_stop = nil
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(H.traced(ctx, "engine.init"), 2)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Admission =======
-- ============================
-- ============================

helpers.describe("who may start gestures", function()
	for _, cleanup in ipairs({ false, "refuse", "throw" }) do
		helpers.it("refuses under a pause, cleanup " .. tostring(cleanup), function()
			H.run({}, function(gestures, ctx)
				gestures.suspend()
				ctx.ctl.cleanup = cleanup or nil
				H.clear(ctx)
				helpers.assert_eq(gestures.start(), false)
				helpers.assert_eq(H.traced(ctx, "actions.force_cleanup:gestures"), 1)
				helpers.assert_eq(#ctx.primers, 0)
				helpers.assert_eq(H.logged(ctx, "warn",
					"Gesture startup refused while ScriptControl suspension is active."), 1)
				helpers.assert_eq(H.logged(ctx, "error", "cleanup under suspension did not settle: "),
					cleanup and 1 or 0)
			end)
		end)
	end

	helpers.it("refuses a start made while another runs", function()
		H.run({}, function(gestures, ctx)
			local nested
			ctx.ctl.hooks.engine_init = function() nested = gestures.start() end
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(H.logged(ctx, "warn", "refused while another start attempt is active"), 1)
			helpers.assert_eq(#ctx.primers, 1)
		end)
	end)

	helpers.it("waits for the Accessibility permission and keeps the choice", function()
		H.run({ gate_open = false }, function(gestures, ctx)
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(#ctx.primers, 0)
			helpers.assert_eq(H.logged(ctx, "info", "Gestures wait for the Accessibility permission."), 1)
			ctx.ctl.gate_open = true
			ctx.listeners.gestures(true)
			helpers.assert_eq(#ctx.primers, 1, "the grant starts what waited")
		end)
	end)

	helpers.it("releases the running owners before it replaces them", function()
		H.run({}, function(gestures, ctx)
			gestures.start()
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(ctx.primers[1].running, false)
			helpers.assert_eq(ctx.wakes[1].running, false)
			helpers.assert_eq(ctx.watchers[1].running_state, false)
			helpers.assert_eq(#H.live_timers(ctx), 1)
			helpers.assert_true(_G.ERGOPTI_GESTURE_PRIMER == ctx.primers[2])
		end)
	end)

	local debts = {
		["primer"] = { "primer_stop", "false", function(ctx) return ctx.primers[1].running end },
		["wake watcher"] = { "wake_stop", "false", function(ctx) return ctx.wakes[1].running end },
		["timer"] = { "cancel_timer", "refuse", function(ctx) return ctx.timers[1].active end },
		["touch watcher"] = { "watcher_stop", "stuck", function(ctx) return ctx.watchers[1].running_state end },
	}
	for name, debt in pairs(debts) do
		helpers.it("settles a " .. name .. " kept by a failed stop before starting", function()
			H.run({}, function(gestures, ctx)
				gestures.start()
				ctx.ctl[debt[1]] = debt[2]
				helpers.assert_eq(gestures.stop(), false)
				H.clear(ctx)
				helpers.assert_eq(gestures.start(), false, "the debt still refuses")
				helpers.assert_eq(H.logged(ctx, "error", "refused while prior cleanup remains pending"), 1)
				helpers.assert_eq(#ctx.primers, 1)
				ctx.ctl[debt[1]] = nil
				helpers.assert_eq(gestures.start(), true)
				helpers.assert_eq(debt[3](ctx), false, "the old owner was released")
			end)
		end)
	end
end)

helpers.describe("who may start gestures, further cases", function()
	for _, cleanup in ipairs({ false, "refuse" }) do
		helpers.it("stops when a pause arrives during that release, cleanup " .. tostring(cleanup), function()
			H.run({}, function(gestures, ctx)
				gestures.start()
				local engine = package.loaded["gestures.engine.engine"]
				local stop = engine.stop
				engine.stop = function()
					engine.stop = stop
					gestures.suspend()
					ctx.ctl.cleanup = cleanup or nil
					return true
				end
				H.clear(ctx)
				helpers.assert_eq(gestures.start(), false)
				helpers.assert_eq(#ctx.primers, 1)
				helpers.assert_eq(H.logged(ctx, "error", "cleanup after owner settlement did not commit: "),
					cleanup and 1 or 0)
			end)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 3/ Refused Boundaries =======
-- =====================================
-- =====================================

helpers.describe("a gesture start rejected by a boundary", function()
	local failures = {
		{ { resume = "refuse" }, "action lifecycle did not commit: false" },
		{ { resume = "throw" }, "action lifecycle did not commit: " },
		{ { engine_init = "refuse" }, "engine reinitialization failed: false" },
		{ { engine_init = "throw" }, "engine reinitialization failed: " },
		{ { primer_new = "throw" }, "primer construction failed: " },
		{ { primer_new = "nil" }, "primer construction failed: nil" },
		{ { primer_new = "no_start" }, "primer construction failed: table" },
		{ { primer_start = "throw" }, "primer start failed: " },
		{ { primer_start = "false" }, "primer start failed: false" },
		{ { primer_start = "idle" }, "primer start failed: " },
		{ { primer_enabled = "throw" }, "primer start failed: " },
		{ { wake_module = "junk" }, "wake watcher module unavailable: junk" },
		{ { wake_module = "no_new" }, "wake watcher module unavailable: table" },
		{ { wake_module = "number" }, "wake watcher module unavailable: 7" },
		{ { primer_new = "no_enabled", primer_start = "false" }, "primer start failed: false" },
		{ { primer_new = "no_enabled", primer_start = "throw" }, "primer start failed: " },
		{ { wake_new = "throw" }, "wake watcher construction failed: " },
		{ { wake_new = "nil" }, "wake watcher construction failed: nil" },
		{ { wake_new = "no_start" }, "wake watcher construction failed: table" },
		{ { wake_start = "throw" }, "wake watcher start failed: " },
		{ { wake_start = "other" }, "wake watcher start failed: table" },
	}
	for index, case in ipairs(failures) do
		helpers.it("rolls back and names it (case " .. index .. ": " .. case[2] .. ")", function()
			H.run(case[1], function(gestures, ctx)
				helpers.assert_eq(gestures.start(), false)
				rejected(ctx, gestures, case[2])
				helpers.assert_eq(H.logged(ctx, "error", "rollback remains incomplete"), 0)
			end)
		end)
	end

	helpers.it("says why the action lifecycle held it back", function()
		H.run({ resume = "refuse" }, function(gestures, ctx)
			gestures.start()
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture startup refused while action cleanup remains pending: false."), 1)
			helpers.assert_eq(H.traced(ctx, "engine.init"), 0)
		end)
	end)

	helpers.it("says when the rollback itself cannot finish", function()
		H.run({ wake_start = "throw", primer_stop = "false" }, function(gestures, ctx)
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture startup rollback remains incomplete and retryable."), 1)
		end)
	end)

	local superseded = {
		{ "resume_after_cleanup", "action lifecycle" },
		{ "engine_init", "engine initialization" },
		{ "devices", "device enumeration" },
		{ "prewarm", "dependency prewarm" },
		{ "primer_factory", "primer construction" },
		{ "kickstart", "HID kickstart" },
		{ "frame_callback", "touch watcher acquisition" },
		{ "timer", "discovery timer acquisition" },
		{ "wake_factory", "wake watcher construction" },
		{ "wake_start", "wake watcher start" },
	}
	for _, case in ipairs(superseded) do
		for _, how in ipairs({ "stop", "disable_all" }) do
			helpers.it("gives up when " .. how .. " arrives during the " .. case[2], function()
				H.run({}, function(gestures, ctx)
					ctx.ctl.hooks[case[1]] = function() gestures[how]() end
					helpers.assert_eq(gestures.start(), false)
					rejected(ctx, gestures, "startup superseded during " .. case[2] .. ".")
				end)
			end)
		end
	end
end)

helpers.describe("a gesture start rejected by a boundary, further cases", function()
	helpers.it("gives up when a refused switch-off arrives during the primer start", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.primer_start = function()
				ctx.ctl.cleanup = "refuse"
				gestures.disable_all()
				ctx.ctl.cleanup = nil
			end
			helpers.assert_eq(gestures.start(), false)
			rejected(ctx, gestures, "startup superseded during primer start.")
		end)
	end)

	helpers.it("keeps the choice and says so when a pause cannot be rolled back", function()
		H.run({ primer_stop = "false" }, function(gestures, ctx)
			ctx.ctl.hooks.primer_start = function() gestures.suspend() end
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(gestures.is_suspended(), true)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture startup rejected: startup superseded during primer start."), 1)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture PAUSE startup rollback remains incomplete and retryable."), 1)
		end)
	end)

	helpers.it("rolls back a pause without reporting debt when all is released", function()
		H.run({}, function(gestures, ctx)
			ctx.ctl.hooks.wake_start = function() gestures.suspend() end
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error", "rejected: startup superseded during wake watcher start."), 1)
			helpers.assert_eq(H.logged(ctx, "error", "PAUSE startup rollback"), 0)
			helpers.assert_eq(ctx.wakes[1].running, false)
		end)
	end)
end)
