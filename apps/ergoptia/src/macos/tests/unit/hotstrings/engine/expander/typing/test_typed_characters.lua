--- tests/unit/hotstrings/engine/expander/typing/test_typed_characters.lua

--- ==============================================================================
--- MODULE: Keymap Typed Characters
--- DESCRIPTION:
--- How each typed character enters the text: its cap, the rescan fence after an
--- expansion, the timing of a shifted key and what the screen keeps.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local Keys = require("tests.support.hotstrings.keymap_sent_keys")
local it = helpers.it
local after = Keys.after

local KEY_A, TAB, RETURN = 0, 48, 36
local SHIFT = { shift = true }

--- Registers mappings as the loaded hotstring files would.
local function add(w, trigger, output, options)
	w.keymap.add(trigger, output, options)
	w.keymap.sort_mappings()
end

--- Calls `body` with the timing each typed character is matched with.
local function with_timing(body)
	World.with(function(w)
		local Expander = require("hotstrings.engine.expander.expander")
		local seen = {}
		Expander.expand_typed = function(_, _, _, gate)
			seen[#seen + 1] = { mult = w.state.cascade_complex_mult, elapsed = w.state.cascade_elapsed,
				gate = gate }
			return false
		end
		body(w, seen)
	end)
end

helpers.describe("keymap empty events", function()
	it("leaves an event with no character to the application", function()
		World.with(function(w)
			helpers.assert_eq(w.down(KEY_A, ""), false)
			helpers.assert_eq(w.down(KEY_A, nil), false)
			helpers.assert_eq(w.logged("error", "Keyboard interception failure"), 0)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)

	it("neither records nor previews an event with no character", function()
		World.with(function(w)
			w.type("a")
			w.clear()
			w.down(KEY_A, "")
			w.down(KEY_A, nil)
			helpers.assert_eq(w.asked("update_preview"), 0)
			helpers.assert_eq(w.state.buffer, "a")
			helpers.assert_eq(w.state.start_is_word_boundary, true)
		end)
	end)

	it("reads the event once, asking for its typed characters only", function()
		World.with(function(w)
			local asked = {}
			w.type("a")
			local event = World.event({ code = KEY_A })
			event.getCharacters = function(_, ignore) asked[#asked + 1] = ignore return "b" end
			w.taps.keyDown.fn(event)
			helpers.assert_eq(asked, { false })
		end)
	end)
end)

helpers.describe("keymap buffer cap", function()
	it("keeps the last 500 characters and drops the word start claim", function()
		World.with(function(w)
			w.state.buffer = string.rep("a", 500)
			w.state.start_is_line_start = true
			w.type("b")
			helpers.assert_eq(#w.state.buffer, 500)
			helpers.assert_eq(w.state.buffer:sub(-2), "ab")
			helpers.assert_eq({ w.state.start_is_word_boundary, w.state.start_is_line_start },
				{ false, false })
		end)
	end)

	it("keeps the word start of a text exactly at the cap", function()
		World.with(function(w)
			w.state.buffer = string.rep("a", 499)
			w.state.start_is_line_start = true
			w.type("b")
			helpers.assert_eq(w.state.start_is_line_start, true)
		end)
	end)
end)

helpers.describe("keymap rescan fence", function()
	it("fires a trigger typed right after a final expansion", function()
		World.with(function(w)
			add(w, "cd", "charlie", { auto_expand = true })
			w.state.no_rescan_until, w.state.no_rescan_keeps_buffer = 1e9, false
			w.type(" cd")
			helpers.assert_eq(w.state.buffer, " charlie")
		end)
	end)

	it("holds it back while a chain step keeps the replacement in the text", function()
		World.with(function(w)
			add(w, "cd", "charlie", { auto_expand = true })
			w.state.no_rescan_until, w.state.no_rescan_keeps_buffer = 1e9, true
			w.clear()
			w.type(" cd")
			helpers.assert_eq(w.state.buffer, " cd")
			helpers.assert_eq(w.asked("update_preview"), 3)
		end)
	end)

	it("lets the trigger fire once the window has just closed", function()
		World.with(function(w)
			add(w, "cd", "charlie", { auto_expand = true })
			w.type(" c")
			w.state.no_rescan_keeps_buffer = true
			w.state.no_rescan_until = w.now + 0.5
			local Scheduler = require("core.events.timer_scheduler")
			local at = w.state.no_rescan_until
			Scheduler.hotstring_time = function() return at end
			w.down(KEY_A, "d")
			helpers.assert_eq(w.state.buffer, " charlie")
		end)
	end)

	it("previews nothing in a field it cannot classify", function()
		World.with(function(w)
			w.secure, w.window_mode = nil, true
			w.state.no_rescan_until, w.state.no_rescan_keeps_buffer = 1e9, true
			w.type("a")
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)

	it("previews nothing for a suppressed key of such a field", function()
		World.with(function(w)
			w.secure, w.window_mode = nil, true
			w.keymap.register_interceptor(function() return "suppress" end)
			helpers.assert_eq(w.down(KEY_A, "a"), false)
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)

	it("previews the text a suppressing interceptor left alone", function()
		World.with(function(w)
			w.keymap.register_interceptor(function() return "suppress" end)
			helpers.assert_eq(w.down(KEY_A, "a"), false)
			helpers.assert_eq(w.asked("update_preview"), 1)
		end)
	end)
end)

helpers.describe("keymap timing of a typed character", function()
	it("widens the delay for a shifted or Option character and the one right after", function()
		with_timing(function(w, seen)
			w.type("a")
			w.down(KEY_A, "B", { flags = SHIFT })
			w.type("c")
			after(w, 1, "d")
			w.down(KEY_A, "e", { flags = { alt = true } })
			w.type("f")
			local mults = {}
			for index, call in ipairs(seen) do mults[index] = call.mult > 1 end
			helpers.assert_eq(mults, { false, true, true, false, true, true })
		end)
	end)

	it("carries the wider delay for 300 ms after a shifted character, not later", function()
		with_timing(function(w, seen)
			w.down(KEY_A, "A", { flags = SHIFT })
			w.state.last_key_time = 1024
			after(w, 0.3, "b")
			w.down(KEY_A, "C", { flags = SHIFT })
			after(w, 1, "d")
			helpers.assert_eq({ seen[2].mult > 1, seen[4].mult > 1 }, { true, false })
		end)
	end)

	it("gives a shifted character the wider delay when a rule is matched", function()
		with_timing(function(w, seen)
			w.type("a")
			after(w, 0.75, "B", { flags = SHIFT })
			helpers.assert_eq(seen[2].gate({ group = "rolls" }), true)
		end)
	end)

	it("counts one character for one key after a key that typed two", function()
		World.with(function(w)
			local lengths = {}
			require("hotstrings.engine.expander.expander").expand_typed = function(_, char_len)
				lengths[#lengths + 1] = char_len
				return false
			end
			w.down(KEY_A, "ab")
			w.down(KEY_A, "c")
			helpers.assert_eq(lengths, { 2, 1 })
		end)
	end)

	it("measures the pause before the character, and applies it to the delay", function()
		with_timing(function(w, seen)
			w.type("a")
			after(w, 0.25, "b")
			helpers.assert_eq(seen[2].elapsed, 0.25)
			local slow = { group = "rolls" }
			helpers.assert_eq(seen[2].gate(slow), true)
			after(w, 0.75, "c")
			helpers.assert_eq(seen[3].gate(slow), false)
		end)
	end)
end)

helpers.describe("keymap Tab", function()
	it("starts a new word after Tab, whatever the end characters say", function()
		World.with(function(w)
			w.type("ab")
			w.down(TAB, "\t")
			helpers.assert_eq({ w.state.buffer, w.state.start_is_word_boundary }, { "", true })
		end)
	end)

	it("keeps an expansion that Return completes", function()
		World.with(function(w)
			add(w, "cd", "charlie", { is_word = true })
			w.type(" cd")
			local consumed = w.down(RETURN, "\r")
			helpers.assert_eq(consumed, true)
			helpers.assert_eq(w.asked("check_nav_reset"), 0)
		end)
	end)
end)
