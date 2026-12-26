--- tests/unit/ai/engine/ollama/test_install_outcome.lua

--- The live install test stops at a failed install instead of waiting out its limit.
local helpers = require("tests.helpers")
local Outcome = require("tests.support.ai.install_outcome")

local function read(pending, enabled, failure)
	return { Outcome.read({ runtime_pending = function() return pending end, is_enabled = function() return enabled end },
		{ failure = function() return failure end }) }
end

helpers.describe("the outcome of an install", function()
	helpers.it("(install-outcome) is none while the install runs, whatever an earlier one left", function()
		helpers.assert_eq(#read(true, false, "runtime_install_failed"), 0)
		helpers.assert_eq(#read(true, true, nil), 0)
	end)
	helpers.it("(install-outcome) names a failure as soon as nothing is pending", function()
		helpers.assert_eq(read(false, false, "runtime_install_failed"), { "failed", "runtime_install_failed" })
	end)
	helpers.it("(install-outcome) is a success once the AI is on", function()
		helpers.assert_eq(read(false, true, nil), { "enabled" })
	end)
	helpers.it("(install-outcome) is none before the install starts", function()
		helpers.assert_eq(#read(false, false, nil), 0)
	end)
end)
