--- tests/support/ai/native_probe_fixture.lua

--- ==============================================================================
--- MODULE: Retained Python Header Probe Fixture
--- DESCRIPTION:
--- Runs the header probe over controlled task, timer, clock and file ports:
--- one world scripts refused native answers, the other hooks inside native calls.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAMESPACE = "/home/me/python/cpython/"
local CANDIDATE = NAMESPACE .. "bin/python3.12"
local ARM_HEADER = "cf fa ed fe 0c 00 00 01 00 00 00 00 02 00 00 00"
M.NAMESPACE, M.CANDIDATE, M.ARM_HEADER = NAMESPACE, CANDIDATE, ARM_HEADER

local SCRIPTED_SCOPE = { "ai.adapters.native_python_probe", "ai.adapters.python_interpreter", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "core.process.adapters.task_lifecycle", "core.events.timer_scheduler",
	"core.logger.engine.logger" }

local HOOKED_SCOPE = { "ai.adapters.native_python_probe", "ai.adapters.python_interpreter", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "core.process.adapters.task_lifecycle", "core.events.timer_scheduler",
	"ai.engine.bootstrap.retry_generated", "core.logger.engine.logger" }

--- The scripted attributes, clock and native answers.
local function new_scripted_world()
	local world = { clock = 100, spawns = {}, started = {}, terminated = {}, timers = {}, errors = 0,
		attributes = { mode = "file", permissions = "rwxr-xr-x", dev = 1, ino = 2, size = 100,
			modification = 3, change = 4 }, status = "ok", absolute = CANDIDATE,
		start_result = true, terminate_result = true, committed = true, cancel_result = true,
		handle_observed = true, timer_observed = true }
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	return world
end

