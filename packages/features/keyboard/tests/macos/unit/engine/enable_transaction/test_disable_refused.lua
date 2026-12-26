--- tests/unit/keyboard/engine/enable_transaction/test_disable_refused.lua

--- ==============================================================================
--- MODULE: A Disable That Does Not Complete
--- DESCRIPTION:
--- Turning « Ergopti uses Karabiner » off stops the rules, retires the guardian,
--- saves the choice, then removes the rules. A refusal at any step before the
--- save brings the rules back, leaves the switch on in memory and on disk, and
--- answers every caller once with the step that failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

local TOKEN = "ffeeddccbbaa99887766554433221100"

--- Turns the switch off in a bridge, its rollback under the test's control.
--- @param options table World options.
--- @param body function Receives the world, the recorded answers and `disable`.
local function with_disable(options, body)
	World.with_world(options, function(world)
		local on_done, answers = World.recorder()
		world.rollbacks = {}
		world.remap.regenerate = function(on_rolled_back)
			world.rollbacks[#world.rollbacks + 1] = on_rolled_back
			return true
		end
		body(world, answers, function() return world.remap.set_enabled(false, on_done) end)
	end)
end

--- Asserts the switch stayed on and nothing says otherwise on disk.
local function assert_still_on(world, label)
	helpers.assert_eq(world.remap.get_enabled(), true, label)
	helpers.assert_eq(world.calls.save, 0, label)
	helpers.assert_eq(world.calls.rule_removals, {}, label)
end

helpers.describe("turning Karabiner off", function()
	helpers.it("stops, retires the guardian, saves, then removes the rules", function()
		with_disable({ unregister_mode = "async" }, function(world, answers, disable)
			helpers.assert_eq(disable(), true)
			helpers.assert_eq(world.calls.stop_reasons, { "integration_disabled" })
			world.calls.stop_callback(true)
			assert_still_on(world)
			local clears = world.calls.classifier_clears
			world.calls.unregister_callback(true, "unregistered")
			helpers.assert_eq(world.calls.saved_enabled, { false })
			helpers.assert_eq(world.calls.classifier_clears, clears + 1)
			helpers.assert_eq(#world.calls.rule_removals, 1)
			helpers.assert_eq(answers, { { true, "stopped", 1 } })
			helpers.assert_eq(world.remap.get_enabled(), false)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			helpers.assert_eq(world.rollbacks, {})
			world.calls.unregister_callback(false, "late")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(#world.calls.rule_removals, 1)
		end)
	end)

	helpers.it("reports rules it could not remove, with the switch off", function()
		with_disable({ rule_removal_succeeds = false }, function(world, answers, disable)
			disable()
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, "rules-not-removed: synthetic karabiner.json refusal" } })
			helpers.assert_eq(world.logged("error", "Karabiner integration disable: "), 1)
			helpers.assert_eq(world.remap.get_enabled(), false)
			helpers.assert_eq(world.calls.saved_enabled, { false })
		end)
	end)

	helpers.it("with the switch already off, only stops and removes what is left", function()
		with_disable({ initially_enabled = false }, function(world, answers, disable)
			helpers.assert_eq(disable(), true)
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { true, "removed", 1 } })
			helpers.assert_eq(world.calls.save, 0, "the file already says so")
			helpers.assert_eq(world.remap.get_enabled(), false)
		end)
		with_disable({ initially_enabled = false }, function(world, answers, disable)
			disable()
			world.calls.finish_stop(false)
			helpers.assert_eq(answers, { { false, "stop-failed" } })
			disable()
			world.calls.stop_callback(false)
			helpers.assert_eq(answers[2], { false, "disable-failed" })
			helpers.assert_eq(world.rollbacks, {}, "there are no rules to bring back")
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			helpers.assert_eq(world.calls.unregister_guardian, nil)
		end)
	end)
end)

--- Every step that can refuse a disable, and what the caller is told.
local REFUSALS = {
	{ reason = "stop-cli-failed", accepted = true, run = function(world, disable)
		local accepted = disable()
		world.calls.stop_callback(false, "stop-cli-failed")
		return accepted
	end },
	{ reason = "disable-failed", accepted = true, run = function(world, disable)
		local accepted = disable()
		world.calls.stop_callback(nil)
		return accepted
	end },
	{ reason = "stop-request-rejected", accepted = false, run = function(world, disable)
		world.lease.stop = function() return false end
		return disable()
	end },
	{ reason = "guardian-unregistration-rejected", accepted = true, options = { unregister_mode = "refuse" } },
	{ reason = "guardian-unregistration-raised", accepted = true, options = { unregister_mode = "throw" } },
	{ reason = "partial-native-removal", accepted = true, options = { unregister_mode = "async" },
		run = function(world, disable)
			local accepted = disable()
			world.calls.stop_callback(true, "stopped")
			world.calls.unregister_callback(false, "partial-native-removal")
			return accepted
		end },
	{ reason = "guardian-unregistration-failed", accepted = true, options = { unregister_mode = "async" },
		run = function(world, disable)
			local accepted = disable()
			world.calls.stop_callback(true, "stopped")
			world.calls.unregister_callback(nil)
			return accepted
		end },
	{ reason = "persistence-failed-after-STOPPED", accepted = true, options = { save_succeeds = false } },
}

