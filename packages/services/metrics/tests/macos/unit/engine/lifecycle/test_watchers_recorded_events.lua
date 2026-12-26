--- tests/unit/metrics/engine/lifecycle/test_watchers_recorded_events.lua

--- ==============================================================================
--- MODULE: Sensor Events: What Reaches The Store
--- DESCRIPTION:
--- Fires the real hardware, sleep and lock callbacks and states each row they
--- write: its kind, its fields, the foreground time it closes, and the silence
--- of a paused, disabled or stopped collector.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "core.process.adapters.task_lifecycle", "core.events.timer_scheduler",
	"core.logger.engine.logger", "core.timing.engine.timings", "core.network.adapters.info",
	"metrics.engine.journal.log_manager", "metrics.engine.system.watchers",
	"metrics.adapters.topology_watcher", "metrics.adapters.network_watcher",
	"metrics.engine.privacy.context", "metrics.engine.context_tracker" }

local EDGES = { systemWillSleep = 1, screensDidSleep = 2, systemDidWake = 3, screensDidWake = 4,
	screensDidLock = 5, screensDidUnlock = 6 }

local function object_watcher(world, name, callback)
	world.callbacks[name] = callback
	local watcher = {}
	function watcher:start() return self end
	function watcher:stop() return self end
	return watcher
end

--- A scripted Mac around the real watcher layer.
local function native(world)
	local device = {
		uid = function() return "out" end,
		volume = function() return 40 end,
		muted = function() return true end,
	}
	function device:watcherCallback(callback) world.callbacks.device = callback return self end
	function device:watcherStart() world.device_running = true return self end
	function device:watcherStop() world.device_running = false return self end
	function device:watcherIsRunning() return world.device_running == true end
	local audio = {
		setCallback = function(callback) world.callbacks.audio = callback end,
		start = function() world.audio_running = true end,
		stop = function() world.audio_running = false end,
		isRunning = function() return world.audio_running == true end,
	}
	local function factory(name)
		return { new = function(callback) return object_watcher(world, name, callback) end }
	end
	return {
		timer = { absoluteTime = function() return world.now * 1000000 end },
		mouse = { absolutePosition = function() return { x = 0, y = 0 } end },
		caffeinate = { watcher = EDGES },
		wifi = { watcher = factory("wifi") },
		spaces = { watcher = factory("spaces") },
		battery = { watcher = factory("battery"), percentage = function() return world.battery end,
			isCharging = function() return false end, powerSource = function() return "Battery Power" end },
		audiodevice = { watcher = audio, defaultOutputDevice = function() return device end },
	}
end

local function replace_ports(world)
	local noop = function() end
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.timing.engine.timings"] = { ms = function(_, key)
		return key == "system_load_poll_ms" and 1000 or 60000
	end }
	package.loaded["core.network.adapters.info"] = { getSsidHash = function() return "abc123" end }
	package.loaded["core.events.timer_scheduler"] = {
		hotstring_time = function() return world.now / 1000 end,
		after = function(_, callback) return { callback = callback }, true end,
		cancel = function() return true end,
	}
	package.loaded["core.process.adapters.task_lifecycle"] = {
		native = function(_, path, _, args)
			table.insert(world.spawned, { path = path, args = args })
			return nil
		end,
		start = noop,
	}
	package.loaded["metrics.engine.journal.log_manager"] = {
		log_system_event = function(kind, data) table.insert(world.events, { kind, data }) end,
		log_app_switch = function(from, to, ms) table.insert(world.switches, { from, to, ms }) end,
		log_passive_period = function(kind, ms) table.insert(world.periods, { kind, ms }) end,
		flush_buffer = noop,
		append_log = noop,
	}
	local idle = { start = noop, stop = noop, tick = noop, is_running = function() return true end }
	package.loaded["metrics.adapters.topology_watcher"] = idle
	package.loaded["metrics.adapters.network_watcher"] = idle
	package.loaded["metrics.engine.privacy.context"] = { allows_logging = function() return true end }
end

