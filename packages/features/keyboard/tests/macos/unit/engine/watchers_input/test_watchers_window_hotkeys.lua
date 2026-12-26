--- tests/unit/keyboard/engine/watchers_input/test_watchers_window_hotkeys.lua

--- ==============================================================================
--- MODULE: F17 Window Hotkeys
--- DESCRIPTION:
--- F17 goes round the windows of the application in front, Shift+F17 to the
--- previous window anywhere, Ctrl+F17 to the previous one on the screen under
--- the cursor. Panels and minimized windows are passed over, and a window that
--- refuses the focus is named.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.engine.watchers_input.desk_world")

local CYCLE, PREVIOUS, ON_SCREEN = "f17", "shift+f17", "ctrl+f17"





-- ======================================
-- ======================================
-- ======= 1/ The Bindings ==============
-- ======================================
-- ======================================

local HOTKEYS = {
	{ start = "start_cycle_windows_hotkey", chord = CYCLE, label = "cycle-windows" },
	{ start = "start_alt_tab_windows_hotkey", chord = PREVIOUS, label = "Alt+Tab windows" },
	{ start = "start_alt_tab_monitor_hotkey", chord = ON_SCREEN, label = "per-screen window" },
	{ start = "start_alt_tab_apps_hotkey", chord = "alt+f17", label = "Alt+Tab apps" },
}

helpers.describe("F17 hotkeys: each binding", function()
	helpers.it("takes its chord, before the Accessibility grant too, and says so", function()
		for _, hotkey in ipairs(HOTKEYS) do
			Desk.run(function(w)
				helpers.assert_eq(w.watchers[hotkey.start](), "handle of " .. hotkey.chord)
				w.expect({ "trace: Registering " .. hotkey.label .. " hotkey (" .. hotkey.chord .. ")…",
					"done: " .. hotkey.label .. " hotkey registered." })
				helpers.assert_eq(w.bindings[hotkey.chord].options, { without_accessibility = true })
			end)
		end
	end)

	helpers.it("a chord the system refuses is an error and no handle", function()
		for _, hotkey in ipairs(HOTKEYS) do
			Desk.run(function(w)
				w.refuse_binding = true
				helpers.assert_nil(w.watchers[hotkey.start]())
				w.expect({ "trace: Registering " .. hotkey.label .. " hotkey (" .. hotkey.chord .. ")…",
					"error: " .. hotkey.chord .. " could not be bound — the " .. hotkey.label
						.. " action is unreachable from a key." })
			end)
		end
	end)

	helpers.it("a press that fails is a warning, never an error of the hotkey", function()
		Desk.run(function(w)
			w.watchers.start_cycle_windows_hotkey()
			w.take()
			w.front = { allWindows = function() error("the application quit", 0) end }
			helpers.assert_eq(w.press(CYCLE), false)
			w.expect({ "warn: f17 callback failed: the application quit" })
		end)
	end)
end)





-- ========================================================
-- ========================================================
-- ======= 2/ The Windows of One Application ==============
-- ========================================================
-- ========================================================

