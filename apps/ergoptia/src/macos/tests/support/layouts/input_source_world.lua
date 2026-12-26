--- tests/support/layouts/input_source_world.lua

--- ==============================================================================
--- MODULE: Input-source Test World
--- DESCRIPTION:
--- A small Mac the input-source layer runs on: native tasks and timers a test
--- drives by hand, one keyboard-layout list, and stand-ins of the folders, the
--- Python resolver and the launcher commands. The process runner and the timer
--- scheduler between them are the real ones.
---
--- FEATURES & RATIONALE:
--- 1. Every native refusal is one field of the world, set before the call that
---    must survive it.
--- 2. told() answers which levels were logged since the last call, so a case can
---    require that a failure was reported without pinning a sentence.
--- 3. The whole run is a stub scope: modules and globals are put back, and a
---    task or timer still owned at the end, a call of a missing callback or
---    an observer that raised fails the case.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.PYTHON, M.LAUNCHER = "/virtual/python3", "/virtual/launcher"
local LOG = "menu.keyboard_layout"
local OWNED = {
	"layouts.engine.input_sources", "layouts.engine.registry.install", "layouts.adapters.input_source_selector",
	"core.logger.engine.logger", "core.timing.engine.timings", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner", "ai.adapters.python_interpreter", "ai.ui.python_runtime_offer",
}

