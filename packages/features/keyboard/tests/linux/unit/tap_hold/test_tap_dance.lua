--- tests/unit/keyboard/tap_hold/test_tap_dance.lua

--- ==============================================================================
--- MODULE: Tap Dance
--- DESCRIPTION:
--- The shared tap-dance machine's own rules (tap_hold/engine/tap_dance.lua),
--- then the Linux engine running it: a key that types one thing on a tap,
--- others on several taps, and holds after some taps. The step by step
--- decisions are the cross-driver corpus's
--- (tests/meta/corpus/test_corpus_tap_dance.lua); this file holds what the
--- corpus cannot say: refused shapes, the tap plan, and what the desktop
--- receives from the engine. The modifier and typing keys are in
--- test_tap_dance_keys.lua, the configuration in test_tap_dance_config.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapDance = require("tap_hold.engine.tap_dance")
local Fields = require("tap_hold.engine.tap_dance_fields")
local Session = require("tests.support.keyboard.tap_dance_session")
local with_session, HEAD = Session.with_session, Session.HEAD
local MAX = require("tap_hold.engine.loader").tap_dance_fields().max_count
-- Five events of a double tap, each free to answer with one small table.
local MAX_BYTES_PER_DOUBLE_TAP = 1024

local function spec(overrides)
	local base = { taps = { [1] = "tap" }, holds = {}, term_ms = 200, interrupt = "hold", max_count = MAX }
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end

