--- tests/unit/hotstrings/engine/expander/test_magic_key_space.lua

--- ==============================================================================
--- MODULE: Magic Key Space Through the Keymap (macOS)
--- DESCRIPTION:
--- Drives the real keymap eventtap with the real rule and the shipped characters.
--- A small screen applies every key the tap lets through and every edit it sends,
--- so each case checks what the application shows once a hotstring fired by the
--- magic key gets its space (hotstrings.magic_key_space_enabled).
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")

local KEYCODE_LEFT = 123
local KEYCODE_RIGHT = 124
local KEYCODE_RETURN = 36

local MAPPINGS = {
	{ "fb★", "Facebook", { auto_expand = true } },
	{ "op★", "(", { auto_expand = true } },
	{ "fin★", "Fin", { auto_expand = true, final_result = true } },
	{ "yt!", "YouTube", { auto_expand = true } },
	{ "gm", "Gmail", {} },
	{ "go★", "go{Left}", { auto_expand = true } },
}

local drop_last = KeymapWorld.drop_last

--- Runs a case in a world where the space is on.
--- @param options table { off, unread, typography, language, undo_off, app,
---   mappings = { { trigger, replacement, options } } }
--- @param body function(screen) `screen` types and answers what the application shows.
local function with_screen(options, body)
	KeymapWorld.with({ on_restore = function()
		require("hotstrings.engine.dynamic.typography.typography_settings")._reset_for_tests()
	end }, function(w)
		local TextSender = require("platform.input.text_sender")
		local original = TextSender.focusedAppIdentity
		TextSender.focusedAppIdentity = function() return "com.example.app", options.app or "Notes" end
		local keymap = w.keymap
		for _, mapping in ipairs(options.mappings or MAPPINGS) do keymap.add(table.unpack(mapping)) end
		keymap.sort_mappings()
		if options.off then
			helpers.assert_eq(keymap.is_magic_key_space_enabled(), false, "it starts off")
		else
			helpers.assert_eq(keymap.set_magic_key_space_enabled(true), true)
		end
		if options.undo_off then keymap.set_backspace_restore_enabled(false) end
		helpers.assert_eq(keymap.set_typography_settings({ active = options.typography == true,
			language = options.language or "fr" }), true)
		local Utils = package.loaded["hotstrings.engine.expander.utils"]
		if options.unread then
			Utils.is_secure_field = function() return nil, 0 end
			Utils.window_mode_admits = function() return true end
		end
		local Replay, replayed = require("hotstrings.engine.expander.terminator_replay"), nil
		local commit = Replay.commit_prepared
		Replay.commit_prepared = function(owner)
			replayed = owner.key
			return commit(owner)
		end
		local screen = KeymapWorld.screen(w)
		local ok, err = xpcall(body, debug.traceback, {
			keymap = keymap, emitted = w.effects.emitted, wait = w.wait,
			type = screen.type, backspace = screen.backspace, text = screen.text,
			left = function()
				w.press("", KEYCODE_LEFT)
				screen.set(drop_last(screen.text(), 1))
				return screen.text()
			end,
			right = function(moved)
				w.press("", KEYCODE_RIGHT)
				screen.set(screen.text() .. moved)
				return screen.text()
			end,
			space = function() return screen.apply(w.press(" "), function(shown) return shown .. " " end) end,
			-- A Return held back is typed again by the replay's own path, which the
			-- ledger does not name: only then does it reach the application.
			enter = function()
				local consumed = w.press("\r", KEYCODE_RETURN)
				screen.apply(consumed, function(shown) return shown end)
				if consumed ~= true or replayed == "return" then screen.set(screen.text() .. "\n") end
				return screen.text()
			end,
		})
		TextSender.focusedAppIdentity = original
		if not ok then error(err, 0) end
	end)
end

--- What a text types in a fresh world.
local function typed(text, options)
	local shown
	with_screen(options or {}, function(screen) shown = screen.type(text) end)
	return shown
end

require("tests.lua.hotstrings.matcher.automatic_space_contract")(helpers, require("core.text.engine.json"),
	helpers.shared(""), function(options, body)
		with_screen({
			off = not options.enabled, language = options.french and "fr" or "en",
			app = options.field == "text" and "Notes" or options.field == "code" and "Code" or "Terminal",
			mappings = options.replacement and { { options.trigger, options.replacement,
				{ auto_expand = true, is_word = true } } } or {},
		}, function(screen)
			screen.keymap.set_repeat_feature_enabled(options.replacement == nil)
			body(screen)
		end)
	end)

