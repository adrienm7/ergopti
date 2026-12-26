--- tests/unit/hotstrings/engine/dynamic/test_manager_capital_preview.lua

--- ==============================================================================
--- MODULE: Capital @-Tag Preview (Linux)
--- DESCRIPTION:
--- « @P » types the field in capitals, so the bubble must offer what the magic
--- key will type, with the field it is masked against.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_manager_world")

helpers.describe("capital @-tag preview", function()
	helpers.it("offers the capital form of a single-letter tag", function()
		World.ready({}, function(manager)
			helpers.assert_eq(manager.preview_candidates("@P", true), { {
				trigger = "@P*", replacement = "ADA", field = "first_name", group = "personal",
				section = "personal_info", fires = true } })
		end)
	end)
end)
