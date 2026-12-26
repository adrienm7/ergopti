--- tests/unit/keyboard/engine/enable_transaction/test_enable_refused.lua

--- ==============================================================================
--- MODULE: An Enable That Does Not Reach Its Rules
--- DESCRIPTION:
--- Turning « Ergopti uses Karabiner » on is answered as done only once the rules
--- run. Whatever fails on the way, the switch ends off in memory and on disk,
--- the generation is stopped once, and every caller is told why, once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- Turns the switch on in a bridge that has it off.
--- @param options table World options.
--- @param body function Receives the world and the recorded answers.
local function with_enable(options, body)
	options.initially_enabled = false
	World.with_world(options, function(world)
		local on_done, answers = World.recorder()
		body(world, answers, function() return world.remap.set_enabled(true, on_done) end)
	end)
end

--- Asserts the transition is over and the switch is off.
local function assert_off(world, label)
	helpers.assert_eq(world.remap.get_enabled(), false, label)
	helpers.assert_eq(world.remap.has_pending_settings_save(), false, label)
end

helpers.describe("turning Karabiner on, when the rules cannot be requested", function()
	helpers.it("names what the regeneration did, then stops its generation", function()
		local cases = {
			{ "regenerate-raised", function() error("generator lost") end },
			{ "regenerate-request-rejected", function() return false end },
			{ "deploy-failed", function(on_done) on_done(false, "deploy-failed"); return false end },
			{ "enable-failed", function(on_done) on_done(false); return true end },
			{ "ready", function(on_done) on_done(true, "ready"); return true end },
		}
		for _, case in ipairs(cases) do
			with_enable({}, function(world, answers, enable)
				world.remap.regenerate = case[2]
				helpers.assert_eq(enable(), true, case[1] .. ": the stop is still pending")
				helpers.assert_eq(world.calls.stop_reasons, { "integration_enable_failed" }, case[1])
				helpers.assert_eq(world.remap.has_pending_settings_save(), true, case[1])
				helpers.assert_eq(answers, {}, case[1])
				world.calls.finish_stop(true)
				helpers.assert_eq(answers, { { false, case[1] } })
				helpers.assert_eq(world.calls.save, 0, case[1])
				helpers.assert_eq(world.logged("error", "activation failed: " .. case[1]), 1)
				helpers.assert_eq(world.logged("error", "activation failed"), 1, case[1])
				assert_off(world, case[1])
			end)
		end
	end)

	helpers.it("answers no, and nothing stays pending, once the refusal has settled at once", function()
		with_enable({}, function(world, answers, enable)
			world.remap.regenerate = function() return false end
			world.lease.stop = function(_, on_done) on_done(true, "stopped"); return true end
			helpers.assert_eq(enable(), false)
			helpers.assert_eq(answers, { { false, "regenerate-request-rejected" } })
			assert_off(world)
			world.remap.regenerate = function() error("generator lost") end
			helpers.assert_eq(enable(), false)
			helpers.assert_eq(answers[2], { false, "regenerate-raised" })
			assert_off(world)
		end)
	end)

	helpers.it("a late or repeated regeneration answer changes nothing", function()
		with_enable({}, function(world, answers, enable)
			local late
			world.remap.regenerate = function(on_done) late = on_done; return true end
			helpers.assert_eq(enable(), true)
			late(false, "deploy-failed")
			late(false, "deploy-failed-again")
			helpers.assert_eq(world.calls.stop, 1)
			world.calls.finish_stop(true)
			late(true, "ready")
			helpers.assert_eq(answers, { { false, "deploy-failed" } })
			helpers.assert_eq(world.calls.stop, 1)
			assert_off(world)
		end)
	end)
end)

helpers.describe("turning Karabiner on, when its rules answer more than once", function()
	helpers.it("a regeneration that answers and then raises is refused once", function()
		with_enable({}, function(world, answers, enable)
			world.lease.stop = function(_, on_done)
				world.calls.stop = world.calls.stop + 1
				on_done(true, "stopped")
				return true
			end
			world.remap.regenerate = function(on_done) on_done(false, "deploy-failed"); error("generator lost") end
			helpers.assert_eq(enable(), false)
			helpers.assert_eq(answers, { { false, "deploy-failed" } })
			helpers.assert_eq(world.calls.stop, 1)
		end)
	end)

	helpers.it("a success that comes after the failure of saved rules is no success", function()
		with_enable({}, function(world, answers, enable)
			local regenerate, answer = world.remap.regenerate, nil
			world.remap.regenerate = function(on_done, ...)
				answer = on_done
				return regenerate(on_done, ...)
			end
			enable()
			world.calls.deliver_ready()
			helpers.assert_eq(world.remap.get_enabled(), true)
			answer(false, "resume-lost")
			answer(true, "resumed")
			helpers.assert_eq(answers, {})
			helpers.assert_eq(world.calls.saved_enabled, { true, false })
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			assert_off(world)
		end)
	end)
end)

