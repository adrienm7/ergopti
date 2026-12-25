--- tests/unit/ai/ui/menu/models/mutation_switcher/test_chat_proof.lua

--- ==============================================================================
--- MODULE: Model Switcher Chat Proof
--- DESCRIPTION:
--- A preset name pair that proves a model is instruction-tuned outweighs a
--- catalogue type that calls it a completion model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

helpers.describe("switcher power level: a proven chat model", function()
	helpers.it("rates it by size although the catalogue calls it a completion model", function()
		local fx = Fixture.ready()
		fx.presets = { { families = { { models = { { name = "foo" }, { name = "foo-it" } } } } } }
		fx.infos["foo-it"] = { params = 4, type = "completion" }
		helpers.assert_eq(fx.switcher.get_model_power_level("foo-it"), 3)
	end)
end)
