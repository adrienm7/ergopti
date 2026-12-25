--- tests/support/ai/bootstrap_pause_owner_world.lua

--- ==============================================================================
--- MODULE: Dependency Bootstrap Pause Owner World
--- DESCRIPTION:
--- One real pause controller over a scripted ScriptControl facade, a scripted
--- timer scheduler and the three hooks a dependency checker supplies.
--- ==============================================================================

local Fixture = require("tests.support.ai.bootstrap_unit_fixture")
local Warmup = require("tests.support.ai.warmup_world_fixture")

local M = {}

--- Answers with a scripted value, or calls a scripted function.
local function answer(value, ...)
	if type(value) == "function" then return value(...) end
	return value
end

--- Runs one scenario.
--- @param callback function fn(controller, world). world.paused, world.pending and
---   world.epoch are the published ScriptControl state; world.quiesce, world.replay and
---   world.replay_failure are the hooks' answers; world.owner is the registered owner.
--- @param options table|nil { unconfigured = true, options = table } overrides.
function M.run(callback, options)
	options = options or {}
	local world = { paused = false, pending = false, epoch = 4, quiesce = true, replay = true,
		replay_failure = true, registration = true, registered = {}, replays = {}, failures = {}, quiesced = 0 }
	world.control = {
		is_paused = function() return answer(world.paused) end,
		is_pause_transition_pending = function() return answer(world.pending) end,
		get_pause_epoch = function() return answer(world.epoch) end,
		register_pause_owner = function(name, owner)
			world.registered[#world.registered + 1] = name
			world.owner = owner
			return answer(world.registration)
		end,
	}
	--- Delivers one native timer as the adapter does: stop first, then callback.
	function world.fire(index)
		local handle = world.handles[index or #world.handles]
		world.settle(handle)
		handle.callback()
	end
	Fixture.with_module("ai.engine.bootstrap.dependency_bootstrap_pause_owner", {
		["core.events.timer_scheduler"] = Warmup.scheduler_of(world),
	}, function(Owner, records)
		world.records = records
		local controller = Owner.new(options.options or {
			owner_name = "test_bootstrap", label = "Test",
			quiesce = function() world.quiesced = world.quiesced + 1; return answer(world.quiesce) end,
			replay = function(...) world.replays[#world.replays + 1] = table.pack(...); return answer(world.replay, ...) end,
			replay_failure = function(...)
				world.failures[#world.failures + 1] = table.pack(...)
				return answer(world.replay_failure)
			end,
		})
		world.owner = controller.owner_for_test()
		if not options.unconfigured then assert(controller.configure(world.control) == true) end
		callback(controller, world)
	end)
end

--- Counts the errors logged in one world.
M.errors = Warmup.errors

--- Begins and commits one intent.
--- @return table token
--- @return integer authorization
function M.committed(controller)
	local token = assert(controller.begin())
	local authorization = assert(controller.capture(token))
	assert(controller.commit(token) == true)
	return token, authorization
end

return M
