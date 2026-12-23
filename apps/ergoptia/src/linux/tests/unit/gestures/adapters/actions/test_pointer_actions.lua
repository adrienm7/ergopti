--- tests/unit/gestures/adapters/actions/test_pointer_actions.lua

--- ==============================================================================
--- MODULE: Clicks and Wheel Turns on X11 (Linux)
--- DESCRIPTION:
--- Drives the click and scroll actions through the real executor with a
--- recorded shell, and the modifier release through the real reader, writer
--- and hook on controlled byte ports.
---
--- ROOT CAUSES ENCODED:
--- 1. No action could turn the wheel or click once: the catalogue only held
---    a button down.
--- 2. A scroll sent while the Ctrl of its own shortcut is held zooms the page
---    instead of scrolling it.
--- 3. A click the driver sends moves the caret without a mouse report, so the
---    hotstring buffer kept the text typed at the old place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.modifier_broker_fixture")
local Shell = require("core.process.adapters.shell_runner")
local Display = require("core.ui.engine.display_server")
local EvdevCodes = require("platform.input.evdev_codes")

local KEY_LEFTCTRL = 29

--- Runs actions through the real executor with a recorded shell.
--- @param session string Display server kind.
--- @param actions table Action ids.
--- @param answer any What every command returns.
--- @return table commands, table clicks
local function run(session, actions, answer)
	local commands, clicks = {}, {}
	Display._set_for_test(session, "")
	Shell._set_runner(function(cmd)
		commands[#commands + 1] = cmd
		return answer
	end)
	local ok, err = pcall(function()
		local Gestures = helpers.load_module("gestures.engine.manager")
		Gestures.set_click_observer(function(code) clicks[#clicks + 1] = code end)
		for _, action in ipairs(actions) do Gestures.execute_action(action, "test__slot") end
	end)
	Shell._reset_runner()
	Display._set_for_test(nil, nil)
	if not ok then error(err, 0) end
	return commands, clicks
end

helpers.describe("linux pointer actions on X11 (pointer-actions)", function()
	helpers.it("each action presses its own X11 button, the wheel three times (pointer-actions)", function()
		local ids = { "left_click", "middle_click", "right_click", "double_click",
			"scroll_up", "scroll_down", "scroll_left", "scroll_right" }
		local commands = run(Display.X11, ids, true)
		local seen = {}
		for _, cmd in ipairs(commands) do
			local count, button = cmd:match("xdotool click %-%-repeat (%d+) %-%-delay 1 (%d+) ")
			if count then seen[#seen + 1] = count .. "x" .. button end
		end
		helpers.assert_eq(table.concat(seen, " "), "1x1 1x2 1x3 2x1 3x4 3x5 3x6 3x7")
	end)

	helpers.it("a click is told to the daemon as its button, a scroll is not (pointer-actions)", function()
		local _, clicks = run(Display.X11, { "double_click", "right_click", "scroll_up" }, true)
		helpers.assert_eq(clicks, { EvdevCodes.BTN_LEFT, EvdevCodes.BTN_RIGHT })
	end)

	helpers.it("a click that failed is not told, and Wayland runs nothing (pointer-actions)", function()
		local _, clicks = run(Display.X11, { "left_click" }, false)
		helpers.assert_eq(clicks, {})
		local commands, wayland_clicks = run(Display.WAYLAND, { "left_click", "scroll_up" }, true)
		helpers.assert_eq(#commands, 0)
		helpers.assert_eq(wayland_clicks, {})
	end)

	helpers.it("a click is refused while a hold keeps a button down (pointer-actions)", function()
		local Pointer = helpers.load_module("gestures.adapters.pointer_actions")
		local function unmodified(_, body) return body() end
		local ran = 0
		Display._set_for_test(Display.X11, "")
		Shell._set_runner(function() ran = ran + 1 return true end)
		local deps = { holding = function() return true end, without_modifiers = unmodified,
			timings = require("core.timing.engine.timings"), shell = Shell }
		local clicked, scrolled = Pointer.run("left_click", deps), Pointer.run("scroll_up", deps)
		Shell._reset_runner()
		Display._set_for_test(nil, nil)
		helpers.assert_eq(clicked, false)
		helpers.assert_eq(scrolled, true, "a wheel turn releases no button")
		helpers.assert_eq(ran, 1)
	end)
end)

--- The runner the gesture executor builds, over the session's own device.
local function neutral_runner()
	return helpers.load_module("gestures.engine.neutral_modifiers").new({
		writer = require("platform.input.uinput_writer"), broker = require("platform.input.modifier_broker"),
		modifier_codes = require("gestures.engine.combo_emitter").modifier_codes,
		emergency_stop = require("platform.input.keyboard_hook").emergency_stop })
end

helpers.describe("linux pointer actions: no borrowed modifier (pointer-actions)", function()
	helpers.it("the held Ctrl is up while the body runs, then down again (pointer-actions)", function()
		Fixture.with_session(nil, function(s)
			helpers.load_module("gestures.engine.combo_emitter")
			local without_modifiers = neutral_runner()
			s.queue("a", KEY_LEFTCTRL, 1, 1); s.pump()
			local written
			helpers.assert_eq(without_modifiers("test", function()
				written = #s.rows
				return true
			end), true)
			helpers.assert_eq(written, 2, "Ctrl is released before the body, or a scroll would zoom")
			helpers.assert_eq(s.rows, { { KEY_LEFTCTRL, 1 }, { KEY_LEFTCTRL, 0 }, { KEY_LEFTCTRL, 1 } })
			helpers.assert_eq(s.view().down, { KEY_LEFTCTRL }, "the hand still holds it")
			s.queue("a", KEY_LEFTCTRL, 0, 2); s.pump()
			helpers.assert_eq(s.view().down, {}, "and its release is not lost")
		end)
	end)

	helpers.it("a body that raises still gives the modifier back (pointer-actions)", function()
		Fixture.with_session(nil, function(s)
			helpers.load_module("gestures.engine.combo_emitter")
			local without_modifiers = neutral_runner()
			s.queue("a", KEY_LEFTCTRL, 1, 1); s.pump()
			helpers.assert_eq(without_modifiers("test", function() error("tool failure") end), false)
			helpers.assert_eq(s.view().down, { KEY_LEFTCTRL })
		end)
	end)
end)
