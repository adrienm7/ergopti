--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_order.lua

--- ==============================================================================
--- MODULE: Declared Category Order Regression (Linux)
--- DESCRIPTION:
--- The shared index declares which categories the menu lists first.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

helpers.describe("the category order the shared index declares", function()
	helpers.it("puts its categories first, ahead of the alphabet", function()
		World.booted({ categories = { autocorrection = {}, french_magickey = {}, magickey = {} } }, function(_, config)
			helpers.assert_eq(config.get_category_order(), { "autocorrection", "magickey", "french_magickey" })
		end)
	end)
end)

return helpers
