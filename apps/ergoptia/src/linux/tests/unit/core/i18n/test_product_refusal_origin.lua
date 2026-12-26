-- tests/unit/core/i18n/test_product_refusal_origin.lua

--- ==============================================================================
--- MODULE: Product Placeholder Refusal Origin
--- DESCRIPTION:
--- The refusal of an unknown product placeholder reaches the log as text: it
--- names the product-name module as its origin, not an unrelated caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local ProductNames = require("core.i18n.engine.product_names")

helpers.describe("unknown product placeholder", function()
	helpers.it("is refused under the product-name module's own position", function()
		local ok, detail = pcall(function() return ProductNames.fill("{@nope}") end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("product_names%.lua:%d+: unknown product placeholder {@nope}") ~= nil,
			tostring(detail))
	end)
end)
