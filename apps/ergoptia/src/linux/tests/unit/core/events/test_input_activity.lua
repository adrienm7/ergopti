--- tests/unit/core/events/test_input_activity.lua

--- ==============================================================================
--- MODULE: Keyboard Activity Clock Tests
--- DESCRIPTION:
--- The periodic tick may touch the configuration folder only once the keyboard
--- has been quiet for the shared delay. The cases sit on both sides of that
--- delay, with an instant given by the caller and with the daemon's own clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local IDLE_MS = require("core.timing.engine.timings").ms("debounce", "config_folder_idle_ms")

--- Runs a case over a private activity clock and a controlled monotonic one.
--- @param body function Called with (activity, clock).
local function with_activity(body)
	local Monotonic = require("core.logger.engine.monotonic")
	local native_now, clock = Monotonic.now_ms, { now = 0 }
	Monotonic.now_ms = function() return clock.now end
	local ok, failure = pcall(function() body(helpers.fresh_module("core.events.input_activity"), clock) end)
	Monotonic.now_ms = native_now
	if not ok then error(failure, 0) end
end

helpers.describe("keyboard activity clock", function()
	helpers.it("is quiet before the first press and again once the delay has passed", function()
		with_activity(function(activity)
			helpers.assert_eq(activity.config_folder_quiet(0), true)
			activity.note_press(5000)
			helpers.assert_eq(activity.config_folder_quiet(5000), false)
			helpers.assert_eq(activity.config_folder_quiet(5000 + IDLE_MS - 1), false)
			helpers.assert_eq(activity.config_folder_quiet(5000 + IDLE_MS), true)
			activity.note_press(5000 + IDLE_MS)
			helpers.assert_eq(activity.config_folder_quiet(5001 + IDLE_MS), false, "each press starts the delay again")
		end)
	end)

	helpers.it("reads the daemon's clock when no instant is given", function()
		with_activity(function(activity, clock)
			clock.now = 700
			activity.note_press()
			clock.now = 700 + IDLE_MS - 1
			helpers.assert_eq(activity.config_folder_quiet(), false)
			clock.now = 700 + IDLE_MS
			helpers.assert_eq(activity.config_folder_quiet(), true)
		end)
	end)

	helpers.it("forgets the last press when reset", function()
		with_activity(function(activity)
			activity.note_press(5000)
			activity._reset()
			helpers.assert_eq(activity.config_folder_quiet(5000), true)
		end)
	end)
end)
