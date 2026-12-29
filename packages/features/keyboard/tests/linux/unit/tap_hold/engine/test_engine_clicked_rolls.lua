--- tests/unit/keyboard/tap_hold/engine/test_engine_clicked_rolls.lua

--- ==============================================================================
--- MODULE: A Typing Key Clicked Over (Linux)
--- DESCRIPTION:
--- A click while a typing key waits takes its tap away, not the letter struck
--- over it, which still leaves in the step of its own window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")

local UP, DOWN = Bench.UP, Bench.DOWN
local SPACE, A = 57, 30

helpers.describe("a typing key clicked over (engine-clicked-rolls)", function()
	helpers.it("types the letter struck over it and no tap of its own", function()
		local e = Bench.engine({ space = { tap_action = "space", hold_modifier = "shift", time_activation_seconds = 0.2 } },
			{ roll_keys = { "space" } })
		Bench.capture(e)
		e:process(SPACE, DOWN, 1000)
		e:process(A, DOWN, 1010)
		e:activity()
		local rows, tap, _, journal = e:process(SPACE, UP, 1100)
		helpers.assert_eq({ Bench.spell(rows), tap, Bench.steps(journal) }, { "30v", nil, { " @57", "30v @30" } })
	end)
end)
