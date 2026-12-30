--- _shared/tests/lua/ai/policy/process_port_fixture.lua

--- ==============================================================================
--- MODULE: Process Port Fixture
--- DESCRIPTION:
--- The fake timers, children and worker both contracts of process_port.lua run on,
--- and the reading of a request as its caller sees it.
---
--- FEATURES & RATIONALE:
--- 1. The child is shaped like core/process/adapters/owned_process.lua: cancelling
---    only signals, and a timer is closed once its close callback ran.
--- 2. The shared worker is the real one; the hand-driven worker replaces it where
---    the real one hides an answer of the port.
--- ==============================================================================

local M = {}

local ProcessPort = require("ai.engine.policy.process_port")
local SharedWorker = require("core.lifecycle.engine.native_worker_owner")

-- Stands for a missing value in a table of cases
M.NONE = {}

-- A complete successful receipt, as the native owner gives it
M.SUCCESS = { ok = true, exit_code = 0, stdout = "out", stderr = "" }

--- An admission that always holds.
--- @return boolean admitted
function M.always() return true end

--- Answers a truthy value that is not true.
--- @return string answer
function M.say_yes() return "yes" end

--- Raises true, which misleads a caller reading only pcall's second value.
function M.raise_true() error(true, 0) end

--- Builds a table that can be called but is no function.
--- @param call function What the call runs.
--- @return table callable
function M.callable(call) return setmetatable({}, { __call = call }) end

--- Builds the fake child one native start returns.
--- @param call table The recorded native start.
--- @return table child
local function new_child(call)
	local child = { started = true }
	function child.is_settled() return call.settled end
	function child.is_running()
		call.running_checks = call.running_checks + 1
		return not call.settled and call.cancels == 0
	end
	function child.pid() return 4243 end
	function child.on_settled(_, listener)
		call.listeners[#call.listeners + 1] = listener
		return true
	end
	function child.cancel()
		call.cancels = call.cancels + 1
		return call.settled
	end
	return child
end

--- Builds the fake native timers and child starter, recording into a world.
--- @param world table The world.
--- @return table native
--- @return table process
local function new_ports(world)
	local native, process = {}, {}
	function native.new_timer()
		world.timers[#world.timers + 1] = {}
		return world.timers[#world.timers]
	end
	function native.timer_start(timer, delay, interval, tick)
		timer.delay, timer.interval, timer.tick = delay, interval, tick
		return world.refuse_timer and -1 or 0
	end
	function native.timer_stop() return 0 end
	function native.close(timer, closed) timer.closed = closed return 0 end
	function process.start(program, arguments, options, done)
		local call = { program = program, arguments = arguments, options = options, done = done,
			settled = false, cancels = 0, running_checks = 0, listeners = {} }
		call.child = new_child(call)
		world.calls[#world.calls + 1] = call
		if world.on_start then return world.on_start(call) end
		return call.child
	end
	return native, process
end

--- Builds a port over fake timers and children.
--- @param worker table|nil The worker API; the real shared one by default.
--- @param retry_ms number|nil The port's cadence.
--- @return table world
function M.new_world(worker, retry_ms)
	local world = { timers = {}, calls = {}, received = {}, events = {} }
	local native, process = new_ports(world)
	world.process, world.port = process, ProcessPort.new(worker or SharedWorker, process, native, retry_ms)
	function world.receive(result)
		world.received[#world.received + 1], world.events[#world.events + 1] = result, "result"
	end
	--- Makes the valid request with some parts changed; M.NONE removes one.
	function world.start(changes, service)
		local options = { owner = "owner", authorized = M.always, timeout_ms = not service and 1000 }
		local parts = { program = "tool", arguments = { "--flag" }, callback = world.receive, options = options }
		for key, value in pairs(changes or {}) do
			if value == M.NONE then value = nil end
			if parts[key] ~= nil then parts[key] = value else options[key] = value end
		end
		return world.port[service and "start_service" or "start"](parts.program, parts.arguments, parts.options,
			parts.callback)
	end
	--- Makes a child exit: its result first, then its settlement listeners.
	function world.exit(index, result)
		local call = world.calls[index]
		call.settled = true
		if result then call.done(result) end
		for _, listener in ipairs(call.listeners) do listener() end
	end
	--- Acknowledges every timer close requested so far.
	function world.close_timers()
		for _, timer in ipairs(world.timers) do
			local closed = timer.closed
			timer.closed = nil
			if closed then closed() end
		end
	end
	--- Exits a child, successfully unless told otherwise, and retires its timer.
	function world.finish(index, result)
		world.exit(index, result or M.SUCCESS)
		world.close_timers()
	end
	return world
end

--- Builds a worker API driven by hand, recording what the port gives it.
--- @param changes table|nil Methods of the constructed worker to replace; false removes one.
--- @return table manual
function M.new_manual_worker(changes)
	local manual = { stops = 0, statuses = {} }
	function manual.new(capture, ports)
		local built = {}
		function built.run()
			local request, admission = capture()
			manual.admission = admission
			manual.handle = ports.runner.spawn(request.executable, request.arguments, function(status)
				manual.statuses[#manual.statuses + 1] = status
			end, admission)
		end
		function built.stop() manual.stops = manual.stops + 1 end
		function built.when_settled(listener) manual.settle = listener return true end
		for name, value in pairs(changes or {}) do built[name] = value or nil end
		manual.complete = ports.complete
		return built
	end
	return manual
end

-- What expect() can read; a missing text reads "none"
local READERS = {
	settled = function(_, operation) return operation:is_settled() end,
	current = function(_, operation) return operation:is_current() end,
	running = function(_, operation) return operation:is_running() end,
	started = function(_, operation) return operation.started end,
	error = function(_, operation) return operation.result and operation.result.error or "none" end,
	debt = function(_, operation) return operation.cleanup_error or "none" end,
	received = function(world) return #world.received end,
	calls = function(world) return #world.calls end,
	timers = function(world) return #world.timers end,
	cancels = function(world) return world.calls[1].cancels end,
}

--- Compares what a caller sees of a request with what it was promised.
--- @param helpers table Driver assertions and case registration.
--- @param world table The world.
--- @param operation table The request.
--- @param promised table Expected values by reader name.
function M.expect(helpers, world, operation, promised)
	for name, value in pairs(promised) do helpers.assert_eq(READERS[name](world, operation), value, name) end
end

return M
