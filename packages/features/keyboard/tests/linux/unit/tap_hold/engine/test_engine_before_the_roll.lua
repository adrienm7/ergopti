--- tests/unit/keyboard/tap_hold/engine/test_engine_before_the_roll.lua

--- ==============================================================================
--- MODULE: Keys Around An Undecided One (Linux)
--- DESCRIPTION:
--- While Space waits to be decided, the keys that were down before it keep their
--- own releases, the key struck over it keeps its action, and one struck on two
--- keyboards keeps both.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local send, spell, steps, from = Bench.send, Bench.spell, Bench.steps, Bench.from

local UP, DOWN, REPEAT = Bench.UP, Bench.DOWN, Bench.REPEAT
local SPACE, CAPS, ESC, TAB, SHIFT, LALT, A, B = 57, 58, 1, 15, 42, 56, 30, 48

local function roll(tap, modifier) return { tap_action = tap, hold_modifier = modifier, time_activation_seconds = 0.2 } end

local function engine(keys, over)
	local all = { space = roll("space", "shift") }
	for id, key in pairs(keys or {}) do all[id] = key end
	local options = { roll_keys = { "space", "caps_lock" } }
	for name, value in pairs(over or {}) do options[name] = value end
	return Bench.engine(all, options)
end

local function earlier_cases()
	helpers.it("lets go of a hold taken before it", function()
		local e = engine({ tab = roll("copy", "win") })
		-- The layout answers that no modifier is down: Space waits all the same.
		e.held_modifiers = function() return {} end
		send(e, TAB, DOWN, 900)
		send(e, SPACE, DOWN, 1000)
		helpers.assert_eq({ send(e, TAB, UP, 1010), e.undecided, next(e.key_refs) }, { "125^", SPACE })
	end)

	helpers.it("repeats and lets go of an instant key pressed before it", function()
		local e = engine({ caps_lock = { tap_action = "enter" } })
		send(e, CAPS, DOWN, 900)
		send(e, SPACE, DOWN, 1000)
		helpers.assert_eq({ send(e, CAPS, REPEAT, 1010), send(e, CAPS, UP, 1020), next(e.instant_down) }, { "28v 28^", "" })
	end)

	helpers.it("is not decided by the release of a key pressed before the one struck over it", function()
		local e = engine()
		send(e, B, DOWN, 900)
		send(e, SPACE, DOWN, 1000)
		send(e, A, DOWN, 1010)
		helpers.assert_eq({ send(e, B, UP, 1020), e.undecided }, { "pass", SPACE })
		helpers.assert_eq(send(e, SPACE, UP, 1100), "57v 57^ 30v")
	end)

	helpers.it("knows a key that repeats as still down", function()
		local e = engine({ left_alt = { tap_action = "backspace" } })
		send(e, SHIFT, DOWN, 900)
		send(e, SHIFT, REPEAT, 1200)
		helpers.assert_eq(send(e, LALT, DOWN, 1210), "42^ 111v 111^ 42v", "Delete, as under any held Shift")
	end)
end

local function struck_cases()
	helpers.it("keeps the action of a key struck and let go under its hold", function()
		local e = engine({ escape = { tap_action = "copy" } })
		-- The layout answers before the hold reaches the desktop.
		e.held_modifiers = function() return {} end
		send(e, SPACE, DOWN, 1000)
		send(e, ESC, DOWN, 1010)
		local rows, tap, binding = e:process(ESC, UP, 1020)
		helpers.assert_eq({ spell(rows), tap, binding }, { "42v", "copy", "tap_hold__escape" })
	end)

	helpers.it("lists every step of a typing key struck on both keyboards", function()
		local e = engine({ caps_lock = roll("caps_lock", "ctrl") })
		local port = Bench.capture(e)
		e:process(SPACE, DOWN, 1000, from("a"))
		e:process(CAPS, DOWN, 1010, from("a"))
		local _, _, _, journal = e:process(CAPS, DOWN, 1020, from("b"))
		helpers.assert_eq(steps(journal), { "57v 57^ @57", " @58", "29v @58", " @58" })
		helpers.assert_true(journal[4].origin == port.tokens[3], "the second press leaves in its own window")
	end)

	helpers.it("types nothing for a key held back before the hook could tell its window", function()
		local e
		-- The capture is installed while Space's tap asks what the one-shot Shift types.
		e = engine({ caps_lock = roll("caps_lock", "ctrl") }, { one_shot_result = function() Bench.capture(e) return "-" end })
		local function press(code, value, at)
			local receipt = from("a")
			receipt.physical_down = {}
			return e:process(code, value, at, receipt)
		end
		e:arm_one_shot(990, function() return true end)
		press(SPACE, DOWN, 1000)
		press(CAPS, DOWN, 1010)
		helpers.assert_eq(spell((press(SPACE, UP, 1100))), "12v 12^")
		helpers.assert_eq(e.undecided, CAPS)
		local rows, _, _, journal = press(CAPS, UP, 1110)
		helpers.assert_eq({ rows, journal }, { {}, { refused = true } })
	end)

	helpers.it("claims no release for a window lost before it", function()
		local e = engine({ caps_lock = roll("caps_lock", "ctrl") })
		e.held_modifiers = function() return {} end
		local port = Bench.capture(e)
		e:process(SPACE, DOWN, 1000)
		e:process(CAPS, DOWN, 1010)
		local checks = 0
		port.current_now = function() checks = checks + 1 return checks <= 2 end
		local _, _, _, journal = e:process(CAPS, UP, 1020)
		local claimed = 0
		for _, step in ipairs(journal) do if step.origin == port.tokens[2] then claimed = claimed + 1 end end
		helpers.assert_true(claimed <= 1, "its press only, never the release")
	end)
end

helpers.describe("the keys down before an undecided one (engine-before-the-roll)", earlier_cases)
helpers.describe("the keys struck over an undecided one (engine-before-the-roll)", struck_cases)