helpers.describe("F17: the windows of the application in front", function()
	--- Presses F17 in an application holding `windows`.
	local function cycle(windows_of, focused)
		local answer, ids, lines
		Desk.run(function(w)
			w.watchers.start_cycle_windows_hotkey()
			w.take()
			local windows = windows_of(w)
			w.front = { allWindows = function() return windows end }
			w.focused = windows and windows[focused]
			answer = w.press(CYCLE)
			ids, lines = w.focused_ids, w.take()
		end)
		return answer, ids, lines
	end

	helpers.it("goes to the next one, and from the last to the first", function()
		local function three(w) return { Desk.window(w, 1), Desk.window(w, 2), Desk.window(w, 3) } end
		for from, to in pairs({ [1] = 2, [2] = 3, [3] = 1, [9] = 1 }) do
			local answer, ids, lines = cycle(three, from)
			helpers.assert_eq({ answer, ids, lines }, { true, { to }, {} }, "from window " .. from)
		end
	end)

	helpers.it("passes over the panels and the minimized windows", function()
		local answer, ids = cycle(function(w)
			return { Desk.window(w, 1), Desk.window(w, 2, { panel = true }),
				Desk.window(w, 3, { minimized = true }), Desk.window(w, 4) }
		end, 1)
		helpers.assert_eq({ answer, ids }, { true, { 4 } })
	end)

	helpers.it("one window, none, or no application: nothing moves", function()
		for _, windows_of in ipairs({
			function(w) return { Desk.window(w, 1) } end,
			function(w) return { Desk.window(w, 1), Desk.window(w, 2, { panel = true }) } end,
			function() return nil end,
		}) do
			local answer, ids, lines = cycle(windows_of, 1)
			helpers.assert_eq({ #ids, lines }, { 0, {} })
			helpers.assert_nil(answer)
		end
		Desk.run(function(w)
			w.watchers.start_cycle_windows_hotkey()
			w.take()
			helpers.assert_nil(w.press(CYCLE))
			w.expect({})
		end)
	end)

	helpers.it("a window that refuses the focus is a warning with its answer", function()
		for said, traits in pairs({ ["nil"] = { mute = true }, ["false"] = { answer = false },
			["the window is gone"] = { raises = "the window is gone" } }) do
			local answer, ids, lines = cycle(function(w)
				return { Desk.window(w, 1), Desk.window(w, 2, traits) }
			end, 1)
			helpers.assert_eq({ answer, ids, lines }, { false, { 2 }, { "warn: Window cycle focus was refused: " .. said .. "." } })
		end
	end)
end)





-- =============================================
-- =============================================
-- ======= 3/ The Previous Window ==============
-- =============================================
-- =============================================

helpers.describe("Shift+F17 and Ctrl+F17: the previous window", function()
	--- Presses one chord over windows listed from the front to the back.
	local function press(chord, windows_of, options)
		options = options or {}
		local answer, ids, lines
		Desk.run(function(w)
			w.watchers.start_alt_tab_windows_hotkey()
			w.watchers.start_alt_tab_monitor_hotkey()
			w.take()
			w.ordered = windows_of(w)
			w.focused = type(w.ordered) == "table" and w.ordered[options.focused or 1] or nil
			w.cursor_screen = options.cursor
			answer = w.press(chord)
			ids, lines = w.focused_ids, w.take()
		end)
		return { answer, ids, lines }
	end

	helpers.it("is the first one behind the focused window that can take the focus", function()
		helpers.assert_eq(press(PREVIOUS, function(w)
			return { Desk.window(w, 1), Desk.window(w, 2, { panel = true }), Desk.window(w, 3, { minimized = true }),
				Desk.window(w, nil), Desk.window(w, 5), Desk.window(w, 6) }
		end), { true, { 5 }, {} })
	end)

	helpers.it("is the front one when nothing has the focus", function()
		local function two(w) return { Desk.window(w, 1), Desk.window(w, 2) } end
		helpers.assert_eq(press(PREVIOUS, two, { focused = 9 }), { true, { 1 }, {} })
		helpers.assert_eq(press(PREVIOUS, two, { focused = 2 }), { true, { 1 }, {} })
		helpers.assert_eq(press(PREVIOUS, two), { true, { 2 }, {} })
	end)

	helpers.it("without a second window nothing moves", function()
		for _, windows_of in ipairs({
			function(w) return { Desk.window(w, 1) } end,
			function() return {} end,
			function() return nil end,
			function() return "windows" end,
		}) do
			helpers.assert_eq(press(PREVIOUS, windows_of, { focused = 9 }), { false, {}, {} })
		end
	end)

	helpers.it("a window that refuses the focus is named, and the next one is tried", function()
		helpers.assert_eq(press(PREVIOUS, function(w)
			return { Desk.window(w, 1), Desk.window(w, 2, { mute = true }), Desk.window(w, 3, { answer = false }),
				Desk.window(w, 4, { raises = "gone" }), Desk.window(w, 5) }
		end), { true, { 2, 3, 4, 5 }, {
			"warn: Previous-window focus was refused for window 2: nil.",
			"warn: Previous-window focus was refused for window 3: false.",
			"warn: Previous-window focus was refused for window 4: gone.",
		} })
		helpers.assert_eq(press(PREVIOUS, function(w)
			return { Desk.window(w, 1), Desk.window(w, 2, { answer = false }) }
		end)[1], false, "nobody took the focus")
	end)

	helpers.it("Ctrl+F17 stays on the screen under the cursor", function()
		local function screens(w)
			return { Desk.window(w, 1, { screen = 7 }), Desk.window(w, 2, { screen = 8 }), Desk.window(w, 3),
				Desk.window(w, 4, { screen = 7 }) }
		end
		helpers.assert_eq(press(ON_SCREEN, screens, { cursor = 7 }), { true, { 4 }, {} })
		helpers.assert_eq(press(ON_SCREEN, screens, { cursor = 8 }), { true, { 2 }, {} })
		helpers.assert_eq(press(ON_SCREEN, screens, { cursor = 9 }), { false, {}, {} })
		helpers.assert_eq(press(ON_SCREEN, screens), { false, {},
			{ "debug: Per-screen window cycle: the cursor is on no screen — nothing to cycle." } })
	end)
end)
