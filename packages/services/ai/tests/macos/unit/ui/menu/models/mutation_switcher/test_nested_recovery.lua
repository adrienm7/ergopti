--- tests/unit/ai/ui/menu/models/mutation_switcher/test_nested_recovery.lua

--- ==============================================================================
--- MODULE: Model Switcher Nested Recovery
--- DESCRIPTION:
--- Pins a rollback whose own boundary asks for a recommendation: the profile
--- registry then settles the same rollback through its capability, and the outer
--- rollback must still own every step that was refused to it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Transitions = require("tests.support.ai.models_mutation.switcher_transitions")

local TRANSITIONS = Transitions.TRANSITIONS
local MODEL_RETRY = "WARN Retrying retained model-switch rollback before a new action."
local PROFILE_RETRY = "WARN Retrying retained profile-switch rollback before a new action."

--- Asks for a recommendation from inside a boundary. The registry gate settles
--- the retained rollback first, as the profiles manager does.
--- @param fx table Fixture instance.
--- @return any settled Result of the nested recovery.
local function recover_inside(fx)
	local settled
	fx.script("profile_gate", { function(_, capability)
		settled = fx.switcher.settle_recovery_debts(capability)
		return settled
	end })
	fx.switcher.apply_recommended_prompt_profile("old")
	return settled
end

--- Counts one entry of a journal.
--- @param journal table
--- @param text string
--- @return number
local function count(journal, text)
	local total = 0
	for _, entry in ipairs(journal) do
		if entry == text then total = total + 1 end
	end
	return total
end





-- ==================================
-- ==================================
-- ======= 1/ Model Rollbacks =======
-- ==================================
-- ==================================

helpers.describe("switcher nested recovery: model", function()
	for _, name in ipairs(Transitions.NAMES) do
		helpers.it(name .. " finds its running rollback and keeps the step refused after it", function()
			local fx = Fixture.ready()
			local nested
			fx.script("set_llm_model", { false, function()
				nested = recover_inside(fx)
				return false
			end })
			helpers.assert_eq(TRANSITIONS[name].run(fx), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(count(fx.logs, MODEL_RETRY), 1, "the nested recovery sees the running rollback")
			helpers.assert_eq(count(fx.calls, 'set_llm_model("actual:old")'), 2)
			helpers.assert_eq(fx.switcher.scope_idle(), false, "the refused step is still owed")
			fx.clear()
			helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
			fx.expect_logs({ MODEL_RETRY })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)
	end

	helpers.it("forgets the rollback a canceled restart left once No Model is committed", function()
		local fx = Fixture.ready()
		fx.switcher.dispatch_resumable_requirements("old", nil, function()
			fx.script("set_llm_model", { false, false })
			helpers.assert_eq(fx.switcher.disable_model(), false)
			helpers.assert_eq(fx.switcher.scope_idle(), false)
			return true
		end)
		helpers.assert_eq(fx.switcher.disable_model(), true)
		helpers.assert_eq(fx.switcher.scope_idle(), true)
		fx.clear()
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({}, "the previous model is not restored over No Model")
		helpers.assert_eq(fx.state.llm_model, "")
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Profile Rollbacks =======
-- ====================================
-- ====================================

helpers.describe("switcher nested recovery: profile", function()
	helpers.it("finds the running rollback and keeps the step refused after it", function()
		local fx = Fixture.ready()
		local nested
		fx.script("set_active_profile", { false, function()
			nested = recover_inside(fx)
			return false
		end })
		helpers.assert_eq((fx.switcher.set_llm_profile("advanced")), false)
		helpers.assert_eq(nested, true)
		helpers.assert_eq(count(fx.logs, PROFILE_RETRY), 1, "the nested recovery sees the running rollback")
		helpers.assert_eq(count(fx.calls, 'set_active_profile("basic")'), 2)
		helpers.assert_eq(fx.switcher.scope_idle(), false, "the refused step is still owed")
		fx.clear()
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ 'set_active_profile("basic")' })
	end)

	helpers.it("restores a refused engine from the preference step of the same rollback", function()
		local fx = Fixture.ready()
		fx.script("set_active_profile", { Fixture.OK, false })
		fx.script("save", { false, function() return recover_inside(fx) end })
		helpers.assert_eq((fx.switcher.set_llm_profile("advanced")), false)
		helpers.assert_eq(fx.runtime_profile, "basic", "the engine is back on the previous profile")
	end)

	helpers.it("restores an engine refused after a nested recovery from the menu step", function()
		local fx = Fixture.ready()
		-- The nested recovery settles the engine and the preferences, not the menu;
		-- the engine then moves away again and refuses the outer step.
		fx.script("set_active_profile", { Fixture.OK, function()
			helpers.assert_eq(recover_inside(fx), false)
			fx.runtime_profile = "advanced"
			return false
		end })
		fx.script("menu", { false, false, function() return recover_inside(fx) end })
		helpers.assert_eq((fx.switcher.set_llm_profile("advanced")), false)
		helpers.assert_eq(fx.runtime_profile, "basic", "the engine is back on the previous profile")
	end)
end)
