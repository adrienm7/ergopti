--- tests/support/ai/warmup_world_fixture.lua

--- ==============================================================================
--- MODULE: Warmup Controller World
--- DESCRIPTION:
--- Runs the real warmup controller over a scripted timer scheduler and a scripted
--- AI core. The scheduler keeps the adapter's contract: after() returns a handle
--- and whether its start committed, cancel() is true only once the native timer
--- is gone, and onSettled() runs its observer at that moment.
--- ==============================================================================

local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

local M = {}

-- Distinct delays, so that a swapped constant changes the recorded sequence.
M.INITIAL, M.BASE, M.CAP = 0.5, 2, 10
local TIMINGS = {
	warmup_initial_delay_ms = M.INITIAL, warmup_retry_base_ms = M.BASE, warmup_retry_cap_ms = M.CAP,
}

--- Builds the scripted scheduler of one world. The scenario scripts the next
--- after() with world.after, every cancel() with world.cancel_answer and every
--- onSettled() with world.observe_answer.
--- @param world table Receives delays, handles, cancels, observed and settle().
--- @return table scheduler
function M.scheduler_of(world)
	world.delays, world.handles, world.cancels, world.observed = {}, {}, {}, 0
	local scheduler = {}
	local function settle(handle)
		if handle.timer == nil then return end
		handle.timer = nil
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	world.settle = settle

	function scheduler.after(delay, callback)
		world.delays[#world.delays + 1] = delay
		local handle = { timer = {}, observers = {}, callback = callback }
		world.handles[#world.handles + 1] = handle
		local script = world.after
		if script then
			world.after = nil
			return script(handle)
		end
		return handle, true
	end

	function scheduler.cancel(handle)
		world.cancels[#world.cancels + 1] = handle
		if world.on_cancel then
			local hook = world.on_cancel
			world.on_cancel = nil
			hook(handle)
		end
		if world.cancel_answer then return world.cancel_answer(handle) end
		settle(handle)
		return true
	end

	function scheduler.onSettled(handle, observer)
		world.observed = world.observed + 1
		if world.observe_answer then return world.observe_answer(handle, observer) end
		if handle.timer == nil then observer() else handle.observers[#handle.observers + 1] = observer end
		return true
	end
	return scheduler
end

--- Runs one scenario.
--- @param callback function fn(controller, world, records).
---   world.core holds the AI core functions, world.asked the order they were asked in,
---   world.warmed the arguments of every warmup request.
--- @param options table|nil { uninitialized = true } leaves init to the scenario.
function M.run(callback, options)
	local world = { asked = {}, warmed = {}, enabled = true }
	world.core = {
		is_backend_ready = function() return false end,
		is_backend_load_failed = function() return false end,
		get_current_model = function() return "org/model" end,
		get_backend = function() return "mlx" end,
		get_active_profile = function() return "profile" end,
		warmup_model = function() end,
	}
	-- The controller reads its core at each attempt, so the recorder looks the
	-- current script up instead of freezing the first one.
	local core = {}
	for name in pairs(world.core) do
		core[name] = function(...)
			world.asked[#world.asked + 1] = name
			if name == "warmup_model" then world.warmed[#world.warmed + 1] = table.pack(...) end
			return world.core[name](...)
		end
	end
	world.ports = {
		core_llm = core,
		get_llm_enabled = function()
			if type(world.enabled) == "function" then return world.enabled() end
			return world.enabled
		end,
	}
	--- Delivers one native timer.
	function world.fire(index) world.handles[index or #world.handles].callback() end

	Fixture.with_module("ai.engine.local_servers.warmup_controller", {
		["core.events.timer_scheduler"] = M.scheduler_of(world),
		["core.timing.engine.timings"] = { sec = function(section, key)
			return section == "llm" and TIMINGS[key] or error("unknown timing " .. tostring(key))
		end },
	}, function(controller, records)
		world.records = records
		if not (options and options.uninitialized) then assert(controller.init(world.ports) == true) end
		callback(controller, world, records)
	end)
end

--- Counts the errors logged in one world.
function M.errors(world) return #Fixture.texts(world.records, "error") end

return M
