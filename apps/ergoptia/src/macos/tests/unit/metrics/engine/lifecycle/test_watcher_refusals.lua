--- tests/unit/metrics/engine/lifecycle/test_watcher_refusals.lua

--- What the hardware watchers report, roll back and keep owing when a native
--- call refuses, and what a lifecycle observer is told about them.
local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

helpers.describe("hardware watcher startup refusals", function()
	helpers.it("names the watcher that refused and rolls back without residue", function()
		world.run(function(watchers, w)
			w.refuse.wifi_start = true
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			helpers.assert_true(w.logged("Wi-Fi watcher start failed"), table.concat(w.lines, "\n"))
			helpers.assert_eq(w.logged("rollback remains incomplete"), false)
		end)
	end)

	helpers.it("refuses an audio watcher that lacks a method or never runs", function()
		for _, case in ipairs({ "stop", "running" }) do
			world.run(function(watchers, w)
				if case == "stop" then _G.hs.audiodevice.watcher.stop = nil
				else w.refuse.audio_start = true end
				helpers.assert_eq(watchers.init_hardware_watchers(), false, case)
			end)
		end
	end)

	helpers.it("fails the start when a stop arrives while the output device is acquired", function()
		world.run(function(watchers, w)
			w.hooks.device_start = function()
				w.hooks.device_start = nil
				watchers.stop_hardware_watchers()
			end
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			helpers.assert_true(w.logged("audio device watcher refused startup"), table.concat(w.lines, "\n"))
		end)
	end)

	helpers.it("stops cleanly without reporting pending cleanup", function()
		world.run(function(watchers, w)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_eq(watchers.stop_hardware_watchers(), true)
			helpers.assert_eq(w.logged("cleanup remains pending"), false)
		end)
	end)
end)

helpers.describe("output device notifications", function()
	helpers.it("rebinds only for a default-output change", function()
		world.run(function(watchers, w)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local device = w.device
			w.audio_callback("vOut ")
			helpers.assert_eq(device.installs, 1)
			w.audio_callback("dOut")
			helpers.assert_eq(device.installs, 2)
		end)
	end)

	helpers.it("ignores the old device while its refused stop keeps it owned", function()
		world.run(function(watchers, w)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local old = w.device
			w.refuse.device_stop = true
			w.new_device("output-2")
			w.audio_callback("dOut")
			w.device = old
			local before = #w.events
			old.callback("output-1", "vmvc", "outp")
			helpers.assert_eq(#w.events, before)
		end)
	end)

	helpers.it("starts the system-load sample it created", function()
		world.run(function(watchers, w)
			w.load_task = { name = "top" }
			w.now = 10000000
			watchers.check_idle()
			helpers.assert_eq(w.started_tasks, { w.load_task })
		end)
	end)

	helpers.it("names the battery watcher whose callback raised", function()
		world.run(function(watchers, w)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			w.hooks.battery = function() error("battery gone") end
			w.watchers.battery.callback()
			helpers.assert_true(w.logged("Battery watcher callback failed"), table.concat(w.lines, "\n"))
		end)
	end)
end)

helpers.describe("wake refresh and maintenance reports", function()
	helpers.it("reports an uncommitted wake timer and keeps the field secure", function()
		world.run(function(watchers, w, state)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			w.refuse.timer = true
			watchers.caffeinate_cb(world.EDGES.systemDidWake)
			helpers.assert_eq(state.is_secure_field, true)
			helpers.assert_true(w.logged("context refresh timer was not committed"), table.concat(w.lines, "\n"))
		end)
	end)

	helpers.it("tells a stalled midnight rotation from one waiting for recovery", function()
		world.run(function(watchers, w)
			local real_date = os.date
			os.date = function(format, ...)
				if format == "%Y-%m-%d" then return "2099-01-02" end
				return real_date(format, ...)
			end
			w.rollover = "disk full"
			local ok, failure = pcall(watchers.perform_maintenance)
			os.date = real_date
			assert(ok, failure)
			helpers.assert_true(w.logged("Midnight rotation stalled"), table.concat(w.lines, "\n"))
			helpers.assert_eq(w.logged("waits for the aggregate cache recovery"), false)
		end)
	end)

	helpers.it("reports a topology tick that raised", function()
		world.run(function(watchers, w)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			w.hooks.topology_tick = function() error("topology broke") end
			watchers.perform_maintenance()
			helpers.assert_true(w.logged("Window topology tick failed"), table.concat(w.lines, "\n"))
		end)
	end)
end)

helpers.describe("physical lifecycle observation of the watchers", function()
	helpers.it("reports settled once everything has been released", function()
		world.run(function(watchers)
			watchers.init_hardware_watchers()
			watchers.stop_hardware_watchers()
			helpers.assert_eq(world.snapshot(watchers).settled, true)
		end)
	end)

	helpers.it("reports unsettled while one refused stop is still owed", function()
		world.run(function(watchers, w)
			watchers.init_hardware_watchers()
			w.refuse.spaces_stop = true
			watchers.stop_hardware_watchers()
			helpers.assert_eq(world.snapshot(watchers).settled, false)
		end)
	end)

	helpers.it("qualifies nothing when state moves under the pause question", function()
		for _, case in ipairs({ "disabled", "flip" }) do
			world.run(function(watchers, w, state)
				watchers.init_hardware_watchers()
				w.hooks.paused = function()
					if case == "flip" then w.paused = not w.paused else state.is_enabled = false end
				end
				local point = world.snapshot(watchers)
				helpers.assert_eq(point.fields_complete, false, case)
				helpers.assert_eq(point.enabled, nil, case)
			end)
		end
	end)

	helpers.it("names an invalid receipt budget", function()
		world.run(function(watchers)
			local token, reason = watchers.bind_physical_lifecycle_observer({}, "many", function() return true end)
			helpers.assert_eq(token, nil)
			helpers.assert_eq(reason, "Invalid native lifecycle receipt budget")
		end)
	end)
end)
