--- tests/unit/keyboard/engine/generator/test_home_row_slow_roll_ends.lua

--- ==============================================================================
--- MODULE: How A Slow Roll Ends (macOS)
--- DESCRIPTION:
--- Once a hand has rolled its letters past the delay, they are typed when the last
--- modifier comes up, and nothing of the roll modifies what is struck next: neither
--- a further letter of the hand still down, nor a key of the other hand.
--- ==============================================================================

local helpers = require("tests.helpers")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")

helpers.describe("The end of a slow roll (home-row-slow-roll-ends)", function()
	helpers.it("types a further letter of the hand once, and nothing twice", function()
		for _, opposite_hand in ipairs({ true, false }) do
			for _, script in ipairs({ "+s 20 +d 220 -s 20 +f 20 -d 20 -f", "+s 120 +d 220 -s 120 +f 20 -d 120 -f" }) do
				helpers.assert_eq({ HomeRow.play({ opposite_hand = opposite_hand }, script) }, { "s d f" },
					script .. ", opposite hand rule: " .. tostring(opposite_hand))
			end
			helpers.assert_eq({ HomeRow.play({ opposite_hand = opposite_hand }, "+s 20 +a 220 -s 20 +f 20 -a 20 +j 20 -j 20 -f") },
				{ "s a f j" }, "a key of the other hand after it, opposite hand rule: " .. tostring(opposite_hand))
		end
	end)

	helpers.it("types the next key of the other hand as a letter while one of the roll is still down", function()
		for _, opposite_hand in ipairs({ true, false }) do
			helpers.assert_eq({ HomeRow.play({ opposite_hand = opposite_hand }, "+s 20 +a 20 +f 220 -a 300 -f 300 +j 20 -j -s") },
				{ "s a f j" }, "opposite hand rule: " .. tostring(opposite_hand))
		end
	end)
end)
