--- tests/unit/ai/engine/api/token_crypto/world.lua

--- ==============================================================================
--- MODULE: API Token Crypto World
--- DESCRIPTION:
--- Runs the real ai/engine/api/token_crypto.lua over scripted ports: the signed
--- launcher resolver, the process runner, the one-shot scheduler and the logger.
---
--- FEATURES & RATIONALE:
--- 1. Each port records what it received; the test answers it in the order it
---    chooses, so a late, synchronous or refused answer is scripted.
--- 2. A hook in the options replaces one port answer, with the arity of the real
---    port, and never decides anything for the module under test.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")

M.LAUNCHER = "/Applications/Ergoptia.app/Contents/MacOS/Ergoptia"
M.DEADLINE_SEC = 7.5

local OWNED = {
	"ai.engine.api.token_crypto", "core.process.adapters.shell_runner", "core.events.timer_scheduler",
	"core.timing.engine.timings", "core.logger.engine.logger", "keyboard.adapters.karabiner.lease_helper",
}





-- ========================
-- ========================
-- ======= 1/ Ports =======
-- ========================
-- ========================

--- One prepared process (core/process/adapters/shell_runner.lua handle surface).
--- @param world table
--- @param executable string
--- @param args table
--- @param on_done function
--- @param extra table Further spawn arguments, packed.
--- @return table task
local function new_task(world, executable, args, on_done, extra)
	local task = { executable = executable, args = args, done = on_done, extra = extra, inputs = {} }
	function task.set_input(value)
		world.steps[#world.steps + 1] = "input"
		task.inputs[#task.inputs + 1] = value
		if world.on_input then return world.on_input(task) end
		return true
	end
	function task.start()
		world.steps[#world.steps + 1] = "start"
		if world.on_start then return world.on_start(task) end
		return true
	end
	function task.terminate()
		world.steps[#world.steps + 1] = "terminate"
		if world.on_terminate then return world.on_terminate(task) end
		return true, "pending"
	end
	return task
end

--- The scripted scheduler (core/events/timer_scheduler.lua surface).
--- @param world table
--- @return table scheduler
local function new_scheduler(world)
	local scheduler = {}
	function scheduler.after(delay, callback)
		world.steps[#world.steps + 1] = "arm"
		local handle = { timer = {}, delay = delay, fire = callback, observers = {}, cancels = 0 }
		world.timers[#world.timers + 1] = handle
		if world.on_after then return world.on_after(handle) end
		return handle, true
	end
	function scheduler.cancel(handle)
		world.steps[#world.steps + 1] = "disarm"
		handle.cancels = handle.cancels + 1
		if world.on_cancel then return world.on_cancel(handle) end
		handle.timer = nil
		return true
	end
	function scheduler.onSettled(handle, observer)
		world.steps[#world.steps + 1] = "observe"
		if world.on_observe then return world.on_observe(handle, observer) end
		handle.observers[#handle.observers + 1] = observer
		return true
	end
	return scheduler
end

--- A logger that formats each line for real and keeps it.
--- @param world table
--- @return table logger
local function new_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module, format, ...)
			helpers.assert_eq(module, "llm.api_token_crypto", "a log line names its module")
			world.logs[#world.logs + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	return logger
end





-- ========================
-- ========================
-- ======= 2/ World =======
-- ========================
-- ========================

--- Runs one scenario over a fresh module.
--- @param hooks table|nil Port answers, set before the module loads.
--- @param body function Receives the world; world.crypto is the real module.
function M.run(hooks, body)
	helpers.with_fresh_modules(OWNED, function()
		local world = { steps = {}, tasks = {}, timers = {}, logs = {}, calls = {}, resolutions = 0 }
		for key, value in pairs(hooks or {}) do world[key] = value end

		--- The caller's callback: keeps each packed delivery.
		function world.receive(...) world.calls[#world.calls + 1] = table.pack(...) end
		--- Settles a timer as its native stop does, then reports it.
		function world.settle_timer(handle)
			handle.timer = nil
			local observers = handle.observers
			handle.observers = {}
			for _, observer in ipairs(observers) do observer() end
		end
		--- Requires the port calls since the last check, in order.
		function world.expect_steps(expected)
			local seen = table.concat(world.steps, " ")
			world.steps = {}
			helpers.assert_eq(seen, expected, "ordered port calls")
		end
		--- Requires exactly one delivery with these values, nils and arity included.
		function world.expect_delivery(...)
			local want = table.pack(...)
			helpers.assert_eq(#world.calls, 1, "one delivery")
			local got = world.calls[1]
			helpers.assert_eq(got.n, want.n, "delivery arity")
			for index = 1, want.n do
				helpers.assert_eq(got[index], want[index], "delivered value " .. index)
			end
		end
		--- Requires the exact log lines since the last check, by level and fragment.
		function world.expect_logs(expected)
			local seen = world.logs
			world.logs = {}
			local listing = table.concat(seen, "\n")
			helpers.assert_eq(#seen, #expected, "log lines:\n" .. listing)
			for index, want in ipairs(expected) do
				local level, fragment = want:match("^(%a+: )(.*)$")
				helpers.assert_eq(seen[index]:sub(1, #level), level, listing)
				helpers.assert_true(seen[index]:find(fragment, 1, true) ~= nil,
					"line " .. index .. " must say « " .. fragment .. " »:\n" .. listing)
			end
		end

		local loaded = package.loaded
		loaded["core.logger.engine.logger"] = new_logger(world)
		loaded["core.timing.engine.timings"] = { sec = function(section, key)
			return section == "llm" and key == "keychain_operation_timeout_ms" and M.DEADLINE_SEC or nil
		end }
		loaded["core.events.timer_scheduler"] = new_scheduler(world)
		loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function()
			world.resolutions = world.resolutions + 1
			if world.on_resolve then return world.on_resolve() end
			return M.LAUNCHER
		end }
		loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, args, on_done, ...)
			world.steps[#world.steps + 1] = "spawn"
			local task = new_task(world, executable, args, on_done, table.pack(...))
			world.tasks[#world.tasks + 1] = task
			if world.on_spawn then return world.on_spawn(task) end
			return task
		end }
		world.crypto = require("ai.engine.api.token_crypto")
		body(world)
	end)
end

return M
