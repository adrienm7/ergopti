--- tests/unit/keyboard/tap_hold/engine/test_engine_one_press_at_a_time.lua

--- ==============================================================================
--- MODULE: What Each Press Takes From The Others (Linux)
--- DESCRIPTION:
--- A key struck while another is held makes it a hold, whatever the struck key
--- then does. A press already down is not taken again, and what an armed Shift
--- or modifier wrapped stays with that press until its release.
--- ==============================================================================

local helpers = require("tests.helpers")

local Script = require("tests.unit.keyboard.tap_hold.engine.two_keyboards_script")
local plays = Script.plays

local CTRL = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local ALT_TAB = { tap_action = "copy", hold_modifier = "alt", time_activation_seconds = 0.2 }
local LAYER = { tap_action = "copy", hold_layer = "nav", time_activation_seconds = 0.2 }
local ACTION = { tap_action = "paste" }
local SHIFT_ON_HOLD = { tap_action = "one_shot_shift", time_activation_seconds = 0.2 }

local TEXT = { [30] = "a", [48] = "b", [52] = ".", [57] = " " }
local PLAN = { A = { keycode = 30, mods = { "shift" } }, B = { keycode = 48, mods = { "shift" } },
	["-"] = { keycode = 12, mods = {} }, [":"] = { keycode = 39, mods = {} } }
local RESULTS = { [" "] = "-", ["."] = ":" }

--- An engine on a layout: "a" and "b" have a capital, Space gives "-", "." ":".
local function engine(keys, over)
	local options = { key_text = function(code) return TEXT[code] end, one_shot_result = function(char) return RESULTS[char] end,
		plan_text = function(text) return PLAN[text] and { PLAN[text] } or nil end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Script.engine(keys, options)
end

local function always() return true end

local function struck_cases()
	helpers.it("is a hold when the key struck under it is the layer's, itself or swallowed, let go last", function()
		local swallowed = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = 0.2 }
		for struck, said in pairs({ tab = "pass", lalt = "" }) do
			plays(engine({ caps_lock = LAYER, tab = ALT_TAB, left_alt = swallowed }), ([[
				- caps v 1000 =
				- KEY v 1010 = SAID
				- caps ^ 1100 =
				- KEY ^ 1110 = SAID
			]]):gsub("KEY", struck):gsub("SAID", said))
		end
	end)

	helpers.it("is a hold when the key struck under its modifier is itself or acts at once", function()
		for struck, said in pairs({ tab = "pass", win = "paste<tap_hold__win>" }) do
			plays(engine({ caps_lock = CTRL, tab = ALT_TAB, win = ACTION }), ([[
				- caps v 1000 = 29v
				- KEY v 1010 = SAID
				- caps ^ 1100 = 29^
			]]):gsub("KEY", struck):gsub("SAID", said))
		end
	end)

	helpers.it("is a hold when a letter or another held key struck under it is let go last", function()
		for struck, said in pairs({ B = "pass", lalt = "56v" }) do
			plays(engine({ caps_lock = CTRL, left_alt = ALT_TAB }), ([[
				- caps v 1000 = 29v
				- KEY v 1010 = SAID
				- caps ^ 1100 = 29^
			]]):gsub("KEY", struck):gsub("SAID", said))
		end
	end)

	helpers.it("arms no Shift for a right Ctrl that Shift+Tab or a skipped left Alt was struck under", function()
		plays(engine({ right_ctrl = { tap_action = "one_shot_shift", hold_modifier = "ctrl", time_activation_seconds = 0.2 },
			left_alt = { tap_action = "tab", hold_layer = "nav", time_activation_seconds = 0.2 } }), [[
			- rctrl v 1000 = 97v
			- lalt v 1010 = 97^ 42v 15v 15^ 42^ 97v
			- rctrl ^ 1100 = 97^
			- lalt ^ 1110 =
			- A v 1120 = pass
		]])
		plays(engine({ right_ctrl = SHIFT_ON_HOLD, left_alt = SHIFT_ON_HOLD }), [[
			- rctrl v 1000 =
			- lalt v 1010 =
			- rctrl ^ 1100 =
			- A v 1110 = pass
			- lalt r 1115 =
			- lalt ^ 1120 =
		]])
	end)
end

