--- tests/unit/ai/engine/api/token_crypto/test_token_crypto_answer_with_input.lua

--- ==============================================================================
--- MODULE: API Token Crypto — an Answer That Comes With the Input
--- DESCRIPTION:
--- A helper may answer while it is still being handed the secret. That answer is
--- final: nothing is started afterwards, and the operation stays pending for its
--- owner only as long as its deadline timer refuses to stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.token_crypto.world")

--- Answers the write while its input is being set.
local function answer_at_once(task)
	task.done(0, "", "")
	return true
end

helpers.describe("token_crypto: an answer that comes with the input", function()
	helpers.it("publishes it once and never starts the helper", function()
		World.run({ on_input = answer_at_once }, function(world)
			local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.expect_delivery(true, "keychain:entry", nil)
			world.expect_steps("spawn input arm")
			world.expect_logs({})
			local settled, state = operation.cancel()
			helpers.assert_eq({ settled, state }, { true, "settled" })
			world.expect_steps("disarm")
			helpers.assert_eq(#world.calls, 1)
		end)
	end)

	helpers.it("stays pending until its deadline timer really stopped", function()
		World.run({ on_input = answer_at_once, on_cancel = function() return false end }, function(world)
			local operation = world.crypto.encrypt_async("entry", "sk-secret", world.receive)
			world.expect_steps("spawn input arm")
			local settled, state = operation.cancel()
			helpers.assert_eq({ settled, state }, { false, "pending" })
			world.expect_steps("disarm observe")
			world.expect_logs({ "error: Keychain token write timeout cleanup failed: false" })

			world.settle_timer(world.timers[1])
			settled, state = operation.cancel()
			helpers.assert_eq({ settled, state }, { true, "settled" })
			world.expect_steps("")
			world.expect_delivery(true, "keychain:entry", nil)
		end)
	end)
end)

return true
