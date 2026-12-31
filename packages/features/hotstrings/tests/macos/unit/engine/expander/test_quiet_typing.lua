--- tests/unit/hotstrings/engine/expander/test_quiet_typing.lua

--- ==============================================================================
--- MODULE: Quiet Typing Through the Keymap (macOS)
--- DESCRIPTION:
--- The shared vectors, then « leave my text alone » on the real keymap eventtap: a
--- small screen applies every key the tap lets through and every edit it sends, so
--- each case checks what the application shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")

require("tests.lua.hotstrings.matcher.quiet_typing_contract")(helpers)

-- Each text, then what it shows while the features run and while they are quiet.
local TEXTS = {
	{ "yt!", "YouTube", "yt!", "a hotstring without the magic key" },
	{ "gm ", "Gmail ", "gm ", "a hotstring an end character completes" },
	{ "12+30=", "12+30=42", "12+30=", "a sum" },
	{ "l'ami", "l’ami", "l'ami", "an apostrophe" },
	{ "bonjuor ", "bonjour ", "bonjuor ", "a correction of the dictionary" },
	{ "fb★", "Facebook ", "Facebook", "the magic key asks, and no space is added" },
}

--- Runs a case in a fresh keymap world with every feature on.
local function with_screen(body)
	KeymapWorld.with({ on_restore = function()
		require("hotstrings.engine.dynamic.typography.typography_settings")._reset_for_tests()
	end }, function(w)
		local TextSender = require("platform.input.text_sender")
		local original = TextSender.focusedAppIdentity
		TextSender.focusedAppIdentity = function() return "com.example.app", "Notes" end
		local Dictionary = require("dictionary.engine.dictionary_layer")
		local correct = Dictionary.correction_for
		Dictionary.correction_for = function(before)
			if before:sub(-7) ~= "bonjuor" then return nil, "no_correction" end
			return { word = "bonjuor", output = "bonjour", erase = 7, kind = "word", language = "fr", section = "words" }
		end
		local keymap = w.keymap
		keymap.add("fb★", "Facebook", { auto_expand = true })
		keymap.add("yt!", "YouTube", { auto_expand = true })
		keymap.add("gm", "Gmail", {})
		keymap.sort_mappings()
		assert(keymap.set_magic_key_space_enabled(true))
		assert(keymap.set_typed_sums_enabled(true))
		assert(keymap.set_typography_settings({ active = true, apostrophe = true, language = "fr" }))
		local ok, err = xpcall(body, debug.traceback, KeymapWorld.screen(w),
			require("hotstrings.engine.matcher.quiet_typing"))
		TextSender.focusedAppIdentity, Dictionary.correction_for = original, correct
		if not ok then error(err, 0) end
	end)
end

helpers.describe("leave my text alone (macOS)", function()
	for _, case in ipairs(TEXTS) do
		helpers.it("(leave-text-alone) " .. case[4], function()
			with_screen(function(screen, Quiet)
				helpers.assert_eq(Quiet.is_on(), false, "a new start begins with it off")
				helpers.assert_eq(screen.type(case[1]), case[2])
			end)
			with_screen(function(screen, Quiet)
				helpers.assert_eq(Quiet.toggle(), true)
				helpers.assert_eq(screen.type(case[1]), case[3])
			end)
			with_screen(function(screen, Quiet)
				Quiet.toggle()
				Quiet.toggle()
				helpers.assert_eq(screen.type(case[1]), case[2])
			end)
		end)
	end

	helpers.it("(leave-text-alone) turns over with its action", function()
		with_screen(function(_, Quiet)
			local turn = require("shortcuts.engine.actions.own_features").HANDLERS.leave_text_alone
			turn()
			helpers.assert_eq(Quiet.is_on(), true)
			turn()
			helpers.assert_eq(Quiet.is_on(), false)
		end)
	end)
end)
