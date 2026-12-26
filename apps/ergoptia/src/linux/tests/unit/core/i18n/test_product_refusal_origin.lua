-- tests/unit/core/i18n/test_product_refusal_origin.lua

--- ==============================================================================
--- MODULE: Product Placeholder Refusal Origin
--- DESCRIPTION:
--- The refusal of an unknown product placeholder reaches the log as text: it
--- names the code that asked for the text, not the product-name module.
--- ==============================================================================

local helpers = require("tests.helpers")
local ProductNames = require("core.i18n.engine.product_names")

helpers.describe("unknown product placeholder", function()
	helpers.it("is refused under the position of the code that asked", function()
		local ok, detail = pcall(function() ProductNames.fill("{@nope}") end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("test_product_refusal_origin%.lua:%d+: unknown product placeholder {@nope}") ~= nil,
			tostring(detail))
	end)
end)
