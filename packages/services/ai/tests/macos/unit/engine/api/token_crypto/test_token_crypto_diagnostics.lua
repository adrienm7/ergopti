--- tests/unit/ai/engine/api/token_crypto/test_token_crypto_diagnostics.lua

--- ==============================================================================
--- MODULE: API Token Crypto — Diagnostics And Retention
--- DESCRIPTION:
--- A refused stop names the step that asked for it and the operation it served,
--- and a delivered answer is not kept alive by the operation handle.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.token_crypto.world")

local function refuse() return false, "refused" end

--- Requires one log line holding the fragment.
local function assert_logged(world, fragment)
	local listing = table.concat(world.logs, "\n")
	helpers.assert_true(listing:find(fragment, 1, true) ~= nil, "« " .. fragment .. " » missing from:\n" .. listing)
end

local FAILED = "task termination failed after "

helpers.describe("a refused stop names its step", function()
	for step, hooks in pairs({
		["completion during construction"] = { on_spawn = function(task)
			task.done(0, "early", "")
			return task
		end },
		["stdin setup failure"] = { on_input = function() return false end },
		["deadline setup failure"] = { on_after = function(handle) return handle, false end },
		["launch failure"] = { on_start = function() return false end },
	}) do
		helpers.it("after " .. step, function()
			hooks.on_terminate = refuse
			World.run(hooks, function(world)
				world.crypto.encrypt_async("entry", "sk-secret", world.receive)
				assert_logged(world, "Keychain token write " .. FAILED .. step .. ": refused")
			end)
		end)
	end

	helpers.it("when the stop answers an empty state", function()
		World.run({ on_terminate = function() return false, "" end }, function(world)
			local operation = world.crypto.decrypt_async("keychain:entry", world.receive)
			operation.cancel()
			assert_logged(world, FAILED .. "cancellation")
		end)
	end)
end)

helpers.describe("the delete operation", function()
	helpers.it("names itself when its launcher cannot be resolved", function()
		World.run({ on_resolve = function() return nil, "helper missing" end }, function(world)
			world.crypto.delete_async("entry", world.receive)
			assert_logged(world, "Keychain token delete launcher helper resolution failed: helper missing")
		end)
	end)
end)

--- Exits the first task with a fresh output object, watched through `weak`.
local function exit_with_output(world, weak)
	weak.output = {}
	world.tasks[1].done(0, "", weak.output)
end

helpers.describe("a delivered answer", function()
	helpers.it("is released while the operation handle is still held, even when the exit repeats", function()
		for _, exits in ipairs({ 1, 2 }) do
			World.run(nil, function(world)
				local operation = world.crypto.delete_async("entry", world.receive)
				local weak = setmetatable({}, { __mode = "v" })
				for _ = 1, exits do exit_with_output(world, weak) end
				world.expect_delivery(true, nil)
				collectgarbage("collect")
				collectgarbage("collect")
				helpers.assert_nil(weak.output, "the handle retains the output of exit " .. exits)
				helpers.assert_eq(type(operation.cancel), "function")
			end)
		end
	end)
end)

return true
