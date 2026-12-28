--- tests/unit/keyboard/tap_hold/engine/test_engine_typed_text.lua

--- ==============================================================================
--- MODULE: Text And Shortcuts A Tap Types (Linux)
--- DESCRIPTION:
--- The keystrokes a one-shot Shift's result, a Backspace tap or a chord types:
--- on their own level, whatever modifier or lock is on, which is given back
--- after them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local engine, send, spell = Bench.engine, Bench.send, Bench.spell

local UP, DOWN, REPEAT = Bench.UP, Bench.DOWN, Bench.REPEAT
local CAPS, SPACE, A, B, C, SHIFT, RSHIFT, ALTGR, CTRL, RCTRL, LALT, WIN = 58, 57, 30, 48, 46, 42, 54, 100, 29, 97, 56, 125

local function lifted(code) return { code = code, value = UP, handoff = "suspended" } end
local function restored(code) return { code = code, value = DOWN, handoff = "restored" } end
local function key(code, value) return { code = code, value = value } end

--- What a key struck with the one-shot Shift armed sends, on an engine of `over`.
local function shifted(code, over, before)
	local e = engine({}, over)
	if before then before(e) end
	e:arm_one_shot(1000, function() return true end)
	return e:process(code, DOWN, 1100)
end

--- The same, armed by a tap: no input owner.
local function shifted_by_tap(code, over)
	local e = engine({ right_ctrl = { tap_action = "one_shot_shift", hold_modifier = "win", time_activation_seconds = 0.2 } }, over)
	send(e, RCTRL, DOWN, 1000)
	send(e, RCTRL, UP, 1100)
	return e:process(code, DOWN, 1200)
end

local function text_cases()
	helpers.it("types a result with each step's level keys, pressed in order and lifted in reverse", function()
		local over = { plan_text = function() return { { keycode = 16, mods = { "shift", "altgr" } }, { keycode = 17 } } end }
		helpers.assert_eq((shifted(SPACE, over)), { key(SHIFT, DOWN), key(ALTGR, DOWN), key(16, DOWN), key(16, UP), key(ALTGR, UP),
			key(SHIFT, UP), key(17, DOWN), key(17, UP) })
	end)

	helpers.it("refuses a plan on a level that has no key, naming it", function()
		local ok, err = pcall(shifted, SPACE, { plan_text = function() return { { keycode = 16, mods = { "hyper" } } } end })
		helpers.assert_true(not ok and tostring(err):find("no key for the level modifier hyper", 1, true) ~= nil, tostring(err))
	end)

	helpers.it("lifts the level keys the layout names, each once, and gives them back in reverse", function()
		local want = { lifted(ALTGR), lifted(SHIFT), key(12, DOWN), key(12, UP), restored(SHIFT), restored(ALTGR) }
		helpers.assert_eq((shifted(SPACE, { held_text_modifier_codes = function() return { ALTGR, SHIFT, ALTGR } end })), want)
		helpers.assert_eq((shifted(SPACE, { held_text_modifier_codes = function() return {} end },
			function(e) send(e, SHIFT, DOWN, 900) end)), { key(12, DOWN), key(12, UP) })
		helpers.assert_eq((shifted(SPACE, nil, function(e)
			send(e, RSHIFT, DOWN, 900)
			e:combination_hold({ mods = { ALTGR } })
			send(e, CTRL, DOWN, 910)
		end)), { lifted(RSHIFT), lifted(ALTGR), key(12, DOWN), key(12, UP), restored(ALTGR), restored(RSHIFT) })
	end)
end