--- Installs hs.task: a task that starts, stops or is refused as the world says.
--- @param world table
--- @return table api
local function task_api(world)
	return { new = function(executable, finished, args)
		if world.no_task then return nil end
		local task = { executable = executable, args = args, live = false, kills = 0, child = {} }
		task.environment = function(self) return self.child end
		task.setEnvironment = function(self, child) self.child = child; return self end
		task.isRunning = function(self) return self.live end
		task.start = function(self)
			self.live = not world.no_start
			-- A refused start can still have launched the process.
			return self.live and not world.starts_unseen and self
		end
		task.terminate = function(self)
			self.kills = self.kills + 1
			if world.dies_at_once then self.exit(15, "", "") end
			return not world.no_kill and self
		end
		task.exit = function(code, out, err)
			task.live = false
			finished(code, out, err or "")
		end
		world.tasks[#world.tasks + 1] = task
		return task
	end }
end

--- Installs hs.timer: timers a case fires by hand.
--- @param world table
--- @return table api
local function timer_api(world)
	return {
		absoluteTime = function() return world.awake * 1e9 end,
		secondsSinceEpoch = function() return 1000 + world.awake end,
		new = function(delay, fire)
			local timer = { delay = delay, armed = false, fire = fire }
			timer.running = function(self) return self.armed end
			timer.start = function(self)
				self.armed = not world.no_timer
				return self.armed and self
			end
			timer.stop = function(self)
				if world.no_stop then return false end
				self.armed = false
				return self
			end
			world.timers[#world.timers + 1] = timer
			return timer
		end,
	}
end

--- Notes a call of something else than a function: an assertion raised here would
--- end inside the process runner, which reports a raising callback and goes on.
--- @param world table
--- @param call any
local function note_uncallable(world, call)
	if type(call) ~= "function" then world.uncallable = type(call) end
end

--- Builds a logger that keeps each line's level and checks it can be written.
--- @param world table
--- @return table logger
local function new_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "start", "info", "success", "warn", "error" }) do
		logger[level] = function(component, message, ...)
			if component ~= LOG then
				-- The process runner and the timers report a raising observer and go on.
				if message:find("raised", 1, true) then world.raised = string.format(message, ...) end
				return
			end
			world.lines[#world.lines + 1] = { level = level, text = string.format(message, ...) }
		end
	end
	logger.callback = function(component, label, call, ...)
		helpers.assert_eq(component, LOG, "a callback that raises is reported under this component")
		note_uncallable(world, call)
		world.label, world.labels[label] = label, true
		return xpcall(call, debug.traceback, ...)
	end
	logger.pcall = function(component, call, ...)
		helpers.assert_eq(component, LOG, "a waiter that raises is reported under this component")
		note_uncallable(world, call)
		return pcall(call, ...)
	end
	return logger
end

--- Makes one real owner unable to tell when its native side settled.
--- @param world table
local function blind(world)
	if world.unseen == "task" then
		local Runner = require("core.process.adapters.shell_runner")
		local spawn = Runner.spawn
		Runner.spawn = function(...)
			local handle = spawn(...)
			handle.onSettled = function() return false end
			return handle
		end
	elseif world.unseen == "deadline" then
		require("core.events.timer_scheduler").onSettled = function() return false end
	end
end

--- Installs the stand-ins of the modules around the input-source layer.
--- @param world table
local function install_neighbours(world)
	helpers.provide_timings()
	local real = package.loaded["core.timing.engine.timings"]
	package.loaded["core.timing.engine.timings"] = setmetatable({
		sec = function(section, key) return world.seconds[key] or real.sec(section, key) end,
	}, { __index = real })
	package.loaded["core.logger.engine.logger"] = new_logger(world)
	package.loaded["layouts.engine.registry.install"] = {
		USER_LAYOUTS_DIR = "/u", SYSTEM_LAYOUTS_DIR = "/s", version_gt = function() return false end,
		highest_installed = function(dir) return dir == "/u" and world.bundle or nil, true end,
		bundle_variants = function() return world.variants end,
	}
	package.loaded["ai.adapters.python_interpreter"] = { resolve = function()
		if world.no_python then return nil, { kind = "python_missing" } end
		return M.PYTHON, nil
	end }
	package.loaded["ai.ui.python_runtime_offer"] = { offer = function(state)
		world.offers[#world.offers + 1] = state.kind
		return true
	end }
	local function command(...)
		if world.no_launcher then return nil, nil, nil, "helper_unavailable" end
		return M.LAUNCHER, { ... }, { IDENTITY = "launcher" }, nil
	end
	package.loaded["layouts.adapters.input_source_selector"] = {
		command = function(id) return command("id", id) end,
		command_named = function(name, id) return command("name", name, id) end,
		upgrade = function(list)
			world.replacements = list
			return command("upgrade")
		end,
	}
end

--- Runs a case on a fresh Mac and checks that it left nothing running.
--- @param options table|nil Fields of the world to set first.
--- @param body function fn(IS, world)
function M.run(options, body)
	helpers.with_stub_scope(OWNED, function()
		local world = { tasks = {}, timers = {}, lines = {}, labels = {}, offers = {}, seconds = {}, variants = {},
			awake = 0, current = "French", layouts = { "French" } }
		for key, value in pairs(options or {}) do world[key] = value end
		install_neighbours(world)
		_G.hs = { task = task_api(world), timer = timer_api(world), keycodes = {
			currentLayout = function() return world.current end,
			layouts = function() return world.layouts end,
			setLayout = world.set_layout,
		} }
		--- Takes the levels logged since the last call.
		function world.told()
			local levels = {}
			for index, line in ipairs(world.lines) do levels[index] = line.level end
			world.lines = {}
			return table.concat(levels, ",")
		end
		blind(world)
		body(require("layouts.engine.input_sources"), world)
		helpers.assert_nil(world.uncallable, "only a callback or a waiter is called")
		helpers.assert_nil(world.raised, "no observer raises")
		for _, task in ipairs(world.tasks) do helpers.assert_eq(task.live, false, "a child was left running") end
		for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.armed, false, "a timer was left armed") end
	end)
end

--- Builds a completion callback that keeps every answer it receives.
--- @return function on_done
--- @return table answers List of { ok, output, reason }, packed with n.
function M.answers()
	local answers = {}
	return function(...) answers[#answers + 1] = { ... } end, answers
end

return M
