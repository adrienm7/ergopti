--- tests/unit/ai/engine/api/token_crypto/test_token_crypto_callback_labels.lua

--- ==============================================================================
--- MODULE: Keychain Callback Failures Are Named By Operation
--- DESCRIPTION:
--- A caller's callback that raises is logged under the operation it answered,
--- on every path that answers, so the log says which step broke.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.token_crypto.world")

local function raising() error("caller broke") end

--- The labels of the "callback raised" lines of one world.
local function raised_labels(world)
	local labels = {}
	for _, line in ipairs(world.logs) do
		local label = line:match("^error: (.-) callback raised: ")
		if label then labels[#labels + 1] = label end
	end
	return labels
end

--- Asserts one immediate call reports its callback under `label`.
local function assert_immediate(label, call)
	World.run(nil, function(world)
		call(world.crypto)
		helpers.assert_eq(raised_labels(world), { label })
	end)
end

--- Asserts one launched call reports its callback under `label` once it exits.
local function assert_settled(label, call, code, stdout)
	World.run(nil, function(world)
		call(world.crypto)
		world.tasks[1].done(code, stdout or "", "")
		helpers.assert_eq(raised_labels(world), { label }, label)
	end)
end

helpers.describe("Keychain answers given at once", function()
	helpers.it("names the write, the read and the removal", function()
		assert_immediate("Keychain token write", function(crypto) crypto.encrypt_async("", "x", raising) end)
		assert_immediate("Keychain token write", function(crypto) crypto.encrypt_async("e", "keychain:e", raising) end)
		assert_immediate("Keychain token read", function(crypto) crypto.decrypt_async("", raising) end)
		assert_immediate("Keychain token read", function(crypto) crypto.decrypt_async("plain", raising) end)
		assert_immediate("Keychain token delete", function(crypto) crypto.delete_async("", raising) end)
	end)
end)

helpers.describe("Keychain answers given by the helper", function()
	helpers.it("names the result of each operation, succeeded or not", function()
		local function write(crypto) crypto.encrypt_async("entry", "secret", raising) end
		local function read(crypto) crypto.decrypt_async("keychain:entry", raising) end
		local function remove(crypto) crypto.delete_async("entry", raising) end
		assert_settled("Keychain token write result", write, 0)
		assert_settled("Keychain token write result", write, 1)
		assert_settled("Keychain token read result", read, 0, "secret\n")
		assert_settled("Keychain token read result", read, 69)
		assert_settled("Keychain token read result", read, 1)
		assert_settled("Keychain token delete result", remove, 0)
		assert_settled("Keychain token delete result", remove, 1)
	end)
end)

return true
