--- tests/unit/metrics/ui/test_widget_window.lua

--- ==============================================================================
--- MODULE: The Speed Widget's Window (Linux)
--- DESCRIPTION:
--- How the window is made, shown, hidden, named for a screen reader and
--- dragged, and what the log says when the desktop refuses.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Screen = require("tests.support.metrics.surface_world")

local FRAME = { width = 80, height = 68 }

local function asked(W, name)
	local found = {}
	for _, request in ipairs(W.asked) do
		if request[1] == name then found[#found + 1] = { request[2], request[3] } end
	end
	return found
end

local function shown(spec, body)
	Screen.with(spec or {}, function(W, surface, lines)
		assert(surface.draw(FRAME, 10, 20))
		body(W, surface, lines)
	end)
end

local function press(W, fields)
	local event = { button = 1, x = 0, y = 0, x_root = 100, y_root = 200 }
	for key, value in pairs(fields or {}) do event[key] = value end
	return W.window.on_button_press_event(W.window, event)
end

H.describe("speed widget window", function()
	H.it("is a popup above everything that never takes the keyboard (window-made)", function()
		shown(nil, function(W)
			H.assert_eq(W.options, { type = 1 })
			for name, value in pairs({ set_app_paintable = true, set_decorated = false, set_skip_taskbar_hint = true,
				set_skip_pager_hint = true, set_keep_above = true, set_accept_focus = false,
				set_focus_on_map = false }) do
				H.assert_eq(asked(W, name), { { value } }, name)
			end
			H.assert_eq(asked(W, "add_events"), { { 7 } })
			H.assert_eq(asked(W, "set_visual"), {})
		end)
		Screen.with({}, function(W, surface)
			W.visual = "rgba"
			surface.draw(FRAME, 0, 0)
			H.assert_eq(asked(W, "set_visual"), { { "rgba" } })
		end)
	end)

	H.it("is drawn once, at the rounded place and the frame's size (window-draw)", function()
		Screen.with({}, function(W, surface)
			H.assert_eq(surface.is_visible(), false)
			H.assert_nil(surface.position())
			H.assert_eq(surface.draw(FRAME, 10.5, 20.4), true)
			H.assert_eq(asked(W, "resize"), { { 80, 68 } })
			H.assert_eq({ surface.position() }, { 11, 20 })
			H.assert_eq(surface.is_visible(), true)
			H.assert_eq(surface.draw({ width = 1, height = 2, edit = { width = 100, height = 90 } }, 1.4, 2.6), true)
			H.assert_eq(asked(W, "resize")[2], { 100, 90 })
			H.assert_eq({ surface.position() }, { 1, 3 })
			H.assert_eq(#W.windows, 1)
			H.assert_eq(#asked(W, "show_all"), 1)
			H.assert_eq(#asked(W, "queue_draw"), 2)
		end)
	end)

	H.it("says when the desktop refuses a step of the drawing (window-draw-refused)", function()
		for _, name in ipairs({ "resize", "move", "show_all", "queue_draw" }) do
			Screen.with({}, function(W, surface, lines)
				W.answers[name] = function() return false end
				H.assert_eq(surface.draw(FRAME, 0, 0), false, name)
				H.assert_contains(World.said(lines, "error"), "did not acknowledge its visible state")
			end)
		end
		Screen.with({}, function(W, surface)
			W.refuse_after("show_all", function(window) window.visible = true end)
			H.assert_eq(surface.draw(FRAME, 0, 0), false, "a refused show is not acknowledged")
		end)
		Screen.with({}, function(W, surface)
			W.answers.show_all = function() return nil end
			H.assert_eq(surface.draw(FRAME, 0, 0), false, "asked but not visible")
		end)
	end)

	H.it("hides, says when it will not, and forgets a drag (window-hide)", function()
		shown(nil, function(W, surface, lines)
			press(W)
			H.assert_eq(surface.is_dragging(), true)
			H.assert_eq(surface.hide(), true)
			H.assert_eq(surface.is_visible(), false)
			H.assert_eq(surface.is_dragging(), false)
			surface.draw(FRAME, 0, 0)
			press(W)
			W.answers.hide = function(window) window.visible = false; return false end
			H.assert_eq(surface.hide(), false)
			H.assert_eq(surface.is_dragging(), true)
			H.assert_contains(World.said(lines, "error"), "did not acknowledge its hidden state")
			W.window.get_visible = function() error("gone") end
			H.assert_eq(surface.is_visible(), false)
			W.window.get_visible = function() return "yes" end
			H.assert_eq(surface.is_visible(), false)
		end)
		Screen.with({}, function(_, surface)
			H.assert_eq(surface.hide(), true)
		end)
	end)
end)

H.describe("speed widget window, continued", function()
	H.it("paints the frame it was last given, and logs a failed painting (window-paint)", function()
		shown(nil, function(W, surface, lines)
			local painted = {}
			surface.paint = function(cr, frame) painted[#painted + 1] = { cr, frame } end
			H.assert_eq(W.window.on_draw(W.window, "cr"), true)
			H.assert_eq(painted, { { "cr", FRAME } })
			H.assert_eq(World.said(lines, "error"), "")
			surface.paint = function() error("no cairo") end
			H.assert_eq(W.window.on_draw(W.window, "cr"), true)
			H.assert_contains(World.said(lines, "error"), "Painting the widget failed: ")
			H.assert_contains(World.said(lines, "error"), "no cairo")
			surface.destroy()
			surface.paint = function() error("nothing to paint") end
			local before = #lines
			H.assert_eq(W.window.on_draw(W.window, "cr"), true)
			H.assert_eq(#lines, before)
		end)
	end)

	H.it("a destroyed window is made again (window-destroy)", function()
		shown(nil, function(W, surface)
			press(W)
			surface.destroy()
			H.assert_eq(#asked(W, "destroy"), 1)
			H.assert_eq(surface.is_dragging(), false)
			H.assert_eq(surface.is_visible(), false)
			surface.draw(FRAME, 0, 0)
			H.assert_eq(#W.windows, 2)
			W.answers.destroy = function() error("gone") end
			surface.destroy()
			surface.destroy()
			H.assert_nil(surface.position())
		end)
	end)

	H.it("draws nothing without a toolkit (window-none)", function()
		Screen.with({}, function(W, surface, lines)
			surface._set_binding_for_test(false)
			H.assert_eq(surface.draw(FRAME, 0, 0), false)
			H.assert_eq(World.said(lines, "error"), "", "a machine without a toolkit is no fault")
			H.assert_eq(surface.is_available(), false)
			H.assert_eq(surface.draw(FRAME, 0, 0), false)
			H.assert_eq(surface.pump(), 0)
			H.assert_eq(#W.windows, 0)
		end)
	end)
end)

H.describe("speed widget drag", function()
	H.it("follows the pointer and reports where it was dropped (drag-move)", function()
		shown(nil, function(W, surface)
			local dropped
			surface.on_moved(function(x, y) dropped = { x, y } end)
			H.assert_eq(W.window.on_motion_notify_event(W.window, {}), false)
			H.assert_eq(press(W, { button = 2 }), false)
			H.assert_eq(surface.is_dragging(), false)
			H.assert_eq(press(W), true)
			H.assert_eq(W.window.on_motion_notify_event(W.window, { x_root = 130.2, y_root = 190.6 }), true)
			H.assert_eq({ surface.position() }, { 40, 11 })
			H.assert_eq(surface.draw(FRAME, 500, 500), true)
			H.assert_eq({ surface.position() }, { 40, 11 }, "held where the user keeps it")
			H.assert_eq(W.window.on_button_release_event(W.window, { button = 3 }), false)
			H.assert_nil(dropped)
			H.assert_eq(W.window.on_button_release_event(W.window, { button = 1 }), true)
			H.assert_eq(dropped, { 40, 11 })
			H.assert_eq(surface.is_dragging(), false)
			H.assert_eq(W.window.on_button_release_event(W.window, { button = 1 }), false)
		end)
	end)

	H.it("a drop nobody listens to, or a listener that fails, is harmless (drag-listener)", function()
		shown(nil, function(W, surface, lines)
			press(W)
			H.assert_eq(W.window.on_button_release_event(W.window, { button = 1 }), true)
			surface.on_moved(function() error("disk") end)
			press(W)
			H.assert_eq(W.window.on_button_release_event(W.window, { button = 1 }), true)
			H.assert_contains(World.said(lines, "error"), "moved-widget handler failed: ")
		end)
	end)

	H.it("an edited widget asks what the press does (drag-edit)", function()
		Screen.with({}, function(W, surface, lines)
			local pressed, sizes, answer = {}, {}, "resize"
			surface.on_edit_press(function(x, y) pressed[#pressed + 1] = { x, y }; return answer end)
			surface.on_resize(function(dx, dy, done) sizes[#sizes + 1] = { dx, dy, done } end)
			local moved = 0
			surface.on_moved(function() moved = moved + 1 end)
			surface.draw({ width = 1, height = 1, edit = { width = 90, height = 90 } }, 10, 20)
			H.assert_eq(press(W, { x = 3, y = 4 }), true)
			H.assert_eq(pressed, { { 3, 4 } })
			H.assert_eq(W.window.on_motion_notify_event(W.window, { x_root = 110, y_root = 230 }), true)
			H.assert_eq({ surface.position() }, { 10, 20 }, "a resize does not move the window")
			H.assert_eq(surface.draw({ width = 1, height = 1, edit = { width = 90, height = 90 } }, 30, 40), true)
			H.assert_eq({ surface.position() }, { 30, 40 }, "the resized window follows its place")
			H.assert_eq(W.window.on_button_release_event(W.window, { button = 1, x_root = 140, y_root = 260 }), true)
			H.assert_eq(sizes, { { 10, 30, false }, { 40, 60, true } })
			H.assert_eq(moved, 0)
			answer = "done"
			H.assert_eq(press(W), true)
			H.assert_eq(surface.is_dragging(), false)
			answer = "move"
			press(W)
			W.window.on_button_release_event(W.window, { button = 1 })
			H.assert_eq(moved, 1)
			surface.on_edit_press(function() error("canon") end)
			H.assert_eq(press(W), true)
			H.assert_eq(surface.is_dragging(), true)
			H.assert_contains(World.said(lines, "error"), "pointer handler failed: ")
			surface.on_edit_press(nil)
			H.assert_eq(press(W), true)
		end)
	end)

	H.it("an unedited widget never asks (drag-unedited)", function()
		shown(nil, function(W, surface)
			surface.on_edit_press(function() error("not asked") end)
			H.assert_eq(press(W), true)
			H.assert_eq(surface.is_dragging(), true)
		end)
	end)
end)

H.describe("speed widget and the screen reader", function()
	H.it("names the window by the speed, once per new speed (reader-name)", function()
		Screen.with({}, function(W, surface)
			surface.draw({ width = 1, height = 1, label = "1 MPM" }, 0, 0)
			H.assert_eq(W.named, {}, "no reader, no name")
			W.reader = true
			for _, label in ipairs({ "1 MPM", "1 MPM", "2 MPM" }) do
				surface.draw({ width = 1, height = 1, label = label }, 0, 0)
			end
			surface.draw({ width = 1, height = 1 }, 0, 0)
			H.assert_eq(W.named, { { "atk", nil, "1 MPM" }, { "atk", nil, "2 MPM" } })
			W.reader = false
			surface.draw({ width = 1, height = 1, label = "2 MPM" }, 0, 0)
			W.reader = true
			surface.draw({ width = 1, height = 1, label = "2 MPM" }, 0, 0)
			H.assert_eq(#W.named, 3, "named again when the reader returns")
			surface.destroy()
			surface.draw({ width = 1, height = 1, label = "2 MPM" }, 0, 0)
			H.assert_eq(#W.named, 4, "a new window has no name yet")
			W.refuse_name = true
			surface.draw({ width = 1, height = 1, label = "3 MPM" }, 0, 0)
			W.refuse_name = false
			surface.draw({ width = 1, height = 1, label = "3 MPM" }, 0, 0)
			H.assert_eq(#W.named, 6, "a refused name is tried again")
		end)
	end)

	H.it("reads the label, else the number and unit (reader-text)", function()
		Screen.with({}, function(_, surface)
			H.assert_eq(surface.readout({ label = "7 MPM", number = "1", unit = "x" }), "7 MPM")
			H.assert_eq(surface.readout({ label = "", number = "7", unit = "MPM" }), "7 MPM")
			H.assert_eq(surface.readout({ label = 3, number = "7", unit = "MPM" }), "7 MPM")
			H.assert_nil(surface.readout({ number = "7" }))
			H.assert_nil(surface.readout({ unit = "MPM" }))
		end)
	end)
end)

H.describe("speed widget drag without listeners", function()
	H.it("a drop or a resize nobody listens to is silent (drag-silent)", function()
		Screen.with({}, function(W, surface, lines)
			local dropped = 0
			surface.draw(FRAME, 0, 0)
			press(W)
			W.window.on_button_release_event(W.window, { button = 1 })
			surface.draw({ width = 1, height = 1, edit = { width = 9, height = 9 } }, 0, 0)
			press(W)
			surface.on_edit_press(function() return "resize" end)
			press(W)
			W.window.on_motion_notify_event(W.window, { x_root = 1, y_root = 1 })
			W.window.on_button_release_event(W.window, { button = 1, x_root = 1, y_root = 1 })
			surface.on_moved(function() dropped = dropped + 1 end)
			surface.on_edit_press(function() return "move" end)
			press(W)
			W.window.on_button_release_event(W.window, { button = 1 })
			H.assert_eq(dropped, 1)
			H.assert_eq(World.said(lines, "error"), "")
		end)
	end)

	H.it("an unedited widget does not consult the edit at all (drag-unasked)", function()
		Screen.with({}, function(W, surface)
			local asked_edit = 0
			surface.on_edit_press(function() asked_edit = asked_edit + 1; return "done" end)
			surface.draw(FRAME, 0, 0)
			H.assert_eq(press(W), true)
			H.assert_eq(asked_edit, 0)
			H.assert_eq(surface.is_dragging(), true)
		end)
	end)
end)
