--- tests/unit/shortcuts/engine/script_control/test_tap_lifecycle.lua

--- ==============================================================================
--- MODULE: Script Control Tap Lifecycle
--- DESCRIPTION:
--- The script tap and its watchdog are owned together: a start that cannot get
--- both releases what it took and says why, the watchdog brings a disabled tap
--- back, and a stop reports what stayed owned.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local function with(scenario, prepare)
	Desk.run(scenario, prepare)
end

helpers.describe("script control: start", function()
	helpers.it("watches key presses and modifier changes and says it started", function()
		with(function(desk)
			helpers.assert_eq(desk.sc.is_started(), false)
			helpers.assert_eq(desk.start(), true)
			helpers.assert_eq(desk.tap.types[1], Desk.KEY_DOWN)
			helpers.assert_eq(desk.tap.types[2], Desk.FLAGS_CHANGED)
			helpers.assert_eq(desk.sc.is_started(), true)
			helpers.assert_true(desk.logged("start", "Starting script control…"))
			helpers.assert_true(desk.logged("success", "Script control started."))
			helpers.assert_eq(desk.logged("warn", "module not provided"), false)
			helpers.assert_eq(desk.watchdogs[1].seconds,
				require("core.timing.engine.timings").sec("ui", "script_control_tap_watchdog_interval_ms"))
			helpers.assert_eq(desk.start(), true)
			helpers.assert_true(desk.logged("warn", "M.start() called more than once — ignoring duplicate call."))
			helpers.assert_eq(#desk.taps, 1)
		end)
	end)

	helpers.it("warns about each module it was not given", function()
		with(function(desk)
			helpers.assert_eq(desk.sc.start(nil, "no", 3), true)
			for _, name in ipairs({ "keymap", "shortcuts", "gestures" }) do
				helpers.assert_true(desk.logged("warn",
					"M.start(): " .. name .. " module not provided — pause/resume will be partial."), name)
			end
		end)
	end)

	helpers.it("refuses a pause while a given tap has no module to stop", function()
		for _, missing in ipairs({ "keymap", "shortcuts", "gestures" }) do
			with(function(desk)
				desk[missing] = nil
				desk.start(true)
				desk.sc.pause_all()
				helpers.assert_eq(desk.sc.is_paused(), false, missing)
				helpers.assert_true(desk.logged("error", missing .. " dependency unavailable"), missing)
			end)
		end
	end)

	helpers.it("skips and names a missing module before any start", function()
		with(function(desk)
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_true(desk.logged("warn", "Pre-start pause dependency skipped: keymap.pause_processing API unavailable."))
			helpers.assert_true(desk.logged("warn", "keymap.reset_predictions API unavailable"))
		end)
	end)

	helpers.it("reports a tap it cannot create", function()
		for _, mode in ipairs({ "nil", "throw" }) do
			with(function(desk)
				desk.fail["tap.new"] = mode
				helpers.assert_eq(desk.start(), false)
				helpers.assert_true(desk.logged("error", "Failed to create script-control eventtap — "
					.. (mode == "nil" and "nil." or "")), mode)
				helpers.assert_eq(desk.sc.is_started(), false)
				helpers.assert_eq(#desk.watchdogs, 0)
			end)
		end
	end)
end)

helpers.describe("script control: a start that cannot own both", function()
	helpers.it("names why a tap did not start and releases it", function()
		local cases = {
			{ fail = { ["tap.no_start"] = "true" }, line = "eventtap has no start method." },
			{ fail = { ["tap.start"] = "false" }, line = "failed while starting the exact eventtap." },
			{ fail = { ["tap.start"] = "throw" }, line = "failed while starting the exact eventtap." },
			{ fail = { ["tap.no_query"] = "true" }, line = "eventtap has no enabled-state query.", owned = true },
			{ fail = { ["tap.start"] = "disabled" }, line = "the exact eventtap is not enabled." },
			{ fail = { ["tap.query"] = "throw" }, line = "the exact eventtap is not enabled.", owned = true },
		}
		for _, case in ipairs(cases) do
			with(function(desk)
				desk.fail = case.fail
				helpers.assert_eq(desk.start(), false, case.line)
				helpers.assert_true(desk.logged("error", "Script-control startup failed"), case.line)
				helpers.assert_true(desk.logged("error", case.line), case.line)
				helpers.assert_eq(desk.taps[1].stops, 1, "the candidate is stopped")
				helpers.assert_eq(desk.sc.is_started() == nil, case.owned == true,
					"a tap whose state cannot be read stays owned")
				helpers.assert_eq(desk.logged("success", "Script control started."), false)
			end)
		end
	end)

	helpers.it("releases the tap when the watchdog cannot be armed", function()
		for _, mode in ipairs({ "false", "throw" }) do
			with(function(desk)
				desk.fail["timer.every"] = mode
				helpers.assert_eq(desk.start(), false)
				helpers.assert_true(desk.logged("error",
					"Script-control watchdog could not be armed; eventtap startup rolled back — "
						.. (mode == "false" and "false." or "")), mode)
				helpers.assert_eq(desk.tap.enabled, false)
				helpers.assert_eq(desk.sc.is_started(), false)
				if mode == "false" then helpers.assert_eq(desk.watchdogs[1].cancelled, true) end
			end)
		end
		with(function(desk)
			package.loaded["core.events.timer_scheduler"].every = function() return "handle", true end
			helpers.assert_eq(desk.start(), false)
			helpers.assert_eq(desk.sc.is_started(), false)
		end)
	end)

	helpers.it("refuses a successor while the previous pair is still owned", function()
		with(function(desk)
			desk.start()
			desk.fail["tap.stop"] = "false"
			helpers.assert_eq(desk.sc.stop(), false)
			helpers.assert_eq(desk.start(), false)
			helpers.assert_true(desk.logged("error", "Script control cannot start while prior native cleanup is pending."))
			desk.fail = {}
			helpers.assert_eq(desk.start(), true)
			helpers.assert_eq(#desk.taps, 2)
		end)
	end)
end)

helpers.describe("script control: watchdog", function()
	helpers.it("re-enables a tap macOS disabled", function()
		with(function(desk)
			desk.start()
			desk.watchdogs[1].callback()
			helpers.assert_eq(desk.tap.starts, 1, "a live tap is left alone")
			desk.tap.enabled = false
			desk.watchdogs[1].callback()
			helpers.assert_eq(desk.tap.enabled, true)
			helpers.assert_true(desk.logged("warn", "Script-control eventtap was disabled by macOS — re-enabling."))
			desk.tap.enabled = false
			desk.fail["tap.start"] = "false"
			desk.watchdogs[1].callback()
			helpers.assert_true(desk.logged("error", "Script-control watchdog recovery failed while starting"))
		end)
	end)

	helpers.it("does nothing once replaced or stopped", function()
		with(function(desk)
			desk.start()
			local stale, old = desk.watchdogs[1].callback, desk.tap
			desk.sc.stop()
			desk.start()
			desk.tap.enabled = false
			stale()
			helpers.assert_eq(old.starts, 1)
			helpers.assert_eq(desk.tap.starts, 1)
			desk.sc.stop()
			desk.watchdogs[2].callback()
			helpers.assert_eq(desk.tap.starts, 1)
		end)
	end)
end)

helpers.describe("script control: stop", function()
	helpers.it("releases the pair, the synthetic-input fence and says so", function()
		with(function(desk)
			desk.enabled = false
			desk.start()
			desk.sc.pause_all()
			desk.forget_logs()
			helpers.assert_eq(desk.sc.stop(), true)
			helpers.assert_nil(desk.fence)
			helpers.assert_eq(desk.watchdogs[1].cancelled, true)
			helpers.assert_eq(desk.tap.enabled, false)
			helpers.assert_eq(desk.sc.is_started(), false)
			helpers.assert_true(desk.logged("start", "Stopping script control…"))
			helpers.assert_true(desk.logged("success", "Script control stopped."))
		end)
	end)

	helpers.it("answers false while synthetic input stays closed", function()
		with(function(desk)
			desk.enabled = false
			desk.start()
			desk.sc.pause_all()
			desk.fail["input.release"] = "false"
			helpers.assert_eq(desk.sc.stop(), false)
			helpers.assert_true(desk.logged("error", "Script control could not stop completely."))
			helpers.assert_eq(desk.sc.is_started(), false)
		end)
	end)

	helpers.it("keeps and names a watchdog it cannot cancel", function()
		for _, mode in ipairs({ "false", "throw" }) do
			with(function(desk)
				desk.start()
				desk.fail["timer.cancel"] = mode
				helpers.assert_eq(desk.sc.stop(), false)
				helpers.assert_true(desk.logged("error", "Script-control watchdog stop failed; retained for retry — "
					.. (mode == "false" and "false." or "cancel exploded.")), mode)
				helpers.assert_nil(desk.sc.is_started())
				desk.fail = {}
				helpers.assert_eq(desk.sc.stop(), true)
			end)
		end
	end)

	helpers.it("keeps and names a tap that stays enabled", function()
		for _, mode in ipairs({ "false", "throw" }) do
			with(function(desk)
				desk.start()
				desk.fail["tap.stop"] = mode
				helpers.assert_eq(desk.sc.stop(), false)
				helpers.assert_true(desk.logged("error", "Script-control eventtap teardown remains owned: stop="), mode)
				helpers.assert_true(desk.logged("error", "native enabled=true."), mode)
				helpers.assert_nil(desk.sc.is_started())
			end)
		end
		with(function(desk)
			desk.fail["tap.no_stop"] = "true"
			desk.start()
			helpers.assert_eq(desk.sc.stop(), false)
			helpers.assert_true(desk.logged("error", "stop=false; native enabled=true."))
		end)
	end)
end)

helpers.describe("script control: stop during a pause", function()
	helpers.it("keeps a request queued behind a pause it cannot interrupt", function()
		with(function(desk)
			desk.start()
			desk.sc.pause_all()
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.stop(), false)
			helpers.assert_true(desk.logged("error", "pause transaction true remains owned."))
			desk.turn()
			desk.answer(true, "paused")
			desk.turn()
			desk.answer(true, "resumed")
			helpers.assert_eq(desk.sc.stop(), true)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("abandons a pause still waiting for synthetic input", function()
		with(function(desk)
			desk.defer_idle = true
			desk.start()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.stop(), false)
			helpers.assert_true(desk.logged("error", "pause transaction synthetic-input-drain remains owned."))
		end)
	end)
end)
