--- tests/unit/hotstrings/engine/expander/test_typed_sums.lua

--- ==============================================================================
--- MODULE: Typed Sums Through the Keymap (macOS)
--- DESCRIPTION:
--- Drives the real keymap eventtap with the shared rule. A small screen applies
--- every key the tap lets through and every edit it sends, so each case checks
--- what the application shows once « = » ends a sum, for each answer of
--- hotstrings.typed_sums.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")
local OfferWorld = require("tests.support.keymap_world")

--- Runs a case in a fresh keymap world.
--- @param options table { mode, language, unread, undo_off }
--- @param body function(screen)
local function with_screen(options, body)
	KeymapWorld.with({ on_restore = function()
		require("hotstrings.engine.dynamic.typography.typography_settings")._reset_for_tests()
	end }, function(w)
		local keymap = w.keymap
		helpers.assert_eq(keymap.get_typed_sums(), "offer", "it starts by offering")
		helpers.assert_eq(keymap.set_typed_sums(options.mode or "off"), true)
		if options.undo_off then keymap.set_backspace_restore_enabled(false) end
		helpers.assert_eq(keymap.set_typography_settings({ active = false, language = options.language or "fr" }), true)
		if options.unread then
			local Utils = package.loaded["hotstrings.engine.expander.utils"]
			Utils.is_secure_field = function() return nil, 0 end
			Utils.window_mode_admits = function() return true end
		end
		local screen = KeymapWorld.screen(w)
		body({ keymap = keymap, emitted = w.effects.emitted, wait = w.wait, type = screen.type, backspace = screen.backspace })
	end)
end

--- What a text types in a fresh world.
local function typed(text, options)
	local shown
	with_screen(options, function(screen) shown = screen.type(text) end)
	return shown
end

helpers.describe("typed sums (macOS)", function()
	helpers.it("types nothing when it is off", function()
		with_screen({}, function(screen)
			helpers.assert_eq(screen.type("12 + 30 ="), "12 + 30 =")
			helpers.assert_eq(#screen.emitted, 0, "no edit")
		end)
	end)

	helpers.it("types the result after « = », after the same space as stands before it", function()
		helpers.assert_eq(typed("12 + 30 =", { mode = "write" }), "12 + 30 = 42")
		helpers.assert_eq(typed("12+30=", { mode = "write" }), "12+30=42")
		with_screen({ mode = "write" }, function(screen)
			screen.type("12 + 30 =")
			helpers.assert_eq(#screen.emitted, 1, "one edit types « = » and the result together")
			helpers.assert_eq(screen.emitted[1].text, "= 42")
			helpers.assert_eq(screen.emitted[1].deletes, 0, "nothing on screen is erased")
		end)
	end)

	helpers.it("parts the decimals as the language of the text does", function()
		helpers.assert_eq(typed("10/4=", { mode = "write", language = "fr" }), "10/4=2,5")
		helpers.assert_eq(typed("10/4=", { mode = "write", language = "fr-CA" }), "10/4=2,5")
		helpers.assert_eq(typed("10/4=", { mode = "write", language = "en" }), "10/4=2.5")
	end)

	helpers.it("types nothing after what only looks like a sum", function()
		helpers.assert_eq(typed("f(2) =", { mode = "write" }), "f(2) =")
		helpers.assert_eq(typed("12 =", { mode = "write" }), "12 =")
	end)

	helpers.it("goes on from the result just typed", function()
		helpers.assert_eq(typed("12 + 30 = + 8 =", { mode = "write" }), "12 + 30 = 42 + 8 = 50")
	end)

	helpers.it("types nothing in a field nobody could read, which may hold a password", function()
		helpers.assert_eq(typed("12 + 30 =", { mode = "write", unread = true }), "12 + 30 =")
	end)

	helpers.it("lets Backspace take the result back and keep « = »", function()
		with_screen({ mode = "write" }, function(screen)
			screen.type("12 + 30 =")
			helpers.assert_eq(screen.backspace(), "12 + 30 =")
			helpers.assert_eq(screen.backspace(), "12 + 30 ", "the next Backspace is an ordinary one")
		end)
		with_screen({ mode = "write", undo_off = true }, function(screen)
			screen.type("12 + 30 =")
			helpers.assert_eq(screen.backspace(), "12 + 30 = 4", "without the undo, one character goes")
		end)
	end)
end)

local KEYCODE_TAB, KEYCODE_BACKSPACE = 48, 51

--- Types a text where the result is offered.
--- @param body function(world, keymap, last()) last gives the last edit sent.
local function offered(text, body)
	local w = OfferWorld.new()
	local ok, err = xpcall(function()
		helpers.assert_eq(w.keymap.set_typed_sums("offer"), true)
		w.type(text)
		body(w, function() return w.effects.emitted[#w.effects.emitted] end)
	end, debug.traceback)
	w.restore()
	if not ok then error(err, 0) end
end

helpers.describe("the result of a typed sum on offer (macOS)", function()
	helpers.it("is shown, typed by Tab, and given back by Backspace", function()
		offered("12 + 30 =", function(w, last)
			helpers.assert_eq(#w.effects.emitted, 0, "nothing is typed by itself")
			helpers.assert_eq(w.effects.suggested, "42", "without the space it is typed with")
			helpers.assert_eq(w.press("\t", KEYCODE_TAB), true, "Tab does not reach the application")
			helpers.assert_eq({ last().deletes, last().text }, { 0, " 42" })
			helpers.assert_eq(w.press("", KEYCODE_BACKSPACE), true)
			helpers.assert_eq({ last().deletes, last().text }, { 4, "=" }, "« = 42 » goes, « = » comes back")
		end)
	end)

	helpers.it("is let go by the next key", function()
		offered("12+30=x", function(w)
			helpers.assert_eq(w.press("\t", KEYCODE_TAB) == true, false)
			helpers.assert_eq(#w.effects.emitted, 0)
		end)
	end)

	helpers.it("shows nothing after what is no sum", function()
		offered("f(2) =", function(w) helpers.assert_eq(w.effects.suggested, nil) end)
	end)
end)
