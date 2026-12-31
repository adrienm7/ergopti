--- tests/unit/metrics/engine/context_tracker/test_absence.lua

--- ==============================================================================
--- TEST MODULE: Time Nobody Lived
--- DESCRIPTION:
--- Pins what is stored when nobody uses the computer any more: the application
--- and the window in front keep the time before, get none of the time after, and
--- own the first key of whoever comes back.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_tracker = require("tests.support.metrics.context_tracker_fixture").with_tracker

local function window(title)
	return { title = function() return title end, isFullScreen = function() return false end, id = function() return 7 end }
end

helpers.describe("a computer nobody uses", function()
	helpers.it("stops the time of what is in front, and goes on at the return", function()
		with_tracker(function(world, tracker)
			world.window = window("Essay")
			world.activate("Notes")
			world.now_ms = 105000
			tracker.on_absence(true, world.now_ms)
			tracker.on_absence(true, world.now_ms)
			helpers.assert_eq({ world.switches[1][1], world.switches[1][2], world.switches[1][3] }, { "Notes", nil, 5000 })
			helpers.assert_eq({ world.rows[1].prev_title, world.rows[1].next_title, world.rows[1].duration_ms }, { "Essay", nil, 5000 })
			world.now_ms = 900000
			helpers.assert_eq(tracker.get_active_app_snapshot(), { app = "Notes", duration_ms = 0 })
			tracker.on_absence(false, world.now_ms)
			helpers.assert_eq(world.state.active_app_name, "Notes")
			world.now_ms = 903000
			world.activate("Mail")
			helpers.assert_eq({ #world.switches, world.switches[2][3] }, { 2, 3000 })
		end)
	end)

	helpers.it("credits nothing to what changes in front of nobody", function()
		with_tracker(function(world, tracker)
			world.window = window("Essay")
			world.activate("Notes")
			tracker.on_absence(true, world.now_ms)
			world.now_ms = 200000
			world.window = window("Reminder")
			tracker.update_private_status()
			world.activate("Mail")
			helpers.assert_eq(world.switches[1][3], 0)
			world.now_ms = 300000
			tracker.close_active_app()
			helpers.assert_eq({ #world.switches, #world.rows }, { 1, 0 })
		end)
	end)

	helpers.it("writes nothing while the driver is paused, and still knows nobody is there", function()
		with_tracker(function(world, tracker)
			world.window = window("Essay")
			world.activate("Notes")
			world.now_ms, world.paused = 105000, true
			tracker.on_absence(true, world.now_ms)
			helpers.assert_eq({ #world.switches, #world.rows, world.state.unattended }, { 0, 0, true })
		end)
	end)

	helpers.it("has nothing to stop without an application in front", function()
		with_tracker(function(world, tracker)
			tracker.on_absence(true, world.now_ms)
			tracker.on_absence(false, world.now_ms)
			helpers.assert_eq({ #world.switches, #world.rows, world.state.unattended }, { 0, 0, false })
		end)
	end)
end)
