--- tests/unit/keyboard/engine/generator_build/test_generator_build_unheard_chord.lua

--- ==============================================================================
--- MODULE: A Chord Sends No Signal While Nobody Hears It
--- DESCRIPTION:
--- Without the event taps no signal key may reach an application, which would
--- take it for typing. A chord whose first key holds the navigation layer turns
--- the layer off in its own `after both keys are up` list, inside `from`.
---
--- ROOT CAUSE ENCODED:
--- `from` was skipped whole when the signals were removed, as if it only held the
--- keys the user presses, so releasing such a chord sent F19 to the application.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

--- The chord of Command, which holds the layer, and Tab.
--- @param heard boolean Whether the event taps hear the signals.
--- @return table lines
local function chord(heard)
	return World.rules_named({
		keys = { World.key("left_command", "Command") }, pairs = { World.pair("Pair", "left_command", "f19") },
		state = World.state({ control_signals_heard = heard, tap_hold_config = { left_command = { hold = "layer" } },
			mod_combos_config = { Pair = { combo = "escape" } } }),
	}, "Pair")
end

helpers.describe("a chord whose first key holds the layer", function()
	helpers.it("sends no signal key without the event taps, and still waits for its own keys", function()
		World.expect(chord(false), {
			"Pair: Escape [chord]",
			"  left_command+f19 [any?] strict after: @left_command=0, layer_active=0"
				.. " -> @left_command=1, layer_active=1, escape | together=100",
		})
	end)

	helpers.it("tells the driver the layer ends when it listens", function()
		helpers.assert_contains(chord(true)[1], "after: @left_command=0, f19, layer_active=0")
	end)
end)
