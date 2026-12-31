--- tests/unit/layouts/engine/registry/test_emulation_keys.lua

--- ==============================================================================
--- MODULE: Layout Emulation: One Key-down at a Time (macOS)
--- DESCRIPTION:
--- What each kind of press leaves on its own event over the composed fixture
--- layout: its text, its key code and its flags, the key a game reads under
--- « letters », the text a pending dead key ends with, and the release that
--- follows a rewritten press.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.emulation_fixture")
local press, release = Fixture.press, Fixture.release

-- macOS key codes, and what the fixture layout types there.
local KC_A, KC_Z, KC_E, KC_DEAD = 0, 6, 14, 33
-- The key the shipped Ergopti layout sends a chord's z from.
local KC_Q = 12
local KC_F1, KC_UNKNOWN = 122, 200

local function game_key_cases()
	local LETTERS = { emulated_layout = "composed", game_keys = "letters" }

	helpers.it("moves a letter to its key under « letters », whatever its case, and its release once", function()
		Fixture.run({ layout = LETTERS, keys = { a = 12, e = KC_E, ffi = 99 } }, function(emulation)
			for _, flags in ipairs({ {}, { shift = true } }) do
				local consumed, e = press(emulation, KC_A, flags)
				helpers.assert_eq({ consumed, e.keycode, e.unicode }, { false, 12, flags.shift and "A" or "a" })
				local kept, up = release(emulation, KC_A)
				helpers.assert_eq({ kept, up.keycode }, { false, 12 })
				helpers.assert_nil(select(2, release(emulation, KC_A)).keycode, "one release per press")
			end
			local _, same = press(emulation, KC_E)
			helpers.assert_nil(same.keycode, "already on its key")
			helpers.assert_nil(select(2, release(emulation, KC_E)).keycode)
			helpers.assert_nil(select(2, press(emulation, KC_Z)).keycode, "no key types z on the input source")
			local _, several = press(emulation, KC_Q, { shift = true })
			helpers.assert_eq({ several.unicode, several.keycode }, { "FFI" }, "only one letter changes case")
		end)
	end)

	helpers.it("asks which application is in front only when some choice is « letters »", function()
		local GAME = "com.example.Game"
		for _, case in ipairs({
			{ { game_keys_apps = { [GAME] = "physical" } }, GAME, 0, nil },
			{ { game_keys = "letters", game_keys_apps = { [GAME] = "physical" } }, GAME, 1, nil },
			{ { game_keys = "letters", game_keys_apps = { [GAME] = "physical" } }, "com.other", 1, 12 },
			{ { game_keys_apps = { [GAME] = "letters", ["com.other"] = "physical" } }, GAME, 1, 12 },
			{ { game_keys_apps = { [GAME] = "letters" } }, nil, 1, nil },
		}) do
			case[1].emulated_layout = "composed"
			Fixture.run({ layout = case[1], keys = { a = 12 }, front = case[2] }, function(emulation, record)
				helpers.assert_eq(select(2, press(emulation, KC_A)).keycode, case[4])
				helpers.assert_eq(record.front_reads, case[3])
			end)
		end
	end)

	helpers.it("moves the installed Ergopti layout's characters to their US key, chords and pauses aside", function()
		Fixture.run({ layout = { game_keys = "letters" }, ergopti = true }, function(emulation, record)
			local consumed, e = press(emulation, KC_A, {}, "E")
			helpers.assert_eq({ consumed, e.keycode, e.unicode, e.clean }, { false, 14, nil, false })
			helpers.assert_eq(select(2, release(emulation, KC_A)).keycode, 14)
			for _, case in ipairs({ { { cmd = true }, "e" }, { { ctrl = true }, "e" }, { {}, "" }, { {}, "é" } }) do
				helpers.assert_nil(select(2, press(emulation, KC_A, case[1], case[2])).keycode)
			end
			helpers.assert_eq(record.front_reads, 2, "asked for a character alone, never for a chord or an empty key")
			record.paused = true
			helpers.assert_nil(select(2, press(emulation, KC_A, {}, "e")).keycode)
		end)
		Fixture.run({ unloaded = true, ergopti = true }, function(emulation)
			helpers.assert_nil(select(2, press(emulation, KC_A, {}, "e")).keycode, "no settings read yet")
		end)
	end)
end

