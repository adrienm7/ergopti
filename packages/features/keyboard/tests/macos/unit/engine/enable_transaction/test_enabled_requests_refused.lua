--- tests/unit/keyboard/engine/enable_transaction/test_enabled_requests_refused.lua

--- ==============================================================================
--- MODULE: Refused And Joined Requests Of The Karabiner Switch
--- DESCRIPTION:
--- « Ergopti uses Karabiner » answers every request exactly once: a request the
--- bridge cannot take now is refused with a stable reason and changes nothing, a
--- request for the state already on its way shares that transition's outcome.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- Asserts one request was refused at once and left the switch alone.
--- @param world table Enabled state world.
--- @param target boolean Requested state.
--- @param reason string Expected reason.
local function assert_refused(world, target, reason)
	local before = world.remap.get_enabled()
	local stops, builds = world.calls.stop, world.calls.build
	local on_done, answers = World.recorder()
	helpers.assert_eq(world.remap.set_enabled(target, on_done), false, reason)
	helpers.assert_eq(answers, { { false, reason } })
	helpers.assert_eq(world.remap.get_enabled(), before, reason)
	helpers.assert_eq(world.calls.save, 0, reason)
	helpers.assert_eq(world.calls.stop, stops, reason)
	helpers.assert_eq(world.calls.build, builds, reason)
	local raised = world.logged("error", "set_enabled callback failed")
	helpers.assert_eq(world.remap.set_enabled(target, function() error("broken menu row") end), false, reason)
	helpers.assert_eq(world.logged("error", "set_enabled callback failed"), raised + 1,
		"a raising caller is named: " .. reason)
end

helpers.describe("the Karabiner switch refuses a request the lifecycle cannot take", function()
	helpers.it("before the bridge is initialized", function()
		World.with_world({ skip_init = true }, function(world)
			helpers.assert_eq(world.remap.get_enabled(), false)
			assert_refused(world, true, "not-initialized")
			assert_refused(world, false, "not-initialized")
			helpers.assert_eq(world.logged("error", "'set_enabled' called before M.init()"), 4)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("while the bridge is still starting", function()
		local answers
		local variables = "keyboard.adapters.karabiner.ke_variables"
		World.with_world({ skip_init = true }, function(world)
			local owner = package.loaded[variables]
			local register = owner.set_recovery_observer
			owner.set_recovery_observer = function(observer)
				local on_done
				on_done, answers = World.recorder()
				helpers.assert_eq(world.remap.set_enabled(false, on_done), false)
				helpers.assert_eq(world.remap.is_running(), false)
				return register(observer)
			end
			helpers.assert_eq(world.remap.init({ expand_path = function(path) return path end }), true)
			owner.set_recovery_observer = register
			helpers.assert_eq(answers, { { false, "lifecycle-inactive" } })
			helpers.assert_eq(world.remap.get_enabled(), true)
			helpers.assert_eq(world.logged("warn", "refused while lifecycle is inactive"), 1)
		end)
	end)

	helpers.it("while the bridge shuts down, then once it is down", function()
		World.with_world({}, function(world)
			world.remap.revoke("quit")
			assert_refused(world, true, "shutdown-in-progress")
			assert_refused(world, false, "shutdown-in-progress")
			world.calls.finish_stop(true)
			helpers.assert_eq(world.remap.teardown_local(), true)
			assert_refused(world, false, "shutdown-in-progress")
		end)
	end)
end)

helpers.describe("the Karabiner switch joins or refuses a request behind another", function()
	helpers.it("answers a request for the state in force at once", function()
		World.with_world({}, function(world)
			helpers.assert_eq(world.remap.set_enabled(true, function() error("broken menu row") end), true)
			helpers.assert_eq(world.logged("error", "set_enabled callback failed"), 1)
			local on_done, answers = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(true, on_done), true)
			helpers.assert_eq(answers, { { true, "already-enabled" } })
			helpers.assert_eq(world.calls.build, 0)
			helpers.assert_eq(world.calls.save, 0)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("shares one enable and refuses to disable during it, whatever its phase", function()
		World.with_world({ initially_enabled = false }, function(world)
			local first, first_answers = World.recorder()
			local second, second_answers = World.recorder()
			local third, third_answers = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(true, first), true)
			helpers.assert_eq(world.remap.set_enabled(true, "not a callback"), true)
			helpers.assert_eq(world.remap.set_enabled(true, second), true)
			assert_refused(world, false, "transition-in-progress")
			world.calls.deliver_ready(false, "worker-lost")
			helpers.assert_eq(world.remap.set_enabled(true, third), true, "an aborting enable is still an enable")
			assert_refused(world, false, "transition-in-progress")
			helpers.assert_eq(world.calls.stop, 1)
			world.calls.finish_stop(true)
			for _, answers in ipairs({ first_answers, second_answers, third_answers }) do
				helpers.assert_eq(answers, { { false, "worker-lost" } })
			end
			helpers.assert_eq(world.calls.start_paused, 1)
		end)
	end)

	helpers.it("shares one disable and refuses to enable during it", function()
		World.with_world({}, function(world)
			local first, first_answers = World.recorder()
			local second, second_answers = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(false, first), true)
			helpers.assert_eq(world.remap.set_enabled(false), true)
			helpers.assert_eq(world.remap.set_enabled(false, second), true)
			assert_refused(world, true, "transition-in-progress")
			helpers.assert_eq(world.logged("warn", "opposite transition is in flight"), 2)
			world.calls.finish_stop(true, "stopped")
			helpers.assert_eq(first_answers, { { true, "stopped", 1 } })
			helpers.assert_eq(second_answers, { { true, "stopped", 1 } })
			helpers.assert_eq(world.calls.stop, 1)
		end)
	end)

	helpers.it("a raising callback does not silence the callers after it", function()
		World.with_world({}, function(world)
			local second, second_answers = World.recorder()
			world.remap.set_enabled(false, function() error("broken menu row") end)
			world.remap.set_enabled(false, second)
			world.calls.finish_stop(true, "stopped")
			helpers.assert_eq(second_answers, { { true, "stopped", 1 } })
			helpers.assert_eq(world.logged("error", "set_enabled callback failed"), 1)
			helpers.assert_eq(world.logged("error", "broken menu row"), 1)
		end)
	end)
end)
