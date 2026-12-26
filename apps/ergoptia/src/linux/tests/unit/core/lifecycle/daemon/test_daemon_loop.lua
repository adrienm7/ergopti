--- tests/unit/core/lifecycle/daemon/test_daemon_loop.lua

--- ==============================================================================
--- MODULE: The Running Daemon's Loop And Its End
--- DESCRIPTION:
--- What each idle turn and periodic tick drives, how a lost keyboard hook is
--- recovered or ends the daemon, the signals, and the clean exit.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local RUNTIME_FAILURE = require("core.lifecycle.engine.shutdown.coordinator").RUNTIME_FAILURE_EXIT_CODE

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

helpers.describe("an idle turn", function()
	helpers.it("pumps the keyboard, the focus answers and the metrics acknowledgement", function()
		World.ready({}, function(world)
			world.forget()
			world.idle()
			helpers.assert_eq(world.count("hook.pump"), 1)
			helpers.assert_eq(world.count("keys.pump_flush"), 1)
			helpers.assert_eq(world.count("guard.refresh"), 0, "nothing is being probed")
			world.context_pending = true
			world.idle()
			helpers.assert_eq(world.called("guard.refresh")[1], { false })
		end)
	end)

	helpers.it("pumps the touchpad, and a failed reader stops alone", function()
		with({ "gestures" }, {}, function(world)
			world.forget()
			world.idle()
			helpers.assert_eq(world.count("gestures.pump"), 1)
			package.loaded["gestures.engine.manager"].pump = function() error("touchpad gone") end
			world.idle()
			helpers.assert_eq(world.count("gestures.stop_reading"), 1)
			helpers.assert_eq(world.count("hook.pump"), 2)
		end)
	end)

	helpers.it("sleeps on the loop's and the tray's descriptors", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.loop.idleWait(40, "loop-fd"), "waited")
			helpers.assert_eq(world.called("hook.idle_wait")[1], { 40, { "loop-fd" } })
			world.forget()
			world.loop.idleWait(10, nil)
			helpers.assert_eq(world.called("hook.idle_wait")[1], { 10, {} })
		end)
	end)

	helpers.it("ends the daemon as failed when the keyboard pump raises", function()
		World.run({}, function(world)
			world.pump_error = "device vanished"
			world.idle()
			helpers.assert_eq(world.count("hook.emergency"), 1)
			local resumed, detail = coroutine.resume(world.thread)
			helpers.assert_eq(resumed, false, "the process leaves with a status")
			helpers.assert_eq(world.exit, RUNTIME_FAILURE, tostring(detail))
			helpers.assert_true(world.logged("error", "Daemon exiting after a run-time failure: "))
		end)
	end)

	helpers.it("restarts a hook that stopped on its own, with a reopened channel", function()
		World.ready({}, function(world)
			world.hook_running, world.hook_stop = false, { deliberate = false, reason = "capture retired" }
			world.forget()
			for _ = 1, 3 do
				world.idle()
				world.now = world.now + 60000
			end
			helpers.assert_true(world.count("output.reopen") >= 1)
			helpers.assert_true(world.count("hook.start") >= 1)
			helpers.assert_eq(world.hook_running, true)
			helpers.assert_eq(world.called("hook.start")[1][1].outputBroker, { id = "broker" })
			helpers.assert_eq(world.count("layout.publish") >= 1, true)
		end)
		World.ready({ grabbed = false, args = { "--device", "/d", "--config", "/c", "--no-grab" } }, function(world)
			world.hook_running, world.hook_stop = false, { deliberate = false }
			world.forget()
			for _ = 1, 3 do
				world.idle()
				world.now = world.now + 60000
			end
			helpers.assert_eq(world.count("output.reopen"), 0, "observing owns no channel")
			helpers.assert_eq(world.count("hook.start"), 1)
		end)
	end)
end)

