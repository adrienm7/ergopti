--- tests/unit/core/lifecycle/engine/startup/test_startup_transaction_dense_list.lua

--- ==============================================================================
--- MODULE: Startup Transaction Dense List
--- DESCRIPTION:
--- A list with a hole was read up to it: the steps after it were neither judged
--- nor started, yet the transaction answered that everything had started
--- (startup-list-hole). A teardown list with a hole was already refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorded = require("tests.support.core.lifecycle.recorded_module")

local MODULE = "core.lifecycle.engine.startup_transaction"

helpers.describe("startup transaction list (startup-list-hole)", function()
	for name, build in pairs({
		["a hole before the last step"] = function(step) return { step("a"), nil, step("c") } end,
		["a hole at the first step"] = function(step) return { nil, step("b") } end,
		["a step under a name"] = function(step) return { step("a"), last = step("b") } end,
		["a step before the first"] = function(step) return { [0] = step("zero"), step("a") } end,
		["a step between two"] = function(step) return { step("a"), [1.5] = step("b") } end,
	}) do
		helpers.it("starts nothing for " .. name, function()
			Recorded.run(MODULE, function(transaction, log)
				local ran = {}
				local function step(label)
					return { name = label, start = function() ran[#ran + 1] = label; return true end,
						stop = function() return true end }
				end
				helpers.assert_eq(transaction.run(build(step)), false)
				helpers.assert_eq(ran, {})
				Recorded.assert_log(MODULE, log, "dense array")
			end)
		end)
	end
end)

return true
