--- tests/support/gestures/system_conflicts_fixture.lua

--- ==============================================================================
--- MODULE: System Gesture Conflicts Fixture
--- DESCRIPTION:
--- Loads the real conflict policy over controlled process, logger, translation,
--- timer and application-activation boundaries, and records what it does.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"gestures.engine.conflicts", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"gestures.ui.conflict_notice", "core.process.adapters.shell_runner",
	"core.events.timer_scheduler", "hotstrings.adapters.front_application",
}

--- The four preference domains, in the order the module reads them.
M.DOMAINS = {
	"com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad",
	"-globalDomain", "com.apple.dock",
}

--- A prepared process handle with the ShellRunner contract. Tests flip `settled`
--- and the answers of start, terminate and onSettled.
local function new_task(bin, args, callback)
	local task = { bin = bin, args = args, callback = callback, starts = 0, terminations = 0,
		queries = 0, observers = {}, settled = false, start_answer = true, observe_answer = true }
	task.handle = {
		start = function()
			task.starts = task.starts + 1
			if task.start_raises then error("start raised") end
			return task.start_answer
		end,
		isSettled = function()
			task.queries = task.queries + 1
			if task.query_raises then error("isSettled raised") end
			return task.settled
		end,
		terminate = function()
			task.terminations = task.terminations + 1
			if task.on_terminate then task.on_terminate() end
			return false
		end,
		onSettled = function(observer)
			task.observers[#task.observers + 1] = observer
			if task.observe_raises then error("onSettled raised") end
			return task.observe_answer
		end,
	}
	function task.finish(code, output, stderr)
		task.settled = true
		task.callback(code, output, stderr)
	end
	return task
end

--- @return table env Recording doubles and helpers; `env.subject` is the module.
local function new_env()
	local env = { tasks = {}, logs = {}, notices = {}, opened = {}, open_answer = true }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(module_name, fmt, ...)
			env.logs[#env.logs + 1] = { level = level, module = module_name, text = string.format(fmt, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
	package.loaded["gestures.ui.conflict_notice"] = {
		show = function(warning) env.notices[#env.notices + 1] = warning end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(bin, args, callback)
			local task = new_task(bin, args, callback)
			env.tasks[#env.tasks + 1] = task
			if env.on_spawn then return env.on_spawn(task, #env.tasks) end
			return task.handle
		end,
		open = function(url)
			env.opened[#env.opened + 1] = url
			return env.open_answer
		end,
	}

	--- Settles every not yet settled process with one output.
	function env.answer(output, stderr, code)
		for _, task in ipairs(env.tasks) do
			if not task.settled then task.finish(code or 0, output or "", stderr or "") end
		end
	end
	--- Reads once and settles the four processes, one output each when a list.
	function env.read(outputs)
		local first = #env.tasks
		local accepted = env.subject.refresh()
		for index = 1, #env.tasks - first do
			local output = type(outputs) == "table" and outputs[index] or outputs
			env.tasks[first + index].finish(0, output, "")
		end
		return accepted
	end
	--- @return table Texts logged at one level.
	function env.texts(level)
		local texts = {}
		for _, entry in ipairs(env.logs) do
			if entry.level == level and entry.module == "gestures.conflicts" then texts[#texts + 1] = entry.text end
		end
		return texts
	end
	return env
end

--- Runs `body(env)` over a fresh module; every owned module is restored after.
--- @param body function
function M.with(body)
	helpers.with_fresh_modules(OWNED, function()
		local env = new_env()
		env.subject = require("gestures.engine.conflicts")
		body(env)
	end)
end

--- A recording timer scheduler: `every` answers what the test sets.
--- @return table timers
function M.scheduler()
	local timers = { armed = {}, cancelled = {}, cancel_answer = true }
	timers.every = function(interval, tick)
		local handle = { timer = true, interval = interval, tick = tick }
		timers.armed[#timers.armed + 1] = handle
		return handle, true
	end
	timers.cancel = function(handle)
		timers.cancelled[#timers.cancelled + 1] = handle
		if timers.cancel_raises then error("cancel raised") end
		return timers.cancel_answer
	end
	return timers
end

--- A recording application-activation port.
--- @return table front
function M.front()
	local front = { stops = 0 }
	front.watch = function(on_activated)
		front.activate = on_activated
		return { stop = function()
			front.stops = front.stops + 1
			if front.stop_raises then error("stop raised") end
		end }
	end
	return front
end

return M
