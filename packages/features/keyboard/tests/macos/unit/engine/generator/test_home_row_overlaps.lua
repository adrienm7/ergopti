--- tests/unit/keyboard/engine/generator/test_home_row_overlaps.lua

--- ==============================================================================
--- MODULE: Home Row Keys That Overlap Longer (macOS)
--- DESCRIPTION:
--- Longer sequences than test_home_row_sequences.lua: a letter struck again, a
--- modifier kept for the next hold, a roll after a shortcut. Each types what the
--- shared machine types on the other systems, and leaves nothing for the next
--- letters: a mark forgotten by a rule shows only there.
--- ==============================================================================

local helpers = require("tests.helpers")
local Events = require("tap_hold.engine.home_row_events")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")

-- { keys struck, what is typed }. A number waits that many ms.
local OPPOSITE_HAND = {
	{ "+d 190 +k 220 +a 20 +j 20 -j 20 -k 190 -d 20 -a", "shift+k shift+super+j" },
	{ "+spacebar 20 +k 400 -spacebar 120 -k", "spacebar k" },
	{ "+a 20 +d 20 +r 120 -d 120 -r 20 -a", "a d r" },
	{ "+j 20 +spacebar 20 +s 20 -j 20 -spacebar 300 -s", "j spacebar s" },
	{ "+l 190 +k 600 -k 400 +s 20 -l 20 -s", "alt+s" },
	{ "+d 20 +k 20 -d 220 -k", "d k" },
	{ "+j 220 +k 20 +a 300 -k 600 -a 300 -j", "ctrl+shift+a" },
	{ "+d 20 +f 220 -d 20 -f", "d f" },
	{ "+a 400 +r 300 -r 190 -a", "a r" },
	{ "+f 20 +r 300 -r 20 +l 220 -l 300 -f", "f r l" },
	{ "+f 300 +j 600 +s 300 -s 190 -j 220 -f", "ctrl+j s" },
	{ "+s 400 -s 20 LAYER 20 +d 220 -d 600 BASE 120 +d 190 -d", "s shift+d" },
	{ "+r -r 60 +f 60 -f 100 +f 300 +j -j -f", "r f f j" },
	{ "+f 20 +j 20 -j +r 20 -r 20 +j 20 -j -f", "ctrl+j r j" },
	{ "+f 20 +j 20 -j +d 300 +k -k -d -f", "ctrl+j ctrl+shift+k" },
	{ "+f 20 +r 20 -f -r 20 +d 300 +j -j -d", "f r d j" },
	{ "+f 20 +right_command -right_command 20 -f 50 +d 300 +k -k -d", "f d k" },
	{ "+f -f 160 +f 300 +j -j -f", "f f j" },
	{ "+s 20 +spacebar 20 +right_command -right_command 20 -spacebar -s 20 +f 300 +j -j -f", "s spacebar f j" },
	{ "+f 20 +j 20 +r 20 -f -j -r 300 +d 20 +k 20 -k -d", "f j r shift+k" },
	{ "+f 20 +j 300 -f 200 +f 20 +k 20 -j 20 -k -f", "ctrl+j ctrl+k" },
	{ "+a 20 +s 20 +d 20 +f 20 +j 20 -j -f -d -s -a", "ctrl+shift+alt+super+j" },
	{ "+a 20 +s 20 +d 20 +f 20 +j 20 +k 20 -a -s -d -f -j -k", "a s d f j k" },
	{ "+f 20 +d 20 +j 20 -j -f 20 +k 20 -k -d", "ctrl+shift+j shift+k" },
	{ "+a 300 +s 300 +d 300 +f 300 +j -j -f -d 20 +f 20 +d 20 -f -d -s -a", "ctrl+shift+alt+super+j f d" },
	{ "+a 300 +j -j +s 300 +d 300 +f 300 -a 20 +a 20 +r -r -a -f -d -s", "super+j s d f a r" },
	{ "+f 20 +r 20 -r 200 +d 20 +j 20 -j -d 20 +k -k -f", "f r shift+j k" },
	{ "+f 20 +right_command -right_command 200 +d 20 +j 20 -j -d 20 +k -k -f", "f shift+j k" },
	{ "+f 20 +j 20 +r 20 -j -r 200 +d 20 +k 20 -k -d 20 +l -l -f", "f j r shift+k l" },
	{ "+f 20 +j 20 -j +d 20 +right_command 20 -right_command 20 +k 20 -k -d -f", "ctrl+j ctrl+shift+k" },
	{ "LAYER +f -f BASE +j -j 200 +f 20 +j 20 -j 20 +k 20 -k -f", "ctrl+j ctrl+j ctrl+k" },
	{ "LAYER +f -f BASE +j -j 200 +f 20 +j 20 -j 20 +k 20 -k 20 +l -l -f", "ctrl+j ctrl+j ctrl+k ctrl+l" },
	{ "+j 20 +spacebar 20 -spacebar 20 +k 20 +s 20 -s 20 +f 20 -f -k -j", "ctrl+spacebar ctrl+shift+s ctrl+shift+f" },
	{ "+d 300 +s 20 +l 20 -l 20 +f 300 +k -k -f -s -d", "shift+alt+l ctrl+shift+alt+k" },
	{ "+s 120 +f 220 -s 20 +d 20 -f 20 -d", "s f d" },
	{ "+f -f 160 +f 20 -f 20 +l 300 +r -r -l", "f f l r" },
	{ "+left_arrow -left_arrow 20 +f 300 +j -j -f", "left_arrow ctrl+j" },
}

