--- tests/unit/keyboard/engine/enable_transaction/test_disable_file_recovery.lua

--- ==============================================================================
--- MODULE: Giving The Settings File Back After A Failed Disable
--- DESCRIPTION:
--- A disable whose save touched the settings file without completing owes it its
--- previous content, then owes the user their rules back. The file is restored
--- first, a rollback that fails is fenced before another one starts, and a quit
--- stops the rules, restores the file and starts nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- Fails the save of one disable, its publication left with a receipt.
--- @param body function Receives the world, the recorded answers and the receipt.
local function with_owed_disable(body)
	World.with_world({}, function(world)
		local file = { path = "/remap/tap_hold.toml", candidate = "OFF", source = { status = "ok", content = "ON" } }
		world.script_saves({ { false, file } })
		world.rollbacks = {}
		world.remap.regenerate = function(on_done)
			world.rollbacks[#world.rollbacks + 1] = on_done
			return true
		end
		local on_done, answers = World.recorder()
		helpers.assert_eq(world.remap.set_enabled(false, on_done), true)
		world.calls.stop_callback(true, "stopped")
		body(world, answers, file)
	end)
end

--- Lets the file be restored, which starts the rollback.
local function restore(world)
	world.inverse.restores = true
	return world.remap.retry_settings_recovery()
end

--- Asserts the disable still owes something: switch on, nobody answered.
local function assert_owed(world, answers, label)
	helpers.assert_eq(world.remap.get_enabled(), true, label)
	helpers.assert_eq(world.remap.has_pending_settings_save(), true, label)
	helpers.assert_eq(answers, {}, label)
end

--- Asserts the disable was refused once and nothing is owed any more.
local function assert_refused(world, answers, label)
	helpers.assert_eq(answers, { { false, "persistence-failed-after-STOPPED" } }, label)
	helpers.assert_eq(world.remap.get_enabled(), true, label)
	helpers.assert_eq(world.remap.has_pending_settings_save(), false, label)
end

--- Asks for a quit and returns its answer and its callback's.
local function quit(world)
	local on_done, answers = World.recorder()
	return world.remap.revoke("quit", on_done), answers
end

helpers.describe("a failed disable that touched the settings file", function()
	helpers.it("restores the file before it brings the rules back", function()
		with_owed_disable(function(world, answers, file)
			helpers.assert_eq(world.inverse.attempts, 1)
			helpers.assert_true(rawequal(world.inverse.file, file))
			helpers.assert_eq(world.rollbacks, {}, "no rules over a file not restored")
			assert_owed(world, answers)
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.inverse.attempts, 2)

			helpers.assert_eq(restore(world), false, "the rules are not back yet")
			helpers.assert_eq(#world.rollbacks, 1)
			assert_owed(world, answers)
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(#world.rollbacks, 1, "one rollback at a time")
			helpers.assert_eq(world.inverse.attempts, 3, "a restored file is left alone")
			world.rollbacks[1](true, "ready")
			assert_refused(world, answers)
			world.rollbacks[1](true, "again")
			helpers.assert_eq(#answers, 1)
		end)
	end)

	helpers.it("a second request to disable shares the debt and takes it up again", function()
		with_owed_disable(function(world, answers)
			world.inverse.restores = true
			local on_done, joined = World.recorder()
			local opposite, opposite_answers = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(true, opposite), false)
			helpers.assert_eq(opposite_answers, { { false, "transition-in-progress" } })
			helpers.assert_eq(world.rollbacks, {})
			helpers.assert_eq(world.remap.set_enabled(false, on_done), true)
			helpers.assert_eq(#world.rollbacks, 1)
			world.rollbacks[1](true, "ready")
			helpers.assert_eq(joined, answers)
			assert_refused(world, answers)
		end)
	end)

	helpers.it("answers at once when the rules come back at once", function()
		with_owed_disable(function(world, answers)
			world.remap.regenerate = function(on_done) on_done(true, "ready"); return true end
			helpers.assert_eq(restore(world), true)
			assert_refused(world, answers)
		end)
	end)
end)

helpers.describe("a rollback that fails while the file was owed", function()
	helpers.it("is fenced before the next one, and its late answer is ignored", function()
		with_owed_disable(function(world, answers)
			restore(world)
			world.rollbacks[1](false, "deploy-failed")
			assert_owed(world, answers)
			helpers.assert_eq(world.logged("error", "remains owned before READY: deploy-failed"), 1)
			helpers.assert_eq(world.calls.stop, 1, "nothing is fenced until it is taken up again")

			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.calls.stop_reasons[2], "enabled_publication_recovery_failed")
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.calls.stop, 2, "one fence at a time")
			helpers.assert_eq(#world.rollbacks, 1)
			local fence = world.calls.stop_callback
			fence(true, "stopped")
			helpers.assert_eq(#world.rollbacks, 2)
			fence(true, "stopped again")
			world.rollbacks[1](true, "late")
			helpers.assert_eq(#world.rollbacks, 2)
			assert_owed(world, answers)
			world.rollbacks[2](true, "ready")
			assert_refused(world, answers)
		end)
	end)

	helpers.it("a fence that is refused is asked again, and only its own answer counts", function()
		with_owed_disable(function(world, answers)
			restore(world)
			world.rollbacks[1](false, "deploy-failed")
			local stop = world.lease.stop
			for _, broken in ipairs({ function() error("controller lost") end, function() return false end }) do
				world.lease.stop = broken
				helpers.assert_eq(world.remap.retry_settings_recovery(), false)
				assert_owed(world, answers)
			end
			world.lease.stop = stop
			world.remap.retry_settings_recovery()
			local first = world.calls.stop_callback
			helpers.assert_eq(world.calls.stop, 2)
			first(false, "revoker-lost")
			helpers.assert_eq(#world.rollbacks, 1)
			world.remap.retry_settings_recovery()
			helpers.assert_eq(world.calls.stop, 3)
			first(true, "late")
			helpers.assert_eq(#world.rollbacks, 1)
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(#world.rollbacks, 2)
			world.rollbacks[2](true, "ready")
			assert_refused(world, answers)
		end)
	end)

	helpers.it("settles in one retry when the fence and the rules answer at once", function()
		with_owed_disable(function(world, answers)
			restore(world)
			world.rollbacks[1](false, "deploy-failed")
			world.lease.stop = function(_, on_done) on_done(true, "stopped"); return true end
			world.remap.regenerate = function(on_done) on_done(true, "ready"); return true end
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			assert_refused(world, answers)
		end)
	end)

	helpers.it("raising or refused, it keeps the debt too", function()
		for _, broken in ipairs({ function() error("generator lost") end, function() return false end }) do
			with_owed_disable(function(world, answers)
				world.remap.regenerate = broken
				helpers.assert_eq(restore(world), false)
				assert_owed(world, answers)
				helpers.assert_eq(world.remap.retry_settings_recovery(), false)
				helpers.assert_eq(world.calls.stop_reasons[2], "enabled_publication_recovery_failed")
			end)
		end
	end)
end)

helpers.describe("a quit while a failed disable owes the settings file", function()
	helpers.it("waits for its own stop and the file, then starts no rules", function()
		with_owed_disable(function(world, answers)
			local accepted, quit_answers = quit(world)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(quit_answers, { { false, "enabled-publication-recovery-pending" } })
			helpers.assert_eq(world.calls.stop_reasons[2], "enabled_publication_lifecycle")
			world.inverse.restores = true
			helpers.assert_eq(quit(world), false)
			helpers.assert_eq(world.calls.stop, 2, "one stop at a time")
			helpers.assert_eq(world.inverse.attempts, 1, "no restore before the stop")
			assert_owed(world, answers)
			world.calls.stop_callback(true, "stopped")
			assert_refused(world, answers)
			helpers.assert_eq(world.rollbacks, {})
			helpers.assert_eq(quit(world), true)
		end)
	end)

	helpers.it("after a proven stop, only the restore is tried again", function()
		with_owed_disable(function(world, answers)
			quit(world)
			world.calls.stop_callback(true, "stopped")
			assert_owed(world, answers, "the restore was refused")
			world.inverse.restores = true
			helpers.assert_eq(quit(world), true)
			helpers.assert_eq(world.calls.stop_reasons[3], "quit")
			assert_refused(world, answers)
		end)
	end)

	helpers.it("asks again for a stop that was refused, and ignores the old answer", function()
		with_owed_disable(function(world, answers)
			world.inverse.restores = true
			local stop = world.lease.stop
			for _, broken in ipairs({ function() error("controller lost") end, function() return false end }) do
				world.lease.stop = broken
				helpers.assert_eq(quit(world), false)
			end
			world.lease.stop = stop
			quit(world)
			local first = world.calls.stop_callback
			first(false, "revoker-lost")
			assert_owed(world, answers)
			quit(world)
			helpers.assert_eq(world.calls.stop, 3)
			first(true, "late")
			assert_owed(world, answers)
			world.calls.stop_callback(true, "stopped")
			assert_refused(world, answers)
		end)
	end)
end)

helpers.describe("a quit that finds a failed disable half way", function()
	helpers.it("goes through at once when the stop settles at once", function()
		with_owed_disable(function(world, answers)
			world.inverse.restores = true
			world.lease.stop = function(_, on_done) on_done(true, "stopped"); return true end
			helpers.assert_eq(quit(world), true)
			assert_refused(world, answers)
			helpers.assert_eq(world.rollbacks, {})
		end)
	end)

	helpers.it("takes over a rollback on its way, whose answer no longer counts", function()
		with_owed_disable(function(world, answers)
			restore(world)
			helpers.assert_eq(quit(world), false)
			world.rollbacks[1](true, "ready")
			assert_owed(world, answers)
			world.calls.stop_callback(true, "stopped")
			assert_refused(world, answers)
			helpers.assert_eq(#world.rollbacks, 1)
		end)
	end)
end)

helpers.describe("a quit beside a regeneration someone else asked for", function()
	helpers.it("leaves that regeneration to its own answer", function()
		World.with_world({}, function(world)
			world.calls.lease_phase = "prepared"
			local on_built, built = World.recorder()
			helpers.assert_eq(world.remap.regenerate(on_built), true)
			world.script_saves({ { false, { path = "/remap/tap_hold.toml", candidate = "OFF",
				source = { status = "ok", content = "ON" } } } })
			world.remap.set_enabled(false)
			world.calls.stop_callback(true, "stopped")
			quit(world)
			helpers.assert_eq(built, {}, "the failed disable owns only its own rollback")
		end)
	end)
end)

helpers.describe("an answer that comes twice or too late for the file still owed", function()
	helpers.it("a rollback refused before it answered does not end the next one", function()
		with_owed_disable(function(world, answers)
			local held
			world.remap.regenerate = function(on_done) held = on_done; return false end
			restore(world)
			local late = held
			world.remap.regenerate = function(on_done) held = on_done; return true end
			world.remap.retry_settings_recovery()
			world.calls.stop_callback(true, "stopped")
			late(true, "late")
			assert_owed(world, answers)
			held(true, "ready")
			assert_refused(world, answers)
		end)
	end)

	helpers.it("a rollback that failed cannot succeed afterwards", function()
		with_owed_disable(function(world, answers)
			restore(world)
			world.rollbacks[1](false, "deploy-failed")
			world.rollbacks[1](true, "ready")
			assert_owed(world, answers)
		end)
	end)

	helpers.it("a stop, once refused, counts no more, for the rollback as for a quit", function()
		for _, asks in ipairs({ function(world) world.remap.retry_settings_recovery() end, quit }) do
			with_owed_disable(function(world, answers)
				restore(world)
				world.rollbacks[1](false, "deploy-failed")
				local stop, held = world.lease.stop, nil
				world.lease.stop = function(_, on_done) held = on_done; return false end
				asks(world)
				local late = held
				world.lease.stop = stop
				asks(world)
				late(true, "late")
				helpers.assert_eq(#world.rollbacks, 1)
				assert_owed(world, answers)
				local pending = world.calls.stop_callback
				pending(false, "revoker-lost")
				pending(true, "stopped")
				helpers.assert_eq(#world.rollbacks, 1)
				assert_owed(world, answers)
			end)
		end
	end)
end)

helpers.describe("the rules a quit cut short", function()
	helpers.it("do not start from the late answer of their rollback", function()
		World.with_world({}, function(world)
			world.script_saves({ { false, { path = "/remap/tap_hold.toml", candidate = "OFF",
				source = { status = "ok", content = "ON" } } } })
			world.inverse.restores = true
			world.remap.set_enabled(false)
			world.calls.finish_stop(true)
			helpers.assert_eq(world.calls.start_paused, 1, "the reproduction must start the rollback")
			quit(world)
			world.calls.finish_stop(true)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			world.calls.deliver_ready()
			helpers.assert_eq(world.calls.lease_bound_starts, 0)
			helpers.assert_eq(world.calls.resume_prepared or 0, 0)
		end)
	end)
end)
