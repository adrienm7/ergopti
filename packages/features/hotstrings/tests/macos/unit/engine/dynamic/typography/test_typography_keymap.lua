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
local with_screen = require("tests.support.hotstrings.typography_screen").with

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
			screen.pause()
			helpers.assert_eq(screen.type('ail" '), "le «\u{00A0}détail\u{00A0}» ")
			screen.pause()
			helpers.assert_eq(screen.type("?"), "le «\u{00A0}détail\u{00A0}»\u{202F}?")
			helpers.assert_eq(screen.backspace(), "le «\u{00A0}détail\u{00A0}» ?")
		end)
	end)

	helpers.it("opens the quotation again once Backspace erased a guillemet a pause made the hotstrings forget", function()
		with_screen({}, function(screen)
			helpers.assert_eq(screen.type('le "'), "le «\u{00A0}")
			screen.pause()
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
