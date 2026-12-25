--- tests/unit/ai/engine/runtime/serving/test_inference_refusal_messages.lua

--- ==============================================================================
--- MODULE: Shared Inference Policy Refusal Messages
--- DESCRIPTION:
--- An inference policy that cannot be used fails with exactly its own message,
--- and clearing the cache says so under the module's tag.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.inference"
local PATHS, WRITER = "core.fs.engine.paths", "core.text.engine.toml_codec.writer"
local LOGGER = "core.logger.engine.shim"

local function with_policy(text, body)
	local names = { MODULE, PATHS, WRITER, LOGGER }
	local saved, lines = {}, {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[PATHS] = { shared = function() return "/shared/inference.json" end }
	package.loaded[WRITER] = { read_classified = function() return text, "ok" end }
	package.loaded[LOGGER] = { warn = function() end, info = function() end, error = function() end,
		debug = function(tag, message) lines[#lines + 1] = tag .. " " .. message end }
	local ok, err = pcall(function() body(helpers.load_module(MODULE), lines) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

helpers.describe("Inference policy refusal messages", function()
	helpers.it("says exactly which file is malformed", function()
		with_policy("[]", function(inference)
			local ok, message = pcall(inference.max_attempts, 1)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(message, "inference.json is missing or malformed: /shared/inference.json")
		end)
	end)

	helpers.it("says exactly which value is not a number", function()
		with_policy('{"diversity_temperature":{},"retry":{"max_multiplier":"many"}}', function(inference)
			local ok, message = pcall(inference.max_attempts, 1)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(message, "inference.json retry.max_multiplier is not a number")
		end)
	end)

	helpers.it("says the cache was cleared", function()
		with_policy("{}", function(inference, lines)
			inference._reset_for_test()
			helpers.assert_eq(lines, { "ai.engine.local_servers.inference Inference policy cache cleared." })
		end)
	end)
end)
