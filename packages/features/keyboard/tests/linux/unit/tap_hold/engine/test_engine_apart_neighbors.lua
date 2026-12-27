--- tests/unit/keyboard/tap_hold/engine/test_engine_apart_neighbors.lua

--- ==============================================================================
--- MODULE: Keys Set Apart And Their Neighbors (Linux)
--- DESCRIPTION:
--- A key set apart on one keyboard has rules of its own, but it is still that
--- key to the others: the combinations of Left Alt, Right Ctrl and Caps Lock
--- read the configuration of the keyboard it is held on, and the desktop sees
--- one key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local spell, from = Bench.spell, Bench.from

local UP, DOWN = Bench.UP, Bench.DOWN
local CTRL, RCTRL, LALT, SHIFT, RMETA, A = 29, 97, 56, 42, 126, 30

local function apart(keyboards, keys, over)
	local options = { keyboard_of = function(source) return keyboards[source] and source end, keyboards = keyboards }
	for name, value in pairs(over or {}) do options[name] = value end
	return Bench.engine(keys, options)
end

--- One event of the keyboard `name`, with the keys the hook sees down.
local function strike(e, name, code, value, at, down)
	local receipt = from(name)
	if down then
		receipt.physical_down = {}
		for _, held in ipairs(down) do receipt.physical_down[held] = true end
	end
	return e:process(code, value, at, receipt)
end

local function key(tap, hold) return { tap_action = tap, hold_modifier = hold, time_activation_seconds = 0.2 } end

local function neighbor_cases()
	helpers.it("types what Left Alt types under the Right Ctrl of the keyboard it is held on", function()
		local one_shot, plain = key("one_shot_shift", "shift"), key("copy", "ctrl")
		for _, case in ipairs({
			{ own = one_shot, general = plain, on = "p", shifted = true },
			{ own = plain, general = one_shot, on = "p", shifted = false },
			{ own = plain, general = one_shot, on = "q", shifted = true },
			{ own = one_shot, general = plain, on = "q", shifted = false },
		}) do
			-- Another key of the same keyboard is held too: it is no Right Ctrl.
			local e = apart({ p = { keys = { right_ctrl = { evdev = RCTRL, binding = "p__right_ctrl", config = case.own },
				caps_lock = { evdev = 58, binding = "p__caps_lock", config = key("copy", "ctrl") } } } },
				{ right_ctrl = case.general, left_alt = { tap_action = "tab" } })
			strike(e, "p", 58, DOWN, 900, { 58 })
			strike(e, case.on, RCTRL, DOWN, 1000, { 58, RCTRL })
			-- Shift+Tab leaves the two holds, Ctrl and Shift, and gives them back.
			helpers.assert_eq(spell((strike(e, "q", LALT, DOWN, 1010, { 58, RCTRL, LALT }))),
				case.shifted and "42^ 29^ 42v 15v 15^ 42^ 29v 42v" or "15v 15^", case.on)
		end
	end)

	helpers.it("reads no other key held on that keyboard as Right Ctrl", function()
		local e = apart({ p = { keys = { caps_lock = { evdev = 58, binding = "p__caps_lock", config = key("one_shot_shift", "win") } } } },
			{ left_alt = { tap_action = "tab" } })
		strike(e, "p", 58, DOWN, 900, { 58 })
		strike(e, "q", RCTRL, DOWN, 1000, { 58, RCTRL })
		helpers.assert_eq(spell((strike(e, "q", LALT, DOWN, 1010, { 58, RCTRL, LALT }))), "15v 15^")
	end)

	helpers.it("types Right Ctrl's plain Backspace while Left Alt's one-shot Shift is up", function()
		local keys = { right_ctrl = { tap_action = "backspace" }, left_alt = { tap_action = "one_shot_shift" } }
		helpers.assert_eq(Bench.send(Bench.engine(keys), RCTRL, DOWN, 1000), "14v 14^")
	end)

	helpers.it("types Delete under a Left Shift, whichever keyboard sets Left Alt apart", function()
		local e = apart({ p = { keys = { left_alt = { evdev = LALT, binding = "p__left_alt", config = { tap_action = "backspace" } } } } })
		strike(e, "q", SHIFT, DOWN, 900, { SHIFT })
		helpers.assert_eq(spell((strike(e, "p", LALT, DOWN, 1000, { SHIFT, LALT }))), "42^ 111v 111^ 42v")
	end)
end

local function native_cases()
	helpers.it("knows a key passed on its own keyboard as the one key the desktop sees", function()
		for _, code in ipairs({ 0, A }) do
			local own = { evdev = code, typing = true, binding = "p__key", config = { tap_action = "copy" } }
			local held = { evdev = code, binding = "q__key", config = key("", "win") }
			local e = apart({ p = { keys = { key = own } }, q = { keys = { key = held } } })
			e:process(CTRL, DOWN, 900)
			helpers.assert_eq(spell((e:process(code, DOWN, 1000, from("p")))), "pass", "under Ctrl it is itself")
			e:process(code, DOWN, 1010, from("q"))
			local rows = e:process(code, UP, 1100, from("q"))
			helpers.assert_eq({ rows[#rows - 1], rows[#rows] }, { { code = code, value = UP, handoff = "suspended" },
				{ code = code, value = DOWN, handoff = "restored" } }, "the hand still holds it on the other keyboard")
		end
	end)

	helpers.it("types the capital of a letter that holds a modifier on its own keyboard", function()
		local letter = { evdev = A, typing = true, binding = "p__KeyA", config = key("", "win") }
		local e = apart({ p = { keys = { KeyA = letter } } })
		e:arm_one_shot(900, function() return true end)
		e:process(A, DOWN, 1000, from("p"))
		helpers.assert_eq(spell((e:process(A, UP, 1100, from("p")))), "42v 30v 30^ 42^")
	end)

	helpers.it("masks the right Super of a keyboard that taps it twice", function()
		local e = apart({ p = { keys = { right_super = { evdev = RMETA, binding = "p__right_super",
			config = { tap_action = "none", tap_action_2 = "copy", time_activation_seconds = 0.2 } } } } }, {},
			{ tap_dance_fields = require("tap_hold.engine.loader").tap_dance_fields() })
		helpers.assert_eq(spell((e:process(RMETA, DOWN, 1000, from("p")))), "126v")
		helpers.assert_eq(spell((e:process(RMETA, UP, 1500, from("p")))), "194v 194^ 126^")
	end)
end

helpers.describe("the neighbors of a key set apart (engine-apart-neighbors)", neighbor_cases)
helpers.describe("the desktop's view of a key set apart (engine-apart-neighbors)", native_cases)
