--- tests/unit/keyboard/tap_hold/engine/test_engine_joined_holds.lua

--- ==============================================================================
--- MODULE: A Hold Joined Over An Undecided Key (Linux)
--- DESCRIPTION:
--- Two keyboards whose events do not say which one they come from: the second
--- presses a key the first already holds, while Space waits to be decided. The
--- press sends nothing new, yet it was struck over Space and decides it once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local spell = Bench.spell

local UP, DOWN = Bench.UP, Bench.DOWN
local CAPS, SPACE, SHIFT = 58, 57, 42

local function hold(tap, modifier) return { tap_action = tap, hold_modifier = modifier, time_activation_seconds = 0.2 } end

--- An engine where one keyboard holds Caps Lock and Left Shift, then presses Space.
local function waiting()
	local e = Bench.engine({ caps_lock = hold("copy", "ctrl"), left_shift = hold("copy", "shift"), space = hold("space", "alt") },
		{ roll_keys = { "space" }, held_modifiers = function() return {} end })
	e:process(CAPS, DOWN, 1000)
	e:process(SHIFT, DOWN, 1010)
	e:process(SPACE, DOWN, 1500)
	helpers.assert_eq(e.undecided, SPACE)
	return e
end

helpers.describe("a hold joined over an undecided key (engine-joined-holds)", function()
	helpers.it("counts as a key struck under the hold: Alt is no lone Alt", function()
		local e = waiting()
		helpers.assert_eq(spell((e:process(CAPS, DOWN, 1510))), "")
		helpers.assert_eq(spell(e:tick(1701)), "56v")
		helpers.assert_eq(spell((e:process(SPACE, UP, 1800))), "56^")
	end)

	helpers.it("types the tap once when two are struck, not again at the release", function()
		local e = waiting()
		e:process(CAPS, DOWN, 1510)
		helpers.assert_eq(spell((e:process(SHIFT, DOWN, 1520))), "57v 57^")
		helpers.assert_eq(spell((e:process(SPACE, UP, 1600))), "")
	end)
end)
