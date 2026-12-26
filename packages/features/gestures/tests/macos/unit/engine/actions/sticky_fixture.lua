--- tests/unit/gestures/engine/actions/sticky_fixture.lua

--- ==============================================================================
--- MODULE: Sticky modifiers test fixture
--- DESCRIPTION:
--- Loads the real sticky policy over recording doubles of its injector, its
--- timer scheduler and the logger. Each double takes a queue of outcomes, so a
--- test says which native call refuses and reads back what the policy did.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "gestures.engine.sticky_modifiers"

--- Takes the next scripted outcome of one native call.
--- @param queue table Outcomes, first in first out.
--- @return any
local function next_outcome(queue)
	return table.remove(queue, 1)
end

--- Answers a scripted refusal, or true when nothing is scripted.
--- @param mode string|nil "false", "nil", "truthy" or "throw".
--- @return any
local function settle(mode)
	if mode == "throw" then error("native refusal") end
	if mode == "false" then return false end
	if mode == "nil" then return nil end
	if mode == "truthy" then return "yes" end
	return true
end

local function recording_logger(world)
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "error" }) do
		logger[level] = function(tag, message, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger
end

local function injector_double(world)
	local injector = world.injector
	return {
		arm = function(flags, on_applied)
			injector.arm_calls = injector.arm_calls + 1
			local mode = next_outcome(injector.arm_modes)
			local hook = next_outcome(injector.arm_hooks)
			if settle(mode) ~= true then
				if hook then hook(on_applied) end
				return settle(mode)
			end
			local copy = {}
			for name in pairs(flags) do copy[name] = true end
			injector.armed_with = copy
			injector.callbacks[#injector.callbacks + 1] = on_applied
			if hook then hook(on_applied) end
			return true
		end,
		disarm = function()
			injector.disarm_calls = injector.disarm_calls + 1
			local result = settle(next_outcome(injector.disarm_modes))
			if result == true then injector.armed_with = nil end
			return result
		end,
	}
end

--- One scripted timer acquisition: "uncommitted", "truthy_commit", "no_handle",
--- "throw" or nil for a committed timer.
local function scheduler_double(world)
	local timers = world.timers
	return {
		after = function(delay, fn)
			local mode = next_outcome(timers.after_modes)
			local hook = next_outcome(timers.after_hooks)
			if mode == "throw" then error("timer acquisition exploded") end
			if mode == "no_handle" then return nil, true end
			local handle = { delay = delay, fn = fn, timer = {} }
			timers.scheduled[#timers.scheduled + 1] = handle
			if hook then hook(fn) end
			if mode == "uncommitted" then return handle, false end
			if mode == "truthy_commit" then return handle, "yes" end
			return handle, true
		end,
		cancel = function(handle)
			timers.cancels[#timers.cancels + 1] = handle
			local result = settle(next_outcome(timers.cancel_modes))
			if result == true then handle.timer = nil end
			return result
		end,
	}
end

--- Loads a fresh policy.
--- @return table world Fields: sticky, injector, timers, logs.
function M.new()
	local world = {
		logs = {},
		injector = { arm_calls = 0, disarm_calls = 0, arm_modes = {}, arm_hooks = {},
			disarm_modes = {}, callbacks = {} },
		timers = { scheduled = {}, cancels = {}, after_modes = {}, after_hooks = {}, cancel_modes = {} },
	}
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["platform.input.modifier_injector"] = injector_double(world)
	package.loaded["core.events.timer_scheduler"] = scheduler_double(world)
	package.loaded[MODULE] = nil
	world.sticky = helpers.load_with_stubs(MODULE)

	--- The armed names, sorted and comma-joined; "-" when nothing is armed.
	function world.armed()
		local names = {}
		for name in pairs(world.sticky.armed()) do names[#names + 1] = name end
		table.sort(names)
		return #names > 0 and table.concat(names, ",") or "-"
	end

	--- Counts the log lines of one level holding a fragment.
	--- @param level string "debug", "trace", "done" or "error".
	--- @param fragment string Plain text the line must contain.
	function world.count(level, fragment)
		local count = 0
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(fragment, 1, true) then count = count + 1 end
		end
		return count
	end

	return world
end

return M
