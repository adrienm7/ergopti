--- tests/unit/gestures/engine/engine/test_lifecycle_watchers.lua

--- ==============================================================================
--- MODULE: Gesture Touch Watchers
--- DESCRIPTION:
--- How one watcher per trackpad is attached, kept, replaced and released, and
--- what the log says when the native library answers badly.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function started(overrides, scenario)
	H.run(overrides, function(gestures, ctx)
		helpers.assert_eq(gestures.start(), true)
		scenario(gestures, ctx)
	end)
end

local function refused(overrides, scenario)
	H.run(overrides, function(gestures, ctx)
		helpers.assert_eq(gestures.start(), false)
		helpers.assert_eq(_G.ERGOPTI_TOUCH_WATCHERS[42], nil)
		scenario(gestures, ctx)
	end)
end

--- Runs the health check once, as its recurring timer would.
local function health_tick(ctx)
	ctx.timers[1].callback()
	_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
	ctx.timers[1].callback()
	local health = ctx.timers[#ctx.timers]
	helpers.assert_eq(health.interval, 30)
	return health
end





-- =============================
-- =============================
-- ======= 1/ Attachment =======
-- =============================
-- =============================

helpers.describe("attaching a touch watcher", function()
	helpers.it("announces the device, describes it and confirms the attachment", function()
		started({}, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "info", "create_watcher: ENTRY deviceID=42"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "id=42, builtin=built-in, alive=alive-yes, running=err:"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "MTHID=hid, driverReady=ready, productName=no_method"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "ATTACHED device=42, running=true, alive=false"), 1)
			helpers.assert_eq(H.logged(ctx, "error", ""), 0)
		end)
	end)

	helpers.it("reports the watcher's own alive answer, or that it cannot be read", function()
		started({ watcher_alive = true }, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "info", "running=true, alive=true"), 1)
		end)
		started({ watcher_alive = "throw" }, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "info", "running=true, alive=err"), 1)
		end)
	end)

	for _, mode in ipairs({ "throw", "nil" }) do
		helpers.it("refuses a device the library cannot open (" .. mode .. ")", function()
			refused({ for_device = mode }, function(_, ctx)
				helpers.assert_eq(H.logged(ctx, "error",
					"touchdevice.forDeviceID FAILED (ok=" .. tostring(mode == "nil") .. ", dev="), 1)
				helpers.assert_eq(H.logged(ctx, "error", "rejected: touch watcher acquisition failed"), 1)
			end)
		end)
	end

	for _, mode in ipairs({ "throw", "nil" }) do
		helpers.it("refuses a frame callback that is not registered (" .. mode .. ")", function()
			refused({ frame_callback = mode }, function(_, ctx)
				helpers.assert_eq(H.logged(ctx, "error", "create_watcher: frameCallback failed for device=42: "), 1)
				helpers.assert_eq(H.logged(ctx, "error", "watcher contract incomplete"), 0)
			end)
		end)
	end

	for _, mode in ipairs({ "number", "no_start", "no_stop", "no_running" }) do
		helpers.it("never starts an incomplete watcher (" .. mode .. ")", function()
			refused({ frame_callback = mode }, function(_, ctx)
				helpers.assert_eq(H.logged(ctx, "error", "watcher contract incomplete for device=42 (w="), 1)
				for _, watcher in ipairs(ctx.watchers) do helpers.assert_eq(watcher.start_calls, 0) end
			end)
		end)
	end

	helpers.it("refuses a watcher whose members cannot even be read", function()
		H.run({}, function(gestures, ctx)
			local hostile = setmetatable({}, { __index = function() error("no member") end })
			ctx.touchdevice.forDeviceID = function()
				return { frameCallback = function() return hostile end }
			end
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error", "watcher contract incomplete for device=42"), 1)
		end)
	end)
end)