local function text_cases()
	helpers.it("types the layout's text on the event, without the Option flag that chose it", function()
		Fixture.run({}, function(emulation, record)
			local consumed, e = press(emulation, KC_A, { shift = true, fn = true })
			helpers.assert_eq({ consumed, e.unicode, e.keycode, e.flag_writes }, { false, "A", nil, 0 })
			local _, altgr = press(emulation, KC_A, { alt = true, shift = true })
			helpers.assert_eq(altgr.flags, { shift = true })
			helpers.assert_eq(select(2, press(emulation, KC_A, { capslock = true })).unicode, "A", "Caps Lock is on")
			helpers.assert_eq(#record.posts, 0)
		end)
	end)

	helpers.it("leaves unknown keys, system keys and a paused driver's keys as they are", function()
		Fixture.run({}, function(emulation, record)
			for _, key_code in ipairs({ KC_UNKNOWN, KC_F1 }) do
				local consumed, e = press(emulation, key_code, { alt = true })
				helpers.assert_eq({ consumed, e.unicode, e.keycode, e.flag_writes }, { false, nil, nil, 0 })
			end
			record.paused = true
			local consumed, e = press(emulation, KC_A)
			helpers.assert_eq({ consumed, e.unicode }, { false, nil })
		end)
	end)

	helpers.it("completes a dead key with the system layout's character on a row it leaves alone", function()
		Fixture.run({ layout = { emulated_layout = "composed", emulate_home_row = false } }, function(emulation)
			helpers.assert_eq(press(emulation, KC_DEAD), true, "the dead key is deleted")
			local consumed, e = press(emulation, KC_A, {}, "e")
			helpers.assert_eq({ consumed, e.unicode, e.clean }, { false, "ê", false })
			press(emulation, KC_DEAD)
			local kept, other = press(emulation, KC_A, {}, "q")
			helpers.assert_eq({ kept, other.unicode }, { false, "^q" }, "no composition: the accent, then the character")
			press(emulation, KC_DEAD)
			local passed, silent = press(emulation, KC_A, {}, "")
			helpers.assert_eq({ passed, silent.unicode }, { false, "^" }, "a system key typing nothing: the accent alone")
			local _, alone = press(emulation, KC_A, {}, "q")
			helpers.assert_eq({ alone.unicode, alone.clean }, {}, "nothing pending: the system layout types it")
		end)
	end)

	helpers.it("forgets a pending dead key on a pause or a reset, and says whether there was one", function()
		Fixture.run({}, function(emulation)
			press(emulation, KC_DEAD)
			helpers.assert_eq({ emulation.drop_pending_dead_key(), emulation.drop_pending_dead_key() }, { true, false })
			helpers.assert_eq(select(2, press(emulation, KC_E)).unicode, "e")
			press(emulation, KC_DEAD)
			emulation.reset()
			helpers.assert_eq(select(2, press(emulation, KC_E)).unicode, "e")
		end)
	end)
end

local function chord_cases()
	helpers.it("sends a chord on the key of the layout's character and releases it there", function()
		Fixture.run({ ergopti_text = true, keys = { z = 16 } }, function(emulation)
			local flags = { cmd = true, alt = true }
			local consumed, e = press(emulation, KC_Q, flags)
			helpers.assert_eq({ consumed, e.keycode, e.unicode, e.flag_writes }, { false, 16, nil, 0 })
			helpers.assert_true(e.flags == flags, "Cmd+Option is macOS's own chord family")
			helpers.assert_eq(select(2, release(emulation, KC_Q)).keycode, 16)
		end)
	end)

	helpers.it("releases a key held through a change of layout where it was pressed", function()
		Fixture.run({ ergopti_text = true, keys = { z = 16 } }, function(emulation, record)
			press(emulation, KC_Q, { cmd = true })
			record.layout = {}
			emulation.reload_if_started()
			helpers.assert_eq(select(2, release(emulation, KC_Q)).keycode, 16, "no key stays down in the application")
			local _, e = press(emulation, KC_Q, { cmd = true })
			helpers.assert_nil(e.keycode, "the next press is the new layout's")
		end)
	end)

	helpers.it("keeps a chord's own key when the source has none, or the same", function()
		for _, keys in ipairs({ {}, { z = "6" }, { z = KC_Q } }) do
			Fixture.run({ ergopti_text = true, keys = keys }, function(emulation)
				local consumed, e = press(emulation, KC_Q, { ctrl = true })
				helpers.assert_eq({ consumed, e.keycode, e.unicode }, { false, keys.z == KC_Q and KC_Q or nil, nil })
				helpers.assert_nil(select(2, release(emulation, KC_Q)).keycode, "its release is untouched")
			end)
		end
	end)

	helpers.it("suspends Option for Ctrl+Option alone", function()
		Fixture.run({ ergopti_text = true, keys = { z = KC_Z } }, function(emulation)
			for _, case in ipairs({
				{ { ctrl = true, alt = true, shift = true }, { ctrl = true, shift = true } },
				{ { ctrl = true, alt = true, cmd = true }, { ctrl = true, alt = true, cmd = true } },
				{ { ctrl = true }, { ctrl = true } },
			}) do
				helpers.assert_eq(select(2, press(emulation, KC_Q, case[1])).flags, case[2])
			end
		end)
	end)
end

helpers.describe("layout emulation (macOS): the key a game reads", game_key_cases)
helpers.describe("layout emulation (macOS): the text a press types", text_cases)
helpers.describe("layout emulation (macOS): chords", chord_cases)
