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

local MODULES = { "hotstrings.ui.hotstring_editor", "hotstrings.engine.expander", "core.ui.ui.builder", "hotstrings.adapters.template_desktop",
	"platform.focus.secure_field_detector", "core.ui.adapters.ax_caret_text", "core.events.timer_scheduler", "hotstrings.adapters.editor_selection",
	"hotstrings.ui.hotstring_editor.opening" }

--- Presses the shortcut in one state of the desktop.
--- @param desktop table { ax, answered, field, copied, line_copy, copy_refused, secure, app, bundle, focused }
--- @return table seen { toggled, intents, copies, reads, timer }
local function press(desktop)
	helpers.provide_timings()
	local saved = {}
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local seen = { toggled = 0, intents = {}, copies = 0, reads = 0, refreshed = false }
	package.loaded["hotstrings.ui.hotstring_editor"] = {
		is_open = function() return desktop.focused ~= nil end,
		window = function() return desktop.focused ~= nil and "view" or nil end,
		open_with_intent = function(intent) seen.intents[#seen.intents + 1] = intent; return true end,
	}
	package.loaded["hotstrings.engine.expander"] = { last_typed_word = function() return desktop.typed end }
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
	package.loaded["core.ui.adapters.ax_caret_text"] = { read = function() return desktop.field end }
	package.loaded["hotstrings.adapters.template_desktop"] = {
		frontmost = function() return { name = desktop.app or "Notes", bundle_id = desktop.bundle or "com.apple.Notes" } end,
		selection_ax = function() seen.reads = seen.reads + 1; return desktop.ax, desktop.answered end,
		selection_copy = function(done, is_selection)
			seen.copies = seen.copies + 1
			if desktop.copy_refused then return false end
			local saved_hs = _G.hs
			_G.hs = { pasteboard = { readDataForUTI = function(_, uti)
				helpers.assert_eq(uti, "org.chromium.web-custom-data")
				return desktop.line_copy ~= nil and ("\1\0" .. ('{"isFromEmptySelection":' .. tostring(desktop.line_copy) .. "}"):gsub(".", "%0\0")) or nil
			end } }
			local selected = is_selection()
			_G.hs = saved_hs
			if desktop.copied == "never" then seen.late = done else done(selected and desktop.copied or nil) end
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

--- Asserts that the press opened an empty form: nothing to propose, editor closed.
local function assert_empty_form(seen, message)
	helpers.assert_eq(seen.toggled, 0, message)
	helpers.assert_eq(seen.intents, { { kind = "create", trigger = "", output = "", source = "none" } }, message)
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
		assert_empty_form(empty)
		helpers.assert_eq(empty.copies, 0, "a field that holds no selection is not copied from")
		local finder = press({ bundle = "com.apple.finder", copied = "file.txt" })
		assert_empty_form(finder)
		helpers.assert_eq(finder.copies, 0, "the Finder would copy its files")
	end)

	helpers.it("proposes the word at the caret when nothing is selected, without a copy", function()
		local field = { selected = false, before = "vu aujourd’", after = "hui.", cut_before = true, cut_after = false }
		for _, answered in ipairs({ true, false }) do
			local seen = press({ answered = answered, field = field, copied = "the whole line" })
			helpers.assert_eq(seen.toggled, 0)
			helpers.assert_eq(seen.intents[1].output, "aujourd’hui")
			helpers.assert_eq(seen.intents[1].source, "word")
			helpers.assert_eq(seen.copies, 0)
		end
		field = { selected = false, before = "the ", after = " fox", cut_before = false, cut_after = false }
		assert_empty_form(press({ answered = true, field = field, copied = "the whole line" }))
	end)

	helpers.it("does not believe an empty field, and refuses a line copied without a selection", function()
		local empty = { selected = false, before = "", after = "", cut_before = false, cut_after = false }
		assert_opened_with(press({ answered = true, field = empty, copied = "selected", line_copy = false }), "selected")
		local line = press({ answered = true, field = empty, copied = "the whole line", line_copy = true })
		assert_empty_form(line)
		helpers.assert_eq(line.copies, 1)
		assert_opened_with(press({ field = { selected = true }, copied = "selected" }), "selected")
	end)

	helpers.it("toggles the window when nothing is selected or the copy is refused", function()
		assert_empty_form(press({}))
		assert_empty_form(press({ copied = " \n" }))
		assert_empty_form(press({ copy_refused = true }))
	end)

	helpers.it("opens without the text once the wait is over, exactly once", function()
		assert_empty_form(press({ copied = "never" }))
	end)

	helpers.it("reads nothing in a password field, a password manager or the editor itself", function()
		for _, desktop in ipairs({ { secure = true }, { app = "Vault" }, { focused = true } }) do
			desktop.ax, desktop.answered = "secret", true
			local seen = press(desktop)
			if desktop.focused then assert_toggled(seen) else assert_empty_form(seen) end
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

helpers.describe("the editor shortcut and the last word typed", function()
	helpers.it("falls back on the last word typed, after everything else", function()
		for label, desktop in pairs({ ["nothing copied"] = {}, ["a password field"] = { secure = true },
			["on no word"] = { field = { selected = false, before = "the ", after = " fox", cut_before = false, cut_after = false } } }) do
			desktop.typed = "quick"
			local seen = press(desktop)
			helpers.assert_eq(seen.toggled, 0, label)
			helpers.assert_eq(seen.intents, { { kind = "create", trigger = "", output = "quick", source = "typed" } }, label)
		end
		assert_opened_with(press({ typed = "quick", ax = "text" }), "text")
		assert_toggled(press({ typed = "quick", focused = true }))
	end)end)
