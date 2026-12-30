--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_keymap.lua

--- ==============================================================================
--- MODULE: Typography Through the Keymap (macOS)
--- DESCRIPTION:
--- Drives the real keymap eventtap with the real typography layer and its shipped
--- data. A small screen applies every key the tap lets through and every edit it
--- sends, so each case checks what the application shows: the conversions, their
--- Backspace undo, the pause that empties the hotstring buffer, and the windows
--- where nothing changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")

local KEYCODE_BACKSPACE = 51
local IDLE_SECONDS = 4
local SETTINGS = { active = true, apostrophe = true, quotes = true, spaces = true, ellipsis = true,
	dashes = true, language = "fr" }

local function drop_last(text, count)
	for _ = 1, count do text = text:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
	return text
end

--- Runs a case in a world where typography is on.
--- @param options table { app = display name, secure = boolean, settings = changes }
--- @param body function(screen) `screen` types and answers what the application shows.
local function with_screen(options, body)
	KeymapWorld.with({ secure = options.secure, on_restore = function()
		require("hotstrings.engine.dynamic.typography.typography_settings")._reset_for_tests()
	end }, function(w)
		local TextSender = require("platform.input.text_sender")
		local original = TextSender.focusedAppIdentity
		TextSender.focusedAppIdentity = function() return "com.example.app", options.app or "Notes" end
		local settings = {}
		for name, value in pairs(SETTINGS) do settings[name] = value end
		for name, value in pairs(options.settings or {}) do settings[name] = value end
		helpers.assert_eq(w.keymap.set_typography_settings(settings), true)
		local screen, seen = "", 0
		local function apply(consumed, typed)
			if consumed ~= true then screen = typed(screen) end
			for index = seen + 1, #w.effects.emitted do
				local edit = w.effects.emitted[index]
				screen = drop_last(screen, edit.deletes) .. edit.text
			end
			seen = #w.effects.emitted
			return screen
		end
		local ok, err = xpcall(body, debug.traceback, {
			keymap = w.keymap, emitted = w.effects.emitted, wait = w.wait,
			type = function(text)
				for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
					apply(w.press(char), function(shown) return shown .. char end)
				end
				return screen
			end,
			backspace = function()
				return apply(w.press("\b", KEYCODE_BACKSPACE), function(shown) return drop_last(shown, 1) end)
			end,
		})
		TextSender.focusedAppIdentity = original
		if not ok then error(err, 0) end
	end)
end

helpers.describe("typography through the keymap (macOS)", function()
	helpers.it("types the maintainer's example", function()
		with_screen({}, function(screen)
			helpers.assert_eq(screen.type([[L'important, c'est le "détail"... Non ?]]),
				"L’important, c’est le «\u{00A0}détail\u{00A0}»… Non\u{202F}?")
			helpers.assert_eq(screen.emitted[1].variant, "typography")
		end)
	end)

	helpers.it("gives back what was typed on an immediate Backspace, and leaves the place alone", function()
		with_screen({}, function(screen)
			screen.type("l'")
			helpers.assert_eq(screen.backspace(), "l'")
			helpers.assert_eq(screen.type("eau et l'air"), "l'eau et l’air")
		end)
	end)

	helpers.it("gives a straight quote back although « starts a word", function()
		with_screen({}, function(screen)
			screen.type('le "')
			helpers.assert_eq(screen.backspace(), 'le "')
			helpers.assert_eq(screen.type('mot" '), 'le "mot" ')
		end)
	end)

	helpers.it("deletes one character after a conversion taken back", function()
		with_screen({}, function(screen)
			helpers.assert_eq(screen.type("foo ?b"), "foo ?b")
			helpers.assert_eq(screen.backspace(), "foo ?")
		end)
	end)

	helpers.it("still knows the text a pause made the hotstrings forget", function()
		with_screen({}, function(screen)
			screen.type('le "dét')
			screen.wait(IDLE_SECONDS)
			helpers.assert_eq(screen.type('ail" '), "le «\u{00A0}détail\u{00A0}» ")
			screen.wait(IDLE_SECONDS)
			helpers.assert_eq(screen.type("?"), "le «\u{00A0}détail\u{00A0}»\u{202F}?")
			helpers.assert_eq(screen.backspace(), "le «\u{00A0}détail\u{00A0}» ?")
		end)
	end)

	helpers.it("opens the quotation again once Backspace erased a guillemet a pause made the hotstrings forget", function()
		with_screen({}, function(screen)
			helpers.assert_eq(screen.type('le "'), "le «\u{00A0}")
			screen.wait(IDLE_SECONDS)
			screen.backspace()
			helpers.assert_eq(screen.backspace(), "le ")
			helpers.assert_eq(screen.type('"'), "le «\u{00A0}")
		end)
	end)

	helpers.it("lets a word hotstring fire inside the quotes and keeps the quotation open around it", function()
		with_screen({}, function(screen)
			screen.keymap.add("adn", "ADN", { auto_expand = true, is_word = true, final_result = true })
			screen.keymap.sort_mappings()
			helpers.assert_eq(screen.type('un "adn" ici'), "un «\u{00A0}ADN\u{00A0}» ici")
		end)
	end)
end)

helpers.describe("typography through the keymap (macOS): where nothing changes", function()
	helpers.it("changes nothing in a terminal, a code editor or a remote desktop", function()
		for _, app in ipairs({ "Terminal", "Code", "Screen Sharing" }) do
			with_screen({ app = app }, function(screen)
				helpers.assert_eq(screen.type([[l'eau "vive" ?]]), [[l'eau "vive" ?]], app)
			end)
		end
	end)

	helpers.it("changes nothing where only the personal hotstrings run", function()
		with_screen({}, function(screen)
			local Filter = require("hotstrings.engine.expander.language_filter")
			Filter.publish({ personal_only_apps = { "com.example.app" } })
			Filter.set_front("com.example.app")
			local ok, shown = pcall(screen.type, [[l'eau "vive" ?]])
			Filter.publish({})
			assert(ok, shown)
			helpers.assert_eq(shown, [[l'eau "vive" ?]])
		end)
	end)

	helpers.it("changes nothing in a password field nor while its switch is off", function()
		with_screen({ secure = true }, function(screen)
			helpers.assert_eq(screen.type("secret?l'eau"), "secret?l'eau")
		end)
		with_screen({ settings = { active = false } }, function(screen)
			helpers.assert_eq(screen.type("l'eau ?"), "l'eau ?")
		end)
	end)
end)
