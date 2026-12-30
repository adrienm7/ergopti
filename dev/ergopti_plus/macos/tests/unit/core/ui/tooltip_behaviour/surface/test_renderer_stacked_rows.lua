--- tests/unit/core/ui/tooltip_behaviour/surface/test_renderer_stacked_rows.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Stacked Rows
--- DESCRIPTION:
--- Proves every element M.render_stacked() writes for one, two and three rows:
--- backgrounds, corner caps, glyph chips, outputs, trigger labels, separators
--- and border, the canvas reused between two stacks, and the measurement cache.
---
--- WHY:
--- The stack is laid out by hand from measured texts. One wrong term moves a
--- label into its neighbour or clips the last row, on a surface only a user
--- sees. Sizes are declared per text so that each sum below is checkable.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_renderer_world")

local RADII = { xRadius = 6, yRadius = 6 }
local WHITE = { white = 1, alpha = 1 }
local MAIN = { name = "Main", size = 14 }
local HINT = { name = "Main", size = 11 }
local CHIP = { white = 0.82, alpha = 1 }

--- Draws rows and returns the stacked canvas.
local function render(world, rows)
	world.events = {}
	local rendered = world.renderer.render_stacked(rows, {}, function() world.note("started") end)
	return rendered, world.canvases[2]
end

--- The one piece of an element's styled text.
local function piece(world, element) return World.plain(world, element.text)[1] end