helpers.describe("tap dance: the fields derive from the one maximum (tap-dance-max)", function()
	local function section(overrides)
		local base = { max_tap_count = 7, tap_field = "tap_action_{n}", hold_field = "hold_after_taps_{n}",
			at_once_keys = { "backspace" }, risky_keys = { "space" }, superseded_by = { copy = { "cut" } } }
		for key, value in pairs(overrides or {}) do base[key] = value end
		return base
	end

	helpers.it("names one tap field per count and one hold field per number of taps before it", function()
		local fields = Fields.parse(section())
		helpers.assert_eq({ fields.taps[2], fields.taps[7], fields.taps[8] }, { "tap_action_2", "tap_action_7" })
		helpers.assert_eq({ fields.holds[2], fields.holds[7] }, { "hold_after_taps_1", "hold_after_taps_6" })
		helpers.assert_eq(#fields.all, 12)
	end)

	helpers.it("tells a count out of range from an unknown field", function()
		local fields = Fields.parse(section())
		local function classify(name)
			local kind, count = Fields.classify(fields, name)
			return tostring(kind) .. ":" .. tostring(count)
		end
		helpers.assert_eq(classify("tap_action_7"), "tap:7")
		helpers.assert_eq(classify("tap_action_8"), "tap:nil")
		helpers.assert_eq(classify("tap_action_1"), "tap:nil")
		helpers.assert_eq(classify("tap_action_02"), "tap:nil", "a leading zero names no field")
		helpers.assert_eq(classify("hold_after_taps_6"), "hold:7")
		helpers.assert_eq(classify("hold_after_taps_7"), "hold:nil")
		helpers.assert_eq(classify("tap_action"), "nil:nil")
		helpers.assert_eq(classify("tap_action_two"), "nil:nil")
	end)

	helpers.it("refuses an unusable maximum or template", function()
		for _, broken in ipairs({ { max_tap_count = 1 }, { max_tap_count = 2.5 }, { max_tap_count = "5" },
			{ tap_field = "tap_action" }, { hold_field = "tap_action_{n}" }, { at_once_keys = { "delete", "delete" } }, { risky_keys = "space" },
			{ superseded_by = "copy" }, { superseded_by = { copy = "cut" } } }) do
			helpers.assert_throws(function() Fields.parse(section(broken)) end)
		end
	end)
end)

helpers.describe("tap dance: the shared machine", function()
	helpers.it("refuses a count past the maximum, a missing term or maximum and an unknown policy", function()
		helpers.assert_throws(function() TapDance.new(spec({ taps = { [MAX + 1] = "x" } })) end)
		helpers.assert_throws(function() TapDance.new(spec({ taps = { [0] = "x" } })) end)
		helpers.assert_throws(function() TapDance.new({ taps = { [1] = "tap" }, interrupt = "hold", max_count = MAX }) end)
		helpers.assert_throws(function() TapDance.new({ taps = { [1] = "tap" }, interrupt = "hold", term_ms = 200 }) end)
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

	helpers.it("(tap-dance-perf) builds a bounded amount of memory for each double tap", function()
		-- What a pathological regression costs (a table built per event, a history
		-- that grows) is counted, never timed: the host's speed does not matter.
		local machine = TapDance.new(spec({ taps = { [1] = "tap", [2] = "double" }, holds = { [1] = "ctrl" } }))
		local at = 0
		local function double_taps(count)
			collectgarbage("collect"); collectgarbage("stop")
			local before = collectgarbage("count")
			for _ = 1, count do
				machine:down(at); machine:tick(at + 10); machine:up(at + 20)
				machine:down(at + 40); machine:up(at + 60)
				at = at + 1000
			end
			local bytes = (collectgarbage("count") - before) * 1024 / count
			collectgarbage("restart")
			return bytes
		end
		double_taps(1000)
		local early, late = double_taps(1000), (double_taps(20000) and double_taps(1000))
		helpers.assert_true(early < MAX_BYTES_PER_DOUBLE_TAP, string.format("one double tap built %.0f bytes", early))
		helpers.assert_true(late < MAX_BYTES_PER_DOUBLE_TAP, string.format("after many, one built %.0f bytes", late))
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

-- CapsLock: Enter on a tap, CapsWord on two, Escape on three, Ctrl on a hold,
-- Ctrl+Shift after one tap.
local CAPS_DANCE = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n'
	.. 'tap_action_2 = "caps_word"\ntap_action_3 = "escape"\nhold_after_taps_1 = "ctrl+shift"\n'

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
			local _, actions = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 60 }, { CAPS, DOWN, 100 }, { CAPS, UP, 140 },
				{ false, nil, 350 } })
			helpers.assert_eq(actions, "caps_word")
			local rows = drive({ { CAPS, DOWN, 1000 }, { CAPS, UP, 1060 }, { CAPS, DOWN, 1080 }, { CAPS, UP, 1120 },
				{ CAPS, DOWN, 1160 } })
			helpers.assert_true(rows:find(ESC .. ":1 " .. ESC .. ":0", 1, true) ~= nil, "Escape at the third key-down: " .. rows)
			drive({ { CAPS, UP, 1200 } })
		end)
	end)

	helpers.it("(tap-dance-hold) a hold is Ctrl, a tap then a hold is Ctrl+Shift", function()
		with_session(CAPS_DANCE, function(drive)
			local rows = drive({ { CAPS, DOWN, 0 }, { false, nil, 250 }, { KEY_A, DOWN, 260 }, { KEY_A, UP, 270 }, { CAPS, UP, 300 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LCTRL .. ":0")
			rows = drive({ { CAPS, DOWN, 1000 }, { CAPS, UP, 1060 }, { CAPS, DOWN, 1080 }, { false, nil, 1300 },
				{ KEY_A, DOWN, 1310 }, { KEY_A, UP, 1320 }, { CAPS, UP, 1400 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. LCTRL .. ":0 " .. LCTRL .. ":1 " .. LSHIFT .. ":1 "
				.. KEY_A .. ":1 " .. KEY_A .. ":0 " .. LSHIFT .. ":0 " .. LCTRL .. ":0")
		end)
	end)

	helpers.it("(tap-dance-interrupt) a key struck in the gap types the tap before it", function()
		with_session(CAPS_DANCE, function(drive)
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 60 }, { KEY_A, DOWN, 80 }, { KEY_A, UP, 90 } })
			helpers.assert_eq(rows, LCTRL .. ":1 " .. LCTRL .. ":0 " .. ENTER .. ":1 " .. ENTER .. ":0 "
				.. KEY_A .. ":1 " .. KEY_A .. ":0")
		end)
	end)

	helpers.it("(tap-dance-rollover) Space rolled into the next letter is a space, its hold comes from the term", function()
		local text = HEAD .. '[tap_hold.keys.space]\nhold_modifier = "shift"\ntap_action_2 = "enter"\n'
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
