--- tests/unit/ai/ui/menu/models/mutation_switcher/test_profile_intent.lua

--- ==============================================================================
--- MODULE: Model Switcher Profile Intent
--- DESCRIPTION:
--- Pins which profile selections count as an explicit choice that a pending model
--- may not replace, and the intent lease a parent transaction receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

helpers.describe("switcher profile transaction: intent", function()
	--- Selects a profile while a model waits, then lets the model commit.
	--- @param opts table|nil Transaction controls of the selection.
	--- @param settle function|nil Receives the intent lease.
	--- @return boolean followed True when the model still chose its own profile.
	local function model_profile_follows(opts, settle)
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.new = { params = 4 }
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		local results = table.pack(fx.switcher.set_llm_profile("advanced", opts))
		helpers.assert_eq(results[1], true)
		if settle then settle(results[2], fx) else helpers.assert_nil(results[2]) end
		helpers.assert_eq(fx.probes[1].ok(), true)
		return fx.state.llm_active_profile == "batch_advanced"
	end

	helpers.it("protects an explicit selection from the model's recommendation", function()
		helpers.assert_eq(model_profile_follows(), false)
		helpers.assert_eq(model_profile_follows({ record_intent = "yes", defer_intent = "yes" }), false)
	end)

	helpers.it("does not protect a selection that records no intent", function()
		helpers.assert_eq(model_profile_follows({ record_intent = false }), true)
	end)

	helpers.it("waits for the parent to commit or cancel a deferred intent", function()
		helpers.assert_eq(model_profile_follows({ defer_intent = true }, function() end), true)
		helpers.assert_eq(model_profile_follows({ defer_intent = true }, function(lease, fx)
			fx.clear()
			helpers.assert_eq(lease.commit(), true)
			fx.expect_logs({ "DEBUG Deferred profile intent committed by its parent transaction." })
			helpers.assert_eq(lease.commit(), false)
			helpers.assert_eq(lease.cancel(), false)
			fx.expect_logs({})
		end), false)
		helpers.assert_eq(model_profile_follows({ defer_intent = true }, function(lease, fx)
			fx.clear()
			helpers.assert_eq(lease.cancel(), true)
			fx.expect_logs({ "DEBUG Deferred profile intent cancelled by its parent transaction." })
			helpers.assert_eq(lease.cancel(), false)
			helpers.assert_eq(lease.commit(), false)
			fx.expect_logs({})
		end), true)
	end)

	helpers.it("counts every explicit choice, whatever came before the model", function()
		-- A deferred choice after an explicit one, then the other combinations.
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.new = { params = 4 }
		fx.switcher.set_llm_profile("raw")
		fx.switcher.switch_model("new")
		select(2, fx.switcher.set_llm_profile("advanced", { defer_intent = true })).commit()
		fx.probes[1].ok()
		helpers.assert_eq(fx.state.llm_active_profile, "advanced")

		fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.new = { params = 4 }
		fx.switcher.set_llm_profile("raw")
		fx.switcher.switch_model("new")
		fx.switcher.set_llm_profile("advanced")
		fx.probes[1].ok()
		helpers.assert_eq(fx.state.llm_active_profile, "advanced")

		local function defer() return select(2, fx.switcher.set_llm_profile("raw", { defer_intent = true })) end
		fx.switcher.switch_model("new")
		helpers.assert_eq(defer().commit(), true)
		fx.probes[2].ok()
		helpers.assert_eq(fx.state.llm_active_profile, "raw")

		fx.switcher.switch_model("new")
		defer().commit()
		fx.switcher.set_llm_profile("advanced")
		fx.probes[3].ok()
		helpers.assert_eq(fx.state.llm_active_profile, "advanced", "two choices never cancel each other out")
	end)
end)
