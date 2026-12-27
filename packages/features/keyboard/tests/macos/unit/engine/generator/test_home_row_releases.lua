--- tests/unit/keyboard/engine/generator/test_home_row_releases.lua

--- ==============================================================================
--- MODULE: What The Release Of A Home Row Key Leaves (macOS)
--- DESCRIPTION:
--- Longer strikes than the shared corpus holds: letters held past the delay, let go
--- in another order than struck, or struck again. Each one leaves its modifier, its
--- letter or nothing to the keys struck next, and types what the shared machine
--- types on the other systems.
--- ==============================================================================

local helpers = require("tests.helpers")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")

-- { keys struck, what is typed }. A number waits that many ms.
local OPPOSITE_HAND = {
	{ "+d 20 -d 120 +a 220 -a", "d a" },
	{ "+d 600 -d 20 +a 600 -a", "" },
	{ "+s 600 +f 600 -s 20 -f", "" },
	{ "+a 600 +s 220 -s 600 +d 20 -d 20 -a", "a s d" },
	{ "+d 20 +f 300 -f 600 +k 300 -k 20 -d", "d f k" },
	{ "+d 220 +s 20 -d 20 +j 600 -j 300 -s", "d s j" },
	{ "+k 400 +j 190 -j 20 +l 600 -k 20 -l", "k j" },
	{ "+a 220 +s 600 -a 20 -s 400 +k 600 -k", "" },
	{ "+f 190 +s 120 -s 220 +s 20 -f 600 -s", "f s" },
	{ "+f 220 -f 600 +l 20 +f 190 -f 190 -l", "f alt+f" },
	{ "+s 120 +a 600 -a 20 +l 220 -s 190 -l", "alt+l" },
	{ "+s 220 +r 400 +d 120 -s 120 -d 120 -r", "s r d" },
	{ "+s 20 +a 20 +f 220 -a 300 -f 300 +d 600 -d 20 +j 20 -j -s", "s a f j" },
	{ "+a 400 +l 600 -l 20 +d 600 -a 120 +j 20 +a 20 -j 120 -d 600 -a", "super+l shift+j" },
	{ "+a 400 +spacebar 220 +s 20 +j 20 -a 600 -spacebar 400 -j 20 -s", "super+spacebar alt+super+j" },
	{ "+s 400 +f 220 -s 400 +d 20 -d 600 +s 20 -f 400 +f 220 -f 400 -s", "f d s f" },
	{ "+spacebar 190 +f 20 +d 400 -f 400 -d 220 +d 600 -spacebar 120 -d", "spacebar f d" },
}

