--- tests/unit/ai/ui/menu/models/mutation_switcher/test_recommendation_edges.lua

--- ==============================================================================
--- MODULE: Model Switcher Recommendation Edges
--- DESCRIPTION:
--- Pins what a base sibling in the catalogue proves, what the dialog says of a
--- mixture model with no total, what a failed dialog settles, and that a caller
--- keeps its own requirement owner when the switcher holds none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

--- A catalogue holding these model names.
local function presets(...)
	local models = {}
	for _, name in ipairs({ ... }) do models[#models + 1] = { name = name } end
	return { { families = { { models = models } } } }
end

--- Builds a switcher offering a recommendation for a large chat model.
local function large_chat(info)
	local fx = Fixture.ready()
	fx.infos["m"] = info or { params_total = 100 }
	return fx
end

helpers.describe("switcher model kind from catalogue siblings", function()
	for _, sibling in ipairs({ "Foo-base", "Foo_base" }) do
		helpers.it("reads a model beside " .. sibling .. " as instruction-tuned", function()
			local fx = Fixture.ready()
			fx.presets = presets("Foo", sibling)
			fx.infos["Foo"] = { type = "completion" }
			helpers.assert_eq(fx.switcher.get_model_power_level("Foo"), 1)
		end)
	end

	helpers.it("reads a catalogue model without siblings by its type", function()
		local fx = Fixture.ready()
		fx.presets = presets("Foo")
		fx.infos["Foo"] = { type = "completion" }
		helpers.assert_eq(fx.switcher.get_model_power_level("Foo"), 0)
	end)
end)

helpers.describe("switcher recommendation dialog edges", function()
	helpers.it("describes a mixture model without a total by its active size", function()
		local fx = large_chat({ is_moe = true, params_total = 0, params_active = 5 })
		fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true })
		local asked
		for _, call in ipairs(fx.calls) do
			if call:find("block_alert(", 1, true) == 1 then asked = call end
		end
		helpers.assert_true(asked ~= nil and asked:find("t(menu.llm.power_dense) 5|", 1, true) ~= nil,
			tostring(asked))
	end)

	for label, outcome in pairs({
		["raises"] = Fixture.THROW,
		["answers neither button"] = "something else",
	}) do
		helpers.it("is not settled when the dialog " .. label, function()
			local fx = large_chat()
			fx.script("block_alert", { outcome })
			helpers.assert_eq(
				fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), false)
			for _, call in ipairs(fx.calls) do
				helpers.assert_nil(call:find("set_active_profile(", 1, true))
			end
		end)
	end
end)

helpers.describe("switcher requirement owner", function()
	helpers.it("keeps a caller's requirement owner when it holds none", function()
		local fx = Fixture.ready({ ctx = function(ctx) ctx.script_control = nil end })
		fx.switcher.guarded_check_requirements("m", function() return true end,
			function() return true end, { requirement_owner = "caller owner" })
		helpers.assert_eq(fx.probes[1].opts.requirement_owner, "caller owner")
	end)
end)
