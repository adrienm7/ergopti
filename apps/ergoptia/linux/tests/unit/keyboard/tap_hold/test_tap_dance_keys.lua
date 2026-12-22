--- tests/unit/keyboard/tap_hold/test_tap_dance_keys.lua

--- ==============================================================================
--- MODULE: Tap Dance on Modifier and Typing Keys
--- DESCRIPTION:
--- What the desktop receives from the Linux engine for a key that is also a
--- modifier (Left Shift copies, cuts and stays Shift) and for the typing keys,
--- whose tap must survive fast typing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fields = require("tap_hold.engine.tap_dance_fields")
local Session = require("tests.support.keyboard.tap_dance_session")
local with_session, HEAD = Session.with_session, Session.HEAD

local DOWN, UP, REPEAT = 1, 0, 2
local CAPS, LCTRL, LSHIFT, ESC = 58, 29, 42, 1
local LALT, TAB, BACKSPACE = 56, 15, 14
local KEY_A = 30

-- Left Shift: copy on a tap, cut on two, Shift on every hold.
local SHIFT_DANCE = HEAD .. '[tap_hold.keys.left_shift]\ntap_action = "copy"\nhold_modifier = "shift"\n'
	.. 'tap_action_2 = "cut"\nhold_after_taps_1 = "shift"\n'
-- Left Ctrl: paste on a tap, paste plain on two, Ctrl on every hold.
local CTRL_DANCE = HEAD .. '[tap_hold.keys.left_ctrl]\ntap_action = "paste"\nhold_modifier = "ctrl"\n'
	.. 'tap_action_2 = "paste_plain"\nhold_after_taps_1 = "ctrl"\n'

helpers.describe("tap dance: a key that is also a modifier (tap-dance-modifier)", function()
	helpers.it("runs the counted action before the letter struck in the gap", function()
		with_session(SHIFT_DANCE, function(drive)
			local _, _, ordered = drive({ { LSHIFT, DOWN, 0 }, { LSHIFT, UP, 60 }, { KEY_A, DOWN, 100 }, { KEY_A, UP, 120 } })
			helpers.assert_eq(ordered, LSHIFT .. ":1 " .. LSHIFT .. ":0 copy " .. KEY_A .. ":1 " .. KEY_A .. ":0",
				"copied after the letter, the selection would be gone")
		end)
		-- Paste waits for a second tap, so here the letter itself runs it.
		with_session(CTRL_DANCE, function(drive)
			local _, actions, ordered = drive({ { LCTRL, DOWN, 0 }, { LCTRL, UP, 60 }, { KEY_A, DOWN, 100 }, { KEY_A, UP, 120 } })
			helpers.assert_eq(ordered:match("paste.*$"), "paste " .. KEY_A .. ":1 " .. KEY_A .. ":0")
			_, actions = drive({ { LCTRL, DOWN, 1000 }, { LCTRL, UP, 1060 }, { false, nil, 1260 } })
			helpers.assert_eq(actions, "", "still waiting 200 ms after the release")
			_, actions = drive({ { false, nil, 1261 } })
			helpers.assert_eq(actions, "paste", "and pasted at 201 ms")
		end)
	end)

	helpers.it("cuts at the second release, and not on a tap followed by Shift+A", function()
		with_session(SHIFT_DANCE, function(drive)
			local _, actions = drive({ { LSHIFT, DOWN, 0 }, { LSHIFT, UP, 60 }, { LSHIFT, DOWN, 120 } })
			helpers.assert_eq(actions, "copy", "the copy is made; the second press may still be a Shift")
			_, actions = drive({ { LSHIFT, UP, 170 } })
			helpers.assert_eq(actions, "cut")
			local _, _, ordered = drive({ { LSHIFT, DOWN, 1000 }, { LSHIFT, UP, 1060 }, { LSHIFT, DOWN, 1120 },
				{ KEY_A, DOWN, 1150 }, { KEY_A, UP, 1170 }, { LSHIFT, UP, 1200 } })
			helpers.assert_eq(ordered, LSHIFT .. ":1 " .. LSHIFT .. ":0 copy "
				.. LSHIFT .. ":1 " .. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LSHIFT .. ":0", "the tap copies, then the capital")
		end)
	end)

	helpers.it("(tap-dance-early) a tap runs at its release only when every later count supersedes it", function()
		local fields = require("tap_hold.engine.loader").tap_dance_fields()
		local ORDINARY, OTHER = "shift", "ctrl"
		for name, case in pairs({
			["copy then cut"] = { { "copy", "cut" }, { ORDINARY, ORDINARY }, { [1] = true } },
			["no hold at all"] = { { "copy", "cut" }, {}, { [1] = true } },
			["cut twice more"] = { { "copy", "cut", "cut" }, {}, { [1] = true } },
			["a paste after them"] = { { "copy", "cut", "paste" }, {}, {} },
			["a count with no tap"] = { { "copy", nil, "cut" }, {}, {} },
			["another hold after it"] = { { "copy", "cut" }, { ORDINARY, OTHER }, {} },
			["paste is not superseded"] = { { "paste", "paste_plain" }, {}, {} },
			["only a hold after it"] = { { "copy" }, { ORDINARY, ORDINARY }, {} },
		}) do
			helpers.assert_eq(Fields.early_taps(fields, case[1], case[2]), case[3], name)
		end
	end)
end)