helpers.describe("turning Karabiner on, when its generation cannot be stopped", function()
	helpers.it("still answers the caller, keeps the inputs, and says STOPPED was not proven", function()
		local cases = {
			{ "stop-raised", function() error("controller lost") end },
			{ "stop-request-rejected", function() return false end },
			{ "revoker-lost", function(_, on_done) on_done(false, "revoker-lost"); return true end },
		}
		for _, case in ipairs(cases) do
			with_enable({}, function(world, answers, enable)
				world.calls.fail_deploy = true
				world.lease.stop = case[2]
				local clears = world.calls.classifier_clears
				helpers.assert_eq(enable(), false, case[1])
				helpers.assert_eq(answers, { { false, "deploy-failed" } }, case[1])
				helpers.assert_eq(world.logged("error", "STOPPED was not proven: " .. case[1]), 1)
				helpers.assert_eq(world.calls.classifier_clears, clears, case[1])
				assert_off(world, case[1])
			end)
		end
	end)

	helpers.it("releases the inputs only on a proven stop, and only for its own", function()
		with_enable({}, function(world, answers, enable)
			enable()
			world.calls.deliver_ready()
			world.calls.lease_phase = "active"
			world.calls.resume_callback(false, "resume-lost")
			local clears, unbound = world.calls.classifier_clears, world.calls.unbound
			local stop = world.calls.stop_callback
			stop(true, "stopped")
			helpers.assert_eq(world.calls.classifier_clears, clears + 1)
			helpers.assert_eq(world.calls.unbound, unbound + 4, "the four window shortcuts")
			stop(true, "stopped again")
			helpers.assert_eq(world.calls.classifier_clears, clears + 1)
			helpers.assert_eq(#answers, 1)
		end)
	end)
end)

helpers.describe("turning Karabiner on, after the choice was saved", function()
	helpers.it("saves the switch off again when the rules do not start", function()
		with_enable({}, function(world, answers, enable)
			world.script_saves({ { true }, { true } })
			enable()
			world.calls.deliver_ready()
			helpers.assert_eq(world.remap.get_enabled(), true)
			world.calls.deliver_resumed(false, "resume-lost")
			helpers.assert_eq(world.remap.get_enabled(), false, "at once, not after the stop")
			helpers.assert_eq(world.saved, { true, false })
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.logged("error", "could not be persisted"), 0)
			assert_off(world)
		end)
	end)

	helpers.it("is off in memory even when that second save fails, and says so", function()
		with_enable({}, function(world, answers, enable)
			world.script_saves({ { true }, { false } })
			enable()
			world.calls.deliver_ready()
			world.calls.deliver_resumed(false, "resume-lost")
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.logged("error", "enabled=false could not be persisted"), 1)
			helpers.assert_eq(world.logged("error", "preference could not be persisted: false"), 1)
			assert_off(world)
		end)
	end)

	helpers.it("a save that raises refuses the enable and names the error", function()
		with_enable({}, function(world, answers, enable)
			world.config.save_user_config = function() error("disk gone") end
			enable()
			world.calls.deliver_ready()
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, "persistence-failed" } })
			helpers.assert_eq(world.logged("error", "disk gone"), 1)
			assert_off(world)
		end)
	end)

	helpers.it("a stop the user asked for is no failure in the log", function()
		local superseded = require("keyboard.adapters.karabiner.lease_contract").STOPPED_BEFORE_READY
		with_enable({}, function(world, answers, enable)
			enable()
			world.calls.deliver_ready(false, superseded)
			world.calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, superseded } })
			helpers.assert_eq(world.logged("error", "activation failed"), 0)
		end)
	end)

	helpers.it("a deferred layout change is replayed once the switch settles", function()
		with_enable({ layout_changes = true }, function(world, answers, enable)
			world.calls.fail_deploy = true
			enable()
			world.change_layout()
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(world.layout_replays(), 1)
			helpers.assert_eq(world.calls.timers[#world.calls.timers].delay, 0)
		end)
		with_enable({ layout_changes = true }, function(world, answers, enable)
			local ready
			world.remap.regenerate = function(on_done) ready = on_done; return true end
			enable()
			world.change_layout()
			ready(false, "deploy-failed")
			helpers.assert_eq(world.layout_replays(), 0, "not before the stop is proven")
			world.calls.stop_callback(false, "revoker-lost")
			helpers.assert_eq(world.layout_replays(), 1)
			helpers.assert_eq(#answers, 1)
		end)
	end)
end)
