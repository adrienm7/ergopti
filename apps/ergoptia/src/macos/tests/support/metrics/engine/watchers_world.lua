--- tests/support/metrics/engine/watchers_world.lua

--- The real hardware watchers over scripted native ports: each test decides
--- which native call refuses, and reads what was logged and recorded.
local M = {}
local helpers = require("tests.helpers")

local NAMES = {
	"core.logger.engine.logger", "core.timing.engine.timings", "core.network.adapters.info",
	"core.events.timer_scheduler", "core.process.adapters.task_lifecycle", "metrics.engine.journal.log_manager",
	"metrics.adapters.topology_watcher", "metrics.adapters.network_watcher", "metrics.engine.privacy.context",
	"metrics.engine.context_tracker", "metrics.engine.system.watchers",
	"shortcuts.adapters.physical_observation_clock",
}

local EDGES = { systemWillSleep = 1, screensDidSleep = 2, systemDidWake = 3, screensDidWake = 4,
	screensDidLock = 5, screensDidUnlock = 6 }
M.EDGES = EDGES

local function hook(w, name, ...)
	if w.hooks[name] then return w.hooks[name](...) end
end

local function object_watcher(w, name, callback)
	local watcher = { callback = callback }
	function watcher:start()
		if w.refuse[name .. "_start"] then return false end
		return self
	end
	function watcher:stop()
		if w.refuse[name .. "_stop"] then return false end
		return self
	end
	w.watchers[name] = watcher
	return watcher
end

local function output_device(w, uid)
	local device = { installs = 0, running = false }
	function device:uid() return uid end
	function device:volume() return 40 end
	function device:muted() return false end
	function device:watcherCallback(callback)
		if callback then self.callback, self.installs = callback, self.installs + 1 end
		return self
	end
	function device:watcherStart()
		self.running = true
		hook(w, "device_start")
		return self
	end
	function device:watcherStop()
		if w.refuse.device_stop then return false end
		self.running = false
		return self
	end
	function device:watcherIsRunning() return self.running end
	return device
end

local function audio_watcher(w)
	local running = false
	return {
		setCallback = function(callback) w.audio_callback = callback end,
		start = function() running = not w.refuse.audio_start end,
		stop = function() running = false end,
		isRunning = function() return running end,
	}
end

local function native(w)
	local function factory(name)
		return { new = function(callback) return object_watcher(w, name, callback) end }
	end
	return {
		timer = { absoluteTime = function() return w.now * 1000000 end },
		mouse = { absolutePosition = function() return { x = 0, y = 0 } end },
		caffeinate = { watcher = EDGES },
		wifi = { watcher = factory("wifi") },
		spaces = { watcher = factory("spaces") },
		battery = { watcher = factory("battery"), percentage = function() hook(w, "battery"); return 81 end,
			isCharging = function() return false end, powerSource = function() return "AC Power" end },
		audiodevice = { watcher = audio_watcher(w), defaultOutputDevice = function() return w.device end },
	}
end

local function install(w)
	local loaded = package.loaded
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(_, message, ...)
			w.lines[#w.lines + 1] = level .. ": " .. string.format(tostring(message), ...)
		end
	end
	loaded["core.logger.engine.logger"] = logger
	loaded["core.timing.engine.timings"] = { ms = function() return 60000 end }
	loaded["core.network.adapters.info"] = { getSsidHash = function() return "hash" end }
	loaded["core.events.timer_scheduler"] = {
		hotstring_time = function() return w.now / 1000 end,
		after = function(_, callback)
			if w.refuse.timer then return nil, false end
			local handle = { callback = callback, timer = {} }
			w.timers[#w.timers + 1] = handle
			return handle, true
		end,
		cancel = function(handle) handle.timer = nil; return true end,
	}
	loaded["core.process.adapters.task_lifecycle"] = {
		native = function() return w.load_task end,
		start = function(task) w.started_tasks[#w.started_tasks + 1] = task; return true end,
	}
	loaded["metrics.engine.journal.log_manager"] = {
		ROLLOVER_WAITS_FOR_RECOVERY = "recovery",
		log_system_event = function(kind) w.events[#w.events + 1] = kind end,
		flush_buffer = function() return true end,
		append_log = function() return true end,
		day_rollover = function() return w.rollover == nil, w.rollover end,
		log_app_switch = function() end,
		log_passive_period = function() end,
	}
	loaded["metrics.adapters.topology_watcher"] = { start = function() end, stop = function() end,
		is_running = function() return true end, tick = function() hook(w, "topology_tick") end }
	loaded["metrics.adapters.network_watcher"] = { start = function() end, stop = function() end,
		is_running = function() return true end, tick = function() end }
	loaded["metrics.engine.privacy.context"] = { allows_logging = function() return true end }
	loaded["metrics.engine.context_tracker"] = {
		capture_frontmost_app = function() w.captures = w.captures + 1; return true end,
		split_active_app_at_midnight = function() end }
	local ticks = 0
	loaded["shortcuts.adapters.physical_observation_clock"] = { now = function() ticks = ticks + 1; return ticks end }
end

--- Builds one initialized watcher module over a fresh world.
--- @param body function Receives the module, the world and the core state.
function M.run(body)
	helpers.with_fresh_modules(NAMES, function()
		local previous = _G.hs
		local w = { now = 10000, refuse = {}, hooks = {}, watchers = {}, events = {}, lines = {}, timers = {},
			captures = 0, started_tasks = {} }
		w.device = output_device(w, "output-1")
		function w.new_device(uid) w.device = output_device(w, uid); return w.device end
		function w.logged(fragment)
			return table.concat(w.lines, "\n"):find(fragment, 1, true) ~= nil
		end
		_G.hs = native(w)
		install(w)
		local state = { is_enabled = true, buffer_events = {}, session_last_active = 0, mouse_distance_px = 0 }
		local watchers = require("metrics.engine.system.watchers")
		assert(watchers.init(state, function()
			hook(w, "paused")
			return w.paused == true
		end) == true)
		local ok, failure = xpcall(function() body(watchers, w, state) end, debug.traceback)
		_G.hs = previous
		if not ok then error(failure, 0) end
	end)
end

--- Binds a lifecycle observer and returns the point it observed at binding.
function M.snapshot(watchers)
	local records = {}
	local token, reason = watchers.bind_physical_lifecycle_observer({}, 8, function(record)
		records[#records + 1] = record
		return true
	end, nil, true)
	assert(token, reason)
	return records[2]
end

return M