--- @param body function Receives the watchers, the world and the core state.
local function with_watchers(body)
	helpers.with_fresh_modules(OWNED, function()
		local previous = _G.hs
		local world = { now = 10000, battery = 81, paused = false, callbacks = {}, events = {},
			switches = {}, periods = {}, spawned = {} }
		_G.hs = native(world)
		replace_ports(world)
		local state = { is_enabled = true, buffer_events = {}, session_last_active = 0, mouse_distance_px = 0 }
		local watchers = require("metrics.engine.system.watchers")
		assert(watchers.init(state, function() return world.paused end) == true)
		local ok, err = xpcall(function() body(watchers, world, state) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("sensor callbacks write their rows", function()
	helpers.it("writes the network hash, the power source and the space", function()
		with_watchers(function(watchers, world, state)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_eq(state.current_battery_level, 81, "the level is read at start")
			helpers.assert_eq(state.current_audio_volume, 40)
			world.callbacks.wifi()
			world.battery = 55
			world.callbacks.battery()
			world.callbacks.spaces(7)
			helpers.assert_eq(world.events, {
				{ "wifi_change", { ssid_hash = "abc123" } },
				{ "power_change", { source = "Battery Power", level = 55, is_charging = false } },
				{ "space_change", { space_id = 7 } },
			})
			helpers.assert_eq(state.current_battery_level, 55)
		end)
	end)

	helpers.it("writes the output device's volume and mute, for its own notifications only", function()
		with_watchers(function(watchers, world, state)
			watchers.init_hardware_watchers()
			local device = world.callbacks.device
			state.current_audio_volume = nil
			device("out", "vmvc", "outp")
			device("out", "mute", "glob")
			device("other", "vmvc", "outp")
			device("out", "gone", "outp")
			device("out", "vmvc", "inpt")
			helpers.assert_eq(world.events, {
				{ "audio_change", { volume = 40, muted = true, event_code = "vmvc" } },
				{ "audio_change", { volume = 40, muted = true, event_code = "mute" } },
			})
			helpers.assert_eq(state.current_audio_volume, 40)
		end)
	end)

	helpers.it("writes the listed system audio notifications only", function()
		with_watchers(function(watchers, world)
			watchers.init_hardware_watchers()
			for _, code in ipairs({ "vOut ", "mOut ", "sIn ", "dev#" }) do world.callbacks.audio(code) end
			helpers.assert_eq(world.events, {
				{ "audio_change", { volume = 40, muted = true, event_code = "vOut " } },
				{ "audio_change", { volume = 40, muted = true, event_code = "mOut " } },
			})
		end)
	end)

	helpers.it("writes nothing while paused, disabled or stopped", function()
		with_watchers(function(watchers, world, state)
			watchers.init_hardware_watchers()
			local function fire()
				world.callbacks.wifi()
				world.callbacks.battery()
				world.callbacks.spaces(1)
				watchers.caffeinate_cb(EDGES.screensDidLock)
			end
			world.paused = true
			fire()
			world.paused, state.is_enabled = false, false
			fire()
			state.is_enabled = true
			watchers.stop_hardware_watchers()
			fire()
			helpers.assert_eq(world.events, {})
			helpers.assert_nil(state.passive_kind)
		end)
	end)
end)

helpers.describe("sleep and lock close the foreground interval", function()
	for _, case in ipairs({
		{ edge = "systemWillSleep", to = "SYSTEM_SLEEP", row = "sleep" },
		{ edge = "screensDidSleep", to = "SYSTEM_SLEEP", row = "sleep" },
		{ edge = "screensDidLock", to = "SYSTEM_LOCK", row = "lock" },
	}) do
		helpers.it("credits the front app up to " .. case.edge, function()
			with_watchers(function(watchers, world, state)
				watchers.init_hardware_watchers()
				state.active_app_name, state.active_app_start = "Editor", 4000
				state.current_battery_level = 33
				helpers.assert_eq(watchers.caffeinate_cb(EDGES[case.edge]), true)
				helpers.assert_eq(world.switches, { { "Editor", case.to, 6000 } })
				helpers.assert_nil(state.active_app_name)
				helpers.assert_eq(world.events[1][1], case.row)
				helpers.assert_eq(world.events[1][2], case.row == "sleep" and { battery_level = 33 } or nil)
				watchers.caffeinate_cb(EDGES[case.edge])
				helpers.assert_eq(#world.switches, 1, "the interval is closed once")
			end)
		end)
	end

	helpers.it("restarts the foreground clock at wake and at unlock", function()
		with_watchers(function(watchers, world, state)
			watchers.init_hardware_watchers()
			for _, case in ipairs({ { "systemDidWake", "wake" }, { "screensDidWake", "wake" },
				{ "screensDidUnlock", "unlock" } }) do
				world.events, state.active_app_start = {}, 1
				world.now = world.now + 500
				watchers.caffeinate_cb(EDGES[case[1]])
				helpers.assert_eq(state.active_app_start, world.now, case[1])
				helpers.assert_eq(world.events[1][1], case[2], case[1])
			end
			helpers.assert_eq(world.periods, {}, "no sleep was open")
		end)
	end)

	helpers.it("closes a sleep that ends at unlock as a sleep", function()
		with_watchers(function(watchers, world, state)
			watchers.init_hardware_watchers()
			watchers.caffeinate_cb(EDGES.systemWillSleep)
			world.now = world.now + 2000
			watchers.caffeinate_cb(EDGES.screensDidUnlock)
			helpers.assert_eq(world.periods, { { "sleep", 2000 } })
			helpers.assert_nil(state.passive_started_at)
			helpers.assert_nil(state.passive_kind)
		end)
	end)

	helpers.it("refuses a second state and every call before its own", function()
		with_watchers(function(watchers, world, state)
			helpers.assert_eq(watchers.init(state, function() return false end), false)
			helpers.assert_eq(watchers.init({}, function() return world.paused end), false)
		end)
	end)

	helpers.it("answers false before init and for missing dependencies", function()
		helpers.with_fresh_modules(OWNED, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local watchers = helpers.load_with_stubs("metrics.engine.system.watchers")
			helpers.assert_eq(watchers.init("state", function() return false end), false)
			helpers.assert_eq(watchers.init({}, "paused"), false)
			helpers.assert_eq(watchers.caffeinate_cb(1), false)
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
		end)
	end)
end)

helpers.describe("system-load sampling", function()
	helpers.it("samples once per interval with a single top pass", function()
		with_watchers(function(watchers, world)
			watchers.init_hardware_watchers()
			watchers.check_idle()
			helpers.assert_eq(#world.spawned, 1)
			helpers.assert_eq(world.spawned[1], { path = "/usr/bin/top", args = { "-l", "1", "-n", "0" } })
			world.now = world.now + 999
			watchers.check_idle()
			helpers.assert_eq(#world.spawned, 1)
			world.now = world.now + 1
			watchers.check_idle()
			helpers.assert_eq(#world.spawned, 2)
			world.paused, world.now = true, world.now + 5000
			watchers.check_idle()
			helpers.assert_eq(#world.spawned, 2, "a paused script samples nothing")
		end)
	end)
end)
