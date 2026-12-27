--- tests/unit/keyboard/engine/regeneration/test_layout_timer_after_quit.lua

--- ==============================================================================
--- MODULE: A Layout Timer That Fires After A Quit
--- DESCRIPTION:
--- A quit drops the layout change but leaves its timer to the teardown. A timer
--- that fires in between owns nothing any more: its handle stays for the teardown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

helpers.describe("a layout timer that fires after a quit", function()
	helpers.it("is still released by the teardown", function()
		Fixture.with_remap(nil, function(remap, calls)
			calls.change_layout("layout-b")
			local timer = Fixture.layout_timers(calls)[1]
			helpers.assert_eq(remap.revoke("quit"), true)
			helpers.assert_eq(timer:fire(), true)
			local stops, stop = 0, timer.stop
			timer.stop = function(self) stops = stops + 1; return stop(self) end
			helpers.assert_eq(remap.teardown_local(), true)
			helpers.assert_eq(stops, 1)
		end)
	end)
end)
