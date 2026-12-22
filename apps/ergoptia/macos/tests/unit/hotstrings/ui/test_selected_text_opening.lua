--- tests/unit/hotstrings/ui/test_selected_text_opening.lua

--- ==============================================================================
--- MODULE: Selected Text Opens a New Hotstring (macOS driver)
--- DESCRIPTION:
--- The shortcut `open_hotstrings_editor`, pressed while a text is selected, opens
--- the editor on a new hotstring with all of that text: read through
--- Accessibility, else through the Text actions' copy. A field that says it holds
--- no selection is not copied from, a password field is never read, and with no
--- text the shortcut toggles the window as before.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "hotstrings.ui.hotstring_editor", "core.ui.ui.builder", "hotstrings.adapters.template_desktop",
	"platform.focus.secure_field_detector", "core.events.timer_scheduler", "hotstrings.adapters.editor_selection",
	"hotstrings.ui.hotstring_editor.opening" }

--- Presses the shortcut in one state of the desktop.
--- @param desktop table { ax, answered, copied, copy_refused, secure, app, bundle, focused }
--- @return table seen { toggled, intents, copies, reads, timer }
local function press(desktop)
	helpers.provide_timings()
	local saved = {}
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local seen = { toggled = 0, intents = {}, copies = 0, reads = 0, refreshed = false }
	package.loaded["hotstrings.ui.hotstring_editor"] = {
		window = function() return desktop.focused ~= nil and "view" or nil end,
		open_with_intent = function(intent) seen.intents[#seen.intents + 1] = intent; return true end,
	}
	package.loaded["core.ui.ui.builder"] = { is_window_focused = function() return desktop.focused == true end }
	package.loaded["platform.focus.secure_field_detector"] = {
		refresh = function() seen.refreshed = true end,
		-- The verdict of the field before is secure until it is asked again.
		isSecureField = function() return not seen.refreshed or desktop.secure == true end,
		isSecureApp = function(name) return name == "Vault" end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(seconds, fn) seen.timer = { seconds = seconds, fn = fn }; return {} end,
	}
	package.loaded["hotstrings.adapters.template_desktop"] = {
		frontmost = function() return { name = desktop.app or "Notes", bundle_id = desktop.bundle or "com.apple.Notes" } end,
		selection_ax = function() seen.reads = seen.reads + 1; return desktop.ax, desktop.answered end,
		selection_copy = function(done)
			seen.copies = seen.copies + 1
			if desktop.copy_refused then return false end
			if desktop.copied == "never" then seen.late = done else done(desktop.copied) end
			return true
		end,
	}
	local ok, detail = xpcall(function()
		require("hotstrings.ui.hotstring_editor.opening").open_from_shortcut(function()
			seen.toggled = seen.toggled + 1
			return true
		end)
		if seen.late then
			helpers.assert_eq(seen.toggled, 0, "the copy is waited for")
			seen.timer.fn()
			seen.late("too late")
		end
	end, debug.traceback)
	for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
	if not ok then error(detail, 0) end
	return seen
end

--- Asserts that the press opened the editor on a text.
local function assert_opened_with(seen, text)
	helpers.assert_eq(seen.toggled, 0)
	helpers.assert_eq(#seen.intents, 1)
	helpers.assert_eq(seen.intents[1].kind, "create")
	helpers.assert_eq(seen.intents[1].source, "selection")
	helpers.assert_eq(seen.intents[1].trigger, "")
	helpers.assert_eq(seen.intents[1].output, text)
	helpers.assert_nil(seen.intents[1].too_long)
end

--- Asserts that the press only toggled the window.
local function assert_toggled(seen)
	helpers.assert_eq(seen.toggled, 1)
	helpers.assert_eq(#seen.intents, 0)
end

helpers.describe("the editor shortcut on a selected text (macOS)", function()
	helpers.it("opens a new hotstring with the whole text the field gives", function()
		local text = "Dear {name},\n\n\tsee you\n"
		local seen = press({ ax = text, answered = true })
		assert_opened_with(seen, text)
		helpers.assert_eq(seen.copies, 0, "nothing is copied")
	end)

	helpers.it("copies only where the field cannot answer", function()
		assert_opened_with(press({ copied = "from an Electron window" }), "from an Electron window")
		local empty = press({ answered = true, copied = "a whole line" })
		assert_toggled(empty)
		helpers.assert_eq(empty.copies, 0, "a field that holds no selection is not copied from")
		local finder = press({ bundle = "com.apple.finder", copied = "file.txt" })
		assert_toggled(finder)
		helpers.assert_eq(finder.copies, 0, "the Finder would copy its files")
	end)

	helpers.it("toggles the window when nothing is selected or the copy is refused", function()
		assert_toggled(press({}))
		assert_toggled(press({ copied = " \n" }))
		assert_toggled(press({ copy_refused = true }))
	end)

	helpers.it("opens without the text once the wait is over, exactly once", function()
		assert_toggled(press({ copied = "never" }))
	end)

	helpers.it("reads nothing in a password field, a password manager or the editor itself", function()
		for _, desktop in ipairs({ { secure = true }, { app = "Vault" }, { focused = true } }) do
			desktop.ax, desktop.answered = "secret", true
			local seen = press(desktop)
			assert_toggled(seen)
			helpers.assert_eq(seen.reads + seen.copies, 0)
		end
		assert_opened_with(press({ focused = false, ax = "text", answered = true }), "text")
	end)

	helpers.it("says that a text is over the limit instead of cutting it", function()
		local limit = require("core.timing.engine.timings").count("hotstrings", "editor_selection_max_chars")
		local longest = ("é"):rep(limit)
		assert_opened_with(press({ ax = longest, answered = true }), longest)
		local seen = press({ ax = longest .. "é", answered = true })
		helpers.assert_eq(seen.intents[1].too_long, true)
		helpers.assert_eq(seen.intents[1].output, "")
	end)
end)
