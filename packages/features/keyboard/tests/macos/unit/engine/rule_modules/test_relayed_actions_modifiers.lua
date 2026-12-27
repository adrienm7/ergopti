--- tests/unit/keyboard/engine/rule_modules/test_relayed_actions_modifiers.lua

--- ==============================================================================
--- MODULE: The Modifiers Of A Relayed Digit
--- DESCRIPTION:
--- Karabiner presses the left key of each modifier a digit carries, Command
--- included, under the name its rules use.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "keyboard.engine.runtime.relayed_actions"

helpers.describe("Relayed actions: the modifiers of each digit", function()
	helpers.it("types the eleven sets of two modifiers or more, by their Karabiner names", function()
		helpers.with_fresh_modules({ MODULE }, function()
			local choices = {}
			for index = 1, 11 do choices[index] = { value = string.format("a%02d", index) } end
			local Relay = require(MODULE)
			Relay.provide(function() return { get_hotstring_action_choices = function() return choices end } end)
			local index, typed = Relay.complete({}), {}
			for place, choice in ipairs(choices) do
				typed[place] = table.concat(index[choice.value].karabiner_to[3].modifiers, " ")
			end
			helpers.assert_eq(typed, {
				"left_control left_option", "left_control left_shift", "left_option left_shift",
				"left_control left_option left_shift", "left_control left_command", "left_option left_command",
				"left_control left_option left_command", "left_shift left_command",
				"left_control left_shift left_command", "left_option left_shift left_command",
				"left_control left_option left_shift left_command",
			})
		end)
	end)
end)
