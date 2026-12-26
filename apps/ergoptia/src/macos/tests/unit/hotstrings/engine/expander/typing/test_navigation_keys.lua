--- tests/unit/hotstrings/engine/expander/typing/test_navigation_keys.lua

--- ==============================================================================
--- MODULE: Keymap Navigation And Shortcut Keys
--- DESCRIPTION:
--- What Escape, the arrows, shortcuts, Return, Tab and Backspace leave of the
--- typed text, which decides what the next trigger may still match.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local BACKSPACE, ESCAPE, RETURN, ENTER, TAB, KEY_A = 51, 53, 36, 76, 48, 0
local LEFT, RIGHT, DOWN, UP, HOME = 123, 124, 125, 126, 115
local CMD = { cmd = true }

--- A world where the focused application is of the given kind.
local function in_app(kind, body)
	World.with(function(w)
		local Sender = require("platform.input.text_sender")
		Sender.focusedAppIdentity = function()
			if kind == "unreadable" then error("no identity") end
			return "bundle." .. kind, kind
		end
		Sender.isTerminalInputHost = function() return kind == "terminal" end
		require("ai.engine.prediction.app_filter").is_browser_bundle = function(bundle)
			return bundle == "bundle.browser"
		end
		body(w)
	end)
end

--- The text state the next key continues.
local function text(w)
	return { w.state.buffer, w.state.start_is_word_boundary, w.state.start_is_line_start }
end

helpers.describe("keymap Escape", function()
	it("keeps the text on screen as a word left behind and starts a new word", function()
		World.with(function(w)
			w.type("hello")
			w.state.start_is_word_boundary = false
			w.answers.check_escape_reset = true
			helpers.assert_eq(w.down(ESCAPE, "\27"), true, "the AI consumes its own Escape")
			helpers.assert_eq(w.state.start_is_word_boundary, true)
			helpers.assert_eq(w.keymap.last_typed_word(), "hello")
			helpers.assert_eq(w.state.buffer, "hello")
		end)
	end)

	it("passes Escape on when the AI shows nothing", function()
		World.with(function(w)
			helpers.assert_eq(w.down(ESCAPE, "\27"), false)
			helpers.assert_eq(w.asked("check_escape_reset"), 1)
		end)
	end)
end)

helpers.describe("keymap arrows", function()
	it("starts a new word after each of the four arrows and withdraws predictions", function()
		World.with(function(w)
			for index, code in ipairs({ LEFT, RIGHT, DOWN, UP }) do
				w.type("ab")
				helpers.assert_eq(w.down(code, ""), false, "arrow " .. code)
				helpers.assert_eq(text(w), { "", true, false }, "arrow " .. code)
				helpers.assert_eq(w.asked("check_nav_reset"), index, "arrow " .. code)
			end
		end)
	end)

	it("keeps the word going when arrows do not reset it", function()
		World.with(function(w)
			w.keymap.set_arrow_resets_word(false)
			w.type("ab")
			w.down(LEFT, "")
			helpers.assert_eq(w.state.buffer, "ab")
		end)
	end)

	it("withdraws the predictions on a jump the buffer cannot follow", function()
		World.with(function(w)
			w.down(HOME, "")
			helpers.assert_eq(w.asked("check_nav_reset"), 1)
		end)
	end)

	it("treats an arrow with Command as an arrow, not as a shortcut", function()
		World.with(function(w)
			for _, code in ipairs({ LEFT, RIGHT, DOWN, UP }) do
				w.type("ab")
				w.keymap.set_arrow_resets_word(false)
				w.down(code, "", { flags = CMD })
				helpers.assert_eq(w.state.buffer, "ab", "arrow " .. code)
				w.state.buffer = ""
			end
		end)
	end)
end)

