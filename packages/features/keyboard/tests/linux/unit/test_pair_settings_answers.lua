--- tests/unit/keyboard/test_pair_settings_answers.lua

--- ==============================================================================
--- MODULE: Answers of the Pair Settings Owner (Linux)
--- DESCRIPTION:
--- What the menu, the engine and the conflict check read about one pair, and
--- which value each of its three slots accepts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, REVERSE, BINDING = Fixture.PAIR, Fixture.REVERSE, Fixture.BINDING
local CHORDS_OFF = "[mod_combos]\nenabled = false\n"
local SYMMETRIC = "[mod_combos]\nsymmetric = true\n"

helpers.describe("one pair's settings", function()
	helpers.it("answers its tap, its hold and its chord, and nothing for an unknown pair", function()
		Fixture.with(nil, function(state)
			local owner = state.owner
			helpers.assert_eq({ owner.get_action(PAIR), owner.get_hold(PAIR), owner.get_chord(PAIR) }, { "copy", "shift", "paste" })
			helpers.assert_eq({ owner.get_action(REVERSE), owner.get_hold(REVERSE), owner.get_chord(REVERSE) }, { "none", "none", "none" })
			for _, unknown in ipairs({ "tab_then_f13", "tab_then_tab" }) do
				helpers.assert_eq({ owner.get_action(unknown), owner.get_hold(unknown), owner.get_chord(unknown) }, { "none", "none", "none" })
				helpers.assert_nil(owner.chord_pair(unknown))
			end
			helpers.assert_eq(state.read_path, Fixture.PATH)
		end)
	end)
	helpers.it("lists the ordered pairs in the catalogue's order", function()
		Fixture.with(nil, function(state)
			helpers.assert_eq(state.owner.configuration_entries(), {
				{ id = PAIR, first = "caps_lock", second = "tab" }, { id = "caps_lock_then_space", first = "caps_lock", second = "space" },
				{ id = REVERSE, first = "tab", second = "caps_lock" }, { id = "tab_then_space", first = "tab", second = "space" },
				{ id = "space_then_caps_lock", first = "space", second = "caps_lock" }, { id = "space_then_tab", first = "space", second = "tab" },
			})
		end)
	end)
	helpers.it("recognizes the binding of a known pair only", function()
		Fixture.with(nil, function(state)
			helpers.assert_eq(state.owner.configuration_domain(BINDING), "combination")
			for _, binding in ipairs({ PAIR, "combination__tab_then_f13", "tap_hold__tab", "x" .. BINDING, "combination__", 5 }) do
				helpers.assert_nil(state.owner.configuration_domain(binding), tostring(binding))
			end
		end)
	end)
	helpers.it("keeps two chords per key pair until they are symmetric, then one whichever key is first", function()
		Fixture.with(nil, function(state)
			helpers.assert_eq({ state.owner.chord_pair(PAIR), state.owner.chord_pair(REVERSE) }, { PAIR, REVERSE })
		end)
		Fixture.with({ text = SYMMETRIC .. Fixture.TEXT }, function(state)
			helpers.assert_eq({ state.owner.chord_pair(PAIR), state.owner.chord_pair(REVERSE) }, { PAIR, PAIR })
			helpers.assert_eq({ state.owner.get_chord(PAIR), state.owner.get_chord(REVERSE) }, { "paste", "paste" })
			helpers.assert_eq(state.owner.get_action(REVERSE), "none", "only the chord is shared")
		end)
	end)
	helpers.it("answers a build without chords", function()
		Fixture.with({ undeclared = true, text = "" }, function(state)
			helpers.assert_nil(state.owner.chord_settings())
			helpers.assert_eq(state.owner.chord_pair(REVERSE), REVERSE)
			helpers.assert_eq(state.owner.get_chord(PAIR), "none")
			helpers.assert_eq(state.owner.has_bindings(), false)
		end)
	end)
	helpers.it("hands out copies of the chord settings", function()
		Fixture.with(nil, function(state)
			state.owner.chord_settings().combo_symmetric = true
			helpers.assert_eq(state.owner.chord_settings(), { simultaneous_threshold_ms = 100, combo_symmetric = false })
		end)
	end)
end)

helpers.describe("whether any pair is set", function()
	local TAP = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
	local HOLD = '[shortcuts.key_combination_holds]\ncaps_lock_then_tab = "shift"\n'
	local CHORD = '[mod_combos.config.caps_lock_then_tab]\ncombo = "copy"\n'
	local OFF = "[category_enabled]\nkey_combinations = false\n"
	for _, case in ipairs({ { "nothing", "", false, true }, { "a tap", TAP, true, true }, { "a hold", HOLD, true, true },
		{ "a chord", CHORD, true, true }, { "a chord switched off", CHORDS_OFF .. CHORD, false, true },
		{ "a tap with the chords off", CHORDS_OFF .. TAP, true, true },
		{ "a tap with the pairs off", OFF .. TAP, false, false } }) do
		helpers.it("answers for " .. case[1], function()
			Fixture.with({ text = case[2] }, function(state)
				helpers.assert_eq(state.owner.has_bindings(), case[3])
				helpers.assert_eq(state.owner.is_enabled(), case[4])
			end)
		end)
	end
end)

helpers.describe("the values one slot accepts", function()
	helpers.it("checks each slot against its own list", function()
		Fixture.with(nil, function(state)
			local cases = {
				{ "tap", "copy", true }, { "tap", "none", true }, { "tap", "one_shot_shift", true }, { "tap", "mission_control", false },
				{ "tap", "shift", false }, { "tap", "vague", false }, { "tap", 5, false },
				{ "combo", "copy", true }, { "combo", "none", true }, { "combo", "one_shot_shift", false },
				{ "combo", "mission_control", false }, { "combo", "vague", false }, { "combo", 5, false },
				{ "hold", "shift", true }, { "hold", "ctrl+shift", true }, { "hold", "nav", true }, { "hold", "none", true },
				{ "hold", "copy", false }, { "hold", "", false }, { "other", "shift", false }, { "other", "copy", false },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(state.owner.validate_slot(case[1], PAIR, case[2]), case[3], case[1] .. " " .. tostring(case[2]))
			end
			for _, kind in ipairs({ "tap", "combo", "hold" }) do
				helpers.assert_eq(state.owner.validate_slot(kind, "tab_then_f13", "none"), false, "an unknown pair takes no " .. kind)
			end
		end)
	end)
end)
