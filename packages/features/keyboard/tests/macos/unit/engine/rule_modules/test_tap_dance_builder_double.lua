--- tests/unit/keyboard/engine/rule_modules/test_tap_dance_builder_double.lua

--- ==============================================================================
--- MODULE: The Shortest Tap Dance
--- DESCRIPTION:
--- One action on the second press is already a dance: a binding with only a
--- double tap, or only a hold after one tap, is counted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Builder = require("keyboard.engine.runtime.tap_dance_builder")

helpers.describe("Tap dance builder: the shortest dance", function()
	helpers.it("counts two presses for a double tap alone or a hold after one tap", function()
		local cut = { id = "cut", karabiner_to = { { key_code = "x" } } }
		local index = { cut = cut }
		helpers.assert_eq(Builder.of({ id = "tab" }, { tap_action_2 = "cut" }, index),
			{ last = 2, taps = { [2] = cut }, holds = {} })
		helpers.assert_eq(Builder.of({ id = "tab" }, { hold_after_taps_1 = "cut" }, index),
			{ last = 2, taps = {}, holds = { [2] = cut } })
	end)
end)
