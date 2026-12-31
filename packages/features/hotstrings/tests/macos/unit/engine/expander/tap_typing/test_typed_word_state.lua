--- tests/unit/hotstrings/engine/expander/tap_typing/test_typed_word_state.lua

--- ==============================================================================
--- MODULE: Keymap Typed Word State
--- DESCRIPTION:
--- What the key-down tap keeps of the word being typed: Escape leaves it on
--- screen, a password-suspect field withholds it, a pause starts a new one, a
--- bare Return in a terminal submits it, and a key that types several
--- characters counts each of them when a hotstring erases.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local ESCAPE, RETURN, ENTER = 53, 36, 76

helpers.describe("keymap typed word state", function()
	helpers.it("forgets the hotstring buffer on Escape but remembers the word left on screen", function()
		local w = TapWorld.new()
		w.type("abc")
		w.press("", ESCAPE)
		helpers.assert_eq(w.buffer(), "", "Escape starts a new run")
		helpers.assert_eq(w.keymap.last_typed_word(), "abc", "the word is still on screen")
		w.restore()
	end)

	helpers.it("gives the word of a fresh run again after an unclassified field withheld one", function()
		local w = TapWorld.new()
		local Utils = w.module("hotstrings.engine.expander.utils")
		Utils.is_secure_field = function() return nil, 0 end
		Utils.window_mode_admits = function() return true end
		w.type("secret")
		helpers.assert_nil(w.keymap.last_typed_word(), "a field that may be a password gives no last word")
		w.press("", ESCAPE)
		Utils.is_secure_field = function() return false, 0 end
		w.type("abc")
		helpers.assert_eq(w.keymap.last_typed_word(), "abc")
		w.restore()
	end)

	helpers.it("starts a new word after a pause, even when the clock is within its first second", function()
		local w = TapWorld.new()
		local now = 0.5
		w.hs.timer.secondsSinceEpoch = function() return now end
		w.module("core.events.timer_scheduler").hotstring_time = function() return now end
		w.press("", ESCAPE)
		w.type("ab")
		now = now + 3600
		w.type("c")
		helpers.assert_eq(w.buffer(), "c")
		w.restore()
	end)

	for _, case in ipairs({
		{ label = "three characters", key = "abc", deletes = 1 },
		{ label = "an accented letter and a plain one", key = "éa", deletes = 2 },
		{ label = "one accented letter", key = "é", deletes = 3 },
		{ label = "two plain letters", key = "ab", deletes = 2 },
	}) do
		helpers.it("erases only what is on screen when one key types " .. case.label, function()
			local w = TapWorld.new()
			local trigger = case.key == "é" and "xyzé" or ("xy"):sub(1, case.deletes) .. case.key
			w.add(trigger, "done", { auto_expand = true })
			w.type(trigger:sub(1, #trigger - #case.key))
			w.press(case.key)
			helpers.assert_eq(w.typed(), "done")
			helpers.assert_eq(w.effects.emitted[1].deletes, case.deletes,
				"the characters of the key itself never reached the screen")
			w.restore()
		end)
	end
end)

helpers.describe("keymap Return in a terminal", function()
	local function terminal_world()
		local w = TapWorld.new()
		w.module("platform.input.text_sender").focusedAppIdentity = function()
			return "com.apple.Terminal", "Terminal"
		end
		return w
	end

	for label, keycode in pairs({ Return = RETURN, Enter = ENTER }) do
		helpers.it("empties the line a bare " .. label .. " submits", function()
			local w = terminal_world()
			helpers.assert_true(w.keymap.focused_input_is_terminal(), "the world must read a terminal")
			w.type("ls")
			w.press("\r", keycode)
			helpers.assert_eq(w.buffer(), "")
			w.restore()
		end)
	end

	for _, modifier in ipairs({ "shift", "alt" }) do
		helpers.it("keeps the text when " .. modifier .. " makes Return insert a line", function()
			local w = terminal_world()
			w.type("ls")
			local flags = { cmd = false, ctrl = false, alt = false, shift = false }
			flags[modifier] = true
			w.press("\n", RETURN, flags)
			helpers.assert_eq(w.buffer(), " ls\n")
			w.restore()
		end)
	end
end)