helpers.describe("tooltip renderer rows: one row", function()
	helpers.it("draws an output between the pads, speaks it, then starts the watchers", function()
		World.run(nil, function(renderer, world)
			world.anchor = { type = "caret", x = 500, y = 600, h = 20 }
			world.sizes.out = { w = 80, h = 20 }
			local tint = { red = 1 }
			local rendered, canvas = render(world, { { text = "out", tint = tint } })
			helpers.assert_eq(rendered, true)
			helpers.assert_true(rawequal(renderer.stacked_canvas, canvas))
			helpers.assert_eq({ canvas.level_value, canvas.behavior_value }, { 71, 72 })
			helpers.assert_eq(canvas.frames, { { x = 0, y = 0, w = 0, h = 0 }, { x = 515, y = 638, w = 280, h = 40 } })
			helpers.assert_eq(#canvas, 7)
			helpers.assert_eq(canvas[1], { type = "rectangle", action = "fill", frame = { x = 0, y = 0, w = 280, h = 40 },
				fillColor = renderer.apply_tint(tint), roundedRectRadii = RADII })
			helpers.assert_eq({ canvas[2].action, canvas[3].action, canvas[4].action }, { "skip", "skip", "skip" })
			helpers.assert_eq(piece(world, canvas[5]), { text = "out", attributes = { font = MAIN, color = WHITE } })
			helpers.assert_eq({ canvas[5].frame, canvas[5].action }, { { x = 100, y = 10, w = 80, h = 20 }, "fill" })
			helpers.assert_eq(canvas[6].action, "skip")
			helpers.assert_eq(canvas[7], { type = "rectangle", action = "strokeAndFill", fillColor = { white = 0, alpha = 0 },
				strokeColor = { white = 1, alpha = 0.13 }, strokeWidth = 1, roundedRectRadii = RADII,
				frame = { x = 0, y = 0, w = 280, h = 40 } })
			helpers.assert_eq(canvas.measured, { { 2, "out" } })
			helpers.assert_eq(world.events, { "stacked frame", "stacked show",
				{ "placed", "stacked", { w = 280, h = 40 }, world.main_screen }, { "announce", "out" }, "started" })
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("centres a trigger label on its output and gives it its own zone", function()
		World.run(nil, function(_, world)
			world.sizes.out, world.sizes.key = { w = 80, h = 20 }, { w = 30, h = 11 }
			local _, canvas = render(world, { { text = "out", trigger_label = "key" } })
			-- 100 + 80 + a gap of 16 + 30 + 100; the label falls floor((20 - 11) / 2) lower.
			helpers.assert_eq(canvas.frames[2].w, 326)
			helpers.assert_eq(piece(world, canvas[6]),
				{ text = "key", attributes = { font = HINT, color = { white = 0.45, alpha = 1 } } })
			helpers.assert_eq({ canvas[6].action, canvas[6].frame }, { "fill", { x = 196, y = 14, w = 30, h = 11 } })
			helpers.assert_eq(canvas.measured, { { 2, "out" }, { 2, "key" } })
		end)
	end)

	helpers.it("gives a label measured with no height its row's height, and draws none with no width", function()
		World.run(nil, function(_, world)
			world.sizes.out, world.sizes.flat, world.sizes.thin = { w = 80, h = 20 }, { w = 30, h = 0 }, { w = 0, h = 11 }
			local _, canvas = render(world, { { text = "out", trigger_label = "flat" } })
			helpers.assert_eq(canvas[6].frame, { x = 196, y = 10, w = 30, h = 20 })
			render(world, { { text = "out", trigger_label = "thin" } })
			helpers.assert_eq(canvas[6].action, "skip")
			helpers.assert_eq(canvas.frames[3].w, 280)
			render(world, { { text = "out", trigger_label = "" } })
			helpers.assert_eq(canvas[6].action, "skip")
			helpers.assert_eq(canvas.measured, { { 2, "out" }, { 2, "flat" }, { 2, "thin" } })
		end)
	end)

	helpers.it("draws the smallest label and glyph a font can measure", function()
		World.run(nil, function(_, world)
			world.sizes.out = { w = 80, h = 20 }
			world.sizes.dot, world.sizes.G = { w = 1, h = 1 }, { w = 1, h = 0 }
			local _, canvas = render(world, { { text = "out", trigger_label = "dot", glyph = "G" } })
			-- The chip is 1 + 2 * 4 wide, then a gap of 8.
			helpers.assert_eq(canvas.frames[2].w, 100 + 17 + 80 + 17 + 100)
			helpers.assert_eq(canvas[6].frame, { x = 213, y = 19, w = 1, h = 1 })
			helpers.assert_eq(canvas[3].frame, { x = 100, y = 17, w = 9, h = 6 })
		end)
	end)
end)

helpers.describe("tooltip renderer rows: one row (2)", function()
	helpers.it("puts a taller glyph chip first and centres the output on it", function()
		World.run(nil, function(renderer, world)
			world.sizes.out, world.sizes.G = { w = 80, h = 20 }, { w = 12, h = 31 }
			local _, canvas = render(world, { { text = "out", glyph = "G" } })
			-- Chip: 12 + 8 by 31 + 6; its zone is 28; the row is 37 high between the pads.
			helpers.assert_eq(canvas.frames[2], { x = 1846, y = 2934, w = 308, h = 57 })
			helpers.assert_eq({ canvas[3].action, canvas[3].fillColor, canvas[3].frame, canvas[3].roundedRectRadii },
				{ "fill", CHIP, { x = 100, y = 10, w = 20, h = 37 }, nil })
			local ink = renderer.srgb_to_canvas({ white = 0.25, alpha = 0.9 })
			helpers.assert_eq(piece(world, canvas[4]), { text = "G", attributes = { font = HINT, color = ink,
				strokeColor = ink, strokeWidth = -60 / 11, paragraphStyle = { alignment = "center" } } })
			helpers.assert_eq({ canvas[4].action, canvas[4].frame }, { "fill", { x = 100, y = 13, w = 20, h = 31 } })
			helpers.assert_eq(canvas[5].frame, { x = 128, y = 18, w = 80, h = 20 })
			helpers.assert_eq(canvas.measured, { { 2, "out" }, { 2, "G" } })
		end)
	end)

	helpers.it("centres a chip shorter than its output", function()
		World.run(nil, function(_, world)
			world.sizes.out, world.sizes.G = { w = 80, h = 40 }, { w = 12, h = 13 }
			local _, canvas = render(world, { { text = "out", glyph = "G" } })
			helpers.assert_eq(canvas[3].frame, { x = 100, y = 20, w = 20, h = 19 })
			helpers.assert_eq(canvas[4].frame, { x = 100, y = 23, w = 20, h = 13 })
			helpers.assert_eq(canvas[5].frame, { x = 128, y = 10, w = 80, h = 40 })
		end)
	end)

	helpers.it("draws no chip for a glyph with no width, an empty one or one that is no text", function()
		World.run(nil, function(_, world)
			world.sizes.out, world.sizes.G = { w = 80, h = 20 }, { w = 0, h = 13 }
			for _, glyph in ipairs({ "G", "", 3 }) do
				local _, canvas = render(world, { { text = "out", glyph = glyph } })
				helpers.assert_eq({ canvas[3].action, canvas[4].action }, { "skip", "skip" })
				helpers.assert_eq(canvas[5].frame.x, 100)
			end
		end)
	end)

	helpers.it("draws nothing for an empty output, and brings a skipped label back", function()
		World.run(nil, function(_, world)
			local _, canvas = render(world, { { text = "" } })
			helpers.assert_eq(canvas.frames[2].w, 200)
			helpers.assert_eq(canvas[6].action, "skip")
			render(world, { { text = "", trigger_label = "key" } })
			helpers.assert_eq(canvas[6].action, "fill")
		end)
	end)

	helpers.it("measures one hint text once, whether it is a glyph or a label", function()
		World.run(nil, function(_, world)
			local _, canvas = render(world, { { text = "G", glyph = "G", trigger_label = "G" } })
			helpers.assert_eq(canvas.measured, { { 2, "G" }, { 2, "G" } }, "once as an output, once as a hint")
		end)
	end)

	helpers.it("greys a whole dimmed row and strikes its output through", function()
		World.run(nil, function(_, world)
			local _, canvas = render(world, { { text = "out", dimmed = true, trigger_label = "key", glyph = "G" } })
			helpers.assert_eq(canvas[3].fillColor, { white = 0.82, alpha = 0.55 })
			helpers.assert_eq(piece(world, canvas[5]).attributes,
				{ font = MAIN, color = { white = 0.55, alpha = 1 }, strikethroughStyle = 1 })
			helpers.assert_eq(piece(world, canvas[6]).attributes, { font = HINT, color = { white = 0.45, alpha = 0.55 } })
			helpers.assert_eq(world.events[4], { "announce", "nothing" })
		end)
	end)
end)

helpers.describe("tooltip renderer rows: a stack", function()
	helpers.it("lays three rows out under each other with square inner corners", function()
		World.run(nil, function(renderer, world)
			world.sizes = { a = { w = 50, h = 20 }, bb = { w = 90, h = 14 }, c = { w = 70, h = 16 },
				k = { w = 12, h = 8 }, kk = { w = 25, h = 10 }, G = { w = 6, h = 20 }, H = { w = 10, h = 5 } }
			local tints = { { red = 1 }, { green = 1 }, { blue = 1 } }
			local rendered, canvas = render(world, {
				{ text = "a", tint = tints[1], trigger_label = "k", glyph = "H" },
				{ text = "bb", tint = tints[2], trigger_label = "kk" },
				{ text = "c", tint = tints[3], glyph = "G" },
			})
			helpers.assert_eq(rendered, true)
			-- Chip column 18 + 8; widest output 90; widest label 25 behind a gap of 16.
			local width = 100 + 26 + 90 + 41 + 100
			-- The chip is 20 + 6 = 26 high: rows of 46, 34 and 46 with two separators.
			local height = 46 + 1 + 34 + 1 + 46
			helpers.assert_eq(#canvas, 21)
			helpers.assert_eq({ canvas.frames[2].w, canvas.frames[2].h }, { width, height })
			local row = {
				{ y = 0, h = 46, text = { y = 13, h = 20 }, rounded = RADII, cap = { x = 0, y = 40, w = width, h = 6 } },
				{ y = 47, h = 34, text = { y = 57, h = 14 } },
				{ y = 82, h = 46, text = { y = 97, h = 16 }, rounded = RADII, cap = { x = 0, y = 82, w = width, h = 6 } },
			}
			for index, expected in ipairs(row) do
				local base = (index - 1) * 6 + 1
				local color = renderer.apply_tint(tints[index])
				helpers.assert_eq(canvas[base].frame, { x = 0, y = expected.y, w = width, h = expected.h })
				helpers.assert_eq({ canvas[base].action, canvas[base].fillColor }, { "fill", color })
				helpers.assert_eq(canvas[base].roundedRectRadii, expected.rounded)
				helpers.assert_eq(canvas[base + 1].action, expected.cap and "fill" or "skip")
				helpers.assert_eq(canvas[base + 1].frame, expected.cap)
				helpers.assert_eq(canvas[base + 1].fillColor, expected.cap and color or nil)
				helpers.assert_eq(canvas[base + 4].frame, { x = 126, y = expected.text.y, w = 90, h = expected.text.h })
			end
			helpers.assert_eq({ canvas[3].action, canvas[9].action, canvas[15].action }, { "fill", "skip", "fill" })
			helpers.assert_eq({ canvas[3].frame, canvas[15].frame },
				{ { x = 100, y = 10, w = 18, h = 26 }, { x = 100, y = 92, w = 18, h = 26 } })
			helpers.assert_eq({ canvas[6].frame, canvas[12].frame, canvas[18].action },
				{ { x = 232, y = 19, w = 25, h = 8 }, { x = 232, y = 59, w = 25, h = 10 }, "skip" })
			for index, y in ipairs({ 46, 81 }) do
				helpers.assert_eq(canvas[18 + index], { type = "rectangle", action = "fill",
					frame = { x = 0, y = y, w = width, h = 1 }, fillColor = { white = 1, alpha = 0.09 } })
			end
			helpers.assert_eq(canvas[21].frame, { x = 0, y = 0, w = width, h = height })
			helpers.assert_eq(canvas[21].action, "strokeAndFill")
		end)
	end)

	helpers.it("sizes the columns from the largest cell wherever it is", function()
		World.run(nil, function(_, world)
			world.sizes = { wide = { w = 90, h = 20 }, thin = { w = 50, h = 20 }, G = { w = 10, h = 24 }, H = { w = 6, h = 5 },
				kk = { w = 25, h = 10 }, k = { w = 12, h = 8 } }
			for _, order in ipairs({ { 1, 2 }, { 2, 1 } }) do
				local cells = { { text = "wide", glyph = "G", trigger_label = "kk" }, { text = "thin", glyph = "H", trigger_label = "k" } }
				local _, canvas = render(world, { cells[order[1]], cells[order[2]] })
				helpers.assert_eq(canvas.frames[#canvas.frames].w, 100 + 26 + 90 + 41 + 100)
				helpers.assert_eq({ canvas[3].frame.h, canvas[9].frame.h, canvas[3].frame.w }, { 30, 30, 18 })
				helpers.assert_eq({ canvas[6].frame.w, canvas[12].frame.w }, { 25, 25 })
			end
		end)
	end)

	helpers.it("draws no chip and no label in a row that has none beside one that has both", function()
		World.run(nil, function(_, world)
			local full = { text = "full", glyph = "G", trigger_label = "key" }
			local _, canvas = render(world, { { text = "bare", glyph = "", trigger_label = "" }, full, { text = "last" } })
			helpers.assert_eq({ canvas[3].action, canvas[4].action, canvas[6].action }, { "skip", "skip", "skip" })
			helpers.assert_eq({ canvas[9].action, canvas[10].action, canvas[12].action }, { "fill", "fill", "fill" })
			helpers.assert_eq({ canvas[15].action, canvas[16].action, canvas[18].action }, { "skip", "skip", "skip" })
			helpers.assert_eq(canvas[12].frame.h, 11)
		end)
	end)
end)

helpers.describe("tooltip renderer rows: a stack (2)", function()
	helpers.it("starts every stack from the same undrawn elements", function()
		World.run(nil, function(renderer)
			local RECT, SKIPPED = { type = "rectangle", action = "fill" }, { type = "rectangle", action = "skip" }
			local row = { RECT, SKIPPED,
				{ type = "rectangle", action = "skip", fillColor = { white = 0, alpha = 0 } },
				{ type = "text", action = "skip" }, { type = "text", action = "fill" }, { type = "text", action = "fill" } }
			local elements = renderer._build_stacked_elements(2)
			helpers.assert_eq({ table.unpack(elements, 1, 6) }, row)
			helpers.assert_eq({ table.unpack(elements, 7, 12) }, row)
			helpers.assert_eq(elements[13], RECT)
			helpers.assert_eq(#elements, 14)
		end)
	end)

	helpers.it("keeps one canvas, and replaces its elements only when the row count changes", function()
		World.run(nil, function(_, world)
			local _, canvas = render(world, { { text = "a" } })
			render(world, { { text = "b" } })
			helpers.assert_eq({ canvas.replaced, #canvas }, { 0, 7 })
			helpers.assert_eq(render(world, { { text = "a" }, { text = "b" } }), true)
			helpers.assert_eq({ canvas.replaced, #canvas }, { 1, 14 })
			render(world, { { text = "b" }, { text = "c" } })
			helpers.assert_eq({ canvas.replaced, #world.canvases }, { 1, 2 })
		end)
	end)

	helpers.it("refuses to draw on a canvas that kept its former elements", function()
		World.run(nil, function(_, world)
			local _, canvas = render(world, { { text = "a" } })
			canvas.replaceElements = function() return canvas end
			canvas.measured = {}
			helpers.assert_eq(render(world, { { text = "a" }, { text = "b" } }), false)
			helpers.assert_eq(canvas.showing, false)
			helpers.assert_eq(canvas.measured, {}, "nothing is laid out for a canvas of the wrong shape")
			helpers.assert_eq(#world.errors, 2)
			helpers.assert_eq({ world.errors[1][3], world.errors[1][4] }, { 7, 14 })
		end)
	end)

	helpers.it("refuses to draw when no native canvas can be made", function()
		World.run(nil, function(renderer, world)
			world.refuse_canvas = true
			helpers.assert_eq(renderer.render_stacked({ { text = "a" } }, {}), false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_eq(world.errors[1][2]:find("traceback", 1, true), nil, "a missing canvas is no crash")
			helpers.assert_eq(world.events, { "forget", { "removed", "stacked" } })
		end)
	end)

	helpers.it("refuses no row at all, before touching the canvas", function()
		World.run(nil, function(renderer, world)
			helpers.assert_eq(renderer.render_stacked({}, {}), false)
			helpers.assert_eq(renderer.render_stacked(nil, {}), false)
			helpers.assert_eq({ #world.errors, #world.canvases, #world.events }, { 2, 1, 0 })
		end)
	end)

	helpers.it("hides the stack and reports a drawing that raises", function()
		World.run(nil, function(renderer, world)
			helpers.assert_eq(renderer.render_stacked({ { text = "a" } }, {}, "start"), true)
			local canvas = world.canvases[2]
			world.events = {}
			helpers.assert_eq(renderer.render_stacked({ { text = "a" } }, {}, function() error("no watcher") end), false)
			helpers.assert_eq(canvas.showing, false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_contains(world.errors[1][2], "no watcher")
			helpers.assert_eq(world.events[#world.events], "stacked hide")
		end)
	end)
end)

helpers.describe("tooltip renderer rows: the measurement cache", function()
	local CAPACITY = 4096

	helpers.it("answers a private copy of the native size and starts again when it is full", function()
		World.run(nil, function(renderer)
			local measured, native = 0, { w = 3, h = 4, extra = true }
			local canvas = { minimumTextSize = function() measured = measured + 1; return native end }
			local function measure(name) return renderer._measure_styled(canvas, 2, name, "main", {}) end
			local first = measure("first")
			helpers.assert_eq(first, { w = 3, h = 4 })
			for index = 2, CAPACITY do measure("fill " .. index) end
			measure("first")
			helpers.assert_eq(measured, CAPACITY, "a full cache still answers every text it holds")
			measure("one more")
			measure("first")
			helpers.assert_eq(measured, CAPACITY + 2, "the text that found it full emptied it")
			for index = 3, CAPACITY do measure("again " .. index) end
			measure("first")
			helpers.assert_eq(measured, 2 * CAPACITY, "the emptied cache holds as many texts as before")
			measure("last")
			measure("first")
			helpers.assert_eq(measured, 2 * CAPACITY + 2)
		end)
	end)
end)

return true
