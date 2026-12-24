--- tests/unit/ai/engine/api/token_crypto/test_token_crypto_acquisition.lua

--- ==============================================================================
--- MODULE: API Token Crypto — Acquisition Failures
--- DESCRIPTION:
--- Each step before a running launcher (resolution, construction, stdin,
--- deadline, start) refused, raised or answered early: one terminal, the exact
--- cleanup, and no later step.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.token_crypto.world")

local function explode() error("port exploded") end
local function refuse() return false end

--- Requires the handle of an ended operation: cancelling it is settled and silent.
--- @param world table
--- @param operation table
local function expect_ended(world, operation)
	world.steps = {}
	local settled, state = operation.cancel()
	helpers.assert_eq(settled, true)
	helpers.assert_eq(state, "settled")
	world.expect_steps("")
	helpers.assert_eq(#world.calls, 1, "cancelling an ended operation publishes nothing")
end

helpers.describe("token_crypto acquisition: launcher", function()
	for label, case in pairs({
		["raises"] = { explode, "port exploded" },
		["finds nothing"] = { function() return nil, "helper missing" end, "helper missing" },
		["answers an empty path"] = { function() return "", "empty path" end, "empty path" },
		["answers something else than a path"] = { function() return {}, "not a path" end, "not a path" },
	}) do
		helpers.it("stops when the resolver " .. label, function()
			World.run({ on_resolve = case[1] }, function(world)
				local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
				world.expect_delivery(false, nil, "helper_unavailable")
				world.expect_steps("")
				helpers.assert_true(world.logs[1]:find(case[2], 1, true) ~= nil, world.logs[1])
				world.expect_logs({ "error: Keychain token read launcher helper resolution failed: ",
					"error: reason=helper_unavailable" })
				expect_ended(world, operation)
			end)
		end)
	end
end)

helpers.describe("token_crypto acquisition: construction", function()
	for label, case in pairs({
		["raises"] = { explode, "port exploded" }, ["returns nothing"] = { function() return nil end, "nil" },
		["returns false"] = { refuse, "false" },
	}) do
		helpers.it("stops when the runner " .. label, function()
			World.run({ on_spawn = case[1] }, function(world)
				local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
				world.expect_delivery(false, nil, "launch_failed")
				world.expect_steps("spawn")
				helpers.assert_true(world.logs[1]:find(case[2], 1, true) ~= nil, world.logs[1])
				world.expect_logs({ "error: Keychain token write task construction failed: ",
					"error: reason=launch_failed" })
				expect_ended(world, operation)
			end)
		end)
	end

	helpers.it("retires a task that completed while it was built, and starts nothing", function()
		World.run({ on_spawn = function(task)
			task.done(0, "early", "")
			return task
		end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(true, "early", nil)
			world.expect_steps("spawn terminate")
			expect_ended(world, operation)
		end)
	end)
end)

helpers.describe("token_crypto acquisition: stdin", function()
	for label, case in pairs({
		["raises"] = { explode, "port exploded" }, ["refuses"] = { refuse, "false" },
		["does not confirm"] = { function() return "queued" end, "queued" },
	}) do
		helpers.it("stops when the task " .. label .. " the secret", function()
			World.run({ on_input = case[1] }, function(world)
				local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
				world.expect_delivery(false, nil, "input_failed")
				world.expect_steps("spawn input terminate")
				helpers.assert_true(world.logs[1]:find(case[2], 1, true) ~= nil, world.logs[1])
				world.expect_logs({ "error: Keychain token write stdin setup failed: ", "error: reason=input_failed" })
				world.tasks[1].done(0, "", "")
				helpers.assert_eq(#world.calls, 1, "a late exit is discarded")
				expect_ended(world, operation)
			end)
		end)
	end

	helpers.it("keeps its own reason when the retired task exits at once", function()
		World.run({ on_input = refuse, on_terminate = function(task)
			task.done(0, "", "")
			return true, "settled"
		end }, function(world)
			local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.expect_delivery(false, nil, "input_failed")
			expect_ended(world, operation)
		end)
	end)
end)

helpers.describe("token_crypto acquisition: deadline", function()
	helpers.it("stops when the scheduler raises", function()
		World.run({ on_after = explode }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(false, nil, "deadline_failed")
			world.expect_steps("spawn arm terminate")
			helpers.assert_true(world.logs[1]:find("port exploded", 1, true) ~= nil, world.logs[1])
			world.expect_logs({ "error: Keychain token read deadline could not be armed: ",
				"error: reason=deadline_failed" })
			expect_ended(world, operation)
		end)
	end)

	-- The refusal's own value is not in the line: only the failed step is pinned.
	for label, case in pairs({ ["refuses"] = { false, "" }, ["does not confirm"] = { "armed", "armed" } }) do
		helpers.it("stops and retires the handle when the scheduler " .. label, function()
			World.run({ on_after = function(handle) return handle, case[1] end }, function(world)
				local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
				world.expect_delivery(false, nil, "deadline_failed")
				world.expect_steps("spawn arm terminate disarm")
				helpers.assert_eq(world.timers[1].cancels, 1)
				world.expect_logs({ "error: deadline could not be armed: " .. case[2],
					"error: reason=deadline_failed" })
				expect_ended(world, operation)
			end)
		end)
	end

	helpers.it("keeps its own reason when the retired task exits at once", function()
		World.run({ on_after = function(handle) return handle, false end, on_terminate = function(task)
			task.done(0, "late", "")
			return true, "settled"
		end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(false, nil, "deadline_failed")
			expect_ended(world, operation)
		end)
	end)

	helpers.it("keeps the answer of a task that completed while the deadline was armed", function()
		World.run(nil, function(world)
			world.on_after = function(handle)
				world.tasks[1].done(0, "early", "")
				helpers.assert_eq(#world.calls, 0, "nothing is published before the handle is known")
				return handle, true
			end
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(true, "early", nil)
			world.expect_steps("spawn arm disarm")
			world.expect_logs({})
			expect_ended(world, operation)
		end)
	end)

	helpers.it("never starts after a deadline that fired while it was armed", function()
		World.run({ on_after = function(handle)
			handle.fire()
			return handle, true
		end }, function(world)
			local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.expect_delivery(false, nil, "timeout")
			world.expect_steps("spawn input arm terminate disarm")
			world.expect_logs({ "error: Keychain token write timed out after 7.500 seconds.",
				"error: reason=timeout" })
			expect_ended(world, operation)
		end)
	end)
end)

helpers.describe("token_crypto acquisition: start", function()
	for label, case in pairs({
		["raises"] = { explode, "port exploded" }, ["refuses"] = { refuse, "false" },
		["does not confirm"] = { function() return "launched" end, "launched" },
	}) do
		helpers.it("stops when the task " .. label, function()
			World.run({ on_start = case[1] }, function(world)
				local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
				world.expect_delivery(false, nil, "launch_failed")
				world.expect_steps("spawn input arm start terminate disarm")
				helpers.assert_true(world.logs[1]:find(case[2], 1, true) ~= nil, world.logs[1])
				world.expect_logs({ "error: Keychain token write task launch failed: ", "error: reason=launch_failed" })
				world.tasks[1].done(0, "", "")
				helpers.assert_eq(#world.calls, 1, "a late exit is discarded")
				expect_ended(world, operation)
			end)
		end)
	end

	helpers.it("keeps its own reason when the retired task exits at once", function()
		World.run({ on_start = refuse, on_terminate = function(task)
			task.done(0, "late", "")
			return true, "settled"
		end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(false, nil, "launch_failed")
			expect_ended(world, operation)
		end)
	end)

	helpers.it("publishes once a task that completes during its start", function()
		World.run({ on_start = function(task)
			task.done(0, "early", "")
			return true
		end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(true, "early", nil)
			world.expect_steps("spawn arm start disarm")
			expect_ended(world, operation)
		end)
	end)
end)
