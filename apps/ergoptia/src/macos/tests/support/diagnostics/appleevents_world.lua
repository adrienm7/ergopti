--- tests/support/diagnostics/appleevents_world.lua

--- ==============================================================================
--- MODULE: AppleEvent Probe World (test support)
--- DESCRIPTION:
--- The real AppleEvent probe over a controlled clock, identity, deadline owner
--- and task factory, with each refusal set in the options of a case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local MODULE = "diagnostics.ui.healthcheck.appleevents"
local SCOPE = { MODULE, "core.process.adapters.shell_runner", "core.events.timer_scheduler", "core.logger.engine.logger" }
local NONCE = "0123456789abcdef0123456789abcdef"
local APP = "/owned/Example.app"
local OK_LINE = "OK:41:" .. NONCE .. "\n"

--- The logger and the Hammerspoon surface the probe reads.
--- @param options table Port refusals, read live.
--- @param world table
local function install_runtime(options, world)
	package.loaded["core.logger.engine.logger"] = {
		trace = function(_, text) world.traces[#world.traces + 1] = text end,
		done = function(_, text) world.dones[#world.dones + 1] = text end,
		error = function(_, text) world.errors[#world.errors + 1] = text end,
	}
	hs = {
		processInfo = { processID = 41, bundlePath = APP, bundleID = "owned.example",
			executablePath = APP .. "/Contents/MacOS/" .. Identifiers.app.engine_executable },
		host = { uuid = function()
			if options.uuid ~= nil then return options.uuid end
			return "01234567-89AB-CDEF-0123-456789ABCDEF"
		end },
		timer = { absoluteTime = function()
			if options.clock then return options.clock(world) end
			return world.now * 1e6
		end },
		allowAppleScript = function()
			if options.allowed == "absent" then return nil end
			return options.allowed ~= false
		end,
	}
end

--- The deadline owner.
--- @param options table
--- @param world table
local function install_scheduler(options, world)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local held = { callback = callback, delay = delay }
			world.timers[#world.timers + 1] = held
			if options.after_hook then options.after_hook(world) end
			return held, options.timer_uncommitted ~= true
		end,
		onSettled = function(held, callback)
			if options.timer_observer_refused then return false end
			held.observer = callback
			return true
		end,
		cancel = function(held)
			if options.cancel_hook then options.cancel_hook(world) end
			held.stopped = true
			if held.observer then held.observer() end
			return true
		end,
	}
end

--- The native task factory.
--- @param options table
--- @param world table
local function install_shell(options, world)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, args, completed)
			if options.spawn_throws then error("controlled spawn refusal") end
			local task = { executable = executable, args = args, completed = completed, settled = false, started = false }
			world.tasks[#world.tasks + 1] = task
			return {
				isSettled = function()
					if options.is_settled_throws then error("controlled settlement query") end
					return task.settled
				end,
				onSettled = function(callback)
					if options.task_observer_refused then task.settled = true return false end
					task.observer = callback
					return true
				end,
				terminate = function()
					world.terminated = world.terminated + 1
					if options.terminate_settles then task.settled = true end
					return true
				end,
				start = function()
					task.started = true
					if options.start_refused then task.settled = true return false end
					return true
				end,
			}
		end,
	}
end

--- The start and completion drivers of one world.
--- @param options table
--- @param world table
--- @param probe table
local function add_controls(options, world, probe)
	function world.start(started_ms, on_done)
		local actor = probe.body({ timeout_ms = 10000 })(on_done or function(result)
			world.replies[#world.replies + 1] = result
		end, function(cancel)
			world.cancel = cancel
			if options.cancel_at_registration then cancel() end
		end, started_ms or 0)
		return actor
	end
	function world.complete(code, stdout, stderr)
		local task = assert(world.tasks[1])
		task.settled = true
		task.completed(code, stdout, stderr)
		if task.observer then task.observer() end
	end
end

--- Runs body over the real probe and controlled ports.
--- @param options table Port refusals, read live.
--- @param body function(probe, world)
local function with_probe(options, body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { now = 0, tasks = {}, timers = {}, replies = {}, terminated = 0, errors = {}, traces = {}, dones = {} }
		install_runtime(options, world)
		install_scheduler(options, world)
		install_shell(options, world)
		local probe = require(MODULE)
		add_controls(options, world, probe)
		body(probe, world)
	end)
end

--- One case over a fresh probe.
local function case(name, options, body)
	helpers.it(name, function() with_probe(options, body) end)
end

return { case = case, APP = APP, NONCE = NONCE, OK_LINE = OK_LINE }
