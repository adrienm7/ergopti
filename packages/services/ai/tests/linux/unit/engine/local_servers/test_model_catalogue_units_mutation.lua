--- tests/unit/ai/engine/local_servers/test_model_catalogue_units_mutation.lua

--- ==============================================================================
--- MODULE: Model Catalogue Unit Letters
--- DESCRIPTION:
--- Pins where a parameter count's unit letter may stand in
--- ai.engine.local_servers.model_catalogue.
--- ==============================================================================

local helpers = require("tests.helpers")
local Catalogue = require("ai.engine.local_servers.model_catalogue")





-- =====================================
-- =====================================
-- ======= 1/ Unit letters =============
-- =====================================
-- =====================================

helpers.describe("model catalogue unit letters", function()
	helpers.it("reads a unit written before the count", function()
		helpers.assert_eq(Catalogue.parse_billions("K500"), 500 / 1000000)
		helpers.assert_eq(Catalogue.parse_billions("M500"), 500 / 1000)
	end)
end)
