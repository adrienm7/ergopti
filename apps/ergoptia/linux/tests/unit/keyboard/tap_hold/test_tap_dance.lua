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
--- receives from the engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapDance = require("tap_hold.engine.tap_dance")
local Fields = require("tap_hold.engine.tap_dance_fields")
local MAX = require("tap_hold.engine.loader").tap_dance_fields().max_count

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

local DOWN, UP, REPEAT = 1, 0, 2
local CAPS, SPACE, LCTRL, LSHIFT, ENTER, ESC = 58, 57, 29, 42, 28, 1
local LALT, TAB, BACKSPACE = 56, 15, 14
local KEY_A = 30

--- Runs body(drive, s) on the real hook and manager with the user's
--- tap_hold.toml holding `text`. drive(events) feeds { code, value, at_ms }
--- (a code of false only advances the clock; a fourth value names the
--- keyboard, "a" by default) and returns what the desktop receives as
--- "code:value" rows, the actions run, and both in the order they left.
--- `config` is the user's config.toml, for the key combinations.
local function with_session(text, body, config)
	local Fixture = require("tests.support.core.input_owner_fixture")
	Fixture.with_manager_session({ tap_hold_text = text, nav_fixture = true, public_chords = config ~= nil,
		before_manager = config and function(s) s.bytes = config end or nil,
		action_names = { "caps_word", "copy", "cut", "paste", "paste_plain", "select_all", "ctrl_backspace" } }, function(s)
		-- Each action keeps how many keys had left when it ran.
		setmetatable(s.actions, { __newindex = function(actions, index, action)
			action.after = #s.rows
			rawset(actions, index, action)
		end })
		body(function(events)
			local before, actions_before = #s.rows, #s.actions
			for _, event in ipairs(events) do
				if event[1] == false then s.pump_at(event[3]) else s.edge(event[4] or "a", event[1], event[2], event[3]) end
			end
			local emitted = {}
			for index = before + 1, #s.rows do emitted[#emitted + 1] = s.rows[index][1] .. ":" .. s.rows[index][2] end
			local actions = {}
			for index = actions_before + 1, #s.actions do actions[#actions + 1] = s.actions[index][1] end
			local ordered, next_action = {}, actions_before + 1
			for index = before, #s.rows do
				if index > before then ordered[#ordered + 1] = s.rows[index][1] .. ":" .. s.rows[index][2] end
				while s.actions[next_action] and s.actions[next_action].after == index do
					ordered[#ordered + 1] = s.actions[next_action][1]
					next_action = next_action + 1
				end
			end
			return table.concat(emitted, " "), table.concat(actions, " "), table.concat(ordered, " ")
		end, s)
	end)
end

local HEAD = '[tap_hold]\nenabled = true\ninherit_defaults = false\ntime_activation_seconds = 0.2\n'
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

-- Left Shift: copy on a tap, cut on two, Shift on every hold.
local SHIFT_DANCE = HEAD .. '[tap_hold.keys.left_shift]\ntap_action = "copy"\nhold_modifier = "shift"\n'
	.. 'tap_action_2 = "cut"\nhold_after_taps_1 = "shift"\n'

helpers.describe("tap dance: a key that is also a modifier (tap-dance-modifier)", function()
	helpers.it("runs the counted action before the letter struck in the gap", function()
		with_session(SHIFT_DANCE, function(drive)
			local _, _, ordered = drive({ { LSHIFT, DOWN, 0 }, { LSHIFT, UP, 60 }, { KEY_A, DOWN, 100 }, { KEY_A, UP, 120 } })
			helpers.assert_eq(ordered, LSHIFT .. ":1 " .. LSHIFT .. ":0 copy " .. KEY_A .. ":1 " .. KEY_A .. ":0",
				"copied after the letter, the selection would be gone")
		end)
		-- Paste waits for a second tap, so here the letter itself runs it.
		local ctrl = HEAD .. '[tap_hold.keys.left_ctrl]\ntap_action = "paste"\nhold_modifier = "ctrl"\n'
			.. 'tap_action_2 = "paste_plain"\nhold_after_taps_1 = "ctrl"\n'
		with_session(ctrl, function(drive)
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
		local text = HEAD .. '[tap_hold.keys.left_ctrl]\ntap_action = "paste"\nhold_modifier = "ctrl"\n'
			.. 'tap_action_2 = "paste_plain"\nhold_after_taps_1 = "ctrl"\n'
		with_session(text, function(drive)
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

helpers.describe("tap dance: the shared file on Linux", function()
	helpers.it("(tap-dance-config) writes a slot, reads it back canonical, and removes it", function()
		with_session(HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n', function(drive, s)
			-- A writer of its own: another test may have initialised the shared one.
			local shared = package.loaded["tap_hold.engine.writer"]
			package.loaded["tap_hold.engine.writer"] = nil
			local Writer = require("tap_hold.engine.writer")
			package.loaded["tap_hold.engine.writer"] = shared
			-- Wired as the daemon wires it (ergopti_hotstrings.lua).
			Writer.init({ path = s.tap_path, config_path = s.manager.config_path(), reload = s.manager.reload,
				is_tap_action = s.manager.is_tap_action, canonical_hold = s.manager.canonical_hold })
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "tap_action_2", "caps_word"))
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "hold_after_taps_1", "Shift + CTRL"))
			local handle = assert(io.open(s.tap_path, "r"))
			local text = handle:read("*a")
			handle:close()
			helpers.assert_contains(text, 'tap_action_2 = "caps_word"')
			helpers.assert_contains(text, 'hold_after_taps_1 = "ctrl+shift"')
			local engine = s.manager.configuration_snapshot().engine
			helpers.assert_true(engine.dances ~= nil and engine.dances[CAPS] ~= nil, "the reload builds the dance")
			helpers.assert_eq(Writer.set_dance_slot("caps_lock", "tap_action_0", "copy"), false)
			helpers.assert_eq(Writer.set_dance_slot("caps_lock", "tap_action_2", "no_such_action"), false)
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "tap_action_2", ""))
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "hold_after_taps_1", ""))
			engine = s.manager.configuration_snapshot().engine
			helpers.assert_nil(engine.dances, "without a slot the key is an ordinary tap-hold again")
		end)
	end)

	helpers.it("(tap-dance-query) tells a key that dances apart, its single tap staying native", function()
		with_session(HEAD .. '[tap_hold.keys.left_shift]\ntap_action = ""\ntap_action_2 = "copy"\n'
			.. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n', function(_, s)
			helpers.assert_true((s.manager.get_tap_action("left_shift") or "") == "", "its tap says nothing of the dance")
			helpers.assert_eq(s.manager.has_tap_dance("left_shift"), true)
			helpers.assert_eq(s.manager.has_tap_dance("caps_lock"), false, "a tap and a hold are no dance")
			helpers.assert_eq(s.manager.has_tap_dance("no_such_key"), false)
			helpers.assert_eq(s.manager.has_tap_dance(nil), false)
		end)
	end)

	helpers.it("(tap-dance-config) ignores a slot that is not a string and keeps the key", function()
		local text = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\ntap_action_2 = 3\n'
		with_session(text, function(drive, s)
			local loaded = s.manager.configuration_snapshot()
			helpers.assert_nil(loaded.engine.dances)
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 50 } })
			helpers.assert_eq(rows, ENTER .. ":1 " .. ENTER .. ":0")
		end)
	end)

	helpers.it("(tap-dance-max) runs the maximum, refuses one past it with a notice and keeps the key", function()
		local Loader = require("tap_hold.engine.loader")
		local real_notify, told = Loader.notify_dance_limit, {}
		Loader.notify_dance_limit = function(key_id, field, max_count) told[#told + 1] = key_id .. " " .. field .. " " .. max_count end
		local ok, err = pcall(with_session, HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\n'
			.. "tap_action_" .. MAX .. ' = "escape"\ntap_action_' .. (MAX + 1) .. ' = "copy"\nhold_after_taps_' .. MAX .. ' = "ctrl"\n',
			function(drive, s)
				local dance = s.manager.configuration_snapshot().engine.dances[CAPS]
				helpers.assert_eq(dance.shape.last, MAX, "the count past the maximum configures nothing")
				local rows
				for press = 1, MAX do rows = drive({ { CAPS, DOWN, press * 100 }, { CAPS, UP, press * 100 + 50 } }) end
				helpers.assert_eq(rows, ESC .. ":1 " .. ESC .. ":0", "the last count fires")
			end)
		Loader.notify_dance_limit = real_notify
		if not ok then error(err, 0) end
		table.sort(told)
		helpers.assert_eq(told, { "caps_lock hold_after_taps_" .. MAX .. " " .. MAX,
			"caps_lock tap_action_" .. (MAX + 1) .. " " .. MAX })
	end)
end)