helpers.describe("a refused disable", function()
	helpers.it("brings the rules back and names the step, whichever it was", function()
		for _, case in ipairs(REFUSALS) do
			local options = {}
			for key, value in pairs(case.options or {}) do options[key] = value end
			with_disable(options, function(world, answers, disable)
				local run = case.run or function(_, request)
					local accepted = request()
					world.calls.stop_callback(true, "stopped")
					return accepted
				end
				helpers.assert_eq(run(world, disable), case.accepted, case.reason)
				helpers.assert_eq(#world.rollbacks, 1, case.reason)
				helpers.assert_eq(answers, {}, "answered once the rules are back: " .. case.reason)
				helpers.assert_eq(world.remap.has_pending_settings_save(), true, case.reason)
				helpers.assert_eq(world.logged("error", "did not receive STOPPED"), 1)
				world.rollbacks[1](true)
				helpers.assert_eq(answers, { { false, case.reason } })
				helpers.assert_eq(world.remap.get_enabled(), true, case.reason)
				helpers.assert_eq(world.calls.rule_removals, {}, case.reason)
				helpers.assert_eq(world.remap.has_pending_settings_save(), false, case.reason)
				helpers.assert_eq(world.logged("error", "rollback failed"), 0, case.reason)
				world.rollbacks[1](false, "late")
				helpers.assert_eq(#answers, 1, case.reason)
			end)
		end
	end)

	helpers.it("still answers when the rules cannot be brought back, and says why", function()
		local cases = {
			{ "deploy-failed", function(on_done) on_done(false, "deploy-failed"); return false end },
			{ "rollback-raised", function() error("generator lost") end },
			{ "rollback-request-rejected", function() return false end },
		}
		for _, case in ipairs(cases) do
			with_disable({}, function(world, answers, disable)
				world.remap.regenerate = case[2]
				disable()
				world.calls.stop_callback(false, "stop-cli-failed")
				helpers.assert_eq(answers, { { false, "stop-cli-failed" } }, case[1])
				helpers.assert_eq(world.logged("error", "rollback failed before READY: " .. case[1]), 1)
				assert_still_on(world, case[1])
				helpers.assert_eq(world.remap.has_pending_settings_save(), false, case[1])
				helpers.assert_eq(world.logged("error", "generator lost"), case[1] == "rollback-raised" and 1 or 0)
			end)
		end
	end)

	helpers.it("names what the rollback met when the stop gave no reason", function()
		with_disable({}, function(world, answers, disable)
			disable()
			world.calls.stop_callback(false)
			world.rollbacks[1](false, "deploy-failed")
			helpers.assert_eq(answers, { { false, "deploy-failed" } })
		end)
	end)

	helpers.it("a stop that answers and then raises keeps its answer", function()
		with_disable({}, function(world, answers, disable)
			world.lease.stop = function(_, on_done) on_done(true, "stopped"); error("controller lost") end
			helpers.assert_eq(disable(), false)
			helpers.assert_eq(answers, { { true, "stopped", 1 } })
			helpers.assert_eq(world.rollbacks, {})
			helpers.assert_eq(world.remap.get_enabled(), false)
		end)
	end)

	helpers.it("ignores a stop answer that comes back after it settled", function()
		with_disable({}, function(world, answers, disable)
			disable()
			world.calls.stop_callback(true, "stopped")
			world.calls.stop_callback(false, "late")
			world.calls.stop_callback(true, "later")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(world.calls.unregister_guardian, 1)
			helpers.assert_eq(world.rollbacks, {})
		end)
	end)
end)

--- Counts the recovery timers armed; the first timer is the first-run wizard's.
local function recovery_timers(world) return #world.calls.first_run_timers - 1 end

--- Fails one disable with its rollback, the lease then in the given phase.
--- @param status function Answer of the lease controller at that moment.
--- @param body function Receives the world and the number of timers it armed.
local function with_lost_rules(status, body)
	with_disable({}, function(world, _, disable)
		world.remap.regenerate = function(on_done)
			world.lease.status = status
			on_done(false, "deploy-failed")
			return true
		end
		disable()
		world.calls.stop_callback(false, "stop-cli-failed")
		body(world, recovery_timers(world))
	end)
end

local function in_phase(phase, token)
	return function() return phase, { phase = phase, token = token, activation_blocked = false } end
end

helpers.describe("a disable whose rules did not come back", function()
	helpers.it("are tried again at once when the lease has settled, once it has when it has not", function()
		for _, phase in ipairs({ "failed", "idle", "prepared", "paused" }) do
			with_lost_rules(in_phase(phase, TOKEN), function(_, armed) helpers.assert_eq(armed, 1, phase) end)
		end
		for _, phase in ipairs({ "recovering", "fencing", "pausing", "resuming", "starting", "stopping" }) do
			with_lost_rules(in_phase(phase, TOKEN), function(world, armed)
				helpers.assert_eq(armed, 0, phase)
				world.calls.phase_listener("idle", TOKEN)
				helpers.assert_eq(recovery_timers(world), 1, phase)
			end)
		end
	end)

	helpers.it("are not looked for once the rollback brought them back", function()
		for _, phase in ipairs({ "prepared", "stopping" }) do
			with_disable({}, function(world, answers, disable)
				disable()
				world.lease.status = in_phase(phase, TOKEN)
				world.calls.stop_callback(false, "stop-cli-failed")
				world.rollbacks[1](true, "ready")
				helpers.assert_eq(#answers, 1)
				world.calls.phase_listener("idle", TOKEN)
				helpers.assert_eq(recovery_timers(world), 0, phase)
			end)
		end
	end)
end)

helpers.describe("the generation whose lost rules are tried again", function()
	helpers.it("are looked for in the generation the lease holds now", function()
		local successor = "00112233445566778899aabbccddeeff"
		with_lost_rules(in_phase("stopping", successor), function(world)
			world.calls.phase_listener("prepared", successor)
			helpers.assert_eq(recovery_timers(world), 1)
		end)
	end)

	helpers.it("are left alone when the lease runs or cannot be read", function()
		local quiet = { in_phase("active", TOKEN), in_phase("odd", TOKEN), function() error("controller lost") end }
		for index, status in ipairs(quiet) do
			with_lost_rules(status, function(world, armed)
				helpers.assert_eq(armed, 0, "case " .. index)
				world.calls.phase_listener("idle", TOKEN)
				helpers.assert_eq(recovery_timers(world), 0, "case " .. index)
			end)
		end
	end)

	helpers.it("are tried again for the generation before the disable when the lease has none now", function()
		for _, status in ipairs({ in_phase("idle", nil), function() return "idle", nil end }) do
			with_lost_rules(status, function(_, armed) helpers.assert_eq(armed, 1) end)
		end
		with_disable({}, function(world, _, disable)
			world.lease.status = function() return "idle", nil end
			world.remap.regenerate = function(on_done) on_done(false, "deploy-failed"); return true end
			disable()
			world.calls.stop_callback(false, "stop-cli-failed")
			helpers.assert_eq(recovery_timers(world), 0, "no generation was ever known")
		end)
	end)

	helpers.it("keep their retry while their own generation is prepared again", function()
		with_lost_rules(in_phase("stopping", TOKEN), function(world)
			world.calls.phase_listener("prepared", TOKEN)
			helpers.assert_eq(recovery_timers(world), 1)
		end)
		with_lost_rules(in_phase("stopping", nil), function(world)
			world.calls.phase_listener("prepared", TOKEN)
			world.calls.phase_listener("idle", TOKEN)
			helpers.assert_eq(recovery_timers(world), 0, "another generation took over")
		end)
	end)
end)

helpers.describe("a disable replays the layout change it deferred", function()
	helpers.it("whether it completed, was refused, or had nothing to bring back", function()
		local cases = {
			{ {}, function(world) world.calls.stop_callback(true, "stopped") end },
			{ {}, function(world)
				world.calls.stop_callback(false, "stop-cli-failed")
				helpers.assert_eq(world.layout_replays(), 0, "the rules are not back yet")
				world.rollbacks[1](true, "ready")
			end },
			{ { initially_enabled = false }, function(world) world.calls.stop_callback(false, "stop-cli-failed") end },
		}
		for index, case in ipairs(cases) do
			case[1].layout_changes = true
			with_disable(case[1], function(world, answers, disable)
				disable()
				world.change_layout()
				case[2](world)
				helpers.assert_eq(#answers, 1, "case " .. index)
				helpers.assert_eq(world.layout_replays(), 1, "case " .. index)
			end)
		end
	end)
end)