local function layer_and_time_cases()
	helpers.it("counts the left Alt's armed Shift from its press, not from its release", function()
		plays(engine({ left_alt = SHIFT_ON_HOLD }), [[
			- lalt v 1000 = 42v
			- lalt ^ 1100 = 42^
			- A v 3000 = 42v 30v
			- A ^ 3010 = 30^ 42^
			- lalt v 5000 = 42v
			- lalt ^ 5100 = 42^
			- A v 7001 = pass
		]])
	end)

	helpers.it("keeps the layer on for the key that still holds it", function()
		local e = engine({ caps_lock = LAYER })
		plays(e, "- caps v 1000 =")
		e:combination_hold({ layer = true })
		plays(e, "- caps ^ 1300 =\n- A v 1310 = 105v")
	end)

	helpers.it("sends no repeat for a count key, and forgets the count with the layer", function()
		local e = engine({ caps_lock = LAYER }, { nav_layer = { [36] = { repeat_count = 3 },
			[37] = { chords = { { mods = {}, keys = { 105 } } }, counted = true } } })
		plays(e, [[
			- caps v 1000 =
			- J v 1010 =
			- J r 1020 =
			- J ^ 1030 =
			- K v 1040 = 105v 105^ 105v 105^ 105v
			- K r 1050 = 105r
			- K ^ 1060 = 105^
			- J v 1070 =
			- J ^ 1080 =
			- caps ^ 1090 =
			- caps v 1100 =
			- K v 1110 = 105v
		]])
	end)
end

local function again_cases()
	helpers.it("takes nothing from a second press of a key already down", function()
		plays(engine({ caps_lock = CTRL, left_alt = ALT_TAB, win = ACTION }), [[
			- caps v 1000 = 29v
			- lalt v 1010 = 56v
			- caps v 1020 =
			- lalt ^ 1100 = 194v 194^ 56^ copy<tap_hold__left_alt>
			- caps ^ 1110 = 29^
			- win v 2000 = paste<tap_hold__win>
			- win v 2010 =
			- win r 2020 = paste<tap_hold__win>
			- win r 2030 = paste<tap_hold__win>
			- win ^ 2040 =
			- win ^ 2050 = pass
		]])
		plays(engine({ caps_lock = LAYER }), [[
			- caps v 1000 =
			- A v 1010 = 105v
			- A v 1020 =
			- A r 1030 = 105r
			- A ^ 1040 = 105^
		]])
	end)

	helpers.it("stays the key itself through its repeats, and a tap-hold at its next press", function()
		plays(engine({ tab = ALT_TAB }), [[
			- lctrl v 1000 = pass
			- tab v 1010 = pass
			- tab r 1020 = pass
			- tab r 1030 = pass
			- tab ^ 1040 = pass
			- lctrl ^ 1050 = pass
			- tab v 1060 = 56v
		]])
	end)

	helpers.it("sends no second press of a key the layer already holds down", function()
		plays(engine({ caps_lock = LAYER, enter = ALT_TAB }, { nav_layer = { [30] = { mods = {}, keys = { 28 } } } }), [[
			- caps v 1000 =
			- A v 1010 = 28v
			- caps ^ 1020 =
			- lctrl v 1030 = pass
			- enter v 1040 =
			- enter ^ 1050 =
			- A ^ 1060 = 28^
		]])
	end)

	helpers.it("runs an action set on a typing key once a press, and repeats a key it types", function()
		for tap, said in pairs({ paste = { "paste<own>", "" }, enter = { "28v 28^", "28v 28^" } }) do
			local e = engine({}, { keyboard_of = function() return "pad" end, keyboards = { pad = { keys = {
				a = { evdev = 30, typing = true, binding = "own", config = { tap_action = tap } } } } } })
			for _, receipt in ipairs({ { source = "a" }, Script.receipt("a") }) do
				local got = {}
				for index, value in ipairs({ 1, 2, 2, 0 }) do got[index] = Script.spell(e:process(30, value, 1000 + index, receipt)) end
				helpers.assert_eq(got, { said[1], said[2], said[2], "" })
			end
		end
	end)
end