helpers.describe("attaching a touch watcher, further cases", function()
	local failures = {
		{ name = "answers false", ctl = { watcher_start = "false" },
			log = "(call_ok=true, result=false, state_observed=true, running=true)" },
		{ name = "raises", ctl = { watcher_start = "throw" }, log = "(call_ok=false, result=" },
		{ name = "leaves it idle", ctl = { watcher_start = "idle" },
			log = "state_observed=true, running=false)" },
		{ name = "hides its state", ctl = { watcher_running = "text" },
			log = "state_observed=false, running=nil)" },
		{ name = "cannot report its state", ctl = { watcher_running = "throw" },
			log = "state_observed=false, running=nil)" },
	}
	for _, case in ipairs(failures) do
		helpers.it("rejects a start that " .. case.name, function()
			H.run(case.ctl, function(gestures, ctx)
				helpers.assert_eq(gestures.start(), false)
				helpers.assert_eq(H.logged(ctx, "error", "create_watcher: start failed for device=42"), 1)
				helpers.assert_true(H.logged(ctx, "error", case.log) >= 1)
				helpers.assert_eq(H.logged(ctx, "info", "ATTACHED"), 0)
			end)
		end)
	end

	helpers.it("releases a refused watcher at once, or says it is kept", function()
		refused({ watcher_start = "idle" }, function(_, ctx)
			helpers.assert_eq(ctx.watchers[1].stop_calls, 1)
			helpers.assert_eq(H.logged(ctx, "error", "partial acquisition cleanup retained"), 0)
		end)
		H.run({ watcher_start = "false", watcher_stop = "stuck" }, function(gestures, ctx)
			helpers.assert_eq(gestures.start(), false)
			helpers.assert_eq(H.logged(ctx, "error", "partial acquisition cleanup retained for device=42"), 1)
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[42] == ctx.watchers[1])
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Release =======
-- ==========================
-- ==========================

helpers.describe("releasing a touch watcher", function()
	helpers.it("forgets the watcher, its device and its token without a warning", function()
		started({}, function(gestures, ctx)
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_eq(_G.ERGOPTI_TOUCH_WATCHERS, {})
			helpers.assert_eq(_G.ERGOPTI_TOUCH_DEVICES, {})
			helpers.assert_eq(_G.ERGOPTI_TOUCH_WATCHER_TOKENS, {})
			helpers.assert_eq(H.logged(ctx, "warn", "stop error"), 0)
		end)
	end)

	for _, mode in ipairs({ "throw_stopped", "false_stopped" }) do
		helpers.it("accepts a stopped watcher whose stop complained (" .. mode .. ")", function()
			started({}, function(gestures, ctx)
				ctx.ctl.watcher_stop = mode
				helpers.assert_eq(gestures.stop(), true)
				helpers.assert_eq(_G.ERGOPTI_TOUCH_WATCHERS[42], nil)
				helpers.assert_eq(H.logged(ctx, "warn",
					"Watcher device=42 reported a stop error after native state settled: "), 1)
			end)
		end)
	end

	local unsettled = {
		{ ctl = { watcher_stop = "stuck" }, log = "call_ok=true, result=table: " },
		{ ctl = { watcher_stop = "stuck_false" },
			log = "(call_ok=true, result=false, state_observed=true, running=true)" },
		{ ctl = { watcher_running = "text" }, log = "state_observed=false, running=nil)" },
		{ ctl = { watcher_running = "nil" }, log = "state_observed=false, running=nil)" },
	}
	for index, case in ipairs(unsettled) do
		helpers.it("keeps a watcher it cannot prove stopped (case " .. index .. ")", function()
			started({}, function(gestures, ctx)
				for key, value in pairs(case.ctl) do ctx.ctl[key] = value end
				helpers.assert_eq(gestures.stop(), false)
				helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[42] == ctx.watchers[1])
				helpers.assert_eq(H.logged(ctx, "error", "Watcher device=42 stop remains unsettled"), 1)
				helpers.assert_eq(H.logged(ctx, "error", case.log), 1)
			end)
		end)
	end

	helpers.it("says when a watcher has lost its stop method", function()
		started({}, function(gestures, ctx)
			ctx.watchers[1].stop = "gone"
			helpers.assert_eq(gestures.stop(), false)
			helpers.assert_eq(H.logged(ctx, "error", "call_ok=false, result=missing stop method"), 1)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 3/ Recycling =======
-- ============================
-- ============================

helpers.describe("recycling the watchers", function()
	helpers.it("lists what it attaches and how it ended", function()
		started({ devices = { 42, 43 } }, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "info",
				"recycle_watchers: BEGIN (watchers_before=0, first_frame=false, reattach=true)"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "found 2 device(s) to attach"), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "device #1: id=42"), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "device #2: id=43"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "END (watchers_after=2, stopped=0, settled=true)"), 1)
		end)
	end)

	helpers.it("releases without looking for devices again on stop", function()
		started({ devices = { 42, 43 } }, function(gestures, ctx)
			local looked = ctx.enumerations
			H.clear(ctx)
			helpers.assert_eq(gestures.stop(), true)
			helpers.assert_eq(ctx.enumerations, looked)
			helpers.assert_eq(H.logged(ctx, "info", "BEGIN (watchers_before=2, first_frame=false, reattach=false)"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "END (watchers_after=0, stopped=2, settled=true)"), 1)
		end)
	end)

	helpers.it("starts with no trackpad and says gestures cannot work", function()
		started({ devices = {} }, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "error", "no devices found — gestures will not work"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "device(s) to attach"), 0)
		end)
	end)

	for _, mode in ipairs({ "throw", "junk" }) do
		helpers.it("treats a failed enumeration as no trackpad (" .. mode .. ")", function()
			started({ devices_mode = mode }, function(_, ctx)
				helpers.assert_true(H.logged(ctx, "error", "enumerate_devices: touchdevice.devices() failed (ok="
					.. tostring(mode == "junk") .. ", type=string)") >= 1)
				helpers.assert_eq(#ctx.watchers, 0)
				helpers.assert_eq(H.logged(ctx, "info", "devices() returned 0 device(s)"), 1)
			end)
		end)
	end

	helpers.it("refuses a successor while the old watcher will not stop", function()
		started({}, function(_, ctx)
			ctx.ctl.watcher_stop = "stuck"
			H.clear(ctx)
			ctx.wakes[1].callback(11)
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_eq(H.logged(ctx, "error", "device=42 still owns cleanup debt; successor refused"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "stopped=0, settled=false)"), 1)
			helpers.assert_eq(H.logged(ctx, "error", "Wake watcher recycle left cleanup"), 1)
		end)
	end)

	helpers.it("is unsettled when a replacement cannot be attached", function()
		started({}, function(_, ctx)
			ctx.ctl.for_device = "nil"
			H.clear(ctx)
			ctx.wakes[1].callback(11)
			helpers.assert_eq(H.logged(ctx, "info", "END (watchers_after=0, stopped=1, settled=false)"), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ Health Recovery =======
-- ==================================
-- ==================================

helpers.describe("the health check restores listeners", function()
	helpers.it("replaces a dead watcher and leaves a running one alone", function()
		started({}, function(_, ctx)
			local health = health_tick(ctx)
			health.callback()
			helpers.assert_eq(#ctx.watchers, 1)
			ctx.watchers[1].running_state = false
			H.clear(ctx)
			health.callback()
			helpers.assert_eq(#ctx.watchers, 2)
			helpers.assert_eq(H.logged(ctx, "warn", "restoring dead listener for device 42."), 1)
			helpers.assert_eq(H.logged(ctx, "info",
				"existing watcher present (running=false, observed=true, committed=true)"), 1)
			helpers.assert_eq(H.logged(ctx, "error", "recovery failed"), 0)
			helpers.assert_eq(H.logged(ctx, "info", "(re)creating"), 0)
		end)
	end)

	helpers.it("keeps a committed watcher that runs again by the time it is replaced", function()
		started({}, function(_, ctx)
			local health = health_tick(ctx)
			local answers = 0
			ctx.watchers[1].running = function()
				answers = answers + 1
				return answers > 1
			end
			H.clear(ctx)
			health.callback()
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_eq(ctx.watchers[1].stop_calls, 0)
			helpers.assert_eq(H.logged(ctx, "info", "existing watcher already running — keeping it"), 1)
			helpers.assert_eq(H.logged(ctx, "error", "recovery failed"), 0)
		end)
	end)

	helpers.it("releases, never keeps, a running watcher that was not committed", function()
		started({}, function(_, ctx)
			local health = health_tick(ctx)
			ctx.ctl.devices = { 42, 43 }
			ctx.ctl.watcher_stop = "stuck"
			ctx.ctl.watcher_start = "false"
			health.callback()
			local retained = ctx.watcher_of[43]
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[43] == retained)
			local answers = 0
			retained.running = function()
				answers = answers + 1
				return answers > 1
			end
			H.clear(ctx)
			health.callback()
			helpers.assert_eq(H.logged(ctx, "info", "keeping it"), 0)
			helpers.assert_eq(H.traced(ctx, "watcher.stop:43"), 1)
			helpers.assert_eq(H.logged(ctx, "error", "recovery failed for device 43."), 1)
		end)
	end)

	helpers.it("reports a dead watcher it cannot release, and retries it as existing", function()
		started({}, function(_, ctx)
			local health = health_tick(ctx)
			ctx.ctl.watcher_running = "throw"
			H.clear(ctx)
			health.callback()
			helpers.assert_eq(H.logged(ctx, "warn", "restoring dead listener for device 42."), 1)
			helpers.assert_eq(H.logged(ctx, "error", "Health-check: watcher recovery failed for device 42."), 1)
			helpers.assert_eq(H.logged(ctx, "info", "(re)creating watcher for device=42 (existed=true, running="), 1)
			helpers.assert_eq(H.logged(ctx, "error", "ensure_watchers: watcher acquisition failed for device=42."), 1)
			helpers.assert_eq(#ctx.watchers, 1)
		end)
	end)
end)

helpers.describe("the health check restores listeners, further cases", function()
	helpers.it("attaches a trackpad plugged in later", function()
		started({}, function(_, ctx)
			local health = health_tick(ctx)
			ctx.ctl.devices = { 42, 43 }
			H.clear(ctx)
			health.callback()
			helpers.assert_eq(#ctx.watchers, 2)
			helpers.assert_true(_G.ERGOPTI_TOUCH_WATCHERS[43] == ctx.watchers[2])
			helpers.assert_eq(H.logged(ctx, "info",
				"(re)creating watcher for device=43 (existed=false, running=false)"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "device=42 (existed"), 0)
			helpers.assert_eq(H.logged(ctx, "error", "acquisition failed"), 0)
		end)
	end)
end)
