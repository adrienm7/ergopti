--- tests/unit/keyboard/engine/regeneration/test_layout_timer_handle.lua

--- ==============================================================================
--- MODULE: Who Releases A Late Layout Timer
--- DESCRIPTION:
--- A layout timer can fire after the lifecycle that armed it ended and before the
--- teardown released it. It owns nothing any more, so its handle must stay for the
--- teardown, whatever dropped the layout change it was armed for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

--- Counts the stops of one timer that fires late, then of the teardown.
--- @param timer table Timer of the layout change.
--- @param remap table The bridge.
local function assert_released_by_teardown(remap, timer)
	helpers.assert_eq(timer:fire(), true)
	local stops, stop = 0, timer.stop
	timer.stop = function(self) stops = stops + 1; return stop(self) end
	helpers.assert_eq(remap.teardown_local(), true)
	helpers.assert_eq(stops, 1)
end

helpers.describe("a layout timer that fires late", function()
	helpers.it("is released by the teardown after a quit without a lease", function()
		Fixture.with_remap({ initial_phase = "idle" }, function(remap, calls, ports)
			ports.lease.stop = Fixture.stop_without_lease
			calls.change_layout("layout-b")
			helpers.assert_eq(remap.revoke("quit"), true)
			assert_released_by_teardown(remap, Fixture.layout_timers(calls)[1])
		end)
	end)

	helpers.it("is released by the next teardown when it would not stop", function()
		Fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			calls.change_layout("layout-b")
			local timer = Fixture.layout_timers(calls)[1]
			local stop = timer.stop
			timer.stop = function() return false end
			helpers.assert_eq(remap.teardown_local(), false)
			timer.stop = stop
			assert_released_by_teardown(remap, timer)
		end)
	end)

	helpers.it("is released by the teardown after a startup that failed", function()
		Fixture.with_remap(nil, function(_, calls, ports)
			local remap = Fixture.fresh_bridge()
			ports.watchers.start_input_source_watcher = function(on_change) on_change("layout-b"); return false end
			helpers.assert_eq(Fixture.start(remap), false)
			helpers.assert_eq(remap.stop_lease(), true)
			local timers = Fixture.layout_timers(calls)
			assert_released_by_teardown(remap, timers[#timers])
		end)
	end)
end)