--- Installs the file and task construction ports.
local function install_scripted_files(world)
	package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function(path)
		if world.classify_raise then error("refused") end
		world.classified = path
		local copy = {}
		for key, value in pairs(world.attributes) do copy[key] = value end
		return copy, world.status
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(path, args, done, chunk, env, private)
		if world.spawn_raise then error("refused") end
		if world.spawn_result then return world.spawn_result end
		local handle = { path = path, args = args, done = done, private = private, settled = false,
			observers = {} }
		handle.isSettled = function()
			if world.settled_raise then error("refused") end
			return handle.settled
		end
		handle.onSettled = function(observer)
			if world.handle_register_raise then error("refused") end
			handle.observers[#handle.observers + 1] = observer
			return world.handle_observed
		end
		world.spawns[#world.spawns + 1] = handle
		return handle
	end }
end

--- Installs the task start and termination ports.
local function install_scripted_lifecycle(world)
	package.loaded["core.process.adapters.task_lifecycle"] = {
		start = function(handle, label)
			world.started[#world.started + 1] = { handle, label }
			if world.start_hook then world.start_hook(handle) end
			if world.start_raise then error("refused") end
			return world.start_result
		end,
		terminate = function(handle, label)
			world.terminated[#world.terminated + 1] = { handle, label }
			if world.terminate_raise then error("refused") end
			return world.terminate_result
		end,
	}
end

--- Installs the clock and the deadline timer.
local function install_scripted_timers(world)
	package.loaded["core.events.timer_scheduler"] = {
		now_ns = function()
			if world.clock_raise then error("refused") end
			return world.clock and world.clock * 1e9
		end,
		after = function(delay, fn)
			if world.after_raise then error("refused") end
			if world.after_result ~= nil then return world.after_result, world.committed end
			local timer = { delay = delay, fn = fn, cancels = 0 }
			world.timers[#world.timers + 1] = timer
			return timer, world.committed
		end,
		onSettled = function(timer, observer)
			timer.observer = observer
			return world.timer_observed
		end,
		cancel = function(timer)
			timer.cancels = timer.cancels + 1
			if world.cancel_raise then error("refused") end
			return world.cancel_result
		end,
	}
end

--- Loads the probe over the installed ports.
local function load_scripted_probe(world)
	package.loaded["ai.adapters.native_python_probe"] = nil
	helpers.load_with_stubs("ai.adapters.native_python_probe")
	hs.fs.pathToAbsolute = function()
		if world.absolute_raise then error("refused") end
		return world.absolute
	end
	return require("ai.adapters.native_python_probe")
end

--- Runs body over a probe whose every native port is scripted by `world`.
function M.with_scripted_probe(body)
	helpers.with_stub_scope(SCRIPTED_SCOPE, function()
		local world = new_scripted_world()
		install_scripted_files(world)
		install_scripted_lifecycle(world)
		install_scripted_timers(world)
		body(load_scripted_probe(world), world)
	end)
end

--- The counters and the hooks that fire inside native calls.
local function new_hooked_world(options)
	local world = { clock = 100, spawns = {}, started = 0, terminated = 0, timers = {}, resolved = {},
		resolutions = 0, errors = 0 }
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	if options and options.budget then
		package.loaded["ai.engine.bootstrap.retry_generated"] = { admission_seconds = options.budget }
	end
	return world
end

--- Installs the file and task construction ports.
local function install_hooked_files(world)
	package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function()
		if world.vanished then return nil, "absent" end
		return { mode = "file", permissions = "rwxr-xr-x", dev = 1, ino = world.ino or 2,
			size = world.size or 100, modification = 3, change = 4 }, "ok"
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, done)
		local handle = { done = done, settled = world.born_settled == true }
		handle.isSettled = function() return handle.settled end
		handle.onSettled = function(observer)
			handle.observer = observer
			if world.observe_at_once then observer() end
			return true
		end
		world.spawns[#world.spawns + 1] = handle
		if world.spawn_hook then world.spawn_hook() end
		return handle
	end }
end

--- Installs the task start and termination ports.
local function install_hooked_lifecycle(world)
	package.loaded["core.process.adapters.task_lifecycle"] = {
		start = function()
			world.started = world.started + 1
			if world.start_hook then world.start_hook() end
			return true
		end,
		terminate = function()
			world.terminated = world.terminated + 1
			return true
		end,
	}
end

--- Installs the clock and the deadline timer.
local function install_hooked_timers(world)
	package.loaded["core.events.timer_scheduler"] = {
		now_ns = function()
			if world.first_reading then
				local reading = world.first_reading
				world.first_reading = nil
				return reading
			end
			return world.clock and world.clock * 1e9
		end,
		after = function(delay, fn)
			local timer = { delay = delay, fn = fn, cancels = 0 }
			world.timers[#world.timers + 1] = timer
			if world.after_hook then world.after_hook() end
			if world.after_result then return world.after_result, true end
			return timer, true
		end,
		onSettled = function(timer, observer)
			timer.observer = observer
			return true
		end,
		cancel = function(timer)
			if world.cancel_refused then return false end
			timer.cancels = timer.cancels + 1
			if world.cancel_notifies and timer.cancels < 3 then timer.observer() end
			return true
		end,
	}
end

--- Loads the probe over the installed ports.
local function load_hooked_probe(world)
	package.loaded["ai.adapters.native_python_probe"] = nil
	helpers.load_with_stubs("ai.adapters.native_python_probe")
	hs.fs.pathToAbsolute = function(path)
		world.resolutions = world.resolutions + 1
		if world.resolve_hook then world.resolve_hook() end
		return world.resolved[path] or path
	end
	return require("ai.adapters.native_python_probe")
end

--- Runs body over a probe whose native ports run the hooks set on `world`.
--- `options.budget` replaces the generated admission budget.
function M.with_hooked_probe(body, options)
	helpers.with_stub_scope(HOOKED_SCOPE, function()
		local world = new_hooked_world(options)
		install_hooked_files(world)
		install_hooked_lifecycle(world)
		install_hooked_timers(world)
		body(load_hooked_probe(world), world)
	end)
end

return M
