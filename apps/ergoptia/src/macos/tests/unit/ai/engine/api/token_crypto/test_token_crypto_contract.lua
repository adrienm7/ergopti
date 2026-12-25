--- tests/unit/ai/engine/api/token_crypto/test_token_crypto_contract.lua

--- ==============================================================================
--- MODULE: API Token Crypto — Public Contract
--- DESCRIPTION:
--- What each public call sends to the signed launcher and what it hands back:
--- admitted inputs, argument vectors, reference parsing, results and reasons.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.token_crypto.world")

--- Requires a refused or immediate operation: no port ran, and cancel() is settled.
--- @param world table
--- @param operation table
local function expect_no_native_work(world, operation)
	world.expect_steps("")
	helpers.assert_eq(world.resolutions, 0, "the launcher is not even resolved")
	helpers.assert_eq(operation.cancel(), true, "nothing remains to cancel")
end

--- Requires one spawn of the launcher with exactly this argument vector.
--- @param world table
--- @param flag string
--- @param entry_id string
local function expect_argv(world, flag, entry_id)
	helpers.assert_eq(#world.tasks, 1)
	local task = world.tasks[1]
	helpers.assert_eq(task.executable, World.LAUNCHER)
	helpers.assert_eq(#task.args, 2)
	helpers.assert_eq(task.args[1], flag)
	helpers.assert_eq(task.args[2], entry_id)
	helpers.assert_eq(task.extra.n, 0, "no streaming callback: stdin closes by itself")
end

helpers.describe("token_crypto contract: references", function()
	helpers.it("recognises only a prefixed, non-empty reference", function()
		World.run(nil, function(world)
			for _, case in ipairs({
				{ "keychain:a", true }, { "keychain:entry", true }, { "keychain:", false }, { "keychain", false },
				{ "Keychain:entry", false }, { "sk-keychain:entry", false }, { "sk-a-long-clear-token", false },
				{ "", false }, { 12345678901, false }, { {}, false }, { nil, false, n = 2 },
			}) do
				helpers.assert_eq(world.crypto.is_encrypted(case[1]), case[2], tostring(case[1]))
			end
		end)
	end)
end)

helpers.describe("token_crypto contract: write", function()
	for label, case in pairs({
		["a nil id"] = { nil, "secret" }, ["a table id"] = { {}, "secret" }, ["an empty id"] = { "", "secret" },
		["a nil token"] = { "entry", nil }, ["a numeric token"] = { "entry", 12 }, ["an empty token"] = { "entry", "" },
	}) do
		helpers.it("refuses " .. label, function()
			World.run(nil, function(world)
				local operation = world.crypto.encrypt_async(case[1], case[2], world.receive)
				world.expect_delivery(false, nil, "invalid_input")
				expect_no_native_work(world, operation)
			end)
		end)
	end

	helpers.it("hands an existing reference back without writing it", function()
		World.run(nil, function(world)
			local operation = world.crypto.encrypt_async("entry", "keychain:other", world.receive)
			world.expect_delivery(true, "keychain:other", nil)
			expect_no_native_work(world, operation)
		end)
	end)

	helpers.it("sends the secret on stdin and returns the entry's reference", function()
		World.run(nil, function(world)
			world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.expect_steps("spawn input arm start")
			expect_argv(world, "--keychain-token-write", "entry")
			helpers.assert_eq(#world.tasks[1].inputs, 1)
			helpers.assert_eq(world.tasks[1].inputs[1], "sk-secret")
			helpers.assert_eq(world.timers[1].delay, World.DEADLINE_SEC)
			helpers.assert_eq(#world.calls, 0, "nothing is published before the launcher answers")
			world.tasks[1].done(0, "", "")
			world.expect_delivery(true, "keychain:entry", nil)
			world.expect_steps("disarm")
			world.expect_logs({})
		end)
	end)

	helpers.it("reports a refused write with its exit and stderr", function()
		World.run(nil, function(world)
			world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.tasks[1].done(51, "", "denied")
			world.expect_delivery(false, nil, "security_failed")
			world.expect_logs({ "error: write failed for entry 'entry' (reason=nil, rc=51): denied" })
		end)
	end)

	helpers.it("reports the reason of a write that never ran", function()
		World.run({ on_start = function() return false end }, function(world)
			world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.expect_delivery(false, nil, "launch_failed")
			helpers.assert_eq(world.logs[#world.logs],
				"error: Keychain token write failed for entry 'entry' (reason=launch_failed, rc=nil): ")
		end)
	end)
end)

helpers.describe("token_crypto contract: read", function()
	for label, stored in pairs({ ["a table"] = {}, ["a number"] = 4, ["an empty field"] = "", ["false"] = false }) do
		helpers.it("refuses " .. label, function()
			World.run(nil, function(world)
				local operation = world.crypto.decrypt_async(stored, world.receive)
				world.expect_delivery(false, nil, "invalid_input")
				expect_no_native_work(world, operation)
			end)
		end)
	end

	helpers.it("hands legacy cleartext back unchanged", function()
		World.run(nil, function(world)
			local operation = world.crypto.decrypt_async("sk-legacy\n", world.receive)
			world.expect_delivery(true, "sk-legacy\n", nil)
			expect_no_native_work(world, operation)
		end)
	end)

	helpers.it("asks for the exact entry, without stdin", function()
		World.run(nil, function(world)
			world.crypto.decrypt_async("keychain:keychain:x", world.receive)
			world.expect_steps("spawn arm start")
			expect_argv(world, "--keychain-token-read", "keychain:x")
			helpers.assert_eq(world.timers[1].delay, World.DEADLINE_SEC)
		end)
	end)

	for label, case in pairs({
		["a bare key"] = { "sk-key", "sk-key" }, ["a key and its line ends"] = { "sk-key\n\n", "sk-key" },
		["a key holding a line end"] = { "sk\nkey\n", "sk\nkey" },
	}) do
		helpers.it("strips only the final line ends of " .. label, function()
			World.run(nil, function(world)
				world.crypto.decrypt_async("keychain:entry", world.receive)
				world.tasks[1].done(0, case[1], "")
				world.expect_delivery(true, case[2], nil)
				world.expect_logs({})
			end)
		end)
	end

	for label, stdout in pairs({ ["nothing"] = "", ["only line ends"] = "\n\n", ["no text"] = false }) do
		helpers.it("fails a successful read that printed " .. label, function()
			World.run(nil, function(world)
				world.crypto.decrypt_async("keychain:entry", world.receive)
				world.tasks[1].done(0, stdout, "")
				world.expect_delivery(false, nil, "security_failed")
				world.expect_logs({ "error: read failed for entry 'entry' (reason=nil, rc=0): " })
			end)
		end)
	end
end)

helpers.describe("token_crypto contract: failed reads", function()
	helpers.it("never publishes what a failed read printed", function()
		World.run(nil, function(world)
			world.crypto.decrypt_async("keychain:entry", world.receive)
			world.tasks[1].done(70, "partial", "denied")
			world.expect_delivery(false, nil, "security_failed")
			world.expect_logs({ "error: read failed for entry 'entry' (reason=nil, rc=70): denied" })
		end)
	end)

	helpers.it("names an absent item, as a warning", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.crypto.ABSENT_EXIT_CODE, 69)
			world.crypto.decrypt_async("keychain:entry", world.receive)
			world.tasks[1].done(69, "", "")
			world.expect_delivery(false, nil, "absent")
			world.expect_logs({ "warn: no key for entry 'entry'" })
		end)
	end)

	helpers.it("reports the reason of a read that never ran", function()
		World.run({ on_start = function() return false end }, function(world)
			world.crypto.decrypt_async("keychain:entry", world.receive)
			world.expect_delivery(false, nil, "launch_failed")
			helpers.assert_eq(world.logs[#world.logs],
				"error: Keychain token read failed for entry 'entry' (reason=launch_failed, rc=nil): ")
		end)
	end)
end)

helpers.describe("token_crypto contract: delete", function()
	for label, entry_id in pairs({ ["a table id"] = {}, ["an empty id"] = "", ["false"] = false }) do
		helpers.it("refuses " .. label, function()
			World.run(nil, function(world)
				local operation = world.crypto.delete_async(entry_id, world.receive)
				world.expect_delivery(false, "invalid_input")
				expect_no_native_work(world, operation)
			end)
		end)
	end

	helpers.it("deletes the exact entry, without stdin", function()
		World.run(nil, function(world)
			world.crypto.delete_async("entry", world.receive)
			world.expect_steps("spawn arm start")
			expect_argv(world, "--keychain-token-delete", "entry")
			world.tasks[1].done(0, "", "")
			world.expect_delivery(true, nil)
			world.expect_logs({})
		end)
	end)

	helpers.it("reports a refused deletion with its exit and stderr", function()
		World.run(nil, function(world)
			world.crypto.delete_async("entry", world.receive)
			world.tasks[1].done(1, "", "denied")
			world.expect_delivery(false, "security_failed")
			world.expect_logs({ "error: delete failed for entry 'entry' (reason=nil, rc=1): denied" })
		end)
	end)

	helpers.it("reports the reason of a deletion that never ran", function()
		World.run({ on_start = function() return false end }, function(world)
			world.crypto.delete_async("entry", world.receive)
			world.expect_delivery(false, "launch_failed")
			helpers.assert_eq(world.logs[#world.logs],
				"error: Keychain token delete failed for entry 'entry' (reason=launch_failed, rc=nil): ")
		end)
	end)

	helpers.it("waits for a dispatched deletion before it reports its cancellation", function()
		World.run(nil, function(world)
			local operation = world.crypto.delete_async("entry", world.receive)
			local settled, state = operation.cancel()
			helpers.assert_eq(settled, false)
			helpers.assert_eq(state, "pending")
			world.expect_steps("spawn arm start")
			world.tasks[1].done(0, "", "")
			world.expect_delivery(false, "cancelled")
		end)
	end)
end)

helpers.describe("token_crypto contract: the caller's callback", function()
	helpers.it("runs without a callback", function()
		World.run(nil, function(world)
			world.crypto.delete_async("", nil)
			world.crypto.delete_async("entry", nil)
			world.tasks[1].done(0, "", "")
			world.expect_logs({})
			world.expect_steps("spawn arm start disarm")
		end)
	end)

	helpers.it("logs a raise of the callback under its operation", function()
		World.run(nil, function(world)
			world.crypto.delete_async("", function() error("consumer exploded") end)
			world.expect_logs({ "error: Keychain token delete callback raised: " })
			world.crypto.delete_async("entry", function() error("consumer exploded") end)
			world.tasks[1].done(0, "", "")
			helpers.assert_true(world.logs[1]:find("consumer exploded", 1, true) ~= nil, world.logs[1])
			world.expect_logs({ "error: Keychain token delete result callback raised: " })
		end)
	end)
end)
