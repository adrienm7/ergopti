--- tests/unit/hotstrings/ui/test_selected_text_opening.lua

--- ==============================================================================
--- MODULE: Selected Text Opens a New Hotstring (Linux driver)
--- DESCRIPTION:
--- The shortcut `open_hotstrings_editor`, pressed while a text is selected, opens
--- the editor on a new hotstring with all of that text. PRIMARY is believed only
--- when the focused field confirms it, or when the field cannot answer and the
--- focused application published it; anything else is « nothing selected » and
--- the shortcut toggles the window as before.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local OBJECT = "\239\191\188"
local MODULES = { "core.ui.ui.webview_manager", "hotstrings.ui.hotstring_editor.bridge",
	"hotstrings.adapters.editor_selection", "hotstrings.ui.hotstring_editor.opening" }

--- Presses the shortcut in one state of the desktop.
--- @param desktop table { primary, no_reader, field = { ok, text, reason } | "silent", focus, blocked, owns, frontmost, open }
--- @return table seen { toggled, intents, scripts, primary_reads, field_reads, timer }
local function press(desktop)
	local saved = {}
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local seen = { toggled = 0, intents = {}, scripts = {}, primary_reads = 0, field_reads = 0, cancelled = 0 }
	package.loaded["core.ui.ui.webview_manager"] = {
		is_frontmost = function() return desktop.frontmost == true end,
		current_epoch = function() return desktop.open and 3 or nil end,
		eval_js = function(_, script) seen.scripts[#seen.scripts + 1] = script; return true end,
		show = function() seen.shown = true; return true end,
	}
	package.loaded["hotstrings.ui.hotstring_editor.bridge"] = {
		set_pending_intent = function(intent) seen.intents[#seen.intents + 1] = intent end,
	}
	local ok, detail = xpcall(function()
		local answer
		require("hotstrings.adapters.editor_selection").init({
			read = function(focus, authorized, callback, context_chars)
				seen.field_reads = seen.field_reads + 1
				helpers.assert_eq(focus, "atspi:field")
				helpers.assert_true(authorized(), "the read is authorized while it is waited for")
				if desktop.field == "silent" then answer = callback return true end
				helpers.assert_eq(context_chars, Timings.count("hotstrings", "editor_caret_context_chars"))
				callback(desktop.field[1], desktop.field[2] or "", desktop.field[3], nil, desktop.around)
				return true
			end,
			cancel = function() seen.cancelled = seen.cancelled + 1; if answer then answer(false, "", nil) end end,
			focus_id = function() if desktop.focus == false then return nil end return "atspi:field" end,
			blocks_text = function() return desktop.blocked == true end,
			clipboard = {
				has_primary_reader = function() return not desktop.no_reader end,
				read_primary = function()
					seen.primary_reads = seen.primary_reads + 1
					return desktop.primary ~= nil, desktop.primary or ""
				end,
			},
			owns_primary = function() return desktop.owns == true end,
			after = function(seconds, fn) seen.timer = { seconds = seconds, fn = fn } end,
		})
		local opening = require("hotstrings.ui.hotstring_editor.opening")
		opening.init({ attach_typed_word = function() end, typed_word = function() return desktop.typed end })
		opening.open_from_shortcut(function() seen.toggled = seen.toggled + 1 end)
		if desktop.field == "silent" then
			helpers.assert_eq(seen.toggled, 0, "the field is waited for")
			seen.timer.fn()
		end
	end, debug.traceback)
	for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
	if not ok then error(detail, 0) end
	return seen
end

--- Asserts that the press opened the editor on a text.
local function assert_opened_with(seen, text, message)
	helpers.assert_eq(seen.toggled, 0, message)
	helpers.assert_eq(#seen.intents, 1, message)
	helpers.assert_eq(seen.intents[1], { kind = "create", trigger = "", output = text, source = "selection" }, message)
	helpers.assert_true(seen.shown, message)
end

--- Asserts that the press only toggled the window.
local function assert_toggled(seen, message)
	helpers.assert_eq(seen.toggled, 1, message)
	helpers.assert_eq(#seen.intents, 0, message)
end

--- Asserts that the press opened an empty form: nothing to propose, editor closed.
local function assert_empty_form(seen, message)
	helpers.assert_eq(seen.toggled, 0, message)
	helpers.assert_eq(seen.intents, { { kind = "create", trigger = "", output = "", source = "none" } }, message)
end

helpers.describe("the editor shortcut on a selected text (Linux)", function()
	helpers.it("opens a new hotstring with the whole text, line breaks included", function()
		local text = "Dear {name},\n\n\tsee you\n"
		assert_opened_with(press({ primary = text, field = { true, text } }), text, "a confirmed selection")
		assert_opened_with(press({ no_reader = true, field = { true, text } }), text, "no PRIMARY reader")
	end)

	helpers.it("takes the published text where the field holds embedded objects", function()
		local field = { true, "Hello " .. OBJECT .. "\nbye" }
		assert_opened_with(press({ primary = "Hello world\nbye", field = field }), "Hello world\nbye", "agreeing texts")
		assert_empty_form(press({ primary = "an older text", field = field }), "the text of another window")
	end)

	helpers.it("never takes a text the focused field does not hold", function()
		assert_empty_form(press({ primary = "old", owns = true, field = { false, "", "no_selection" } }), "a stale PRIMARY")
		assert_empty_form(press({ primary = "old", field = { false, "", "selection_unavailable" } }), "another application's")
		assert_empty_form(press({ primary = "old", focus = false }), "no known field")
		assert_opened_with(press({ primary = "mine", owns = true, field = { false, "", "selection_unavailable" } }), "mine",
			"the focused application published it")
	end)

	helpers.it("proposes the word at the caret when the field says nothing is selected", function()
		local around = { before = "vu aujourd’", after = "hui.", cut_before = true, cut_after = false }
		for _, primary in ipairs({ false, "an older text" }) do
			local seen = press({ primary = primary or nil, owns = true, field = { false, "", "no_selection" }, around = around })
			helpers.assert_eq(seen.toggled, 0)
			helpers.assert_eq(seen.intents[1], { kind = "create", trigger = "", output = "aujourd’hui", source = "word" })
		end
		around = { before = "the ", after = " fox", cut_before = false, cut_after = false }
		assert_empty_form(press({ field = { false, "", "no_selection" }, around = around }), "between two spaces")
		assert_empty_form(press({ field = { false, "", "no_selection" } }), "a field that gives no text")
	end)

	helpers.it("reads nothing in a password field or from the editor itself", function()
		local blocked = press({ primary = "secret", blocked = true, field = { true, "secret" } })
		assert_empty_form(blocked, "a password field")
		helpers.assert_eq(blocked.primary_reads + blocked.field_reads, 0)
		local own = press({ primary = "text", frontmost = true, field = { true, "text" } })
		assert_toggled(own, "the shortcut closes the focused editor")
		helpers.assert_eq(own.primary_reads + own.field_reads, 0)
	end)

	helpers.it("opens without the text once the wait is over, exactly once", function()
		local seen = press({ primary = "slow", field = "silent" })
		assert_empty_form(seen, "the late field")
		helpers.assert_eq(seen.cancelled, 1, "the abandoned read is stopped")
		helpers.assert_eq(seen.timer.seconds,
			Timings.ms("hotstrings", "editor_selection_accessibility_timeout_ms") / 1000)
	end)

	helpers.it("says that a text is over the limit instead of cutting it", function()
		local limit = Timings.count("hotstrings", "editor_selection_max_chars")
		local longest = ("é"):rep(limit)
		assert_opened_with(press({ primary = longest, field = { true, longest } }), longest, "at the limit, in characters")
		for _, desktop in ipairs({ { primary = longest .. "é", field = { true, longest .. "é" } },
			{ primary = "x", field = { false, "", "too_long" } } }) do
			local seen = press(desktop)
			helpers.assert_eq(seen.intents[1],
				{ kind = "create", trigger = "", output = "", source = "selection", too_long = true })
		end
	end)

	helpers.it("hands the text to an editor that is already open", function()
		local seen = press({ primary = "again", open = true, field = { true, "again" } })
		helpers.assert_eq(#seen.intents, 0)
		helpers.assert_eq(#seen.scripts, 1)
		helpers.assert_contains(seen.scripts[1], '"source":"selection"')
		helpers.assert_contains(seen.scripts[1], '"output":"again"')
		helpers.assert_true(seen.shown)
	end)
end)

helpers.describe("the editor shortcut and the last word typed", function()
	helpers.it("falls back on the last word typed, after everything else", function()
		local intent = { kind = "create", trigger = "", output = "quick", source = "typed" }
		local around = { before = "the ", after = " fox", cut_before = false, cut_after = false }
		local nothing = { false, "", "no_selection" }
		for label, desktop in pairs({ ["on no word"] = { field = nothing, around = around }, ["no text"] = { field = nothing },
			["no field"] = { focus = false }, ["a password field"] = { blocked = true }, ["no answer"] = { field = "silent" } }) do
			desktop.typed = "quick"
			local seen = press(desktop)
			helpers.assert_eq(seen.toggled, 0, label)
			helpers.assert_eq(seen.intents, { intent }, label)
		end
		assert_opened_with(press({ typed = "quick", primary = "text", field = { true, "text" } }), "text", "a selection first")
		around = { before = "the f", after = "ox", cut_before = false, cut_after = false }
		helpers.assert_eq(press({ typed = "quick", field = nothing, around = around }).intents[1].output, "fox")
		helpers.assert_eq(press({ typed = "quick", frontmost = true }).toggled, 1, "from the editor it closes")
	end)end)
