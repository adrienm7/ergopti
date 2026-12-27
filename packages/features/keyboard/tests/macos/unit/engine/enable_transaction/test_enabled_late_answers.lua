--- tests/unit/keyboard/engine/enable_transaction/test_enabled_late_answers.lua

--- ==============================================================================
--- MODULE: Answers That Come After The Karabiner Switch Moved On
--- DESCRIPTION:
--- The rules, the lease and the layout answer the switch asynchronously. An
--- answer that belongs to a finished request must not end the next one, a quit
--- must end a request whose rules never answer, and turning the switch off
--- releases what still waited to deploy rules.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")
local with_remap = require("tests.support.guardian_recovery_fixture").with_remap

--- Enables a bridge up to its saved choice, its regeneration in the test's hands.
--- @param saves table|nil Saves of the enable, as World.script_saves takes them.
--- @param relay function Receives the caller's callback; returns the one the real
---   regeneration gets.
--- @param body function Receives the world and the recorded answers.
local function with_saved_enable(saves, relay, body)
	World.with_world({ initially_enabled = false, layout_changes = true }, function(world)
		if saves then world.script_saves(saves) end
		local regenerate = world.remap.regenerate
		world.remap.regenerate = function(on_done, ...) return regenerate(relay(on_done), ...) end
		local on_done, answers = World.recorder()
		helpers.assert_eq(world.remap.set_enabled(true, on_done), true)
		world.calls.deliver_ready()
		helpers.assert_eq(world.remap.get_enabled(), true)
		body(world, answers)
	end)
end