helpers.describe("an idle turn (2)", function()
	for name, facts in pairs({ ["the channel cannot be reopened"] = { channel_reopens = false },
		["the hook refuses to start"] = { hook_starts = false },
		["the layout cannot be published again"] = { capture_published = false } }) do
		helpers.it("gives up on a restart when " .. name .. ", and fails", function()
			World.run({}, function(world)
				world.hook_running, world.hook_stop = false, { deliberate = false }
				for key, value in pairs(facts) do world[key] = value end
				world.forget()
				for _ = 1, 40 do
					world.idle()
					world.now = world.now + 600000
				end
				helpers.assert_eq(world.hook_running, false)
				helpers.assert_eq(world.count("hook.pump"), 0, "a down hook is not pumped")
				if name == "the layout cannot be published again" then
					helpers.assert_true(world.count("hook.emergency") >= 1)
				end
				coroutine.resume(world.thread)
				helpers.assert_eq(world.exit, RUNTIME_FAILURE)
			end)
		end)
	end

	helpers.it("treats a deliberate stop nobody asked for as a failure", function()
		World.run({}, function(world)
			world.hook_running, world.hook_stop = false, { deliberate = true }
			world.idle()
			coroutine.resume(world.thread)
			helpers.assert_eq(world.exit, RUNTIME_FAILURE)
		end)
	end)

	helpers.it("leaves a recovering hook alone", function()
		World.ready({}, function(world)
			world.hook_running, world.hook_recovering = false, true
			world.forget()
			world.idle()
			helpers.assert_eq(world.count("hook.pump"), 1)
			helpers.assert_eq(world.count("hook.start"), 0)
		end)
	end)
end)

local SAMPLERS = { "hook.check_device", "keys.pump_migration", "keys.refresh_tap_settings", "keys.pump_ledger",
	"network_metrics.daemon_tick", "topology_metrics.daemon_tick" }

helpers.it("watches the keyboard, ticks the focus poll and samples the metrics", function()
	with({ "lifecycle" }, {}, function(world)
		world.forget()
		world.tick(2)
		for _, name in ipairs(SAMPLERS) do helpers.assert_eq(world.count(name), 2, name) end
		local ticks = world.called("lifecycle.tick")
		helpers.assert_eq({ ticks[1][1], ticks[2][1] }, { 1, 2 })
	end)
end)

helpers.describe("a periodic tick", function()
	helpers.it("flushes the metrics at the shared ingest cadence, never sooner", function()
		World.ready({}, function(world)
			local every = math.floor(require("core.timing.engine.timings").ms("keystats", "ingest_tick_ms") / 250)
			world.forget()
			world.tick(every - 1)
			helpers.assert_eq(world.count("keys.flush_periodic"), 0)
			world.tick(1)
			helpers.assert_eq(world.count("keys.flush_periodic"), 1)
		end)
	end)

	helpers.it("drops a focus poll that fails, stopping it once", function()
		with({ "lifecycle" }, {}, function(world)
			package.loaded["core.process.adapters.lifecycle"].tick = function() error("poll broke") end
			world.forget()
			world.tick(3)
			helpers.assert_eq(world.count("lifecycle.stop"), 1)
		end)
	end)

	helpers.it("samples the machine's state only while running", function()
		local ticks, observed = 0, 0
		World.ready({ prepare = function(world)
			world.optional["metrics.engine.system.metrics"] = {
				bind_desktop_source = function() end,
				tick = function(admitted) ticks = ticks + 1; world.admitted_sample = admitted() end,
				observe_desktop = function() observed = observed + 1 end,
			}
		end }, function(world)
			world.tick()
			helpers.assert_eq({ ticks, observed, world.admitted_sample }, { 1, 1, true })
			world.script.toggle_pause()
			world.tick()
			helpers.assert_eq({ ticks, observed }, { 1, 1 })
		end)
	end)

	helpers.it("stops asking anything once a shutdown is under way", function()
		World.ready({}, function(world)
			world.signals.on_term(15)
			world.forget()
			world.tick()
			world.idle()
			helpers.assert_eq(world.count("hook.check_device"), 0)
			helpers.assert_eq(world.count("hook.pump"), 0)
		end)
	end)

	helpers.it("ends the daemon as failed when the device watchdog raises", function()
		World.run({ prepare = function()
			package.loaded["platform.input.keyboard_hook"].check_device = function() error("no /proc") end
		end }, function(world)
			world.tick()
			helpers.assert_eq(world.count("network_metrics.daemon_tick"), 0)
			coroutine.resume(world.thread)
			helpers.assert_eq(world.exit, RUNTIME_FAILURE)
		end)
	end)
end)

