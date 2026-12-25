--- tests/unit/ai/engine/ollama/managed/test_runtime_seal_native_outcomes.lua

--- ==============================================================================
--- MODULE: Managed Runtime Seal Without Its Native Ports
--- DESCRIPTION:
--- With its own reader an absent seal is reported missing, not unreadable, and a
--- host without libuv refuses to write one instead of raising.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.runtime_seal"

helpers.describe("Managed runtime seal native ports", function()
	helpers.it("reports an absent seal as missing", function()
		local Seal = helpers.load_module(MODULE)
		local text, reason = Seal.read("/nonexistent-ergopti/runtime.seal")
		helpers.assert_nil(text)
		helpers.assert_eq(reason, "runtime_seal_missing")
	end)

	helpers.it("refuses to write without libuv", function()
		local loaded, preload, module = package.loaded.luv, package.preload.luv, package.loaded[MODULE]
		package.loaded.luv, package.loaded[MODULE] = nil, nil
		package.preload.luv = function() error("absent in this case") end
		local ok, err = pcall(function()
			helpers.assert_eq(require(MODULE).write("/nonexistent-ergopti/runtime.seal", "seal"), false)
		end)
		package.loaded.luv, package.preload.luv, package.loaded[MODULE] = loaded, preload, module
		assert(ok, err)
	end)
end)
