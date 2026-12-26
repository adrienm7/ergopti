--- tests/unit/metrics/engine/capture_engine/test_shortcuts_pointer_modifiers.lua

--- ==============================================================================
--- MODULE: Shortcut, Pointer and Modifier Capture Tests
--- DESCRIPTION:
--- What a chord, a click, a scroll or a held modifier leaves: the shortcut
--- label and its application, the pointer counts, the press and hold credits.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local MODIFIERS = { 54, 55, 56, 57, 58, 59, 60, 61, 62, 63 }

--- The single shortcut label one chord leaves, or nil.
local function label_of(w, code, chars, flags)
	local before = #w.shortcuts
	w.key(code, chars, flags)
	return w.shortcuts[before + 1] and w.shortcuts[before + 1][1]
end

helpers.describe("capture: shortcuts", function()
	World.it("closes the run, keeps the chord out of the text and re-bases the delay", function(w)
		w.type("a")
		w.wait(100)
		w.key(1, "s", { cmd = true })
		helpers.assert_eq(w.shortcuts, { { "Cmd+S", "Editor" } })
		helpers.assert_eq(#w.rows, 1)
		helpers.assert_eq(w.tokens(), {})
		w.wait(30)
		w.type("b")
		helpers.assert_eq(w.state.buffer_events[1][2], 30)
	end)

	World.it("labels chords in one modifier order", function(w)
		helpers.assert_eq(label_of(w, 6, "z", { ctrl = true }), "Ctrl+Z")
		helpers.assert_eq(label_of(w, 6, "z", { fn = true, shift = true, alt = true, ctrl = true, cmd = true }),
			"Cmd+Ctrl+Alt+Shift+Fn+Z")
		helpers.assert_eq(label_of(w, 3, "f", { fn = true }), "Fn+F")
	end)

	World.it("treats AltGr, Option and Shift alone as typing", function(w)
		for _, flags in ipairs({ { ctrl = true, alt = true }, { alt = true }, { shift = true } }) do
			helpers.assert_eq(label_of(w, 14, "€", flags), nil)
		end
		helpers.assert_eq(w.stored(), { "€", "€", "€" })
	end)

	World.it("names special keys and keys without a printable character", function(w)
		w.hs.keycodes.map = { ["pad0"] = 82, [7] = 83 }
		helpers.assert_eq(label_of(w, 36, "\13", { cmd = true }), "Cmd+Enter")
		helpers.assert_eq(label_of(w, 51, "\8", { cmd = true }), "Cmd+Backspace")
		helpers.assert_eq(label_of(w, 48, "\9", { ctrl = true }), "Ctrl+Tab")
		helpers.assert_eq(label_of(w, 49, " ", { cmd = true }), "Cmd+Space")
		helpers.assert_eq(label_of(w, 53, "\27", { cmd = true }), "Cmd+Escape")
		helpers.assert_eq(label_of(w, 82, "\127", { cmd = true }), "Cmd+Pad0")
		helpers.assert_eq(label_of(w, 82, "", { cmd = true }), "Cmd+Pad0")
		helpers.assert_eq(label_of(w, 84, "\3", { cmd = true }), "Cmd+Keycode 84")
		helpers.assert_eq(label_of(w, 1, "é", { cmd = true }), "Cmd+é")
	end)

	World.it("makes a function key a shortcut with Cmd or Ctrl only", function(w)
		helpers.assert_eq(label_of(w, 122, nil, { cmd = true }), "Cmd+F1")
		helpers.assert_eq(label_of(w, 120, nil, { ctrl = true }), "Ctrl+F2")
		helpers.assert_eq(label_of(w, 99, nil, { alt = true }), nil)
		helpers.assert_eq(w.stored(), { "[F3]" })
	end)

	World.it("names the session application, then Unknown, when none is in front", function(w)
		w.state.active_app_name, w.state.session_app_name = "", "Earlier"
		w.key(1, "s", { cmd = true })
		w.state.active_app_name, w.state.session_app_name = nil, ""
		w.key(1, "s", { cmd = true })
		helpers.assert_eq({ w.shortcuts[1][2], w.shortcuts[2][2] }, { "Earlier", "Unknown" })
	end)

	World.it("feeds a physical copy and paste to the clipboard rows", function(w)
		w.key(8, "c", { cmd = true })
		w.key(9, "v", { cmd = true })
		helpers.assert_eq(w.clipboard, { { "clipboard_copy", "Editor" }, { "clipboard_paste", "Editor" } })
	end)
end)

helpers.describe("capture: pointer", function()
	World.it("counts left and right clicks and scrolls, closing the run", function(w)
		for _, step in ipairs({ { w.click, 1, 0 }, { w.right_click, 1, 0 }, { w.scroll, 0, 1 } }) do
			w.type("a")
			local rows = #w.rows
			local clicks, scrolls = w.state.session_mouse_clicks, w.state.session_mouse_scrolls
			w.wait(200)
			step[1]()
			helpers.assert_eq(#w.rows, rows + 1)
			helpers.assert_eq({ w.state.session_mouse_clicks - clicks, w.state.session_mouse_scrolls - scrolls },
				{ step[2], step[3] })
			w.wait(12)
			w.type("b")
			helpers.assert_eq(w.state.buffer_events[1][2], 12, "measured from the pointer input")
			w.key(1, "s", { cmd = true })
		end
	end)

	World.it("counts no middle click and closes no run for it", function(w)
		w.type("a")
		w.middle_click()
		helpers.assert_eq({ w.state.session_mouse_clicks, #w.rows }, { 0, 0 })
	end)
end)

helpers.describe("capture: modifiers", function()
	World.it("credits one press and one hold per physical modifier", function(w)
		for index, code in ipairs(MODIFIERS) do
			w.modifier(code, { shift = true })
			w.wait(75.9)
			w.modifier(code, {})
			helpers.assert_eq(w.presses[index], { code, "Editor" })
			helpers.assert_eq(w.holds[index], { code, "Editor", 75 })
		end
		helpers.assert_eq({ #w.presses, #w.holds }, { #MODIFIERS, #MODIFIERS })
		helpers.assert_eq(w.stored(), {})
	end)

	World.it("tracks two modifiers held together and ignores other key codes", function(w)
		w.modifier(55, { cmd = true })
		w.wait(10)
		w.modifier(54, { cmd = true })
		w.wait(10)
		w.modifier(55, { cmd = true })
		w.modifier(12, { cmd = true })
		helpers.assert_eq(w.presses, { { 55, "Editor" }, { 54, "Editor" } })
		helpers.assert_eq(w.holds, { { 55, "Editor", 20 } })
		helpers.assert_eq(w.state.prev_flags, { cmd = true })
	end)

	World.it("credits nothing once a physical stream owns the accounting", function(w)
		local Mode = require("metrics.engine.capture.physical_accounting_mode")
		local real = Mode.legacy_credits
		Mode.legacy_credits = function() return false end
		w.modifier(56)
		w.modifier(56)
		w.type("a")
		Mode.legacy_credits = real
		helpers.assert_eq({ #w.presses, #w.holds }, { 0, 0 })
		helpers.assert_eq(w.state.buffer_events[1][3], {}, "no key code either")
	end)
end)

helpers.describe("capture: typing burst and focus", function()
	World.it("ends the burst on a chord, an arrow or a lone modifier, not on silent keys", function(w)
		local function broken(act)
			w.wait(1000)
			w.type("a")
			w.wait(10)
			act()
			local stats = w.engine.get_live_stats()
			return (stats.last_break_time or 0) > stats.last_input_time
		end
		helpers.assert_eq(broken(function() w.key(1, "s", { cmd = true }) end), true)
		helpers.assert_eq(broken(function() w.key(123, nil) end), true)
		helpers.assert_eq(broken(function() w.modifier(55); w.wait(5); w.modifier(55) end), true)
		helpers.assert_eq(broken(function() w.key(90, "x") end), false)
		helpers.assert_eq(broken(function() w.modifier(56); w.wait(5); w.modifier(56) end), false)
		helpers.assert_eq(broken(function() w.key(51, "\8") end), false)
	end)

	World.it("logs the first key after a focus change once", function(w)
		w.state.focus_pending_at, w.state.focus_pending_app = w.now - 320.6, "Mail"
		w.type("a")
		w.type("b")
		helpers.assert_eq(w.focus, { { "Mail", 320 } })
		helpers.assert_eq({ w.state.focus_pending_at, w.state.focus_pending_app }, {})
		w.click()
		w.state.focus_pending_at = w.now
		w.type("c")
		helpers.assert_eq(w.focus[2], { "Editor", 0 })
	end)
end)

helpers.describe("capture: live WPM", function()
	World.it("counts typed characters but no correction, arrow or function key", function(w)
		for _ = 1, 4 do w.wait(100); w.type("a") end
		w.key(123, nil)
		w.key(122, nil)
		helpers.assert_eq({ #w.state.recent_typing_eff, #w.state.recent_typing_phys }, { 4, 4 })
		w.key(51, "\8")
		helpers.assert_eq({ #w.state.recent_typing_eff, #w.state.recent_typing_phys }, { 3, 4 })
		helpers.assert_eq(w.state.typing_last_active, w.now)
	end)
end)