local EITHER_HAND = {
	{ "+f 600 +d 20 -f 20 -d", "ctrl+d" },
	{ "+s 220 +f 20 -f 20 -s", "alt+f" },
	{ "+d 600 -d 300 +f 20 -f", "f" },
	{ "+f 20 -f 120 +d 600 -d", "f d" },
	{ "+f 600 -f 20 +d 600 -d", "" },
	{ "+s 20 +f 600 -f 220 -s", "" },
	{ "+a 190 +d 600 -d 400 -a", "" },
	{ "+s 600 +d 600 -s 220 -d", "" },
	{ "+a 20 +f 220 -a 20 +d 20 -f 20 -d", "a f d" },
	{ "+a 20 +d 220 -d 220 +d 20 -a 20 -d", "a d d" },
	{ "+a 300 +f 220 +s 20 -a 20 -f 20 -s", "ctrl+super+s" },
	{ "+d 20 +s 400 -d 20 -s 20 +s 600 -s", "d s s" },
	{ "+f 220 +s 20 -f 20 +l 220 -s 20 -l", "f s l" },
	{ "+f 220 +a 400 +s 20 -a 20 -s 400 -f", "ctrl+super+s" },
	{ "+s 220 +f 20 +d 20 -s 220 -f 220 -d", "s f d" },
	{ "+f 600 -f 120 +a 600 -a 300 +d 20 -d", "d" },
	{ "+s 220 +d 20 -s 120 -d 220 +s 120 -s", "alt+d s" },
	{ "+s 120 +f 300 -f 300 +f 400 -f 600 -s", "s f f" },
	{ "+s 300 +f 300 +d 120 -f 120 -d 190 -s", "s f d" },
	{ "+f 300 +r 20 -r 20 +d 20 +j 20 -d 20 -j -f", "ctrl+r ctrl+d ctrl+j" },
	{ "+s 300 +a 20 -s 20 -a 300 +f 300 +j 20 -j -f", "alt+a ctrl+j" },
	{ "+d 20 +s 220 -d 600 -s 600 +f 600 +r 20 -r 300 -f", "d s ctrl+r" },
	{ "+d 220 +r 400 +s 20 +f 20 -d 400 -f 600 -r 220 -s", "shift+r s f" },
	{ "+d 600 +s 120 +f 600 -d 20 -s 600 +a 400 -f 20 -a", "a" },
	{ "+f 120 +s 300 +r 190 -s 20 -r 600 +j 20 -j 190 -f", "ctrl+alt+r ctrl+j" },
	{ "+f 190 +s 600 +a 190 +r 20 -s 600 -r 400 -f 20 -a", "ctrl+alt+super+r" },
	{ "+f 20 +a 190 -f 120 +spacebar 600 -spacebar 20 -a", "f a spacebar" },
	{ "+s 20 +f 20 +d 400 -s 600 -d 220 +d 600 -f 300 -d", "s f d" },
	{ "+s 220 +a 120 -a 220 +f 20 +d 20 -d 220 -f 220 -s", "alt+a ctrl+alt+d" },
	{ "+l 300 +k 20 -k 20 +r 20 -r 20 -l 20 +s 300 +j 20 -j -s", "alt+k alt+r alt+j" },
	{ "+s 20 +d 220 -s 20 +f 20 -d 20 -f 300 +a 400 +j 20 -j -a", "s d f super+j" },
	{ "+s 20 +a 20 +f 220 -a 300 -f 300 +d 600 -d 20 +j 20 -j -s", "s a f j" },
	{ "+f 20 +a 220 -a 20 +d 220 +j 20 -f 220 -d 20 +f 20 -j 20 -f", "f a d ctrl+f" },
	{ "+s 600 +a 120 +f 20 -f 120 -s 220 +spacebar 20 -spacebar 120 -a", "alt+super+f super+spacebar" },
	{ "+d 220 +s 220 -s 220 +s 220 -d 120 +f 20 +a 220 -a 220 -f 220 -s", "d s s f a" },
	{ "+s 120 +d 220 -s 220 +a 220 -a 120 +s 220 +a 120 -s 220 -a 120 -d", "s d a s a" },
	{ "+a 220 +f 20 -f 220 +s 220 -a 20 +d 20 -s 20 +f 20 +a 220 -d 20 -f 220 -a", "super+f s d f a" },
}

-- Where macOS types letters and the others a shortcut: the oldest of several letters
-- struck under a held modifier, let go first, begins a roll.
local ROLLED_UNDER_A_MODIFIER = {
	{ "+d 600 +spacebar 400 +s 20 +a 20 -s 300 -a 120 -spacebar 600 -d", "shift+spacebar s a" },
	{ "+s 600 +a 20 -a 400 +a 20 -s 20 +s 20 -a 220 -s", "alt+a a s" },
}

-- Hands with one home row key, then with two.
local FEW_KEYS = {
	{ keys = { KeyF = "ctrl", KeyJ = "ctrl" },
		rows = { { "+f 20 -f", "f" }, { "+f 300 +j 20 -j -f", "ctrl+j" }, { "+f 600 -f", "" } } },
	{ keys = { KeyD = "shift", KeyF = "ctrl", KeyJ = "ctrl" },
		rows = { { "+d 20 +f 220 -d 20 -f", "d f" }, { "+f 20 +d 220 -f 20 -d", "f d" } } },
}

local function typed(rows, over)
	for _, row in ipairs(rows) do
		local strokes, down = HomeRow.play(over, row[1])
		helpers.assert_eq({ row[1], strokes, down }, { row[1], row[2] })
	end
end

helpers.describe("Releases of the home row keys (home-row-releases)", function()
	helpers.it("leave each key what it is worth, with the opposite hand rule", function()
		typed(OPPOSITE_HAND)
	end)

	helpers.it("leave each key what it is worth, when either hand is allowed", function()
		typed(EITHER_HAND, { opposite_hand = false })
		typed(ROLLED_UNDER_A_MODIFIER, { opposite_hand = false })
	end)

	helpers.it("leave each key what it is worth for a hand of one or two home row keys", function()
		for _, hand in ipairs(FEW_KEYS) do
			for _, opposite_hand in ipairs({ true, false }) do
				typed(hand.rows, { keys = hand.keys, opposite_hand = opposite_hand })
			end
		end
	end)

	helpers.it("never give a key struck again its own modifier", function()
		for _, script in ipairs({ "+f 20 +s 220 -f 20 +f 20 -f 20 -s", "+f 20 +s 600 -f 400 +f 20 -s 20 -f" }) do
			local strokes, down = HomeRow.play({ opposite_hand = false }, script)
			helpers.assert_eq({ strokes:find("ctrl", 1, true), down }, {}, script .. ": " .. strokes)
		end
	end)
end)