helpers.describe("keymap Command shortcuts", function()
	it("withdraws the predictions", function()
		World.with(function(w)
			w.down(1, "s", { flags = CMD })
			helpers.assert_eq(w.asked("check_nav_reset"), 1)
		end)
	end)

	it("selects the whole field with Cmd+A outside a terminal and Cmd+L in a browser", function()
		local expected = { a = { other = true, browser = true, terminal = false, unreadable = true },
			l = { other = false, browser = true, terminal = false, unreadable = false } }
		for key, kinds in pairs(expected) do
			for kind, empties_line in pairs(kinds) do
				in_app(kind, function(w)
					w.type("ab")
					w.down(KEY_A, key, { flags = CMD })
					helpers.assert_eq(text(w), { "", true, empties_line }, "Cmd+" .. key .. " in " .. kind)
				end)
			end
		end
	end)

	it("says why an unreadable application is treated as an ordinary one", function()
		in_app("unreadable", function(w)
			helpers.assert_eq(w.keymap.focused_input_is_terminal(), false)
			helpers.assert_eq(w.logged("error", "Focused application identity unreadable"), 1)
		end)
		in_app("terminal", function(w)
			helpers.assert_eq(w.keymap.focused_input_is_terminal(), true)
		end)
		in_app("browser", function(w)
			helpers.assert_eq(w.keymap.focused_input_is_terminal(), false)
		end)
	end)

	it("selects nothing for a shortcut whose key has no character", function()
		in_app("other", function(w)
			w.down(1, nil, { flags = CMD })
			helpers.assert_eq(w.state.start_is_line_start, false)
		end)
	end)

	it("selects nothing with another letter in a browser", function()
		in_app("browser", function(w)
			w.down(1, "s", { flags = CMD })
			helpers.assert_eq(w.state.start_is_line_start, false)
		end)
	end)

	it("tells the reminder that a shortcut or an arrow moved the caret", function()
		local moved = 0
		local Reminder = setmetatable({ caret_moved = function() moved = moved + 1 end,
			mode = function() return "off" end, set_mode = function() return true end },
			{ __index = function() return function() return false end end })
		World.with({ modules = { ["hotstrings.engine.expander.reminder"] = { new = function() return Reminder end } } },
			function(w)
				w.down(1, "s", { flags = CMD })
				helpers.assert_eq(moved, 1)
				w.down(LEFT, "")
				helpers.assert_eq(moved, 2)
			end)
	end)

	it("selects nothing with Command and another letter, or with Control", function()
		in_app("other", function(w)
			w.down(KEY_A, "s", { flags = CMD })
			helpers.assert_eq(w.state.start_is_line_start, false)
			w.down(KEY_A, "a", { flags = { ctrl = true } })
			helpers.assert_eq(w.state.start_is_line_start, false)
		end)
	end)
end)

helpers.describe("keymap Return and Tab", function()
	it("starts an empty line after a bare Return or Enter in a terminal", function()
		for _, code in ipairs({ RETURN, ENTER }) do
			in_app("terminal", function(w)
				w.type("ls")
				w.down(code, "\r")
				helpers.assert_eq(text(w), { "", true, true }, "key " .. code)
			end)
		end
	end)

	it("keeps typing after a modified Return in a terminal, or a Return elsewhere", function()
		for _, flag in ipairs({ "shift", "alt" }) do
			in_app("terminal", function(w)
				w.type("ls")
				w.down(RETURN, "\r", { flags = { [flag] = true } })
				helpers.assert_eq(w.state.start_is_line_start, false, flag)
			end)
		end
		in_app("other", function(w)
			w.type("ls")
			w.down(RETURN, "\r")
			helpers.assert_eq(w.state.start_is_line_start, false)
		end)
	end)

	it("withdraws the predictions on Return, Enter and Tab but not on a letter", function()
		for _, code in ipairs({ RETURN, ENTER, TAB }) do
			World.with(function(w)
				w.down(code, "\r")
				helpers.assert_eq(w.asked("check_nav_reset"), 1, "key " .. code)
			end)
		end
		World.with(function(w)
			w.type("a")
			helpers.assert_eq(w.asked("check_nav_reset"), 0)
		end)
	end)
end)

