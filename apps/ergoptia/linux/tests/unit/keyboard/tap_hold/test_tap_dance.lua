--- tests/unit/keyboard/tap_hold/test_tap_dance.lua

--- ==============================================================================
--- MODULE: Tap Dance
--- DESCRIPTION:
--- The shared tap-dance machine's own rules (tap_hold/engine/tap_dance.lua),
--- then the Linux engine running it: a key that types one thing on a tap,
--- others on two to four taps, and holds after zero to three taps. The step
--- by step decisions are the cross-driver corpus's
--- (tests/meta/corpus/test_corpus_tap_dance.lua); this file holds what the
--- corpus cannot say: refused shapes, the tap plan, and what the desktop
--- receives from the engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapDance = require("tap_hold.engine.tap_dance")

local function spec(overrides)
	local base = { taps = { [1] = "tap" }, holds = {}, term_ms = 200, interrupt = "hold" }
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end

helpers.describe("tap dance: the shared machine", function()
	helpers.it("refuses a count past four, a missing term and an unknown policy", function()
		helpers.assert_throws(function() TapDance.new(spec({ taps = { [5] = "x" } })) end)
		helpers.assert_throws(function() TapDance.new(spec({ taps = { [0] = "x" } })) end)
		helpers.assert_throws(function() TapDance.new({ taps = { [1] = "tap" }, interrupt = "hold" }) end)
		helpers.assert_throws(function() TapDance.new(spec({ term_ms = 12.5 })) end)
		helpers.assert_throws(function() TapDance.new(spec({ interrupt = "permissive" })) end)
	end)

	helpers.it("is no dance with only the single tap and the hold", function()
		helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec({ holds = { [1] = "ctrl" } }))), false)
		helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec({ holds = { [2] = "ctrl" } }))), true)
	end)

	helpers.it("types the single tap N times for a count without its own tap", function()
		local shape = TapDance.shape(spec({ taps = { [1] = "tap", [3] = "triple" } }))
		local slot, times = TapDance.tap_plan(shape, 2)
		helpers.assert_eq({ slot, times }, { 1, 2 })
		slot, times = TapDance.tap_plan(shape, 3)
		helpers.assert_eq({ slot, times }, { 3, 1 })
		slot, times = TapDance.tap_plan(shape, 1)
		helpers.assert_eq({ slot, times }, { 1, 1 })
	end)

	helpers.it("(tap-dance-perf) runs a hundred thousand double taps well under a frame each", function()
		-- A coarse bound against a pathological regression (a table built per
		-- event, a scan per tick), not a benchmark: one double tap here costs a
		-- few hundred nanoseconds on the CI runners.
		local machine = TapDance.new(spec({ taps = { [1] = "tap", [2] = "double" }, holds = { [1] = "ctrl" } }))
		local started = os.clock()
		local at = 0
		for _ = 1, 100000 do
			machine:down(at); machine:tick(at + 10); machine:up(at + 20)
			machine:down(at + 40); machine:up(at + 60)
			at = at + 1000
		end
		local elapsed = os.clock() - started
		helpers.assert_true(elapsed < 2, string.format("100000 double taps took %.3f s", elapsed))
	end)
end)




-- =========================================
-- =========================================
-- ======= The Linux engine ================
-- =========================================
-- =========================================

local DOWN, UP = 1, 0
local CAPS, SPACE, LCTRL, LSHIFT, ENTER, ESC = 58, 57, 29, 42, 28, 1
local KEY_A = 30

--- Runs body(drive, s) on the real hook and manager with the user's
--- tap_hold.toml holding `text`. drive(events) feeds { code, value, at_ms }
--- (a code of false only advances the clock) and returns what the desktop
--- receives as "code:value" rows, and the actions run.
local function with_session(text, body)
	local Fixture = require("tests.support.core.input_owner_fixture")
	Fixture.with_manager_session({ tap_hold_text = text, nav_fixture = true,
		action_names = { "caps_word", "copy", "select_all" } }, function(s)
		body(function(events)
			local before, actions_before = #s.rows, #s.actions
			for _, event in ipairs(events) do
				if event[1] == false then s.pump_at(event[3]) else s.edge("a", event[1], event[2], event[3]) end
			end
			local emitted = {}
			for index = before + 1, #s.rows do emitted[#emitted + 1] = s.rows[index][1] .. ":" .. s.rows[index][2] end
			local actions = {}
			for index = actions_before + 1, #s.actions do actions[#actions + 1] = s.actions[index][1] end
			return table.concat(emitted, " "), table.concat(actions, " ")
		end, s)
	end)
end

local HEAD = '[tap_hold]\nenabled = true\ninherit_defaults = false\ntime_activation_seconds = 0.2\n'
-- CapsLock: Enter on a tap, CapsWord on two, Escape on three, Ctrl on a hold,
-- Ctrl+Shift after one tap.
local CAPS_DANCE = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n'
	.. 'double_tap_action = "caps_word"\ntriple_tap_action = "escape"\nhold_after_tap = "ctrl+shift"\n'

