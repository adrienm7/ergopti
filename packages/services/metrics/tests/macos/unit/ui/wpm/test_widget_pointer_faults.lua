--- tests/unit/metrics/ui/wpm/test_widget_pointer_faults.lua

--- ==============================================================================
--- MODULE: WPM Widget, A Pointer That Cannot Be Trusted
--- DESCRIPTION:
--- The place and the size of the widget are saved from what macOS says of the
--- pointer and of the window. A wrong answer must leave the place the user
--- chose as it was, and never write a place that no screen can show.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")
local Probe = require("tests.support.metrics.ui.window_probe")

local pointer_at, box = Probe.pointer_at, Probe.box

local X, Y, SCALE = "wpm_widget.pos_x", "wpm_widget.pos_y", "wpm_widget.scale"
local SAVED = { [X] = "400", [Y] = "300" }

--- Presses in the resize grip of the window on screen.
local function press_grip(canvas)
	local grip = canvas.elements[6].coordinates[2]
	canvas.mouse_callback(canvas, "mouseDown", "_canvas_", grip.x - 1, grip.y - 1)
end

helpers.describe("WPM widget: a drag", function()
	helpers.it("is not started by the events of another window", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas, pointer = state.canvases[1], pointer_at(500, 500)
			local other = { frame = function() return { x = 1, y = 1, w = 1, h = 1 } end }
			canvas.mouse_callback(other, "mouseDown", "_canvas_", 5, 5)
			pointer.x = 600
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 5, 5)
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 5, 5)
			helpers.assert_eq(box(canvas), { x = 400, y = 300, w = 80, h = 68 })
			helpers.assert_eq(state.stored, {})
		end, SAVED)
	end)

	for _, broken in ipairs({ { name = "nothing" }, { "text", name = "a text" },
		{ { x = "left", y = 1 }, name = "no number" }, { { x = 1 }, name = "half a place" } }) do
		helpers.it("saves nothing when its last place is " .. broken.name, function()
			with_widget(function(widget, state)
				helpers.assert_true(widget.start(false))
				local canvas = state.canvases[1]
				pointer_at(500, 500)
				canvas.mouse_callback(canvas, "mouseDown", "_canvas_", 5, 5)
				canvas.frame = function() return broken[1] end
				canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 5, 5)
				helpers.assert_eq(state.stored, {})
			end, SAVED)
		end)
	end

	helpers.it("moves the window wherever it is taken while placing it", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas, pointer = state.canvases[1], pointer_at(500, 500)
			local before = box(canvas)
			-- macOS may tell of a press without its place.
			canvas.mouse_callback(canvas, "mouseDown", "_canvas_")
			pointer.x, pointer.y = 520, 540
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_")
			helpers.assert_eq(box(canvas), { x = before.x + 20, y = before.y + 40, w = before.w, h = before.h })
			helpers.assert_eq(widget.is_editing(), true)
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_")
			helpers.assert_eq(state.stored, { [X] = 420, [Y] = 340 })
		end, SAVED)
	end)
end)

helpers.describe("WPM widget: a resize", function()
	helpers.it("keeps the corner the user left when the widget grows past the screen", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas, pointer = state.canvases[1], pointer_at(500, 500)
			press_grip(canvas)
			pointer.x, pointer.y = 580, 568
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
			helpers.assert_eq(state.stored, { [X] = 1500, [Y] = 900, [SCALE] = 2 })
			local frame = canvas.current_frame
			helpers.assert_true(frame.x + frame.w <= 1600 and frame.y + frame.h <= 1000, "it is still drawn on the screen")
		end, { [X] = "1500", [Y] = "900" })
	end)

	helpers.it("changes nothing while the pointer has no readable place", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas, pointer = state.canvases[1], pointer_at(500, 500)
			local before = box(canvas)
			press_grip(canvas)
			pointer.x = 0 / 0
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
			helpers.assert_eq(box(canvas), before)
		end, SAVED)
	end)

	helpers.it("starts from the size the widget had when it was taken", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas, pointer = state.canvases[1], pointer_at(500, 500)
			press_grip(canvas)
			for _, step in ipairs({ 40, 80 }) do
				pointer.x, pointer.y = 500 + step, 500 + step * 68 / 80
				canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
			end
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
			helpers.assert_eq(state.stored[SCALE], 2.5, "one and a half, plus one for a pill further")
			helpers.assert_eq(canvas.current_frame.w, 200)
		end, { [X] = "400", [Y] = "300", [SCALE] = "1.5" })
	end)
end)
