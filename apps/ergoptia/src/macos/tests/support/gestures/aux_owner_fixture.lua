--- tests/support/gestures/aux_owner_fixture.lua

--- ==============================================================================
--- MODULE: Auxiliary Owner Fixture
--- DESCRIPTION:
--- Loads the real gestures/engine/actions_aux_owner.lua over a timer scheduler
--- and a process runner a test drives by hand. Both follow the contracts of the
--- real adapters (a stopped timer drops its native capability, then tells its
--- observers; a process tells its observers once it is gone) and each can be
--- told to refuse or raise at any of their boundaries.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.DEADLINE_SEC = 10
M.RETRY_SEC = 0.5
M.LOG_TAG = "gestures.actions.aux_owner"

local OWNED = {
	"gestures.engine.actions_aux_owner", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner", "core.timing.engine.timings",
	"core.logger.engine.logger", "shortcuts.adapters.apple_shortcuts_native",
}

--- Answers one boundary the way its mode asks: "raise" throws, any other value
--- is returned as is, and nil lets the double behave.
--- @param mode any
--- @return boolean overridden
--- @return any answer
local function hostile(mode)
	if mode == nil then return false end
	if mode == "raise" then error("the double raised") end
	return true, mode
end

--- @param world table
--- @return table A scheduler with the after/cancel/onSettled contract.
local function scheduler(world)
	local S = {}
	function S.after(delay, callback)
		local options = table.remove(world.timer_options, 1) or {}
		if options.raise then error("the timer raised") end
		if options.answer ~= nil then return options.answer, options.committed ~= false end
		local timer = { delay = delay, callback = callback, observers = {}, cancels = 0, timer = {},
			cancel_mode = options.cancel_mode, observe_mode = options.observe_mode }
		world.timers[#world.timers + 1] = timer
		if options.during then options.during(timer) end
		if options.no_native then timer.timer = nil end
		return timer, options.committed ~= false
	end
	function S.cancel(timer)
		if timer.timer == nil then return true end
		timer.cancels = timer.cancels + 1
		if timer.on_cancel then timer.on_cancel() end
		local overridden, answer = hostile(timer.cancel_mode)
		if overridden then return answer end
		world.stop(timer)
		return true
	end
	function S.onSettled(timer, observer)
		local overridden, answer = hostile(timer.observe_mode)
		if overridden then return answer end
		if timer.timer == nil then observer() else timer.observers[#timer.observers + 1] = observer end
		return true
	end
	return S
end

--- Builds one process the test ends by hand.
--- @param world table
--- @param terminal function Receives the process's result.
--- @param options table
--- @return table process
local function new_process(world, terminal, options)
	local process = { terminal = terminal, observers = {}, terminations = 0, settled = options.settled == true,
		terminate_mode = options.terminate_mode, settles_on = options.settles_on }
	function process.isSettled()
		if process.on_probe then process.on_probe() end
		if process.probe_mode == "raise" then error("the probe raised") end
		return process.settled
	end
	function process.onSettled(observer)
		local overridden, answer = hostile(options.observe_mode)
		if overridden then return answer end
		if process.settled then observer() else process.observers[#process.observers + 1] = observer end
		return true
	end
	function process.terminate()
		process.terminations = process.terminations + 1
		if process.on_terminate then process.on_terminate() end
		if process.settles_on == process.terminations then process.vanish() return true, "settled" end
		local overridden, answer = hostile(process.terminate_mode)
		if overridden then return answer, "refused" end
		return true, "pending"
	end
	function process.hasCleanupDebt()
		if process.on_debt_probe then return process.on_debt_probe() end
		return false
	end
	--- The process is gone; its result, if any, comes later.
	function process.vanish()
		process.settled = true
		local observers = process.observers
		process.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	--- The process ends normally: its result, then its settlement.
	function process.finish(...)
		process.settled = true
		terminal(...)
		process.vanish()
	end
	for _, name in ipairs(options.without or {}) do process[name] = nil end
	world.processes[#world.processes + 1] = process
	return process
end

--- @param world table
--- @return table A process runner recording what it is asked to start.
local function runner(world)
	--- @return boolean|nil started
	--- @return table|nil process
	local function launch(call, terminal)
		world.calls[#world.calls + 1] = call
		local options = table.remove(world.process_options, 1) or {}
		if options.raise then error("the runner raised") end
		if options.answer ~= nil then return true, options.answer end
		local process = new_process(world, terminal, options)
		process.call = call
		if options.during then options.during(process) end
		if options.started ~= nil then return options.started, process end
		return true, process
	end
	--- @return table process with the start method of the private runners.
	local function deferred(call, terminal)
		local options = world.process_options[1] or {}
		local started, process = launch(call, terminal)
		if type(process) ~= "table" then return process end
		process.start = function()
			if options.start_raises then error("the start raised") end
			return started
		end
		return process
	end
	return {
		open = function(target, terminal) return launch({ kind = "open", target = target }, terminal) end,
		applescript = function(script, terminal)
			return launch({ kind = "applescript", script = script }, terminal)
		end,
		run = function(executable, args, terminal)
			return launch({ kind = "run", executable = executable, args = args }, terminal)
		end,
		spawn = function(executable, args, terminal, chunk, environment, private)
			return deferred({ kind = "spawn", executable = executable, args = args, chunk = chunk,
				environment = environment, private = private }, terminal)
		end,
		spawn_private = function(executable, args, terminal, admitted, source)
			return deferred({ kind = "spawn_private", executable = executable, args = args,
				admitted = admitted, source = source }, terminal)
		end,
		private_program_available = function() return true end,
	}, deferred
end

--- @return table world
local function new_world()
	local world = { timers = {}, timer_options = {}, processes = {}, process_options = {}, calls = {}, errors = {} }

	function world.queue_timer(options) world.timer_options[#world.timer_options + 1] = options end
	function world.queue_process(options) world.process_options[#world.process_options + 1] = options end

	--- The native timer is gone: its observers hear it once.
	function world.stop(timer)
		timer.timer = nil
		local observers = timer.observers
		timer.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end

	--- The clock reaches a timer: the scheduler stops it, then runs its callback.
	--- A timer whose stop was refused is only asked to stop again.
	function world.fire(timer)
		if timer.timer == nil then return end
		local first = timer.fired ~= true
		timer.fired = true
		world.scheduler.cancel(timer)
		if first then timer.callback() end
	end

	--- @return boolean Whether one error names every given text.
	function world.reported(...)
		for _, line in ipairs(world.errors) do
			local all = true
			for _, text in ipairs({ ... }) do all = all and line:find(text, 1, true) ~= nil end
			if all then return true end
		end
		return false
	end
	return world
end

--- Runs body against a fresh owner.
--- @param body function fn(world); world.owner is the module under test.
function M.with_owner(body)
	helpers.with_fresh_modules(OWNED, function()
		local world = new_world()
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, format, ...)
			world.errors[#world.errors + 1] = tag .. ": " .. string.format(format, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = { sec = function(section, name)
			local value = ({ aux_shell_timeout_ms = M.DEADLINE_SEC, aux_shell_cleanup_retry_ms = M.RETRY_SEC })[name]
			assert(section == "gestures" and value, "unknown timing " .. tostring(section) .. "." .. tostring(name))
			return value
		end }
		world.scheduler = scheduler(world)
		package.loaded["core.events.timer_scheduler"] = world.scheduler
		local deferred
		world.runner, deferred = runner(world)
		package.loaded["core.process.adapters.shell_runner"] = world.runner
		package.loaded["shortcuts.adapters.apple_shortcuts_native"] = {
			revalidate_program = function(executable, args, terminal, admitted)
				return deferred({ kind = "revalidate", executable = executable, args = args,
					admitted = admitted }, terminal)
			end,
		}
		world.owner = require("gestures.engine.actions_aux_owner")
		body(world)
	end)
end

--- Declares one test over a fresh owner.
--- @param name string
--- @param body function fn(world)
function M.it(name, body)
	helpers.it(name, function() M.with_owner(body) end)
end

return M
