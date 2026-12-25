--- tests/unit/platform/input/keyboard_hook/lifecycle/test_plain_engine_recovery.lua

--- ==============================================================================
--- MODULE: Tap-Holds Without Key Combinations Survive A Recovery
--- DESCRIPTION:
--- With tap-holds on and no key combination set, the manager installs the
--- tap-hold engine itself, which issues no input right. The recovery after a
--- dialog or a queue overflow asked it for one all the same, was refused, and
--- ended the capture: the first dialog of the session gave the keyboard back
--- for good, and so did a keymap change. The recovery cases run the real engine,
--- issuer and reader.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.core.input_owner_fixture")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local CAPS, CTRL, KEY_A = 58, 29, 30
local EV_SYN, SYN_REPORT, SYN_DROPPED = 0, 0, 3

--- Runs a body over a capture whose engine is the plain tap-hold engine.
--- @param body function Receives the controlled session.
local function with_plain_engine(body)
	Owner.with_session({ position_bits = true }, function(s)
		assert(s.hook.set_remapper(s.base), "the plain tap-hold engine must install")
		body(s)
	end)
end

--- Requires the capture to run and CapsLock to act as Ctrl again.
--- @param s table
--- @param label string
local function assert_tap_holds_work(s, label)
	helpers.assert_eq({ s.hook.isRunning(), s.hook.last_stop() }, { true, nil }, label .. ": the capture goes on")
	local before = #s.rows
	s.edge("a", CAPS, 1, 1000)
	s.edge("a", KEY_A, 1, 1400)
	helpers.assert_eq({ s.rows[before + 1], s.rows[before + 2] }, { { CTRL, 1 }, { KEY_A, 1 } }, label .. ": and CapsLock still holds Ctrl")
end

helpers.describe("keyboard hook: tap-holds without key combinations", function()

	helpers.it("keep the keyboard after a dialog", function()
		with_plain_engine(function(s)
			helpers.assert_eq(s.hook.while_released(function() return "answer" end), "answer")
			assert_tap_holds_work(s, "after a dialog")
		end)
	end)

	helpers.it("keep the keyboard after a queue overflow", function()
		with_plain_engine(function(s)
			s.event("a", EV_SYN, SYN_DROPPED, 0, 100)
			s.event("a", EV_SYN, SYN_REPORT, 0, 101)
			assert_tap_holds_work(s, "after an overflow")
		end)
	end)

	helpers.it("keep the keyboard after a keymap change", function()
		Session.run({ engine = function(w) return Session.engine(w, { [CAPS] = CTRL }) end }, function(w)
			w.type("/dev/input/event1", { CAPS, 1 })
			helpers.assert_eq(w.hook.refresh_capture("azerty", function()
				w.map = w.map + 1
				return w.hook.set_layout("azerty")
			end, function() return true end), true, "the new map is applied")
			helpers.assert_eq({ w.hook.isRunning(), w.hook.held_modifiers() }, { true, { ctrl = true } })
		end)
	end)

end)
