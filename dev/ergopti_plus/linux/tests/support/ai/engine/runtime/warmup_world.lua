--- tests/support/ai/engine/runtime/warmup_world.lua

--- ==============================================================================
--- MODULE: Ollama Warmup World
--- DESCRIPTION:
--- Loads the warmup chain unbound over a hand-fired scheduler, scripted transports
--- and a recording logger.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recording = require("tests.support.ai.engine.runtime.recording_logger")
local SUBJECT = "ai.engine.local_servers.warmup"

local M = { ORIGIN = "http://127.0.0.1:11434" }

--- The scheduler port: timers are kept, and only a case fires them.
local function scheduler(world)
	return {
		after = function(seconds, callback)
			if world.refuse_timer ~= nil then return world.refuse_timer end
			local timer = { seconds = seconds, callback = callback, fired = false }
			world.armed[#world.armed + 1] = timer
			return timer
		end,
		cancel = function(timer)
			if world.refuse_cancel then return false end
			timer.cancelled = true
			return true
		end,
	}
end

--- Every port of the module, driven by the world's fields.
local function ports(world)
	return {
		scheduler = scheduler(world),
		target = function()
			if world.target_raises then error("target unavailable") end
			return world.target
		end,
		busy = function()
			if world.during_busy then world.during_busy() end
			return world.busy
		end,
		changed = function()
			world.changed = world.changed + 1
			if world.during_changed then world.during_changed() end
		end,
		request = function(target, on_done)
			local request = { target = target, on_done = on_done }
			world.requests[#world.requests + 1] = request
			if world.during_request then world.during_request(request) end
			if world.build then request.operation = world.build() else request.operation = world.operation(true) end
			return request.operation
		end,
	}
end

--- Gives the world its timer and transport helpers.
local function equip(world)
	--- Fires the latest armed timer, as the loop does once its delay passed.
	function world.fire()
		local timer = world.armed[#world.armed]
		assert(timer and not timer.fired and not timer.cancelled, "no live timer to fire")
		timer.fired = true
		timer.callback()
	end
	--- Builds a well-formed transport.
	function world.operation(started)
		local operation = { started = started, closed = false }
		function operation:is_settled() return self.closed end
		function operation:cancel()
			self.cancelled = true
			self.closed = self.closed or not world.hold_cancel
			return self.closed
		end
		return operation
	end
end

--- Loads an unbound module and runs one scenario.
--- @param scenario function Receives (Warmup, world).
function M.run(scenario)
	local world = { armed = {}, requests = {}, changed = 0, target = { origin = M.ORIGIN, model = "qwen:2b" } }
	equip(world)
	world.ports = ports(world)
	local Doubles = require("tests.support.ai.engine.module_doubles").new(SUBJECT)
	Doubles.replace("core.logger.engine.shim", Recording.attach(world))
	package.loaded[SUBJECT] = nil
	local ok, err = xpcall(function() scenario(require(SUBJECT), world) end, debug.traceback)
	Doubles.restore()
	if not ok then error(err, 0) end
end

--- Binds the ports and starts one chain up to its first request.
function M.begin(Warmup, world)
	helpers.assert_eq(Warmup.init(world.ports), true)
	helpers.assert_eq(Warmup.schedule("enable"), true)
	world.fire()
end

return M
