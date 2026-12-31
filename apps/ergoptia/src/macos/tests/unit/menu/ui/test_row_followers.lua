--- tests/unit/menu/ui/test_row_followers.lua

--- ==============================================================================
--- MODULE: Menu Row Followers (macOS)
--- DESCRIPTION:
--- An engine that changes what a menu row says has the menu drawn again: the
--- whole menu for « leave my text alone », the words that came, the permission and the
--- release that waits, the branch of the shortcuts alone for the clipboard history.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Follows with doubles of the engines, and returns what each one was given.
local function followed(clipboard_history)
	local heard = { menu = 0, shortcuts = 0, said = {} }
	local doubles = {
		["hotstrings.engine.matcher.quiet_typing"] = { follow = function(fn) heard.quiet = fn end },
		["dictionary.engine.word_downloads"] = { follow = function(fn) heard.words = fn end },
		["menu.ui.builder.accessibility_rows"] = { follow = function(fn) heard.permission = fn end },
		["updater.ui.changelog"] = { set_pending_install_observer = function(fn) heard.release = fn end },
		["core.ui.engine.notifications"] = { notify = function(text) heard.said[#heard.said + 1] = text end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
	}
	local names = { "menu.ui.row_followers" }
	for name in pairs(doubles) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		for name, double in pairs(doubles) do package.loaded[name] = double end
		require("menu.ui.row_followers").follow({
			update_menu = function() heard.menu = heard.menu + 1 end,
			refresh_shortcuts = function() heard.shortcuts = heard.shortcuts + 1 end,
			clipboard_history = clipboard_history,
		})
		heard.quiet(true)
		heard.quiet(false)
	end)
	return heard
end

helpers.describe("the engines a menu row speaks for (macOS)", function()
	helpers.it("have the menu drawn again, and the shortcuts branch alone for the clipboard", function()
		local usage
		local heard = followed({ on_usage = function(fn) usage = fn end })
		helpers.assert_eq(heard.said, { "notify.leave_text_alone_on", "notify.leave_text_alone_off" })
		helpers.assert_eq({ heard.menu, heard.shortcuts }, { 2, 0 })
		heard.words()
		usage()
		helpers.assert_eq({ heard.menu, heard.shortcuts }, { 3, 1 })
		heard.permission()
		heard.release()
		helpers.assert_eq({ heard.menu, heard.shortcuts }, { 5, 1 })
	end)

	helpers.it("follow the others when the clipboard history did not load", function()
		helpers.assert_eq(followed(nil).menu, 2)
	end)
end)