helpers.describe("tap dance: the Linux engine", function()
	helpers.it("(tap-dance-count) a single tap types its tap once the gap passes", function()
		with_session(CAPS_DANCE, function(drive)
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 50 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. LCTRL .. ":0", "the count-1 Ctrl is held at key-down and let go")
			rows = drive({ { false, nil, 260 } })
			helpers.assert_eq(rows, ENTER .. ":1 " .. ENTER .. ":0")
		end)
	end)

	helpers.it("(tap-dance-count) a double tap runs its action, a triple tap fires at its key-down", function()
		with_session(CAPS_DANCE, function(drive)
			local _, actions = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 40 }, { CAPS, DOWN, 80 }, { CAPS, UP, 120 },
				{ false, nil, 330 } })
			helpers.assert_eq(actions, "caps_word")
			local rows = drive({ { CAPS, DOWN, 1000 }, { CAPS, UP, 1040 }, { CAPS, DOWN, 1080 }, { CAPS, UP, 1120 },
				{ CAPS, DOWN, 1160 } })
			helpers.assert_true(rows:find(ESC .. ":1 " .. ESC .. ":0", 1, true) ~= nil, "Escape at the third key-down: " .. rows)
			drive({ { CAPS, UP, 1200 } })
		end)
	end)

	helpers.it("(tap-dance-hold) a hold is Ctrl, a tap then a hold is Ctrl+Shift", function()
		with_session(CAPS_DANCE, function(drive)
			local rows = drive({ { CAPS, DOWN, 0 }, { false, nil, 250 }, { KEY_A, DOWN, 260 }, { KEY_A, UP, 270 }, { CAPS, UP, 300 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LCTRL .. ":0")
			rows = drive({ { CAPS, DOWN, 1000 }, { CAPS, UP, 1040 }, { CAPS, DOWN, 1080 }, { false, nil, 1300 },
				{ KEY_A, DOWN, 1310 }, { KEY_A, UP, 1320 }, { CAPS, UP, 1400 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. LCTRL .. ":0 " .. LCTRL .. ":1 " .. LSHIFT .. ":1 "
				.. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LSHIFT .. ":0 " .. LCTRL .. ":0")
		end)
	end)

	helpers.it("(tap-dance-interrupt) a key struck in the gap types the tap before it", function()
		with_session(CAPS_DANCE, function(drive)
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 40 }, { KEY_A, DOWN, 60 }, { KEY_A, UP, 70 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. LCTRL .. ":0 " .. ENTER .. ":1 " .. ENTER .. ":0 "
				.. KEY_A .. ":1 " .. KEY_A .. ":0")
		end)
	end)

	helpers.it("(tap-dance-rollover) Space rolled into the next letter is a space, its hold comes from the term", function()
		local text = HEAD .. '[tap_hold.keys.space]\nhold_modifier = "shift"\ndouble_tap_action = "enter"\n'
		with_session(text, function(drive)
			local rows = drive({ { SPACE, DOWN, 0 }, { KEY_A, DOWN, 30 }, { SPACE, UP, 50 }, { KEY_A, UP, 80 } })
			helpers.assert_eq(rows, SPACE .. ":1 " .. SPACE .. ":0 " .. KEY_A .. ":1 " .. KEY_A .. ":0")
			rows = drive({ { SPACE, DOWN, 1000 }, { false, nil, 1250 }, { KEY_A, DOWN, 1260 }, { KEY_A, UP, 1270 },
				{ SPACE, UP, 1300 } })
			helpers.assert_eq(rows, LSHIFT .. ":1 " .. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LSHIFT .. ":0")
			rows = drive({ { SPACE, DOWN, 2000 }, { SPACE, UP, 2030 }, { SPACE, DOWN, 2060 }, { SPACE, UP, 2090 } })
			helpers.assert_eq(rows, ENTER .. ":1 " .. ENTER .. ":0", "the double tap is the last count: at once")
		end)
	end)

	helpers.it("(tap-dance-latency) a key without a slot keeps its tap at its release", function()
		local text = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n'
		with_session(text, function(drive, s)
			helpers.assert_nil(s.engine.dances, "no machine is built for a key without a slot")
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 50 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. LCTRL .. ":0 " .. ENTER .. ":1 " .. ENTER .. ":0")
		end)
	end)
end)

helpers.describe("tap dance: the shared file on Linux", function()
	helpers.it("(tap-dance-config) writes a slot, reads it back canonical, and removes it", function()
		with_session(HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n', function(drive, s)
			local Writer = require("tap_hold.engine.writer")
			-- Wired as the daemon wires it (ergopti_hotstrings.lua).
			Writer.init({ path = s.tap_path, config_path = s.manager.config_path(), reload = s.manager.reload,
				is_tap_action = s.manager.is_tap_action, canonical_hold = s.manager.canonical_hold })
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "double_tap_action", "caps_word"))
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "hold_after_tap", "Shift + CTRL"))
			local handle = assert(io.open(s.tap_path, "r"))
			local text = handle:read("*a")
			handle:close()
			helpers.assert_contains(text, 'double_tap_action = "caps_word"')
			helpers.assert_contains(text, 'hold_after_tap = "ctrl+shift"')
			local engine = s.manager.configuration_snapshot().engine
			helpers.assert_true(engine.dances ~= nil and engine.dances[CAPS] ~= nil, "the reload builds the dance")
			helpers.assert_eq(Writer.set_dance_slot("caps_lock", "sextuple_tap_action", "copy"), false)
			helpers.assert_eq(Writer.set_dance_slot("caps_lock", "double_tap_action", "no_such_action"), false)
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "double_tap_action", ""))
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "hold_after_tap", ""))
			engine = s.manager.configuration_snapshot().engine
			helpers.assert_nil(engine.dances, "without a slot the key is an ordinary tap-hold again")
		end)
	end)

	helpers.it("(tap-dance-config) ignores a slot that is not a string and keeps the key", function()
		local text = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\ndouble_tap_action = 3\n'
		with_session(text, function(drive, s)
			local loaded = s.manager.configuration_snapshot()
			helpers.assert_nil(loaded.engine.dances)
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 50 } })
			helpers.assert_eq(rows, ENTER .. ":1 " .. ENTER .. ":0")
		end)
	end)
end)
