--- tests/unit/keyboard/tap_hold/test_release_partner.lua

--- ==============================================================================
--- MODULE: Two Keys Released Together Tap Nothing
--- DESCRIPTION:
--- Left Ctrl and left Shift let go together run a shortcut (ADR 013). Driven on
--- the real hook and manager with the shipped taps of both keys: whichever goes
--- down or up first, neither copies, cuts nor pastes; alone, each still taps.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.keyboard.tap_dance_session")
local Codes = require("platform.input.evdev_codes")

local SHIFT, CTRL, T = Codes.KEY_LEFTSHIFT, Codes.KEY_LEFTCTRL, 20
local PLAIN = Session.HEAD .. '[tap_hold.keys.left_shift]\ntap_action = "copy"\nhold_modifier = "shift"\n'
	.. '[tap_hold.keys.left_ctrl]\ntap_action = "paste"\nhold_modifier = "ctrl"\n'
local DANCES = Session.HEAD
	.. '[tap_hold.keys.left_shift]\ntap_action = "copy"\nhold_modifier = "shift"\ntap_action_2 = "cut"\nhold_after_taps_1 = "shift"\n'
	.. '[tap_hold.keys.left_ctrl]\ntap_action = "paste"\nhold_modifier = "ctrl"\ntap_action_2 = "paste_plain"\nhold_after_taps_1 = "ctrl"\n'

--- The actions run by one gesture, then by the time after it.
local function actions(drive, events, at)
	events[#events + 1] = { false, 0, at + 1000 }
	local _, ran = drive(events)
	return ran
end

helpers.describe("release partner: one gesture, one action (release-chord)", function()
	for name, text in pairs({ ["single taps"] = PLAIN, ["tap dances"] = DANCES }) do
		helpers.it("(release-chord) no order of the two keys taps, with " .. name, function()
			Session.with_session(text, function(drive, s)
				s.manager.set_release_pairs({ { "left_ctrl", "left_shift" } })
				local at = 1000
				for _, order in ipairs({ { SHIFT, CTRL, SHIFT, CTRL }, { SHIFT, CTRL, CTRL, SHIFT },
					{ CTRL, SHIFT, CTRL, SHIFT }, { CTRL, SHIFT, SHIFT, CTRL } }) do
					helpers.assert_eq(actions(drive, { { order[1], 1, at }, { order[2], 1, at + 30 },
						{ order[3], 0, at + 100 }, { order[4], 0, at + 130 } }, at), "", table.concat(order, " "))
					at = at + 3000
				end
				helpers.assert_eq(actions(drive, { { SHIFT, 1, at }, { SHIFT, 0, at + 80 } }, at), "copy")
				at = at + 3000
				helpers.assert_eq(actions(drive, { { CTRL, 1, at }, { CTRL, 0, at + 80 } }, at), "paste")
				s.manager.set_release_pairs({})
			end)
		end)

		helpers.it("(release-chord) Ctrl+Shift+T reaches the desktop as it did, with " .. name, function()
			Session.with_session(text, function(drive, s)
				local function chord(at)
					return (drive({ { CTRL, 1, at }, { SHIFT, 1, at + 30 }, { T, 1, at + 60 }, { T, 0, at + 90 },
						{ SHIFT, 0, at + 120 }, { CTRL, 0, at + 150 }, { false, 0, at + 1000 } }))
				end
				local before = chord(1000)
				s.manager.set_release_pairs({ { "left_ctrl", "left_shift" } })
				helpers.assert_eq(chord(5000), before)
				helpers.assert_true(before:find(T .. ":1", 1, true) ~= nil, before)
				s.manager.set_release_pairs({})
			end)
		end)
	end

	helpers.it("(release-chord) with no pair bound, a Ctrl under Shift still taps", function()
		Session.with_session(PLAIN, function(drive)
			helpers.assert_eq(actions(drive, { { SHIFT, 1, 1000 }, { CTRL, 1, 1030 }, { CTRL, 0, 1100 }, { SHIFT, 0, 1130 } }, 1000),
				"paste")
		end)
	end)
end)
