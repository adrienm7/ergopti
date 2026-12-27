--- tests/unit/keyboard/tap_hold/engine/test_engine_stop_and_lend.lua

--- ==============================================================================
--- MODULE: Stopping, Lending And Dancing Around Other Keys (Linux)
--- DESCRIPTION:
--- After a stop every key starts over, whatever it was doing. A hold lent to a
--- pair is no longer its key's to lift. A tap dance under way decides before
--- another key's press, never on its release.
--- ==============================================================================

local helpers = require("tests.helpers")

local Script = require("tests.unit.keyboard.tap_hold.engine.two_keyboards_script")
local engine, plays = Script.engine, Script.plays

local CAPS, A = 58, 30
local CTRL = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local ALT_TAB = { tap_action = "copy", hold_modifier = "alt", time_activation_seconds = 0.2 }
local LAYER = { tap_action = "copy", hold_layer = "nav", time_activation_seconds = 0.2 }
local ACTION = { tap_action = "paste" }

--- A key that pastes on one tap, cuts on two and holds Ctrl.
local function dancing(keys)
	local all = { caps_lock = { tap_action = "paste", hold_modifier = "ctrl", time_activation_seconds = 0.2, tap_action_2 = "cut" } }
	for id, key in pairs(keys or {}) do all[id] = key end
	return engine(all, { tap_dance_fields = require("tap_hold.engine.loader").tap_dance_fields() })
end

local function stop_cases()
	for name, story in pairs({
		["an action"] = { "KB win v 1000 = paste<tap_hold__win>", "KB win v 2000 = paste<tap_hold__win>" },
		["a hold"] = { "KB caps v 1000 = 29v", "KB caps v 2000 = 29v\nKB caps ^ 2100 = 29^ copy<tap_hold__caps_lock>" },
		["a key typed as itself"] = { "KB lctrl v 1000 = pass\nKB tab v 1010 = pass", "KB tab v 2000 = 56v" },
		["a layer key"] = { "KB lalt v 1000 =\nKB A v 1010 = 105v",
			"KB A v 2000 = pass\nKB A ^ 2010 = pass\nKB lalt v 2020 =\nKB A v 2030 = 105v" },
	}) do
		for _, keyboard in ipairs({ "-", "a" }) do
			helpers.it("starts " .. name .. " over after a stop (keyboard " .. keyboard .. ")", function()
				local e = engine({ win = ACTION, caps_lock = CTRL, tab = ALT_TAB, left_alt = LAYER })
				plays(e, (story[1]:gsub("KB", keyboard)))
				e:release_all()
				plays(e, (story[2]:gsub("KB", keyboard)))
			end)
		end
	end

	helpers.it("forgets which keyboard held a key", function()
		local e = engine({})
		plays(e, "a K v 1000 = pass")
		e:release_all()
		plays(e, "b K v 2000 = pass\nb K ^ 2010 = pass")
		helpers.assert_eq(e.physical_down, {})
	end)

	helpers.it("forgets a dance waiting for its next tap, and an undecided key", function()
		local e = dancing()
		plays(e, "- caps v 1000 = 29v\n- caps ^ 1100 = 29^")
		e:release_all()
		plays(e, "tick 3000 =")
		local roll = engine({ caps_lock = { tap_action = "caps_lock", hold_modifier = "ctrl", time_activation_seconds = 0.2 } },
			{ roll_keys = { "caps_lock" } })
		plays(roll, "- caps v 1000 =")
		roll:release_all()
		plays(roll, "tick 3000 =\n- A v 3010 = pass\n- A ^ 3020 = pass")
		helpers.assert_eq(roll:combination_first_available(CAPS), true)
	end)

	helpers.it("forgets an armed Shift, armed modifiers and a key whose text it typed", function()
		local e = engine({}, { key_text = function(code) return code == 57 and " " or "a" end,
			one_shot_result = function(char) return char == " " and "-" or nil end,
			plan_text = function() return { { keycode = 12, mods = {} } } end })
		e:arm_one_shot(1000, function() return true end)
		e:release_all()
		helpers.assert_eq(e:input_arm_state(), nil)
		plays(e, "- A v 1010 = pass\n- A ^ 1020 = pass")
		e:arm_one_shot(1030, function() return true end)
		plays(e, "- space v 1040 = 12v 12^")
		e:arm_sticky(1050, { 29 })
		e:release_all()
		helpers.assert_eq({ e:input_arm_state(), e:sticky_armed() }, {})
		plays(e, "- space v 1060 = pass\n- A v 1070 = pass")
	end)

	helpers.it("knows a key by its own code again after a chord's press was cut short", function()
		local e = engine({}, { keyboard_of = function() return "pad" end, held_modifiers = function() return { ctrl = true } end,
			keyboards = { pad = { keys = {}, chords = { { evdev = A, mods = { ctrl = true }, config = ACTION, binding = "pad_chord" } } } } })
		plays(e, "a A v 1000 = paste<pad_chord>")
		helpers.assert_true(e:key_code(A, "a") ~= A, "the press is the chord's")
		e:release_all()
		helpers.assert_eq(e:key_code(A, "a"), A)
	end)

	helpers.it("hands back the modifier the hand holds too as its own share, not the hand's", function()
		local e = engine({ caps_lock = CTRL })
		plays(e, "- lctrl v 1000 = pass\n- caps v 1010 =")
		e:take_custody()
		helpers.assert_eq(e:release_all(), {})
		helpers.assert_eq(e:take_custody(), { { code = 29, value = 0, physical = false, holder = "hold" } })
	end)
