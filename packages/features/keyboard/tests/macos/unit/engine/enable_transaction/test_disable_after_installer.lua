--- tests/unit/keyboard/engine/enable_transaction/test_disable_after_installer.lua

--- ==============================================================================
--- MODULE: Disabling Karabiner Behind A Running Installer
--- DESCRIPTION:
--- Turning « The app uses Karabiner » off first settles the onboarding installer.
--- Until it answers, nothing is stopped or saved; its refusal, its error and a
--- quit in between each answer every waiting caller once and leave the switch on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- Loads a bridge whose installer settles when the test says so.
--- @param options table World options.
--- @param body function Receives the world and the onboarding double.
local function with_installer(options, body)
	local onboarding = World.deferred_onboarding()
	options.onboarding_module = onboarding
	World.with_world(options, function(world) body(world, onboarding) end)
end

--- Asserts the switch is on and nothing was stopped or saved.
--- @param world table Enabled state world.
local function assert_untouched(world)
	helpers.assert_eq(world.remap.get_enabled(), true)
	helpers.assert_eq(world.calls.stop, 0)
	helpers.assert_eq(world.calls.save, 0)
end

helpers.describe("turning Karabiner off waits for the installer", function()
	helpers.it("shares the wait, refuses to enable meanwhile, then disables once", function()
		with_installer({}, function(world, onboarding)
			local first, first_answers = World.recorder()
			local second, second_answers = World.recorder()
			local opposite, opposite_answers = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(false, first), true)
			helpers.assert_eq(world.remap.set_enabled(false), true)
			helpers.assert_eq(world.remap.set_enabled(false, second), true)
			helpers.assert_eq(#onboarding.pending, 1, "one installer settlement for every caller")
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
			helpers.assert_eq(world.remap.set_enabled(true, opposite), false)
			helpers.assert_eq(opposite_answers, { { false, "transition-in-progress" } })
			helpers.assert_eq(world.logged("warn", "enable request rejected"), 1)
			world.remap.set_enabled(true, function() error("broken menu row") end)
			helpers.assert_eq(world.logged("error", "set_enabled callback failed"), 1)
			helpers.assert_eq(world.remap.set_tap_action("left_shift", "escape"), false,
				"no setting changes while the switch is on its way")
			assert_untouched(world)

			onboarding.settle(true, "installer-stopped")
			helpers.assert_eq(world.calls.stop, 1)
			helpers.assert_eq(first_answers, {})
			world.calls.finish_stop(true, "stopped")
			helpers.assert_eq(first_answers, { { true, "stopped", 1 } })
			helpers.assert_eq(second_answers, { { true, "stopped", 1 } })
			helpers.assert_eq(world.remap.get_enabled(), false)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("keeps the switch on when the installer does not stop", function()
		with_installer({}, function(world, onboarding)
			local on_done, answers = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(false, on_done), true)
			onboarding.settle(false, "installer-stuck")
			helpers.assert_eq(answers, { { false, "onboarding-stop-incomplete" } })
			assert_untouched(world)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			helpers.assert_eq(world.remap.set_enabled(false), true, "a later request starts again")
			helpers.assert_eq(#onboarding.pending, 1)
		end)
	end)

	helpers.it("refuses at once when the installer cannot be asked", function()
		for _, broken in ipairs({ function() error("no installer") end, function() return false end }) do
			with_installer({}, function(world, onboarding)
				onboarding.stop = broken
				local on_done, answers = World.recorder()
				helpers.assert_eq(world.remap.set_enabled(false, on_done), false)
				helpers.assert_eq(answers, { { false, "onboarding-stop-incomplete" } })
				helpers.assert_eq(world.logged("error", "Karabiner integration disable: onboarding installer"), 1)
				assert_untouched(world)
				helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			end)
		end
	end)
end)

helpers.describe("a disable behind an installer that is settled or cut short", function()
	helpers.it("answers the waiting callers once when a quit comes first", function()
		with_installer({}, function(world, onboarding)
			local on_done, answers = World.recorder()
			world.remap.set_enabled(false, on_done)
			local late = onboarding.pending[1]
			world.remap.revoke("quit")
			helpers.assert_eq(answers, { { false, "shutdown-in-progress" } })
			helpers.assert_eq(world.remap.has_pending_settings_save(), false, "the quit owes nothing to it")
			local stops = world.calls.stop
			late(true, "installer-stopped")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(world.calls.stop, stops, "the late installer answer disables nothing")
			helpers.assert_eq(world.remap.get_enabled(), true)
		end)
	end)

	helpers.it("reports at once whether the disable behind a settled installer started", function()
		World.with_world({}, function(world)
			local on_done, answers = World.recorder()
			world.lease.stop = function() error("no controller") end
			helpers.assert_eq(world.remap.set_enabled(false, on_done), false)
			helpers.assert_eq(world.calls.save, 0)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], false)
			helpers.assert_contains(answers[1][2], "no controller")
			helpers.assert_eq(world.remap.get_enabled(), true)
		end)
	end)
end)
