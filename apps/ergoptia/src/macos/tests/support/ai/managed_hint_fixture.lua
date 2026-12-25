--- tests/support/ai/managed_hint_fixture.lua

--- ==============================================================================
--- MODULE: Optional Runtime Metadata Fixture
--- DESCRIPTION:
--- Runs the metadata hint over controlled clock, timer, task, preflight and
--- file ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local DIR, DRIVER = "/opt/managed", "/app/driver"
M.DIR, M.DRIVER = DIR, DRIVER

local SCOPE = { "ai.adapters.managed_ollama_hint", "core.fs.adapters.file_system",
	"ai.engine.bootstrap.managed_native_python", "core.events.timer_scheduler", "core.process.adapters.shell_runner",
	"core.process.adapters.task_lifecycle", "core.logger.engine.logger" }

function M.answer(changes)
	local value = { version = 1, candidate = DIR .. "/ollama", budgets = { admission = 5, idle = 6, retirement = 7 } }
	for key, change in pairs(changes or {}) do
		if change == "nil" then value[key] = nil else value[key] = change end
	end
	return Json.encode(value)
end

--- The scripted clock, tasks, preflight and file answers.
local function new_world()
	local world = { clock = 1000, spawns = {}, timers = {}, started = {}, terminated = {}, warnings = {},
		resolves = {}, cancels = 0, files = {}, directory = "directory", start_result = true, terminate_result = true,
		committed = true, cancel_result = true, observed = true, python = "/native/python3", cancel_preflight = true,
		preflight_registered = true, attributes = { mode = "file", size = 1, modification = 2, change = 3, ino = 4,
			dev = 5, permissions = "rw-------" } }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, format, ...) world.warnings[#world.warnings + 1] = string.format(format, ...) end
	package.loaded["core.logger.engine.logger"] = logger
	return world
end

--- Installs the attribute reader and the interpreter preflight.
local function install_inputs(world)
	package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function(path)
		world.files[#world.files + 1] = path
		if world.file_raise then error("refused") end
		local attributes = {}
		for key, value in pairs(world.attributes) do attributes[key] = value end
		if world.missing == path then return nil, "absent" end
		return attributes, world.file_status or "ok"
	end }
	package.loaded["ai.engine.bootstrap.managed_native_python"] = {
		resolve = function(budget)
			world.resolves[#world.resolves + 1] = budget
			if world.resolve_hook then return world.resolve_hook() end
			return world.python, world.python_state
		end,
		onSettled = function(callback)
			world.preflight_callback = callback
			world.preflight_registrations = (world.preflight_registrations or 0) + 1
			if world.preflight_now then callback() end
			return world.preflight_registered
		end,
		cancel = function() world.cancels = world.cancels + 1; return world.cancel_preflight end,
	}
end

--- Installs the clock and the deadline timer.
local function install_timers(world)
	package.loaded["core.events.timer_scheduler"] = {
		awake_time = function()
			local value = world.clock
			if world.clock_sequence then value = table.remove(world.clock_sequence, 1) or world.clock end
			if value == "raise" then error("refused") end
			return value
		end,
		after = function(delay, fn)
			if world.after_raise then error("refused") end
			local timer = { delay = delay, fn = fn, cancels = 0 }
			world.timers[#world.timers + 1] = timer
			if world.fire_at_once then fn() end
			return timer, world.committed
		end,
		cancel = function(timer)
			timer.cancels = timer.cancels + 1
			if world.cancel_raise then error("refused") end
			return world.cancel_result
		end,
	}
end

--- Installs task construction, start and termination.
local function install_tasks(world)
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(python, args, done, chunk, env, private)
		if world.spawn_raise then error("refused") end
		if world.spawn_result then return world.spawn_result end
		local handle = { python = python, args = args, done = done, private = private, settled = false }
		handle.isSettled = function()
			if world.settled_raise then error("refused") end
			return handle.settled
		end
		handle.onSettled = function(observer)
			if world.register_raise then error("refused") end
			handle.observer = observer
			return world.observed
		end
		world.spawns[#world.spawns + 1] = handle
		if world.spawn_hook then world.spawn_hook(handle) end
		return handle
	end }
	package.loaded["core.process.adapters.task_lifecycle"] = {
		start = function(handle, label)
			world.started[#world.started + 1] = { handle, label }
			if world.start_hook then world.start_hook(handle) end
			return world.start_result
		end,
		terminate = function(handle, label)
			world.terminated[#world.terminated + 1] = { handle, label }
			return world.terminate_result
		end,
	}
end

--- Loads the hint and models the native directory and processor answers.
local function load_hint(world)
	package.loaded["ai.adapters.managed_ollama_hint"] = nil
	helpers.load_with_stubs("ai.adapters.managed_ollama_hint")
	hs.fs.symlinkAttributes = function(path)
		if world.directory == "raise" then error("refused") end
		if world.directory == "none" then return nil end
		world.queried = path
		return { mode = world.directory }
	end
	hs.processInfo = { arch = "arm64" }
	return require("ai.adapters.managed_ollama_hint")
end

--- Runs body over a hint whose every native port is scripted by `world`.
function M.with_hint(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = new_world()
		install_inputs(world)
		install_timers(world)
		install_tasks(world)
		body(load_hint(world), world)
	end)
end

--- Asks the hint for the modelled runtime directory.
function M.get(hint) return hint.get(DIR, DRIVER) end

--- Completes the latest task physically.
function M.finish(world, status, stdout, stderr)
	local handle = world.spawns[#world.spawns]
	handle.settled = true
	handle.done(status or 0, stdout or M.answer(), stderr or "")
end

return M
