--- tests/unit/metrics/ui/wpm/test_widget_drawing.lua

--- ==============================================================================
--- MODULE: WPM Widget, What The User Sees
--- DESCRIPTION:
--- Reads the elements the floating widget draws: the number, the unit, the
--- colours, the graph, the edit chrome and the place of each on the screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

--- The pointer at a settable place, for drags.
local function pointer_at(x, y)
	local pointer = { x = x, y = y }
	hs.mouse = hs.mouse or {}
	hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
	return pointer
end

--- The place and size a canvas has.
local function box(canvas)
	local f = canvas.current_frame
	return { x = f.x, y = f.y, w = f.w, h = f.h }
end

local function shared_stub()
	return package.loaded["metrics.ui.wpm.shared"]
end

--- Makes the engine report one held coloured source.
local function hold_source(state)
	package.loaded["metrics.engine"].get_live_stats = function()
		return { wpm = state.wpm, last_input_time = state.last_input,
			source_holds = { { variant = "autocorrection", time = state.now } } }
	end
	shared_stub().resolve_group_hex = function() return "#ff0000" end
end

helpers.describe("WPM widget drawing: the compact pill", function()
	helpers.it("draws the number over a darker unit strip in the bottom-right corner", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			local canvas = state.canvases[1]
			helpers.assert_eq(box(canvas), { x = 1515, y = 927, w = 80, h = 68 })
			local radii = { xRadius = 10, yRadius = 10 }
			local whole = { x = 0, y = 0, w = 80, h = 68 }
			local strip = { x = 0, y = 48, w = 80, h = 20 }
			helpers.assert_eq(canvas.elements, {
				{ type = "rectangle", action = "fill", frame = whole,
					fillColor = { hex = "#0055cc", alpha = 220 / 255 }, roundedRectRadii = radii },
				{ type = "rectangle", action = "fill", frame = strip,
					fillColor = { hex = "#002252", alpha = 220 / 255 } },
				{ type = "text", text = "42", textColor = { hex = "#ffffff", alpha = 1 }, textSize = 20,
					textAlignment = "center", frame = { x = 0, y = 0, w = 80, h = 44 } },
				{ type = "text", text = "WPM", textColor = { hex = "#ffffff", alpha = 0.9 }, textSize = 8,
					textAlignment = "center", frame = strip },
			})
			helpers.assert_eq(canvas.shows, 1)
		end)
	end)

	helpers.it("takes the source colour unless the colours are switched off", function()
		with_widget(function(widget, state)
			hold_source(state)
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			helpers.assert_eq(canvas.elements[1].fillColor.hex, "#ff0000")
			helpers.assert_eq(widget.configuration_snapshot().colors, true)
			widget.set_use_source_colors(false)
			state.timers[1].run()
			helpers.assert_eq(canvas.elements[1].fillColor.hex, "#0055cc")
			helpers.assert_eq(widget.configuration_snapshot().colors, false)
			widget.set_use_source_colors(nil)
			state.timers[1].run()
			helpers.assert_eq(canvas.elements[1].fillColor.hex, "#ff0000", "only false switches colours off")
		end)
	end)

	helpers.it("asks for the source over the shared hold, and refreshes at the shared rate", function()
		with_widget(function(widget, state)
			local seen
			shared_stub().get_active_source = function(_, hold, now) seen = { hold, now }; return "none" end
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local every, interval = scheduler.every, nil
			scheduler.every = function(seconds, run) interval = seconds; return every(seconds, run) end
			state.now = 7
			state.last_input = 7
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(seen, { 1, 7 })
			helpers.assert_eq(interval, 0.2)
		end)
	end)

	helpers.it("shows zero when the engine reports no speed", function()
		with_widget(function(widget, state)
			state.wpm = nil
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(state.canvases[1].elements[3].text, "0")
		end)
	end)
end)