helpers.describe("signals", function()
	helpers.it("end the daemon on TERM, telling a waiting update watcher once", function()
		World.ready({}, function(world)
			world.forget()
			world.signals.on_term(15)
			world.signals.on_term(2)
			helpers.assert_eq(world.called("boot_ready.report_quit"), { { "signal 15" } })
			helpers.assert_eq(world.count("loop.stop"), 1)
			helpers.assert_eq(world.hook_running, false)
			helpers.assert_eq(world.exit, nil)
		end)
	end)

	helpers.it("ring the local reload control on USR1, or say that none runs", function()
		World.ready({}, function(world)
			world.forget()
			world.signals.on_usr1()
			helpers.assert_eq(world.count("control.handle"), 1)
			world.signals.on_term(15)
			world.signals.on_usr1()
			helpers.assert_eq(world.count("control.handle"), 1)
		end)
		World.ready({ prepare = function()
			package.loaded["core.lifecycle.engine.driver_control"].start = function() return nil end
		end }, function(world)
			world.signals.on_usr1()
			helpers.assert_true(world.logged("warn", "the local reload control is not running"))
		end)
	end)

	helpers.it("answer a reload request with the boot's catalogue outcome", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.control_options.boot_outcome(), true)
		end)
		for _, facts in ipairs({ { committed = false }, { receipt = { complete = false } }, { receipt = "none" } }) do
			World.ready(facts, function(world)
				helpers.assert_eq({ world.control_options.boot_outcome() }, { false, "refused" })
			end)
		end
	end)
end)

helpers.describe("the clean exit", function()
	helpers.it("releases the output, the watchers and the poll, then reports the session", function()
		local logs
		with({ "lifecycle", "overlay" }, {}, function(world)
			world.forget()
			logs = world
		end)
		helpers.assert_eq(logs.exit, nil, "a clean exit returns")
		helpers.assert_eq(logs.count("output.close"), 1)
		helpers.assert_eq(logs.count("lifecycle.stop"), 2)
		helpers.assert_eq(logs.count("keys.stop"), 1)
		helpers.assert_true(logs.logged("info", "Session ended: 7 keystroke(s), ~2 word(s), 3s."))
		helpers.assert_true(logs.logged("info", "Daemon exiting."))
		helpers.assert_eq(logs.called("typed_input_withheld.set_observer")[1], {})
	end)

	helpers.it("tells each key withheld as it happens, at debug level", function()
		World.ready({}, function(world)
			local observer = world.called("typed_input_withheld.set_observer")[1][1]
			observer("press_not_admitted")
			observer("prediction_refused", "table")
			helpers.assert_true(world.logged("debug", "Typed input withheld from the engines: press_not_admitted."))
			helpers.assert_true(world.logged("debug", "prediction_refused (prediction error type table)."))
		end)
	end)

	helpers.it("fails when the output cannot be closed", function()
		World.run({ channel_closes = false }, function(world)
			local resumed = coroutine.resume(world.thread)
			helpers.assert_eq(resumed, false)
			helpers.assert_eq(world.exit, 1)
		end)
	end)

	helpers.it("fails when an owner keeps native work after the loop returned", function()
		World.run({ guard_stops = false }, function(world)
			local resumed = coroutine.resume(world.thread)
			helpers.assert_eq(resumed, false)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.logged("error", "Native shutdown cleanup remains unacknowledged"))
		end)
	end)
end)
