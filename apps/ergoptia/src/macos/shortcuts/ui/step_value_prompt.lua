--- shortcuts/ui/step_value_prompt.lua

--- ==============================================================================
--- MODULE: Workflow Step Value Prompt (macOS)
--- DESCRIPTION:
--- Asks for the value of a workflow step's action with the prompt a binding of
--- the same action uses, so one parameter kind has one editor.
---
--- FEATURES & RATIONALE:
--- 1. The binding prompt reads the stored value and stores the new one through
---    the gestures facade. Here it gets the same facade over the step's own
---    value: nothing is read from or stored in the configuration.
--- ==============================================================================

local M = {}

local StepValue = require("shortcuts.engine.workflows.step_value")

--- @param gestures table The gestures facade.
--- @param action string An action that takes a value.
--- @param prior string The step's value, "" for none.
--- @param done function (value) Called once with a valid value, never when the user cancels.
--- @return boolean chosen
function M.ask(gestures, action, prior, done)
	local over_step = setmetatable({
		get_action_parameter = function() return prior end,
		set_action_parameter = function(_, _, value)
			done(value)
			return true
		end,
	}, { __index = gestures })
	return require("shortcuts.ui.menu.utils").prompt_action_parameter(over_step, StepValue.BINDING, action,
		gestures.get_action_parameter_spec(action))
end

return M
