--- tests/unit/shortcuts/ui/test_step_value_prompt.lua

--- ==============================================================================
--- MODULE: Workflow Step Value Prompt (macOS)
--- DESCRIPTION:
--- Asks for the value of a workflow step through the real binding prompt.
---
--- ROOT CAUSE ENCODED:
--- The binding prompt reads and stores the value of a binding. A step has none:
--- called as it is, the prompt would start from the configuration's value and
--- write the step's one into it.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("workflow step value prompt (workflow-parameters)", function()
	helpers.it("starts from the step's value and hands over a valid one, storing nothing", function()
		package.loaded["shortcuts.ui.menu.utils"] = nil
		helpers.load_with_stubs("shortcuts.ui.menu.utils")
		local dialog = package.loaded["core.ui.engine.dialog_util"]
		local priors, answers, refused = {}, { "bad", "https://b.invalid" }, 0
		dialog.text_prompt = function(_, _, prior, save)
			priors[#priors + 1] = prior
			local answer = table.remove(answers, 1)
			if answer == nil then return "cancel", "" end
			return save, answer
		end
		dialog.block_alert = function() refused = refused + 1 end
		local gestures = {
			get_action_label = function(action) return action end,
			get_action_parameter_spec = function() return "url" end,
			get_action_parameter = function() error("the configuration is not read") end,
			set_action_parameter = function() error("the configuration is not written") end,
			parameter_prompt = function() return "A page:" end,
			parameter_error = function() return "refused" end,
			validate_action_parameter = function(_, value) return value:sub(1, 8) == "https://" end,
		}
		local Prompt = require("shortcuts.ui.step_value_prompt")
		local given = {}
		local function done(value) given[#given + 1] = value end
		helpers.assert_eq(Prompt.ask(gestures, "open_url", "https://a.invalid", done), true)
		helpers.assert_eq(priors, { "https://a.invalid", "bad" }, "a refused value is asked again")
		helpers.assert_eq(refused, 1)
		helpers.assert_eq(given, { "https://b.invalid" })
		helpers.assert_eq(Prompt.ask(gestures, "open_url", "", done), false, "a cancelled prompt")
		helpers.assert_eq(#given, 1, "gives nothing")
	end)
end)