helpers.describe("an answer of the rules to a finished enable", function()
	helpers.it("does not end the disable that follows it", function()
		local answer
		with_saved_enable(nil, function(on_done) answer = on_done; return on_done end, function(world, answers)
			answer(true)
			helpers.assert_eq(answers, { { true, "ready" } })
			local on_done, disabled = World.recorder()
			world.remap.set_enabled(false, on_done)
			answer(true, "ready")
			answer(false, "resume-lost")
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
			helpers.assert_eq(world.calls.stop_reasons[#world.calls.stop_reasons], "integration_disabled")
			helpers.assert_eq(disabled, {})
			world.calls.finish_stop(true)
			helpers.assert_eq(#disabled, 1)
			helpers.assert_eq(#answers, 1)
		end)
	end)

	helpers.it("lets the layout change it deferred through", function()
		local answer
		with_saved_enable(nil, function(on_done) answer = on_done; return on_done end, function(world, answers)
			world.change_layout()
			answer(true, "ready")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(world.layout_replays(), 1)
		end)
	end)
end)

helpers.describe("an answer of the rules to a refused disable", function()
	helpers.it("does not end the disable that follows it", function()
		World.with_world({}, function(world)
			local rollbacks = {}
			world.remap.regenerate = function(on_done) rollbacks[#rollbacks + 1] = on_done; return true end
			world.remap.set_enabled(false)
			world.calls.stop_callback(false, "stop-cli-failed")
			rollbacks[1](true, "ready")
			local first_stop = world.calls.stop_callback
			world.remap.set_enabled(false)
			rollbacks[1](true, "late")
			rollbacks[1](false, "later")
			first_stop(false, "late")
			first_stop(true, "later")
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
			helpers.assert_eq(#rollbacks, 1)
			helpers.assert_nil(world.calls.unregister_guardian)
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(world.remap.get_enabled(), false)
		end)
	end)
end)

helpers.describe("a step of a disable that answers no and is refused too", function()
	--- Turns the switch off with one lease step replaced, and counts the rollbacks.
	local function rollbacks_when(step, answer)
		local rollbacks = 0
		World.with_world({}, function(world)
			world.remap.regenerate = function() rollbacks = rollbacks + 1; return true end
			world.lease[step] = answer
			world.remap.set_enabled(false)
			if step ~= "stop" then world.calls.stop_callback(true, "stopped") end
			helpers.assert_eq(world.remap.get_enabled(), true, step)
		end)
		return rollbacks
	end

	helpers.it("brings the rules back once", function()
		helpers.assert_eq(rollbacks_when("stop", function(_, on_done) on_done(false, "revoker-lost"); return false end), 1)
		helpers.assert_eq(rollbacks_when("unregister_guardian", function(on_done)
			on_done(false, "partial-removal")
			return false
		end), 1)
	end)

	helpers.it("a late answer of the guardian does not complete the next disable", function()
		World.with_world({ unregister_mode = "async" }, function(world)
			local rollbacks = {}
			world.remap.regenerate = function(on_done) rollbacks[#rollbacks + 1] = on_done; return true end
			world.remap.set_enabled(false)
			world.calls.stop_callback(true, "stopped")
			local late = world.calls.unregister_callback
			late(false, "partial-removal")
			rollbacks[1](true, "ready")
			world.remap.set_enabled(false)
			late(true, "unregistered")
			helpers.assert_eq(world.remap.get_enabled(), true)
			helpers.assert_eq(world.calls.save, 0)
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
		end)
	end)
end)

helpers.describe("a quit during an enable whose rules never answer", function()
	--- Saves the choice of an enable whose regeneration answers nobody.
	local function with_silent_rules(body)
		local file = { path = "/remap/tap_hold.toml", candidate = "ON", source = { status = "ok", content = "OFF" } }
		with_saved_enable({ { true, file } }, function() return function() end end, body)
	end

	helpers.it("stops them, gives the file back and answers", function()
		with_silent_rules(function(world, answers)
			helpers.assert_eq(world.remap.revoke("quit"), false)
			helpers.assert_eq(world.calls.stop_reasons[#world.calls.stop_reasons], "integration_enable_failed")
			world.inverse.restores = true
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(answers, { { false, "lease-revocation-requested" } })
			helpers.assert_eq(world.remap.revoke("quit"), true)
		end)
	end)

	helpers.it("goes through at once when they stop at once", function()
		with_silent_rules(function(world, answers)
			world.inverse.restores = true
			world.lease.stop = function(_, on_done) on_done(true, "stopped"); return true end
			helpers.assert_eq(world.remap.revoke("quit"), true)
			helpers.assert_eq(answers, { { false, "lease-revocation-requested" } })
		end)
	end)
end)

helpers.describe("turning Karabiner off releases what waited to deploy", function()
	helpers.it("a regeneration that waits for the layout to settle", function()
		World.with_world({ layout_changes = true }, function(world)
			world.calls.lease_phase = "prepared"
			world.announce_layout()
			local on_built, built = World.recorder()
			world.remap.regenerate(on_built)
			helpers.assert_eq(built, {}, "the reproduction must defer the regeneration")
			world.remap.set_enabled(false)
			helpers.assert_eq(built, { { false, "integration-disable-requested" } })
			helpers.assert_eq(world.calls.build, 0)
		end)
	end)

	helpers.it("a regeneration that waits for the guardian", function()
		with_remap({ enabled = true, initial_phase = "idle", guardian_status = "requires_approval",
			guardian_probe_default_status = "requires_approval" }, function(remap, calls)
			local on_built, built = World.recorder()
			remap.regenerate(on_built)
			helpers.assert_eq(built, {}, "the reproduction must keep the regeneration waiting")
			remap.set_enabled(false)
			helpers.assert_eq(built, { { false, "integration-disable-requested" } })
			helpers.assert_eq(calls.builds, 0)
		end)
	end)

	helpers.it("a retry of rules that were lost", function()
		World.with_world({}, function(world)
			world.calls.phase_listener("failed", "ffeeddccbbaa99887766554433221100")
			local timer = world.calls.first_run_timers[#world.calls.first_run_timers]
			helpers.assert_eq(#world.calls.first_run_timers, 2, "the wizard's timer, then the retry's")
			world.remap.set_enabled(false)
			helpers.assert_nil(timer.timer, "the retry's timer is released")
			timer.callback()
			helpers.assert_eq(world.calls.build, 0)
		end)
	end)

	helpers.it("and refuses a regeneration asked for meanwhile", function()
		World.with_world({}, function(world)
			world.remap.set_enabled(false)
			local on_built, built = World.recorder()
			helpers.assert_eq(world.remap.regenerate(on_built), false)
			helpers.assert_eq(built, { { false, "disable-in-progress" } })
		end)
	end)
end)
