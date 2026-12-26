--- tests/unit/ai/engine/remote/test_api_state_reports.lua

--- ==============================================================================
--- MODULE: What a remote API save reports
--- DESCRIPTION:
--- A refused store operation is named in the log, a caller that asked for no
--- answer is no error, a write that was stopped publishes nothing when it
--- answers late, and a boot timer that was replaced is left to its successor.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, state, with_core = Fixture.entry, Fixture.state, Fixture.with_core

--- A store holding entry "a" under its own Keychain account.
local function saved_store()
	return { [Fixture.STATE_KEY] = state({ entry("a", "keychain:a") }, "a") }
end

--- Refuses one operation on one key, every time.
local function refusing(operation, name)
	return function(op, key) return op == operation and key == name end
end

helpers.describe("a refused settings operation", function()
	helpers.it("names the write and the rollback the store refused", function()
		with_core({ store = saved_store() }, function(_, world)
			world.refuse = refusing("set", Fixture.STATE_KEY)
			world.set_remote({ entry("a", "keychain:a") }, "")
			Fixture.assert_result(world.persist(), false, "settings_readback_failed", false)
			helpers.assert_eq(world.logged("error", "API settings write raised: "), 1)
			helpers.assert_eq(world.logged("error", "API settings rollback raised: "), 1)
			helpers.assert_eq(world.logged("error", "set returned false"), 2)
		end)
	end)

	for key, detail in pairs({
		[Fixture.LEGACY_ENTRIES_KEY] = "entries clear returned false",
		[Fixture.LEGACY_ACTIVE_KEY] = "active-id clear returned false",
	}) do
		helpers.it("names the older key it could not erase: " .. key, function()
			with_core({}, function(_, world)
				world.refuse = refusing("delete", key)
				world.set_remote({}, "")
				Fixture.assert_result(world.persist(), false, "legacy_cleanup_failed", true)
				helpers.assert_eq(world.logged("error", detail), 1)
			end)
		end)
	end
end)

helpers.describe("a caller that asks for no answer", function()
	helpers.it("saves without an error in the log", function()
		with_core({}, function(core, world)
			world.set_remote({}, "")
			core.persist_api_entries()
			helpers.assert_eq(world.store[Fixture.STATE_KEY], state({}, ""))
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("detects the backend, twice, without an error in the log", function()
		with_core({}, function(core, world)
			local answers = {}
			world.hs.timer.secondsSinceEpoch = function() return 1000 end
			world.hs.http.asyncGet = function(_, _, answer) answers[#answers + 1] = answer end
			core.auto_detect_backend()
			for _, answer in ipairs(answers) do answer(0, "") end
			core.auto_detect_backend()
			helpers.assert_eq(#answers, 2, "the second call answers from the first")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)
end)

helpers.describe("a Keychain write stopped for a newer save", function()
	for label, answer in pairs({
		success = function(job) job.succeed() end,
		failure = function(job) job.fail("late") end,
	}) do
		helpers.it("publishes nothing when it answers late with a " .. label, function()
			with_core({ store = saved_store() }, function(_, world)
				world.cancel_encrypt = function() return true end
				world.set_remote({ entry("b", "secret") }, "b")
				local first = world.persist()
				world.set_remote({ entry("a", "keychain:a") }, "a")
				Fixture.assert_result(world.persist(), true, nil, true)
				Fixture.assert_result(first, false, "superseded", false)
				local kept, deletes = world.store[Fixture.STATE_KEY], #world.deletes
				answer(world.encrypts[1])
				helpers.assert_eq(world.store[Fixture.STATE_KEY], kept)
				helpers.assert_eq({ #first, #world.deletes }, { 1, deletes })
			end)
		end)
	end
end)

helpers.describe("a boot timer whose arming was refused", function()
	helpers.it("is left to the bootstrap that started while it was being stopped", function()
		with_core({}, function(core, world)
			local nested
			world.after_mode = "debt"
			world.during_cancel = function(handle)
				handle.timer = nil
				nested = core.start_background_network_bootstrap()
			end
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(core.configuration_idle(), false, "the newer timer keeps its owner")
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_eq(#world.timers, 3, "nothing is armed beside it")
		end)
	end)
end)