end

local function lend_cases()
	helpers.it("offers no key to a pair while another is held", function()
		local e = engine({ caps_lock = CTRL })
		plays(e, "- caps v 1000 = 29v")
		helpers.assert_eq(e:combination_first_available(A), false)
	end)

	helpers.it("offers no left Alt to a pair while a key that silences its armed Shift is down", function()
		local e = engine({ left_alt = { tap_action = "one_shot_shift" } })
		e.by_code[56].tap_at_down = false
		helpers.assert_eq(Script.spell(e:process(37, 1, 1000, Script.receipt("a", { [97] = true }))), "pass")
		helpers.assert_eq(e:combination_first_available(56), false)
		helpers.assert_eq(Script.spell(e:process(37, 0, 1010, Script.receipt("a", {}))), "pass")
		helpers.assert_eq(e:combination_first_available(56), true)
	end)

	helpers.it("lifts nothing for a key let go while its hold was lent", function()
		local e = engine({ caps_lock = CTRL, left_alt = LAYER })
		plays(e, "- caps v 1000 = 29v")
		local rows, frame = e:combination_lift(CAPS)
		helpers.assert_eq(Script.spell(rows), "29^")
		plays(e, "- caps ^ 1100 =")
		helpers.assert_eq(e:combination_restore(frame), {})
		plays(e, "- lalt v 1200 =\n- A v 1210 = 105v")
		local layered = engine({ caps_lock = LAYER })
		plays(layered, "- caps v 1000 =")
		layered:combination_lift(CAPS)
		layered:combination_hold({ layer = true })
		plays(layered, "- caps ^ 1100 =\n- A v 1110 = 105v")
	end)

	helpers.it("opens the layer as usual after a pair that held modifiers only", function()
		local e = engine({ caps_lock = LAYER })
		local _, pair = e:combination_hold({ mods = { 42 } })
		e:combination_release(pair)
		plays(e, "- caps v 1000 =\n- A v 1010 = 105v")
	end)

	helpers.it("gives a modifier back to its key without opening the layer", function()
		local e = engine({ caps_lock = CTRL })
		plays(e, "- caps v 1000 = 29v")
		local _, frame = e:combination_lift(CAPS)
		helpers.assert_eq(Script.spell(e:combination_restore(frame)), "29v")
		plays(e, "- A v 1010 = pass\n- caps ^ 1100 = 29^")
	end)

	helpers.it("takes the pointer for no key of the keyboard", function()
		local e = engine({ caps_lock = LAYER })
		plays(e, "- caps v 1000 =\n- A v 1010 = 105v")
		helpers.assert_eq(e:pointer_bound(), false)
	end)

	helpers.it("forgets a count set on a pair's layer once the pair lets go", function()
		local e = engine({ caps_lock = LAYER }, { nav_layer = { [36] = { repeat_count = 3 },
			[37] = { chords = { { mods = {}, keys = { 105 } } }, counted = true } } })
		local _, pair = e:combination_hold({ layer = true })
		plays(e, "- J v 1000 =\n- J ^ 1010 =")
		e:combination_release(pair)
		plays(e, "- caps v 1020 =\n- K v 1030 = 105v")
	end)
end

local function dance_cases()
	helpers.it("counts two taps around another key's repeat and release", function()
		plays(dancing(), [[
			- A v 1000 = pass
			- caps v 1010 = 29v
			- caps ^ 1080 = 29^
			- A r 1090 = pass
			- A ^ 1100 = pass
			- caps v 1150 = cut<tap_hold__caps_lock>
		]])
	end)

	helpers.it("runs the tap before what the next key does", function()
		for press, said in pairs({ A = "30v*", lalt = "56v", win = "paste<tap_hold__win>" }) do
			plays(dancing({ win = ACTION, left_alt = ALT_TAB }), ([[
				- caps v 1010 = 29v
				- caps ^ 1080 = 29^
				- KEY v 1100 = paste<tap_hold__caps_lock> SAID
			]]):gsub("KEY", press):gsub("SAID", said))
		end
	end)

	helpers.it("runs the tap waiting before a pair that took the next key, once", function()
		local e = dancing()
		plays(e, "- caps v 1000 = 29v\n- caps ^ 1080 = 29^")
		helpers.assert_eq(Script.spell(e:combination_interrupt(1100)), "paste<tap_hold__caps_lock>")
		plays(e, "tick 3000 =")
	end)

	helpers.it("lets a key struck under its hold through unchanged", function()
		plays(dancing(), [[
			- caps v 1010 = 29v
			- A v 1080 = pass
			- A ^ 1090 = pass
			- caps ^ 1100 = 29^
			tick 3000 =
		]])
	end)

	helpers.it("taps nothing after a click under it, and still taps after an earlier click", function()
		local clicked = dancing()
		plays(clicked, "- caps v 1000 = 29v")
		clicked:activity()
		plays(clicked, "tick 1010 =\n- caps ^ 1080 = 29^\ntick 3000 =")
		local before = dancing()
		before:activity()
		plays(before, "- caps v 1000 = 29v\ntick 1010 =\n- caps ^ 1080 = 29^\ntick 3000 = paste<tap_hold__caps_lock>@58")
	end)
end

helpers.describe("stopping the tap-hold engine (engine-stop-lend)", stop_cases)
helpers.describe("lending a hold to a pair (engine-stop-lend)", lend_cases)
helpers.describe("a tap dance around other keys (engine-stop-lend)", dance_cases)