local EITHER_HAND = {
	{ "+s 300 +d 20 -s 20 +r 20 -r -d 200 +f 220 +j -j -f", "s d r ctrl+j" },
	{ "+s 400 +d 220 +spacebar 20 -d 220 -spacebar 400 -s", "shift+alt+spacebar" },
	{ "+f 120 +a 220 -a 190 +s 190 -f 220 -s", "f a s" },
	{ "LAYER 20 +d 300 -d 20 +d 20 -d 20 +r 20 -r", "r" },
	{ "+d 20 -d 120 +a 120 +j 600 -j 120 -a", "d a j" },
	{ "+s 20 LAYER 20 +d 20 -s 300 -d", "s" },
	{ "+d 600 -d 300 +d 120 -d", "d" },
	{ "+f 20 +k 120 -k 20 -f", "ctrl+k" },
	{ "+f 300 -f 20 +j 120 +s 220 -j 20 -s", "f j s" },
	{ "LAYER 20 +d 300 -d 20 +d 600 +a 20 -d 600 -a 20 +r 20 -r", "super+r" },
	{ "+s 300 +d 20 -s 20 +k 20 -k 20 +j -j -d", "s d k j" },
	{ "+s 300 +d 20 -s 20 +k 20 -k -d 20 +f 20 +j 20 -j -f", "s d k f j" },
	{ "+f 300 +d 20 -f 20 +j 20 -j -d 100 +s 300 +k -k -s", "f d j s k" },
	{ "+s 300 +d 20 -s 20 +k -k 200 +f 300 +j 20 -j -f 20 +k -k -d", "s d k ctrl+j k" },
	{ "+s 300 +d 20 -s 20 +k -k -d 300 +f 20 +j 20 -j -f", "s d k ctrl+j" },
	{ "+s 300 +d 20 -s 20 +k -k 20 +f 300 +j -j -f -d", "s d k f j" },
	{ "+f 300 +d 20 +s 20 +a 20 -a -s -d -f", "ctrl+shift+alt+a" },
}

local LAYER_ONE_SHOTS = {
	{ "LAYER 220 +d 220 -d 220 BASE 300 +j 190 LAYER 190 +k 600 -k 400 -j 220 +r 20 -r", "shift+j shift+r" },
	{ "+d 190 +k 190 -k 190 -d", "d k" },
}

-- One key waits under a letter on macOS, so a third makes all three letters
-- (project-home-row-macos-holds-one-key-under): the other systems type Ctrl+Shift+J.
local THIRD_KEY = {
	{ "+f 300 +d 20 +j 20 -f 20 -j -d", "f d j" },
}

local function typed(rows, over)
	for _, row in ipairs(rows) do
		local strokes, down = HomeRow.play(over, row[1])
		helpers.assert_eq({ row[1], strokes, down }, { row[1], row[2] })
	end
end

helpers.describe("home row keys that overlap longer (home-row-overlaps)", function()
	helpers.it("types and modifies them with the opposite hand rule", function() typed(OPPOSITE_HAND) end)

	helpers.it("types and modifies them when either hand is allowed", function()
		typed(EITHER_HAND, { opposite_hand = false })
		typed(THIRD_KEY, { opposite_hand = false })
	end)

	helpers.it("arms and spends the one-shots alone", function() typed(LAYER_ONE_SHOTS, { tap_hold = false }) end)

	helpers.it("leaves a letter to a layer without one-shots", function()
		typed({ { "LAYER +f 300 +j -j -f", "f j" }, { "LAYER +f 300 -f BASE 200 +f 300 +j -j -f", "f ctrl+j" } }, { one_shot = {} })
	end)

	helpers.it("counts a letter as typing up to the last instant of the term, not one more", function()
		-- 150 ms after another letter, 175 ms after itself.
		typed({ { "+r -r 149 +f 300 +j -j -f", "r f j" }, { "+r -r 150 +f 300 +j -j -f", "r ctrl+j" },
			{ "+f -f 174 +f 300 +j -j -f", "f f j" }, { "+f -f 175 +f 300 +j -j -f", "f ctrl+j" } })
	end)

	helpers.it("writes the start of a term and a sum as Karabiner reads them", function()
		helpers.assert_eq(Events.past("x"),
			{ type = "expression_if", expression = "system.now.milliseconds >= ke_held_hr_x + 1" })
		helpers.assert_eq(Events.any_of("x", "y"), { type = "expression_if", expression = "ke_held_hr_x + ke_held_hr_y >= 1" })
	end)
end)