helpers.describe("the space after a magic-key expansion (macOS)", function()
	helpers.it("follows a hotstring the magic key expanded, and the next word starts after it", function()
		helpers.assert_eq(typed("fb★"), "Facebook ")
		helpers.assert_eq(typed("fb★fb★"), "Facebook Facebook ")
		helpers.assert_eq(typed("fin★"), "Fin ")
	end)

	helpers.it("changes nothing when it is off", function()
		with_screen({ off = true }, function(screen)
			helpers.assert_eq(screen.type("fb★"), "Facebook")
			helpers.assert_eq(screen.type(","), "Facebook,")
			helpers.assert_eq(#screen.emitted, 1, "one edit, the expansion's")
		end)
	end)

	helpers.it("comes neither after an opening sign nor after a hotstring another key fired", function()
		helpers.assert_eq(typed("op★"), "(")
		helpers.assert_eq(typed("yt!"), "YouTube")
		helpers.assert_eq(typed("gm "), "Gmail ")
	end)

	helpers.it("never follows the letter the magic key repeats", function()
		with_screen({}, function(screen)
			screen.keymap.set_repeat_feature_enabled(true)
			helpers.assert_eq(screen.type("po★"), "poo")
		end)
	end)

	helpers.it("comes neither after an output that presses a key nor in a field nobody could read", function()
		helpers.assert_eq(typed("go★"):sub(-1) == " ", false)
		helpers.assert_eq(typed("fb★", { unread = true }), "Facebook")
	end)
end)

helpers.describe("the space after a magic-key expansion (macOS): the next key", function()
	helpers.it("is taken back by a sign of the word", function()
		for _, sign in ipairs({ ",", ".", ")", "…" }) do
			helpers.assert_eq(typed("fb★" .. sign), "Facebook" .. sign)
		end
	end)

	helpers.it("is taken back after a pause, after a final hotstring and without the Backspace undo", function()
		with_screen({}, function(screen)
			screen.type("fb★")
			screen.wait(5)
			helpers.assert_eq(screen.type(","), "Facebook,")
		end)
		helpers.assert_eq(typed("fin★,"), "Fin,")
		helpers.assert_eq(typed("fb★,", { undo_off = true }), "Facebook,")
	end)

	helpers.it("is taken back after a hotstring the magic key ended as its end character", function()
		helpers.assert_eq(typed("gm★"), "Gmail ")
		helpers.assert_eq(typed("gm★,"), "Gmail,")
		with_screen({}, function(screen)
			screen.type("gm★")
			helpers.assert_eq(screen.backspace(), "Gmail", "Backspace removes the space first")
		end)
	end)

	helpers.it("is not doubled by Space, and the second Space is the user's", function()
		with_screen({}, function(screen)
			helpers.assert_eq(screen.type("fb★ "), "Facebook ")
			helpers.assert_eq(screen.type(" "), "Facebook  ")
		end)
	end)

	helpers.it("is not taken back once another key was pressed", function()
		helpers.assert_eq(typed("fb★a,"), "Facebook a,")
		helpers.assert_eq(typed("fb★ ,"), "Facebook ,")
		with_screen({}, function(screen)
			screen.type("fb★")
			screen.left()
			helpers.assert_eq(screen.type(","), "Facebook,")
		end)
	end)

	helpers.it("gives the typography of the sign without the space", function()
		helpers.assert_eq(typed("fb★'", { typography = true }), "Facebook’")
		helpers.assert_eq(typed("fb★!", { typography = true }), "Facebook\u{202F}!")
	end)
end)

helpers.describe("the space after a magic-key expansion (macOS): Backspace", function()
	helpers.it("goes first, then the expansion is undone", function()
		with_screen({}, function(screen)
			screen.type("fb★")
			helpers.assert_eq(screen.backspace(), "Facebook")
			helpers.assert_eq(screen.backspace(), "fb")
			helpers.assert_eq(screen.type("★"), "Facebook ", "the magic key expands again at once")
		end)
	end)

	helpers.it("lets a late second Backspace delete one character", function()
		with_screen({}, function(screen)
			screen.type("fb★")
			screen.backspace()
			screen.wait(1)
			helpers.assert_eq(screen.backspace(), "Faceboo")
		end)
	end)

	helpers.it("deletes one character after the space was taken back", function()
		with_screen({}, function(screen)
			screen.type("fb★,")
			helpers.assert_eq(screen.backspace(), "Facebook")
		end)
	end)
end)
