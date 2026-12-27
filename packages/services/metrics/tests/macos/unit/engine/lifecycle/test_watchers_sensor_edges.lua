--- tests/unit/metrics/engine/lifecycle/test_watchers_sensor_edges.lua

--- ==============================================================================
--- MODULE: Sensor Edges: Audio, Sessions, Mouse And Load Samples
--- DESCRIPTION:
--- States what the sensor layer answers, records and logs at the edges of its
--- inputs: an absent or nameless output device, an output that moved before its
--- notification, a failure after a success, a one-pixel move, a finished sample.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.lifecycle.watchers_world")

local SAMPLE = "CPU usage: 20.5% user\nPhysMem: 8192M used"

helpers.describe("output device edges", function()
	helpers.it("starts on a Mac that has no output device", function()
		World.run(nil, function(watchers, world)
			world.output = nil
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_eq(world.error, {})
		end)
	end)

	helpers.it("refuses to start on a device that reports an empty identifier", function()
		World.run(nil, function(watchers, world)
			world.output = World.device(world, "")
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
		end)
	end)

	helpers.it("records nothing from a device that is no longer the default output", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local former = world.output
			world.output = World.device(world, "headset")
			former.callback("out", "vmvc", "outp")
			helpers.assert_eq(world.events, {})
		end)
	end)

	helpers.it("reports a failed rebind that follows a successful one", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local refusing = World.device(world, "headset")
			refusing.watcherCallback = function() return nil end
			world.output = refusing
			world.audio_callback("dOut")
			helpers.assert_true(World.find(world.error, "could not settle") ~= nil)
		end)
	end)

	helpers.it("logs the volume the system notification carried", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			world.audio_callback("vOut ")
			helpers.assert_true(World.find(world.debug, "volume=40%") ~= nil)
		end)
	end)

	helpers.it("names the native error that kept the audio watcher running", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			world.audio_stop_error = "audio stop exploded"
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
			helpers.assert_true(World.find(world.error, "audio stop exploded") ~= nil)
		end)
	end)
end)

helpers.describe("start log", function()
	helpers.it("opens the hardware transaction before it commits it", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local started = World.find(world.debug, "Starting hardware watcher")
			local committed = World.find(world.debug, "transaction committed")
			helpers.assert_true(started ~= nil and committed ~= nil and started < committed)
		end)
	end)
end)

helpers.describe("sleep and wake", function()
	helpers.it("leaves no passive period open once the Mac woke", function()
		World.run(nil, function(watchers, _, state)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			watchers.caffeinate_cb(World.EDGES.systemWillSleep)
			helpers.assert_eq(state.passive_kind, "sleep")
			watchers.caffeinate_cb(World.EDGES.systemDidWake)
			helpers.assert_nil(state.passive_kind, "the front app's time counts again")
			helpers.assert_nil(state.passive_started_at)
		end)
	end)
end)

helpers.describe("maintenance sensors", function()
	helpers.it("counts a one-pixel move of the pointer", function()
		World.run(nil, function(watchers, world, state)
			watchers.perform_maintenance()
			world.mouse_x = 1
			watchers.perform_maintenance()
			helpers.assert_eq(state.mouse_distance_px, 1)
		end)
	end)

	helpers.it("announces the end of a typing session once, only when it ends", function()
		World.run(nil, function(watchers, world, state)
			state.session_start_time, state.session_last_active = world.now - 10, world.now - 10
			watchers.check_idle()
			helpers.assert_nil(World.find(world.debug, "Typing session ended"))
			world.now = world.now + 400000
			watchers.check_idle()
			helpers.assert_true(World.find(world.debug, "Typing session ended") ~= nil)
		end)
	end)

	helpers.it("logs the figures of the load sample it records", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			watchers.check_idle()
			world.complete(0, SAMPLE, "")
			helpers.assert_eq(world.events[1][1], "system_load")
			local line = World.find(world.debug, "System-load sample recorded")
			helpers.assert_true(line ~= nil)
			helpers.assert_true(world.debug[line]:find("20.5", 1, true) ~= nil)
			helpers.assert_true(world.debug[line]:find("8192M", 1, true) ~= nil)
		end)
	end)

	helpers.it("releases a finished load sample from memory", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			watchers.check_idle()
			collectgarbage("collect")
			helpers.assert_true(next(world.tasks) ~= nil, "a running sample stays pinned")
			world.complete(0, SAMPLE, "")
			world.complete = nil
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(next(world.tasks))
		end)
	end)
end)