local function capital_cases()
	helpers.it("types a capital as a real keystroke only when it is the key under Shift alone", function()
		local plans = {
			{ { { keycode = A, mods = { "shift" } } }, "42v 30v" },
			{ { { keycode = B, mods = { "shift" } } }, "42v 48v 48^ 42^" },
			{ { { keycode = A, mods = {} } }, "30v 30^" },
			{ { { keycode = A, mods = { "altgr" } } }, "100v 30v 30^ 100^" },
			{ { { keycode = A, mods = { "shift", "altgr" } } }, "42v 100v 30v 30^ 100^ 42^" },
			{ { { keycode = A, mods = { "shift" } }, { keycode = C, mods = {} } }, "42v 30v 30^ 42^ 46v 46^" },
		}
		for index, case in ipairs(plans) do
			local over = { plan_text = function() return case[1] end }
			helpers.assert_eq({ spell((shifted(A, over))), spell((shifted_by_tap(A, over))) }, { case[2], case[2] }, "plan " .. index)
		end
	end)

	helpers.it("hands a capital no key types to the injector, and to nobody under an input owner", function()
		local none = { plan_text = function() end }
		local rows, tap = shifted_by_tap(A, none)
		helpers.assert_eq({ rows, tap }, { {}, { type_text = "A" } })
		rows, tap = shifted(A, none)
		helpers.assert_eq({ rows, tap }, { {} })
	end)

	helpers.it("types a capital with Caps Lock released, only when the lock is on", function()
		local lock = { caps_locked = function() return true end }
		local typed = { key(CAPS, DOWN), key(CAPS, UP), key(SHIFT, DOWN), key(A, DOWN), key(A, UP), key(SHIFT, UP),
			key(CAPS, DOWN), key(CAPS, UP) }
		helpers.assert_eq((shifted(A, lock)), typed)
		helpers.assert_eq((shifted(SPACE, lock)), { key(CAPS, DOWN), key(CAPS, UP), key(12, DOWN), key(12, UP),
			key(CAPS, DOWN), key(CAPS, UP) })
		for _, off in ipairs({ false, 1 }) do
			helpers.assert_eq(spell((shifted(A, { caps_locked = function() return off end }))), "42v 30v")
			helpers.assert_eq(spell((shifted(SPACE, { caps_locked = function() return off end }))), "12v 12^")
		end
	end)

	helpers.it("types the result of a tapped key too, or hands it over", function()
		local keys = { caps_lock = { tap_action = "space", hold_modifier = "ctrl", time_activation_seconds = 0.2 },
			right_ctrl = { tap_action = "one_shot_shift", hold_modifier = "win", time_activation_seconds = 0.2 } }
		local e = engine(keys)
		send(e, RCTRL, DOWN, 1000)
		send(e, RCTRL, UP, 1100)
		send(e, CAPS, DOWN, 1200)
		helpers.assert_eq(send(e, CAPS, UP, 1300), "29^ 12v 12^")
		local hand = engine(keys, { plan_text = function() end })
		send(hand, RCTRL, DOWN, 1000)
		send(hand, RCTRL, UP, 1100)
		send(hand, CAPS, DOWN, 1200)
		local rows, tap = hand:process(CAPS, UP, 1300)
		helpers.assert_eq({ spell(rows), tap }, { "29^", { type_text = "-" } })
	end)
end

--- LAlt tapping Backspace at each press, with `down` physically down.
local function backspace_under(down, over)
	local e = engine({ left_alt = { tap_action = "backspace" } }, over)
	for index, code in ipairs(down) do send(e, code, DOWN, 900 + index) end
	return e, (e:process(LALT, DOWN, 1000))
end

local function chord_cases()
	helpers.it("lifts every modifier but the chord's own Ctrl around it, and gives it back", function()
		local _, delete = backspace_under({ SHIFT, WIN })
		helpers.assert_eq(delete, { lifted(SHIFT), lifted(WIN), key(111, DOWN), key(111, UP), restored(WIN), restored(SHIFT) })
		local _, word = backspace_under({ CTRL })
		helpers.assert_eq(word, { key(14, DOWN), key(14, UP) }, "the hand's Ctrl is the chord's")
		local _, both = backspace_under({ CTRL, SHIFT })
		helpers.assert_eq(both, { lifted(SHIFT), key(111, DOWN), key(111, UP), restored(SHIFT) })
	end)

	helpers.it("presses the chord's Ctrl when the layout says none is down", function()
		local none = { held_text_modifier_codes = function() return {} end, held_shortcut_modifier_codes = function() return {} end }
		local _, word = backspace_under({ CTRL }, none)
		helpers.assert_eq(word, { key(CTRL, DOWN), key(14, DOWN), key(14, UP), key(CTRL, UP) })
	end)

	helpers.it("lifts what the layout names once, whichever list names it", function()
		local _, rows = backspace_under({ SHIFT }, { held_text_modifier_codes = function() return { SHIFT, ALTGR } end,
			held_shortcut_modifier_codes = function() return { ALTGR, WIN } end })
		helpers.assert_eq(rows, { lifted(SHIFT), lifted(ALTGR), lifted(WIN), key(111, DOWN), key(111, UP), restored(WIN),
			restored(ALTGR), restored(SHIFT) })
	end)

	helpers.it("counts a modifier only a hold keeps down", function()
		local e = engine({ left_alt = { tap_action = "backspace" } })
		send(e, SHIFT, DOWN, 900)
		e:combination_hold({ mods = { WIN, RCTRL } })
		helpers.assert_eq(send(e, LALT, DOWN, 1000), "42^ 97^ 125^ 111v 111^ 125v 97v 42v")
	end)

	helpers.it("spends an armed one-shot Shift", function()
		local e = backspace_under({ SHIFT })
		send(e, LALT, UP, 1010)
		send(e, SHIFT, UP, 1020)
		e:arm_one_shot(1100, function() return true end)
		send(e, SHIFT, DOWN, 1110)
		send(e, LALT, DOWN, 1120)
		send(e, SHIFT, UP, 1130)
		helpers.assert_eq({ e.one_shot_until, send(e, A, DOWN, 1200) }, { nil, "pass" })
	end)
