--- tests/unit/ai/ui/menu/activation/test_pause_rolled_back_in_selection.lua

--- ==============================================================================
--- MODULE: LLM Activation, a pause rolled back while the runtime is chosen
--- DESCRIPTION:
--- Choosing the MLX runtime can last as long as a dialog. A pause that starts and
--- is taken back meanwhile continues the activation by itself: the model's
--- requirements are asked for once, not a second time when the choice returns.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_activation = require("tests.support.ai.activation_fixture")
local with_root = require("tests.support.ai.ui.menu.root_world")

helpers.describe("LLM activation: a pause taken back inside the runtime choice", function()
	helpers.it("asks for the requirements once", function()
		with_activation("mlx", { true }, nil, function(action, state, calls)
			local offer = require("ai.ui.menu.runtime_install_offer")
			offer.select = function(_, on_settled)
				local owner = calls.pause_owners.llm_activation
				on_settled(true)
				helpers.assert_eq(owner.pause(), true)
				helpers.assert_eq(owner.resume(), true)
				helpers.assert_eq(calls.requirements, 1, "the pause taken back continues the activation")
				return true
			end
			helpers.assert_eq(action(), true)
			helpers.assert_eq(calls.requirements, 1)
			helpers.assert_eq(state.llm_enabled, true)
		end)
	end)
end)

helpers.describe("LLM activation: a pause without the requirement manager's join", function()
	helpers.it("is refused, and the log says so", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			require("ai.ui.menu.models.manager").new().pause_requirements = nil
			world.forget()
			helpers.assert_eq(world.pause_owner.pause(), false)
			local refusals = {}
			for _, entry in ipairs(world.log) do
				if entry.level == "error" then refusals[#refusals + 1] = entry.text end
			end
			helpers.assert_eq(refusals, { "LLM activation requirement-task join refused: false." })
		end)
	end)
end)