helpers.describe("WPM widget drawing: the graph", function()
	helpers.it("draws the panel, the curve over its fill and the speed", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(true), true)
			state.wpm = 60
			state.timers[1].run()
			local canvas = state.canvases[1]
			helpers.assert_eq(box(canvas), { x = 1379, y = 923, w = 216, h = 72 })
			local radii = { xRadius = 10, yRadius = 10 }
			local whole = { x = 0, y = 0, w = 216, h = 72 }
			local y1, y2 = 67 - 42 / 120 * 44, 67 - 60 / 120 * 44
			helpers.assert_eq(canvas.elements, {
				{ type = "rectangle", action = "fill", frame = whole,
					fillColor = { hex = "#000000", alpha = 0.8 }, roundedRectRadii = radii },
				{ type = "rectangle", action = "stroke", frame = whole,
					strokeColor = { hex = "#ffffff", alpha = 0.4 }, strokeWidth = 1, roundedRectRadii = radii },
				{ type = "segments", action = "fill", fillColor = { hex = "#0055cc", alpha = 0.2 },
					coordinates = { { x = 5, y = 67 }, { x = 5, y = y1 }, { x = 211, y = y2 }, { x = 211, y = 67 } } },
				{ type = "segments", action = "stroke", strokeColor = { hex = "#0055cc", alpha = 0.8 },
					strokeWidth = 2, coordinates = { { x = 5, y = y1 }, { x = 211, y = y2 } } },
				{ type = "text", text = "60 WPM", textColor = { hex = "#ffffff", alpha = 1 }, textSize = 14,
					textAlignment = "center", frame = { x = 0, y = 5, w = 216, h = 20 } },
			})
		end)
	end)

	helpers.it("scales the text box with the saved size and keeps the pill's bottom-right", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(true))
			local canvas = state.canvases[1]
			helpers.assert_eq(box(canvas), { x = 400 + 160 - 432, y = 300 + 136 - 144, w = 432, h = 144 })
			helpers.assert_eq(canvas.elements[#canvas.elements].frame.h, 28 + 12)
		end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300", ["wpm_widget.scale"] = "2" })
	end)

	helpers.it("a saved size without a saved place grows from the corner", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(box(state.canvases[1]), { x = 1475, y = 893, w = 120, h = 102 })
		end, { ["wpm_widget.scale"] = "1.5" })
	end)
end)

helpers.describe("WPM widget drawing: the edit chrome", function()
	helpers.it("adds the outline, the grip and the done bar round a small pill", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			helpers.assert_eq(widget.set_editing(true), true)
			-- A 40 x 34 pill under the 72 x 22 bar, its right edge on the pill's.
			helpers.assert_eq(box(canvas), { x = 368, y = 278, w = 72, h = 56 })
			local e = canvas.elements
			helpers.assert_eq(#e, 9)
			helpers.assert_eq(e[1].frame, { x = 32, y = 22, w = 40, h = 34 })
			helpers.assert_eq(e[2].frame, { x = 32, y = 22 + 24, w = 40, h = 10 })
			helpers.assert_eq(e[3].frame, { x = 32, y = 22, w = 40, h = 22 })
			helpers.assert_eq(e[5], { type = "rectangle", action = "stroke", frame = { x = 32, y = 22, w = 40, h = 34 },
				strokeColor = { hex = "#ffffff", alpha = 1 }, strokeWidth = 2,
				roundedRectRadii = { xRadius = 5, yRadius = 5 } })
			helpers.assert_eq(e[6], { type = "segments", action = "fill", closed = true,
				coordinates = { { x = 72, y = 42 }, { x = 72, y = 56 }, { x = 58, y = 56 } },
				fillColor = { hex = "#ffffff", alpha = 1 } })
			helpers.assert_eq(e[7], { type = "rectangle", action = "fill", frame = { x = 0, y = 0, w = 72, h = 22 },
				fillColor = { hex = "#000000", alpha = 0.85 }, roundedRectRadii = { xRadius = 5, yRadius = 5 } })
			helpers.assert_eq(e[8], { type = "rectangle", action = "fill", frame = { x = 2, y = 2, w = 68, h = 18 },
				fillColor = { hex = "#0055cc", alpha = 1 }, roundedRectRadii = { xRadius = 5, yRadius = 5 } })
			helpers.assert_eq(e[9], { type = "text", text = "Done", textColor = { hex = "#ffffff", alpha = 1 },
				textSize = 11, textAlignment = "center",
				frame = { x = 2, y = 2 + (18 - 11 * 1.25) / 2, w = 68, h = 11 * 1.25 } })
			helpers.assert_eq(widget.set_editing(false), true)
			helpers.assert_eq(#canvas.elements, 4, "leaving the edit drops the chrome at once")
			helpers.assert_eq(box(canvas), { x = 400, y = 300, w = 40, h = 34 })
		end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300", ["wpm_widget.scale"] = "0.5" })
	end)

	helpers.it("resizes the graph from its grip, keeping its top-left", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(true))
			helpers.assert_true(widget.set_editing(true))
			local canvas = state.canvases[1]
			local pointer = pointer_at(500, 500)
			helpers.assert_eq(box(canvas), { x = 264, y = 296 - 22, w = 216, h = 94 })
			canvas.mouse_callback(canvas, "mouseDown", "_canvas_", 210, 90)
			pointer.x = 580
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
			helpers.assert_eq(box(canvas), { x = 264, y = 274, w = 432, h = 166 })
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
			helpers.assert_eq(state.stored["wpm_widget.scale"], 2)
			helpers.assert_eq(state.stored["wpm_widget.pos_x"], 264 + 432 - 160)
			helpers.assert_eq(state.stored["wpm_widget.pos_y"], 296 + 144 - 136)
		end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300" })
	end)
end)