helpers.describe("tap dance: the shipped defaults and the user's file (tap-dance-defaults)", function()
	local Loader = require("tap_hold.engine.loader")
	local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

	--- Loads `keys` as the user's file over the shipped defaults (inherited or
	--- not) and returns the keys in force and the risky keys the user was told of.
	local function load(keys, inherit)
		local Logger = require("core.logger.engine.shim")
		local real_notify, real_warn = Loader.notify_risky_dance, Logger.warn
		local told, warned = {}, {}
		Loader.notify_risky_dance = function(key_id) told[#told + 1] = key_id end
		Logger.warn = function(_, format, ...) warned[#warned + 1] = string.format(format, ...) end
		local ok, loaded = pcall(Loader.load_document, DEFAULTS, { _meta = { schema_version = 1 },
			tap_hold = { inherit_defaults = inherit, keys = keys } }, nil, "tap_hold.toml")
		Loader.notify_risky_dance, Logger.warn = real_notify, real_warn
		if not ok then error(loaded, 0) end
		return loaded.keys, told, warned
	end

	helpers.it("Left Shift copies then cuts, Left Ctrl pastes then pastes plain, and both stay modifiers", function()
		local keys, told = load({}, true)
		local shift, ctrl = keys.left_shift, keys.left_ctrl
		helpers.assert_eq({ shift.tap_action, shift.tap_action_2, shift.hold_modifier, shift.hold_after_taps_1 },
			{ "copy", "cut", "shift", "shift" })
		helpers.assert_eq({ ctrl.tap_action, ctrl.tap_action_2, ctrl.hold_modifier, ctrl.hold_after_taps_1 },
			{ "paste", "paste_plain", "ctrl", "ctrl" })
		helpers.assert_eq(told, {}, "the shipped defaults raise no warning")
	end)

	helpers.it("ships no tap dance on a key often pressed several times in a row", function()
		local fields = Loader.tap_dance_fields()
		for key_id, entry in pairs(Loader.preset_keys(DEFAULTS)) do
			helpers.assert_true(not (fields.risky[key_id] and Fields.has_slot(fields, entry)), key_id)
		end
		for _, key_id in ipairs({ "backspace", "delete", "enter", "space", "tab", "arrow_left", "page_down" }) do
			helpers.assert_true(fields.risky[key_id] == true, key_id .. " is listed")
		end
	end)

	helpers.it("warns of a risky key in the log at each load and tells it once", function()
		local entry = { tap_action_2 = "copy" }
		local _, told, warned = load({ delete = entry })
		helpers.assert_eq(told, { "delete" })
		helpers.assert_true(table.concat(warned, "\n"):find("'delete' can run by accident", 1, true) ~= nil, "the log names the key")
		_, told, warned = load({ delete = entry })
		helpers.assert_eq(told, {}, "one notice per run")
		helpers.assert_true(table.concat(warned, "\n"):find("'delete' can run by accident", 1, true) ~= nil)
		_, told = load({ caps_lock = { tap_action = "enter", tap_action_2 = "copy" }, enter = { tap_action = "copy" },
			tab = { tap_action_2 = "copy", enabled = false } })
		helpers.assert_eq(told, {}, "nor for another key, a single tap or a key switched off")
	end)

	helpers.it("keeps the shipped dance only on a key that still does what is shipped", function()
		helpers.assert_nil(load({ left_shift = { tap_action = "enter" } }, true).left_shift.tap_action_2)
		helpers.assert_nil(load({ left_shift = { hold_modifier = "" } }, true).left_shift.tap_action_2)
		helpers.assert_eq(load({ left_shift = { tap_action = "copy" } }, true).left_shift.tap_action_2, "cut")
		helpers.assert_eq(load({ left_shift = { tap_action = "enter", tap_action_2 = "copy" } }, true).left_shift.tap_action_2, "copy")
		helpers.assert_nil(load({ left_shift = { tap_action_2 = "" } }, true).left_shift.tap_action_2, "an empty slot switches it off")
	end)

	helpers.it("a slot switched off in the menu stays off over the inherited defaults", function()
		with_session("[_meta]\nschema_version = 1\n[tap_hold]\ninherit_defaults = true\n", function(_, s)
			local shared = package.loaded["tap_hold.engine.writer"]
			package.loaded["tap_hold.engine.writer"] = nil
			local Writer = require("tap_hold.engine.writer")
			package.loaded["tap_hold.engine.writer"] = shared
			Writer.init({ path = s.tap_path, config_path = s.manager.config_path(), reload = s.manager.reload,
				is_tap_action = s.manager.is_tap_action, canonical_hold = s.manager.canonical_hold })
			helpers.assert_true(s.manager.configuration_snapshot().engine.dances[LSHIFT] ~= nil, "shipped")
			helpers.assert_true(Writer.set_dance_slot("left_shift", "tap_action_2", ""))
			helpers.assert_true(Writer.set_dance_slot("left_shift", "hold_after_taps_1", ""))
			helpers.assert_nil(s.manager.configuration_snapshot().engine.dances[LSHIFT], "off, with its wait")
		end)
	end)
end)
