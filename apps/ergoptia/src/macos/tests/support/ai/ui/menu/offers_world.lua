--- tests/support/ai/ui/menu/offers_world.lua

--- ==============================================================================
--- MODULE: AI Offer Dialogs World
--- DESCRIPTION:
--- The boundary the three offer modules of the AI menu talk to (the owned
--- remap runtime, the local AI runtimes, the unreachable backend), recorded:
--- 1. A logger that formats and keeps every record, so a wrong level or a
---    broken format string is visible.
--- 2. An i18n that keeps the key and its arguments visible: "key|arg1|arg2".
--- 3. Modal dialogs, notifications and the native timer, each scripted by the
---    test and recorded with every argument.
--- Every cached module and global it replaces is restored when the scenario
--- ends, even after a failure.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

--- The log file every failure dialog must name.
M.LOG_PATH = "/logs/today.log"

--- The boundary modules every offer shares.
local BOUNDARY = {
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.engine.dialog_util",
	"core.ui.engine.notifications", "core.events.timer_scheduler", "core.timing.engine.deferred_work",
}

--- Builds the recording logger.
--- @param world table Scenario world, its records in `logs`.
--- @return table logger
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			world.logs[#world.logs + 1] = { tag = tag, text = level .. ": " .. string.format(message, ...) }
		end
	end
	logger.today_log_path = function() return M.LOG_PATH end
	logger.callback = function(tag, label, fn, ...)
		world.callbacks[#world.callbacks + 1] = tag .. ": " .. label
		return xpcall(fn, debug.traceback, ...)
	end
	return logger
end

--- Runs a scenario over the recorded boundary.
--- @param extra_modules table Other module names the scenario replaces or reloads.
--- @param scenario function Receives the world.
function M.run(extra_modules, scenario)
	local names = {}
	for _, name in ipairs(BOUNDARY) do names[#names + 1] = name end
	for _, name in ipairs(extra_modules) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		local world = { logs = {}, callbacks = {}, alerts = {}, choices = {}, notices = {}, timers = {},
			timer_committed = true }
		package.loaded["core.logger.engine.logger"] = recording_logger(world)
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key end,
			format = function(key, ...)
				local parts = { key }
				for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
				return table.concat(parts, "|")
			end,
		}
		package.loaded["core.ui.engine.dialog_util"] = {
			block_alert = function(...)
				world.alerts[#world.alerts + 1] = { ... }
				return world.on_alert and world.on_alert(...)
			end,
			choose = function(...)
				world.choices[#world.choices + 1] = { ... }
				return world.on_choose and world.on_choose(...)
			end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body, kind, on_click)
				world.notices[#world.notices + 1] = { title = title, body = body, kind = kind, on_click = on_click }
				if world.on_notify then return world.on_notify() end
				return true
			end,
		}
		-- The real deferred_work runs over this native timer.
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, callback)
				if world.timer_committed ~= true then return nil, false, "timer refused" end
				world.timers[#world.timers + 1] = { delay = delay, callback = callback }
				return {}, true
			end,
		}

		--- The records of one module, oldest first, forgotten once read.
		--- @param tag string Logger tag.
		--- @return table texts
		function world.take_logs(tag)
			local texts, kept = {}, {}
			for _, entry in ipairs(world.logs) do
				if entry.tag == tag then texts[#texts + 1] = entry.text else kept[#kept + 1] = entry end
			end
			world.logs = kept
			return texts
		end

		--- Fires the oldest pending timer.
		--- @return number delay The delay it was armed with.
		function world.fire()
			local timer = assert(table.remove(world.timers, 1), "a timer must be pending")
			timer.callback()
			return timer.delay
		end
		scenario(world)
	end)
end

--- Runs a scenario with some environment variables replaced.
--- @param env table Name to value; false reads as unset. Read live, so a scenario may change it.
--- @param scenario function
function M.with_env(env, scenario)
	local original = os.getenv
	os.getenv = function(name)
		if env[name] == nil then return original(name) end
		return env[name] or nil
	end
	local ok, failure = xpcall(scenario, debug.traceback)
	os.getenv = original
	if not ok then error(failure, 0) end
end

--- Calls a function that must raise.
--- @param fn function
--- @return string message
function M.failure_of(fn)
	local ok, message = pcall(fn)
	helpers.assert_eq(ok, false, "the call must raise")
	return tostring(message)
end

return M