local function wrapped_cases()
	helpers.it("takes the armed Shift back from a letter before a tap-hold key goes down", function()
		local e = engine({ caps_lock = CTRL })
		e:arm_one_shot(1000, always)
		plays(e, [[
			- A v 1010 = 42v 30v
			- caps v 1020 = 42^ 29v
			- A r 1030 = 30r
			- A ^ 1040 = 30^
			- caps ^ 1050 = 29^
		]])
	end)

	helpers.it("leaves the Shift to its letter under a modifier, and takes it back for the next letter", function()
		local e = engine({})
		e:arm_one_shot(1000, always)
		plays(e, [[
			- A v 1010 = 42v 30v
			- lctrl v 1020 = pass
			- lctrl ^ 1030 = pass
			- B v 1040 = 42^ 48v
			- B r 1050 = 48r
			- B ^ 1060 = 48^
			- B v 1070 = pass
			- A ^ 1080 = 30^
			- A v 1090 = pass
		]])
	end)

	helpers.it("ends the input owner's arm with the key that used it, not with an earlier one", function()
		local e = engine({ right_ctrl = SHIFT_ON_HOLD })
		plays(e, "- rctrl v 1000 =\n- rctrl ^ 1100 =\n- dot v 1200 = 39v 39^")
		e:arm_one_shot(1210, always)
		plays(e, "- space v 1220 = 12v 12^\n- dot r 1230 =\n- dot ^ 1240 =")
		helpers.assert_eq(e:input_arm_state(), "consumed")
		plays(e, "- dot v 1250 = pass\n- space r 1260 =\n- space ^ 1270 =")
		helpers.assert_eq(e:input_arm_state(), nil)
		plays(e, "- space v 1280 = pass\n- rctrl v 2000 =\n- rctrl ^ 2100 =\n- A v 2200 = 42v 30v")
		e:arm_one_shot(2210, always)
		plays(e, "- B v 2220 = 42^ 42v 48v\n- A ^ 2230 = 30^")
		helpers.assert_eq(e:input_arm_state(), "consumed")
		plays(e, "- B ^ 2240 = 48^ 42^")
		helpers.assert_eq(e:input_arm_state(), nil)
	end)
end

local function own_press_cases()
	helpers.it("spends no new arm on a second press of a key already wrapped", function()
		local e = engine({ right_ctrl = SHIFT_ON_HOLD })
		e:arm_sticky(1000, { 29 })
		plays(e, "- A v 1010 = 29v 30v")
		e:arm_sticky(1020, { 42 })
		plays(e, "- A v 1030 =")
		helpers.assert_eq(e:sticky_armed(), { 42 })
		local shifted = engine({ right_ctrl = SHIFT_ON_HOLD })
		plays(shifted, "- rctrl v 1000 =\n- rctrl ^ 1100 =\n- A v 1200 = 42v 30v")
		shifted:arm_sticky(1210, { 29 })
		plays(shifted, "- A v 1220 =")
		helpers.assert_eq(shifted:sticky_armed(), { 29 })
		local again = engine({ right_ctrl = SHIFT_ON_HOLD })
		plays(again, [[
			- rctrl v 1000 =
			- rctrl ^ 1100 =
			- A v 1200 = 42v 30v
			- rctrl v 1210 = 42^
			- rctrl ^ 1300 =
			- A v 1310 =
			- space v 1320 = 12v 12^
		]])
	end)

	helpers.it("wraps a key set apart on its keyboard by the code the desktop knows", function()
		local own = { typing = true, binding = "own", config = {} }
		local e = engine({}, { keyboard_of = function() return "pad" end, keyboards = { pad = { keys = {
			a = { evdev = 30, typing = own.typing, binding = own.binding, config = own.config },
			reserved = { evdev = 0, typing = own.typing, binding = own.binding, config = own.config } } } } })
		e:arm_sticky(1000, { 29, 42 })
		plays(e, "a A v 1010 = 29v 42v 30v\na A r 1020 = 30r\na A ^ 1030 = 30^ 42^ 29^\na A v 1040 = pass\na A ^ 1050 = pass")
		e:arm_one_shot(1060, always)
		plays(e, "a A v 1070 = 42v 30v\na A r 1080 = 30r\na A ^ 1090 = 30^ 42^")
		e:arm_sticky(1100, { 29 })
		helpers.assert_eq(Script.spell(e:process(0, 1, 1110, Script.receipt("a"))), "29v 0v")
	end)
end

helpers.describe("a key struck under another (engine-one-press)", struck_cases)
helpers.describe("a key pressed again (engine-one-press)", again_cases)
helpers.describe("a key wrapped by an armed modifier (engine-one-press)", wrapped_cases)
helpers.describe("a wrapped key pressed again, or set apart (engine-one-press)", own_press_cases)
helpers.describe("a key held for its layer or its Shift (engine-one-press)", layer_and_time_cases)
