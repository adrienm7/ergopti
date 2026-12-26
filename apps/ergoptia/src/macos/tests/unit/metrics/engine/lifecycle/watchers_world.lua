--- tests/unit/metrics/engine/lifecycle/watchers_world.lua

--- ==============================================================================
--- MODULE: Sensor Layer World
--- DESCRIPTION:
--- A scripted Mac around the real watcher layer: audio devices, object watchers,
--- caffeinate edges, a manual timer scheduler and every row and log line the
--- layer writes. Each knob of the world stands for one native answer.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = { "core.process.adapters.task_lifecycle", "core.events.timer_scheduler",
	"core.logger.engine.logger", "core.timing.engine.timings", "core.network.adapters.info",
	"metrics.engine.journal.log_manager", "metrics.engine.system.watchers",
	"metrics.adapters.topology_watcher", "metrics.adapters.network_watcher",
	"metrics.engine.privacy.context", "metrics.engine.context_tracker",
	"shortcuts.adapters.physical_observation_clock", "shortcuts.adapters.physical_lifecycle_event",
	"metrics.engine.capture.physical_lifecycle_observation" }

M.EDGES = { systemWillSleep = 1, screensDidSleep = 2, systemDidWake = 3, screensDidWake = 4,
	screensDidLock = 5, screensDidUnlock = 6 }

--- Builds one output device whose notifications the test fires by hand.
--- @param world table The scripted world.
--- @param uid string Native identifier.
--- @return table device
function M.device(world, uid)
	local device = { running = false }
	function device:uid() return uid end
	function device:volume() return world.volume end
	function device:muted() return false end
	function device:watcherCallback(callback) self.callback = callback return self end
	function device:watcherStart() self.running = true return self end
	function device:watcherStop() self.running = false return self end
	function device:watcherIsRunning() return self.running end
	return device
end

local function native(world)
	local audio = {
		setCallback = function(callback) world.audio_callback = callback end,
		start = function() world.audio_running = true end,
		stop = function()
			if world.audio_stop_error then error(world.audio_stop_error, 0) end
			world.audio_running = false
		end,
		isRunning = function() return world.audio_running == true end,
	}
	local function factory(name)
		return { new = function()
			local watcher = {}
			function watcher:start() return world.refused_start ~= name and self or false end
			function watcher:stop() return self end
			return watcher
		end }
	end
	return {
		timer = { absoluteTime = function() return world.now * 1000000 end },
		mouse = { absolutePosition = function() return { x = world.mouse_x, y = 0 } end },
		caffeinate = { watcher = M.EDGES },
		wifi = { watcher = factory("wifi") },
		spaces = { watcher = factory("spaces") },
		battery = { watcher = factory("battery"), percentage = function() return 80 end,
			isCharging = function() return false end, powerSource = function() return "Battery Power" end },
		audiodevice = { watcher = audio, defaultOutputDevice = function() return world.output end },
	}
end

local function replace_ports(world)
	local noop = function() end
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "error" }) do
		logger[level] = function(_, message, ...)
			table.insert(world[level], string.format(message, ...))
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local timings = { system_load_poll_ms = 1000, micro_idle_timeout_ms = 30000, session_timeout_ms = 300000 }
	package.loaded["core.timing.engine.timings"] = { ms = function(_, key) return timings[key] or 60000 end }
	package.loaded["core.network.adapters.info"] = { getSsidHash = function() return "abc" end }
	package.loaded["core.events.timer_scheduler"] = {
		hotstring_time = function() return world.now / 1000 end,
		after = function(_, callback)
			local handle = { callback = callback, timer = {} }
			table.insert(world.timers, handle)
			return handle, true
		end,
		cancel = function() return world.cancel_refused ~= true end,
	}
	package.loaded["core.process.adapters.task_lifecycle"] = {
		native = function(_, _, callback)
			local task = {}
			world.tasks[task] = true
			world.complete = callback
			return task
		end,
		start = function() return true end,
	}
	package.loaded["metrics.engine.journal.log_manager"] = {
		log_system_event = function(kind, data) table.insert(world.events, { kind, data }) end,
		log_app_switch = noop,
		log_passive_period = noop,
		flush_buffer = noop,
		append_log = noop,
		day_rollover = function()
			world.rollovers = world.rollovers + 1
			return true
		end,
	}
	local idle = { start = noop, stop = noop, tick = noop, is_running = function() return true end }
	package.loaded["metrics.adapters.topology_watcher"] = idle
	package.loaded["metrics.adapters.network_watcher"] = idle
	package.loaded["metrics.engine.privacy.context"] = { allows_logging = function() return true end }
	package.loaded["shortcuts.adapters.physical_observation_clock"] = { now = function()
		world.clock = world.clock + 1
		return world.clock
	end }
end

--- Runs a scenario against a fresh watcher layer, initialized unless asked not to.
--- @param options table|nil { uninitialized = true } leaves M.init() to the scenario.
--- @param body function Receives the watchers, the world and the core state.
function M.run(options, body)
	helpers.with_fresh_modules(OWNED, function()
		local previous = _G.hs
		local world = { now = 1000000, clock = 0, mouse_x = 0, volume = 40, events = {}, debug = {},
			error = {}, timers = {}, rollovers = 0, tasks = setmetatable({}, { __mode = "k" }) }
		world.output = M.device(world, "out")
		_G.hs = native(world)
		replace_ports(world)
		local state = { is_enabled = true, buffer_events = {}, session_last_active = 0,
			mouse_distance_px = 0, is_secure_field = false, today_idx = { "kept" } }
		local watchers = require("metrics.engine.system.watchers")
		if not (options and options.uninitialized) then
			assert(watchers.init(state, function() return false end) == true)
		end
		local ok, err = xpcall(function() body(watchers, world, state) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

--- Tells whether one of the lines contains the fragment.
--- @param lines table Formatted log lines.
--- @param fragment string Plain text.
--- @return number|nil index Position of the first matching line.
function M.find(lines, fragment)
	for index, line in ipairs(lines) do
		if line:find(fragment, 1, true) then return index end
	end
end

return M