end

--- An engine whose keyboard "p" sets Ctrl+A apart as `config`.
local function with_chord(config, over)
	local options = { held_modifiers = function() return { ctrl = true } end, keyboard_of = function(source) return source end,
		keyboards = { p = { keys = {}, chords = { { evdev = A, mods = { ctrl = true }, binding = "p__ctrl_KeyA", config = config } } } } }
	for name, value in pairs(over or {}) do options[name] = value end
	local e = engine({}, options)
	send(e, CTRL, DOWN, 900)
	return e
end

local function own_chord_cases()
	helpers.it("types the key a chord is set to, without the chord's Ctrl, and spends the one-shot Shift", function()
		local e = with_chord({ tap_action = "enter" })
		e:arm_one_shot(950, function() return true end)
		local rows, tap = e:process(A, DOWN, 1000, Bench.from("p"))
		helpers.assert_eq({ rows, tap }, { { lifted(CTRL), key(28, DOWN), key(28, UP), restored(CTRL) } })
		helpers.assert_eq(e.one_shot_until, nil)
		helpers.assert_eq(spell((e:process(A, REPEAT, 1300, Bench.from("p")))), "29^ 28v 28^ 29v")
	end)

	helpers.it("leaves the key itself under its Ctrl while the chord's action is unarmed", function()
		local asked = {}
		local e = with_chord({ tap_action = "ai_fix" }, { tap_blocked = function(action) asked[#asked + 1] = action return true end })
		helpers.assert_eq((e:process(A, DOWN, 1000, Bench.from("p"))), { key(A, DOWN), key(A, UP) })
		helpers.assert_eq(asked, { "ai_fix" })
		local armed = with_chord({ tap_action = "ai_fix" }, { tap_blocked = function() return 1 end })
		local rows, tap, binding = armed:process(A, DOWN, 1000, Bench.from("p"))
		helpers.assert_eq({ rows, tap, binding }, { {}, "ai_fix", "p__ctrl_KeyA" })
	end)

	helpers.it("asks the switch of a catalogue action only, never of a key's own tap", function()
		local function never(action) error("asked of " .. tostring(action), 0) end
		for tap, want in pairs({ enter = "28v 28^", none = "", one_shot_shift = "" }) do
			local e = engine({ caps_lock = { tap_action = tap } }, { tap_blocked = never })
			helpers.assert_eq(send(e, CAPS, DOWN, 1000), want, tap)
		end
		local itself = engine({ caps_lock = { tap_action = "", hold_modifier = "ctrl", time_activation_seconds = 0.2 } }, { tap_blocked = never })
		send(itself, CAPS, DOWN, 1000)
		helpers.assert_eq(send(itself, CAPS, UP, 1100), "29^ 58v 58^")
	end)
end

helpers.describe("the text a tap types (engine-typed-text)", text_cases)
helpers.describe("the capital a tap types (engine-typed-text)", capital_cases)
helpers.describe("the shortcut a tap types (engine-typed-text)", chord_cases)
helpers.describe("the chord of one keyboard (engine-typed-text)", own_chord_cases)
