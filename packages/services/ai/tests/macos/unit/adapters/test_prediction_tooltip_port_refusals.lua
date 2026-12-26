--- tests/unit/ai/adapters/test_prediction_tooltip_port_refusals.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Port Refusals
--- DESCRIPTION:
--- Names the refusal of a non table tooltip and points both refusals at the
--- caller of wrap, not at the adapter.
--- ==============================================================================

local helpers = require("tests.helpers")
local Renderer = require("ai.adapters.prediction_tooltip_port")

helpers.describe("prediction tooltip port refusals", function()
	helpers.it("names each refusal and blames the caller's line", function()
		for _, case in ipairs({ { nil, "tooltip must be a table" }, { "x", "tooltip must be a table" },
			{ { show_predictions = true }, "tooltip lacks show_predictions" } }) do
			local ok, err = pcall(function() local renderer = Renderer.wrap(case[1]); return renderer end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "prediction_tooltip_port.wrap: " .. case[2])
			helpers.assert_true(tostring(err):find("test_prediction_tooltip_port_refusals.lua:", 1, true) ~= nil,
				"the error names the caller: " .. tostring(err))
		end
	end)
end)

return true