helpers.describe("keymap Backspace bookkeeping", function()
	it("forgets the line when the text left of it was never seen", function()
		World.with(function(w)
			w.state.start_is_line_start, w.state.start_is_word_boundary = true, false
			w.down(BACKSPACE, "")
			helpers.assert_eq(text(w), { "", false, false })
		end)
	end)

	it("keeps an empty line when Backspace had nothing to delete", function()
		World.with(function(w)
			w.state.start_is_line_start, w.state.start_is_word_boundary = true, true
			w.down(BACKSPACE, "")
			helpers.assert_eq(text(w), { "", true, true })
		end)
	end)

	it("deletes the word before the caret with Option, and withdraws predictions", function()
		World.with(function(w)
			w.type("ab")
			helpers.assert_eq(w.down(BACKSPACE, "", { flags = { alt = true } }), false)
			helpers.assert_eq(text(w), { "", true, false })
			helpers.assert_eq(w.asked("check_nav_reset"), 1)
		end)
	end)

	--- How often the AI context was asked to take a Backspace.
	local function context_backspaces(body)
		local count = 0
		World.with(function(w)
			local Context = require("ai.engine.api.context")
			Context.backspace = function() count = count + 1 end
			body(w)
		end)
		return count
	end

	it("tells the AI context about each Backspace of a classified field only", function()
		helpers.assert_eq(context_backspaces(function(w)
			w.down(BACKSPACE, "")
			w.type("a")
			w.down(BACKSPACE, "")
		end), 2)
		helpers.assert_eq(context_backspaces(function(w)
			w.secure, w.window_mode = nil, true
			w.down(BACKSPACE, "")
			w.type("a")
			w.down(BACKSPACE, "")
		end), 0)
	end)

	it("forgets the AI context a malformed text leaves it unable to follow", function()
		World.with(function(w)
			local resets = 0
			require("ai.engine.api.context").reset = function() resets = resets + 1 end
			w.state.buffer = "a\128"
			require("keyboard.engine.composed_text").last_start = function() error("malformed") end
			w.down(BACKSPACE, "")
			helpers.assert_eq(resets, 1)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)
end)

helpers.describe("keymap preview owed to the AI after a driver action", function()
	--- Types while the AI is closed, presses the key, then lets the AI catch up.
	--- @return number Previews asked for once the AI is open again.
	local function owed_after(code, chars, fields, before)
		local owed
		World.with(function(w)
			assert(w.keymap.start() == true)
			w.epoch = {}
			w.answers.is_runtime_available = false
			w.type("ab")
			if before then before(w) end
			w.down(code, chars, fields)
			w.answers.is_runtime_available = true
			w.clear()
			w.listener(w.epoch)
			owed = w.asked("update_preview")
		end)
		return owed
	end

	it("drops it once a key made the text ineligible", function()
		helpers.assert_eq(owed_after(ESCAPE, "\27"), 0, "Escape")
		helpers.assert_eq(owed_after(LEFT, ""), 0, "arrow")
		helpers.assert_eq(owed_after(HOME, ""), 0, "Home")
		helpers.assert_eq(owed_after(BACKSPACE, "", { flags = { alt = true } }), 0, "Option+Backspace")
		helpers.assert_eq(owed_after(TAB, "\t"), 0, "Tab")
		helpers.assert_eq(owed_after(BACKSPACE, "", nil, function(w)
			w.state.buffer, w.state.start_is_line_start, w.state.start_is_word_boundary = "", true, true
		end), 0, "Backspace on an empty line")
		helpers.assert_eq(owed_after(BACKSPACE, "", nil, function(w) w.state.buffer = "" end), 0,
			"Backspace past the text")
	end)

	it("previews the text a Backspace leaves", function()
		World.with(function(w)
			w.type("ab")
			w.clear()
			w.down(BACKSPACE, "")
			helpers.assert_eq(w.asked("update_preview"), 1)
		end)
	end)
end)
