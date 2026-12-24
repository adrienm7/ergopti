--- tests/unit/ai/engine/api/token_crypto/test_token_crypto_settlement.lua

--- ==============================================================================
--- MODULE: API Token Crypto — Deadline, Cancellation and Settlement
--- DESCRIPTION:
--- A running operation ends once: by its exit, its deadline or its owner. A
--- refused stop of the process or of the deadline keeps the result private until
--- the native side is proven settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.token_crypto.world")

--- Requires the two results of one cancel().
--- @param operation table
--- @param settled boolean
--- @param state string
local function expect_cancel(operation, settled, state)
	local got = table.pack(operation.cancel())
	helpers.assert_eq(got[1], settled)
	helpers.assert_eq(got[2], state)
end

helpers.describe("token_crypto settlement: stopping a read", function()
	helpers.it("waits for the exit after an accepted stop, by cancel or by deadline", function()
		for _, by in ipairs({ "cancelled", "timeout" }) do
			World.run(nil, function(world)
				local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
				world.expect_steps("spawn arm start")
				if by == "timeout" then world.timers[1].fire() else expect_cancel(operation, false, "pending") end
				world.expect_steps("terminate")
				world.expect_logs(by == "timeout" and { "error: Keychain token read timed out after 7.500 seconds." } or {})
				helpers.assert_eq(#world.calls, 0, "SIGTERM is a request, not an exit")
				world.tasks[1].done(0, "late", "")
				world.expect_delivery(false, nil, by)
				expect_cancel(operation, true, "settled")
				world.expect_steps("disarm")
			end)
		end
	end)

	for label, answer in pairs({
		["a settled state"] = function() return true, "settled" end,
		["a settled state over a refused request"] = function() return false, "settled" end,
		["a bare acceptance"] = function() return true end,
	}) do
		helpers.it("publishes at once on " .. label, function()
			for _, by in ipairs({ "cancelled", "timeout" }) do
				World.run({ on_terminate = answer }, function(world)
					local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
					if by == "timeout" then world.timers[1].fire() else expect_cancel(operation, true, "settled") end
					world.expect_delivery(false, nil, by)
					world.expect_steps("spawn arm start terminate disarm")
					helpers.assert_true(world.logs[#world.logs]:find("reason=" .. by, 1, true) ~= nil)
					helpers.assert_eq(#world.logs, by == "timeout" and 2 or 1, "no termination failure")
					world.timers[1].fire()
					world.tasks[1].done(0, "late", "")
					helpers.assert_eq(#world.calls, 1)
					world.expect_steps("")
				end)
			end
		end)
	end

	for label, case in pairs({
		["raises"] = { function() error("stop exploded") end, "stop exploded" },
		["answers a refusal"] = { function() return false, "refused" end, "refused" },
		["answers a bare refusal"] = { function() return false end, "false" },
		["accepts with an unknown state"] = { function() return true, "unknown" end, "unknown" },
	}) do
		helpers.it("keeps the task and logs when the stop " .. label, function()
			for _, by in ipairs({ "cancellation", "deadline" }) do
				World.run({ on_terminate = case[1] }, function(world)
					local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
					if by == "deadline" then
						world.timers[1].fire()
						table.remove(world.logs, 1)
					else
						expect_cancel(operation, false, "refused")
					end
					helpers.assert_eq(#world.calls, 0)
					helpers.assert_true(world.logs[1]:find(case[2], 1, true) ~= nil, world.logs[1])
					world.expect_logs({ "error: Keychain token read task termination failed after " .. by .. ": " })
					world.tasks[1].done(0, "late", "")
					world.expect_delivery(false, nil, by == "deadline" and "timeout" or "cancelled")
				end)
			end
		end)
	end
end)

helpers.describe("token_crypto settlement: stop ordering", function()
	helpers.it("is settled when the exit arrives inside the stop itself", function()
		World.run({ on_terminate = function(task)
			task.done(15, "", "terminated")
			return true, "settled"
		end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			expect_cancel(operation, true, "settled")
			world.expect_delivery(false, nil, "cancelled")
		end)
	end)

	helpers.it("keeps the first reason", function()
		World.run(nil, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			operation.cancel()
			world.timers[1].fire()
			world.tasks[1].done(0, "late", "")
			world.expect_delivery(false, nil, "cancelled")
		end)
		World.run(nil, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.timers[1].fire()
			operation.cancel()
			world.tasks[1].done(0, "late", "")
			world.expect_delivery(false, nil, "timeout")
		end)
	end)
end)

helpers.describe("token_crypto settlement: a dispatched mutation", function()
	helpers.it("is never signalled, by cancel or by deadline", function()
		for _, by in ipairs({ "cancelled", "timeout" }) do
			World.run({ on_terminate = function() return true, "settled" end }, function(world)
				local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
				if by == "timeout" then world.timers[1].fire() else expect_cancel(operation, false, "pending") end
				world.expect_steps("spawn input arm start")
				helpers.assert_eq(#world.calls, 0)
				world.tasks[1].done(0, "", "")
				world.expect_delivery(false, nil, by)
				expect_cancel(operation, true, "settled")
			end)
		end
	end)
end)

helpers.describe("token_crypto settlement: a refused deadline stop", function()
	for label, case in pairs({
		["raises"] = { function() error("disarm exploded") end, "disarm exploded" },
		["is refused"] = { function() return false end, "false" },
		["is not confirmed"] = { function() return "stopping" end, "stopping" },
	}) do
		helpers.it("holds the result when it " .. label .. ", then publishes on settlement", function()
			World.run({ on_cancel = case[1] }, function(world)
				local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
				world.tasks[1].done(0, "sk-key", "")
				world.expect_steps("spawn arm start disarm observe")
				helpers.assert_eq(#world.calls, 0)
				helpers.assert_true(world.logs[1]:find(case[2], 1, true) ~= nil, world.logs[1])
				world.expect_logs({ "error: Keychain token read timeout cleanup failed: " })

				expect_cancel(operation, false, "pending")
				world.expect_steps("disarm")
				helpers.assert_eq(#world.timers[1].observers, 1, "one observer per handle")

				world.settle_timer(world.timers[1])
				world.expect_delivery(true, "sk-key", nil)
				world.expect_steps("")
				expect_cancel(operation, true, "settled")
				world.expect_steps("")
				helpers.assert_eq(#world.calls, 1)
			end)
		end)
	end
end)

helpers.describe("token_crypto settlement: retrying a refused deadline stop", function()
	helpers.it("publishes once when the retried stop settles its observers itself", function()
		World.run({ on_cancel = function() return false end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.tasks[1].done(0, "sk-key", "")
			world.on_cancel = function(handle)
				world.settle_timer(handle)
				return true
			end
			expect_cancel(operation, true, "settled")
			world.expect_delivery(true, "sk-key", nil)
		end)
	end)

	helpers.it("retries the exact handle when its observer runs with the timer still live", function()
		World.run({ on_cancel = function() return false end }, function(world)
			world.crypto.decrypt_async("keychain:entry", world.receive)
			world.tasks[1].done(0, "sk-key", "")
			world.expect_steps("spawn arm start disarm observe")
			table.remove(world.timers[1].observers)()
			world.expect_steps("disarm observe")
			helpers.assert_eq(#world.calls, 0, "a live timer still holds the result")
			world.settle_timer(world.timers[1])
			world.expect_delivery(true, "sk-key", nil)
		end)
	end)

	for label, case in pairs({
		["raises"] = { function() error("observer exploded") end, "observer exploded" },
		["is refused"] = { function() return false end, "false" },
		["is not confirmed"] = { function() return "queued" end, "queued" },
	}) do
		helpers.it("registers again on the next attempt when its observer " .. label, function()
			World.run({ on_cancel = function() return false end, on_observe = case[1] }, function(world)
				local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
				world.tasks[1].done(0, "sk-key", "")
				helpers.assert_true(world.logs[2]:find(case[2], 1, true) ~= nil, world.logs[2])
				world.expect_logs({ "error: timeout cleanup failed: false",
					"error: Keychain token read timeout settlement observer failed: " })
				world.expect_steps("spawn arm start disarm observe")
				world.on_observe = nil
				expect_cancel(operation, false, "pending")
				world.expect_steps("disarm observe")
				world.settle_timer(world.timers[1])
				world.expect_delivery(true, "sk-key", nil)
			end)
		end)
	end
end)

helpers.describe("token_crypto settlement: cancelling behind a refused deadline stop", function()
	helpers.it("settles a cancellation whose refused stop is proven settled at once", function()
		World.run({
			on_cancel = function() return false end, on_terminate = function() return true, "settled" end,
			on_observe = function(handle, observer)
				handle.timer = nil
				observer()
				return true
			end,
		}, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			expect_cancel(operation, true, "settled")
			world.expect_delivery(false, nil, "cancelled")
		end)
	end)

	helpers.it("retains the result without an observer port, until the owner retries", function()
		World.run({ on_cancel = function() return false end }, function(world)
			package.loaded["core.events.timer_scheduler"].onSettled = nil
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			world.tasks[1].done(0, "sk-key", "")
			helpers.assert_eq(#world.calls, 0)
			world.expect_logs({ "error: timeout cleanup failed: false" })
			world.on_cancel = nil
			expect_cancel(operation, true, "settled")
			world.expect_delivery(true, "sk-key", nil)
		end)
	end)

	helpers.it("keeps a cancellation pending while the deadline stop is refused", function()
		World.run({
			on_cancel = function() return false end, on_terminate = function() return true, "settled" end,
		}, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			expect_cancel(operation, false, "pending")
			helpers.assert_eq(#world.calls, 0)
			world.on_cancel = nil
			expect_cancel(operation, true, "settled")
			world.expect_delivery(false, nil, "cancelled")
		end)
	end)
end)