helpers.describe("tap dance: a modifier's own rules (tap-dance-modifier)", function()
	helpers.it("a click that ended one dance does not interrupt the next", function()
		with_session(SHIFT_DANCE, function(_, s)
			-- Straight to the engine: the session's own tick between two edges would
			-- clear the mark a click leaves when the dance ends before the next tick.
			local engine, taps = s.engine, {}
			local function step(value, at)
				for _, row in ipairs(engine:process(LSHIFT, value, at) or {}) do taps[#taps + 1] = row.tap end
			end
			step(DOWN, 0) step(UP, 60) step(DOWN, 100)
			engine:activity()
			step(UP, 160)
			helpers.assert_eq(taps, { "copy", "cut" })
			step(DOWN, 1000) step(UP, 1060)
			engine:tick(1070)
			step(DOWN, 1120) step(UP, 1170)
			helpers.assert_eq(taps, { "copy", "cut", "copy", "cut" }, "the second dance still counts two")
		end)
	end)

	helpers.it("still copies on a slow press alone, and not on a brush", function()
		with_session(SHIFT_DANCE, function(drive)
			local _, actions = drive({ { LSHIFT, DOWN, 0 }, { false, nil, 250 }, { LSHIFT, UP, 400 }, { false, nil, 700 } })
			helpers.assert_eq(actions, "copy", "pressed alone up to the lone modifier window")
			_, actions = drive({ { LSHIFT, DOWN, 1000 }, { false, nil, 1300 }, { LSHIFT, UP, 1600 }, { false, nil, 1900 } })
			helpers.assert_eq(actions, "", "longer than the window is a Shift held for nothing")
			_, actions = drive({ { LSHIFT, DOWN, 2000 }, { LSHIFT, UP, 2030 }, { false, nil, 2400 } })
			helpers.assert_eq(actions, "", "a brush is no tap")
		end)
	end)

	helpers.it("stays the modifier it is when only its double tap is set", function()
		with_session(HEAD .. '[tap_hold.keys.left_shift]\ntap_action_2 = "cut"\n', function(drive)
			local rows = drive({ { LSHIFT, DOWN, 0 }, { KEY_A, DOWN, 40 }, { KEY_A, UP, 60 }, { LSHIFT, UP, 90 } })
			helpers.assert_eq(rows, LSHIFT .. ":1 " .. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LSHIFT .. ":0")
		end)
	end)

	helpers.it("holds one press while two keyboards hold the key, and it is no tap", function()
		with_session(SHIFT_DANCE, function(drive)
			local rows, actions = drive({ { LSHIFT, DOWN, 0, "a" }, { LSHIFT, DOWN, 40, "b" }, { LSHIFT, UP, 80, "a" },
				{ KEY_A, DOWN, 100, "b" }, { KEY_A, UP, 120, "b" }, { LSHIFT, UP, 150, "b" }, { false, nil, 500 } })
			helpers.assert_eq(rows, LSHIFT .. ":1 " .. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LSHIFT .. ":0",
				"Shift stays down until the second keyboard lets go")
			helpers.assert_eq(actions, "")
		end)
	end)

	helpers.it("runs no paste for a Left Ctrl struck under CapsLock", function()
		with_session(CTRL_DANCE, function(drive)
			local _, actions = drive({ { CAPS, DOWN, 0 }, { LCTRL, DOWN, 20 }, { LCTRL, UP, 90 }, { CAPS, UP, 110 }, { false, nil, 400 } })
			helpers.assert_eq(actions, "")
			_, actions = drive({ { LCTRL, DOWN, 1000 }, { LCTRL, UP, 1060 }, { LCTRL, DOWN, 1110 }, { LCTRL, UP, 1160 } })
			helpers.assert_eq(actions, "paste_plain")
		end)
	end)
end)

helpers.describe("tap dance: the typing keys (tap-dance-typing)", function()
	helpers.it("(tap-dance-pairs) a pair struck under the key is its use: no tap of it follows", function()
		local dance = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "paste"\nhold_modifier = "ctrl"\n'
			.. 'tap_action_2 = "cut"\nhold_after_taps_1 = "ctrl"\n'
		local pairs_config = '[shortcuts.key_combination_taps]\ncaps_lock_then_escape = "copy"\n'
		with_session(dance, function(drive)
			local _, actions, ordered = drive({ { CAPS, DOWN, 1000 }, { ESC, DOWN, 1060 }, { ESC, UP, 1100 },
				{ CAPS, UP, 1200 }, { false, 0, 3000 } })
			helpers.assert_eq(actions, "copy")
			helpers.assert_eq(ordered, "29:1 29:0 copy 29:1 29:0", "the pair runs without the held Ctrl, then gets it back")
			-- After a first tap, that tap leaves before the pair and is no cut.
			_, actions = drive({ { CAPS, DOWN, 4000 }, { CAPS, UP, 4060 }, { CAPS, DOWN, 4120 }, { ESC, DOWN, 4160 },
				{ ESC, UP, 4200 }, { CAPS, UP, 4300 }, { false, 0, 6000 } })
			helpers.assert_eq(actions, "paste copy")
			-- A pair struck once the hold is taken.
			_, actions, ordered = drive({ { CAPS, DOWN, 7000 }, { false, 0, 7400 }, { ESC, DOWN, 7500 }, { ESC, UP, 7540 },
				{ CAPS, UP, 7600 }, { false, 0, 9000 } })
			helpers.assert_eq(actions, "copy")
			helpers.assert_eq(ordered, "29:1 29:0 copy 29:1 29:0")
		end, pairs_config)
	end)

	helpers.it("a Tab under a held Alt is the key itself, at once", function()
		with_session(HEAD .. '[tap_hold.keys.tab]\ntap_action_2 = "copy"\n', function(drive)
			local rows = drive({ { LALT, DOWN, 0 }, { TAB, DOWN, 40 }, { TAB, UP, 60 } })
			helpers.assert_eq(rows, LALT .. ":1 " .. TAB .. ":1 " .. TAB .. ":0")
			drive({ { LALT, UP, 100 } })
		end)
	end)

	helpers.it("Backspace deletes at its first press, repeats while held, and counts a quick second one", function()
		with_session(HEAD .. '[tap_hold.keys.backspace]\ntap_action_2 = "ctrl_backspace"\n', function(drive)
			local stroke = BACKSPACE .. ":1 " .. BACKSPACE .. ":0"
			local rows = drive({ { BACKSPACE, DOWN, 0 } })
			helpers.assert_eq(rows, stroke, "no wait on the first press")
			local actions
			rows, actions = drive({ { BACKSPACE, UP, 60 }, { BACKSPACE, DOWN, 120 }, { BACKSPACE, UP, 170 } })
			helpers.assert_eq(rows .. actions, "ctrl_backspace")
			rows = drive({ { BACKSPACE, DOWN, 1000 }, { BACKSPACE, REPEAT, 1500 }, { BACKSPACE, REPEAT, 1530 },
				{ BACKSPACE, UP, 1550 } })
			helpers.assert_eq(rows, stroke .. " " .. stroke .. " " .. stroke, "held, it repeats")
			rows, actions = drive({ { BACKSPACE, DOWN, 1600 }, { BACKSPACE, UP, 1650 }, { false, nil, 1900 } })
			helpers.assert_eq(rows .. actions, stroke, "a press after a repeat counts again from one")
		end)
	end)
end)
