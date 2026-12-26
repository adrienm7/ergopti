--- tests/unit/core/ui/adapters/test_graphics_renderer_drawing.lua

--- ==============================================================================
--- MODULE: Preview Measuring and Drawing (Linux)
--- DESCRIPTION:
--- The panel is measured, placed, then painted, so a wrong width shows as text
--- over text or past the edge. These cases measure rows with a font of known
--- metrics and read the drawing from a cairo double that keeps the state of a
--- real context: what is on the surface, where, in which colour, font and size.
--- ==============================================================================

local h = require("tests.helpers")
local Canvas = require("tests.support.core.ui.cairo_canvas")

local MODULE = "core.ui.adapters.graphics_renderer"

-- One character is as many pixels wide as its point size, one more in bold, and
-- a line is twice its point size high; "^" stands for a taller glyph.
local TALL_EXTRA = 31

local BACKGROUND = { red = 0.2, green = 0.3, blue = 0.4, alpha = 0.5 }
local RED, GREEN, BLUE = { red = 1, green = 0, blue = 0 }, { red = 0, green = 1, blue = 0 }, { red = 0, green = 0, blue = 1 }

--- The test style, with some layout values replaced.
--- @param layout table|nil
--- @return table
local function style_with(layout)
	local style = {
		fonts = { main = "Sans", bold = "Sans Bold" },
		sizes = { main = 10, hint = 7 },
		layout = { label_gap = 8, line_spacing = 2, pad_x = 10, pad_y = 6, llm_max_content_width = 400,
			corner_radius = 4, glyph_badge_pad_x = 3, glyph_badge_pad_y = 1, glyph_badge_gap = 5, glyph_outline = 0.6 },
		colors = { canvas_alpha = 0.5, border_white = 0.9, border_alpha = 0.13, glyph_badge_white = 0.667 },
	}
	for key, value in pairs(layout or {}) do style.layout[key] = value end
	return style
end




-- ===================================
-- ===================================
-- ======= 1/ Doubles ================
-- ===================================
-- ===================================

--- A Pango layout over the font described above.
--- @return table
local function pango_layout()
	local layout = { width = -1, ellipsize = "NONE" }
	function layout:set_font_description(description) self.font, self.size = description.font, description.size / 1024 end
	function layout:set_text(text, length)
		assert(type(text) == "string" and length == -1, "Pango reads the whole of a string")
		self.text = text
	end
	function layout:set_width(width) self.width = width end
	function layout:set_ellipsize(mode) self.ellipsize = mode end
	function layout:get_pixel_size()
		local advance = self.size + (self.font == "Sans Bold" and 1 or 0)
		return #self.text * advance, 2 * self.size + (self.text:find("^", 1, true) and TALL_EXTRA or 0)
	end
	return layout
end

--- The namespaces the renderer draws with.
--- @return table
local function namespaces()
	--- What a layout reads as at the moment it is drawn.
	local function drawn(layout)
		local limited = layout.width ~= -1 or layout.ellipsize ~= "NONE"
		return layout.text, layout.font, layout.size, limited and { layout.width, layout.ellipsize } or nil
	end
	return {
		Pango = { FontDescription = { from_string = function(font)
			assert(type(font) == "string", "Pango needs a font name")
			return { font = font, set_size = function(self, size) self.size = size end }
		end } },
		PangoCairo = {
			create_layout = pango_layout,
			show_layout = function(cr, layout) cr:text(drawn(layout)) end,
			layout_path = function(cr, layout) cr:text_path(drawn(layout)) end,
		},
	}
end

--- Runs a body over the renderer bound to the doubles.
--- @param body function Receives the renderer.
local function with_renderer(body)
	local renderer = h.fresh_module(MODULE)
	renderer._set_binding_for_test(namespaces())
	body(renderer)
end

--- Measures and paints rows, and tells what follows the panel itself.
--- @param rows table
--- @param style table
--- @return table ops, table size, table metrics, table panel The first three operations.
local function painted(rows, style)
	local ops, size, metrics, panel = nil, nil, nil, {}
	with_renderer(function(renderer)
		size, metrics = renderer.measure_rows(rows, style, pango_layout())
		local cr
		cr, ops = Canvas.new()
		renderer._paint_for_test(cr, rows, metrics, style, size, BACKGROUND)
	end)
	for index = 1, 3 do panel[index] = table.remove(ops, 1) end
	return ops, size, metrics, panel
end

--- A drawn text in the main font.
local function text(value, x, y, size, colour, limit)
	return { op = "text", text = value, x = x, y = y, font = "Sans", size = size, colour = colour, limit = limit }
end

--- A filled or stroked path.
local function shape(op, colour, path, width)
	return { op = op, operator = "OVER", colour = colour, path = path, width = width }
end




-- ===================================
-- ===================================
-- ======= 2/ Hotstring rows =========
-- ===================================
-- ===================================

-- A pending row with everything, one the engine refuses, and a bare one.
local ROWS = {
	{ text = "abcd", label = "xy", glyph = "gg", accent = RED },
	{ text = "e^", label = "z", glyph = "g", dimmed = true, struck = true },
	{ text = "abcdefghij" },
}

h.describe("the preview's hotstring rows", function()
	h.it("(preview-drawing) are measured with one badge column and their trigger on the same line", function()
		local _, size, metrics = painted(ROWS, style_with())
		local badge = { w = 20, h = 16, zone = 25 }
		h.assert_eq(metrics, {
			{ text_w = 40, text_h = 20, label_w = 14, height = 20, text_x = 35, badge = badge, glyph_w = 14 },
			{ text_w = 20, text_h = 51, label_w = 7, height = 51, text_x = 35, badge = badge, glyph_w = 7 },
			{ text_w = 100, text_h = 20, label_w = 0, height = 20, text_x = 35 },
		})
		-- 25 + 100 between the paddings; 20 + 51 + 20 with two gaps.
		h.assert_eq(size, { w = 145, h = 107 })
	end)

	h.it("(preview-drawing) are as high as their tallest cell and as wide as text, gap and trigger", function()
		local cases = {
			{ "a tall trigger", { { text = "a", label = "^" } }, { w = 45, h = 57 }, { 45 } },
			{ "a tall glyph", { { text = "a", glyph = "^" }, { text = "a" } }, { w = 48, h = 81 }, { 47, 20 } },
			{ "an empty trigger", { { text = "a", label = "" } }, { w = 30, h = 32 }, { 20 } },
			{ "no text", { { label = "x" } }, { w = 35, h = 32 }, { 20 } },
			{ "no row", {}, { w = 20, h = 12 }, {} },
		}
		for _, case in ipairs(cases) do
			local _, size, metrics = painted(case[2], style_with())
			h.assert_eq(size, case[3], case[1])
			local heights = {}
			for index, row in ipairs(metrics) do heights[index] = row.height end
			h.assert_eq(heights, case[4], case[1])
		end
	end)

	h.it("(preview-drawing) give an empty trigger no room, and the thinnest one its gap", function()
		local style = style_with()
		style.sizes.hint = 15
		local _, size = painted({ { text = "a", label = "" } }, style)
		h.assert_eq(size, { w = 30, h = 32 }, "the trigger's taller font does not count")
		style.sizes.hint = 1
		_, size = painted({ { text = "a", label = "x" } }, style)
		h.assert_eq(size, { w = 39, h = 32 }, "text, gap and one pixel of trigger")
	end)
end)

h.describe("the preview's hotstring rows on their panel", function()
	h.it("(preview-drawing) stand on a cleared, rounded and outlined panel", function()
		local _, _, _, panel = painted(ROWS, style_with())
		local quarter = math.pi / 2
		local outline = { { "start" }, { "arc", 141, 4, 4, -quarter, 0 }, { "arc", 141, 103, 4, 0, quarter },
			{ "arc", 4, 103, 4, quarter, math.pi }, { "arc", 4, 4, 4, math.pi, 3 * quarter }, { "close" } }
		h.assert_eq(panel, {
			{ op = "paint", operator = "SOURCE", colour = { 0, 0, 0, 0 } },
			shape("fill", { 0.2, 0.3, 0.4, 0.25 }, outline),
			shape("stroke", { 0.9, 0.9, 0.9, 0.13 }, outline, 1),
		})
	end)

	h.it("(preview-drawing) draw accent, chip, glyph, text and trigger, a refused one dimmed and struck", function()
		local ops = painted(ROWS, style_with())
		local knocked_out = { 0.2, 0.3, 0.4, 1 }
		local first_glyph, second_glyph = { { "text", "gg", 13, 9, "Sans", 7 } }, { { "text", "g", 16, 46, "Sans", 7 } }
		h.assert_eq(ops, {
			shape("fill", { 1, 0, 0, 1 }, { { "rectangle", 4, 6, 3, 20 } }),
			shape("fill", { 0.667, 0.667, 0.667, 1 }, { { "rectangle", 10, 8, 20, 16 } }),
			shape("fill", knocked_out, first_glyph),
			shape("stroke", knocked_out, first_glyph, 0.6),
			text("abcd", 35, 6, 10, { 1, 1, 1, 1 }),
			text("xy", 121, 6, 7, { 1, 1, 1, 0.6 }),
			shape("fill", { 0.667, 0.667, 0.667, 0.45 }, { { "rectangle", 10, 45, 20, 16 } }),
			shape("fill", knocked_out, second_glyph),
			shape("stroke", knocked_out, second_glyph, 0.6),
			text("e^", 35, 28, 10, { 1, 1, 1, 0.45 }),
			shape("stroke", { 1, 1, 1, 0.45 }, { { "line", 35, 53.5, 55, 53.5 } }, 1),
			text("z", 128, 28, 7, { 1, 1, 1, 0.45 * 0.6 }),
			text("abcdefghij", 35, 81, 10, { 1, 1, 1, 1 }),
		})
	end)

	h.it("(preview-drawing) centre their text beside a taller cell, on a whole pixel", function()
		local ops = painted({ { label = "^", accent = GREEN, dimmed = true }, { text = "a", label = "" } }, style_with())
		h.assert_eq(ops, {
			shape("fill", { 0, 1, 0, 0.45 }, { { "rectangle", 4, 6, 3, 45 } }),
			text("^", 18, 18, 7, { 1, 1, 1, 0.45 * 0.6 }),
			text("a", 10, 53, 10, { 1, 1, 1, 1 }),
		})
	end)

	h.it("(preview-drawing) show a glyph only when it is a text of its own", function()
		with_renderer(function(renderer)
			h.assert_eq(renderer.has_glyph({ glyph = "✓" }), true)
			h.assert_eq(renderer.has_glyph({ glyph = "" }), false)
			h.assert_eq(renderer.has_glyph({ glyph = 7 }), false)
			h.assert_eq(renderer.has_glyph({}), false)
		end)
	end)

	h.it("(preview-drawing) have no size on a machine that cannot draw", function()
		local renderer = h.fresh_module(MODULE)
		renderer._set_binding_for_test(false)
		h.assert_eq({ renderer.measure_rows(ROWS, style_with(), pango_layout()) }, { { w = 0, h = 0 }, {} })
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Prediction rows ========
-- ===================================
-- ===================================

h.describe("the preview's prediction rows", function()
	h.it("(preview-drawing) are measured piece by piece in each piece's font", function()
		local rows = {
			{ prefix = ">", label = "xy", segments = { { text = "ab" }, { text = "cd", bold = true }, {},
				{ text = "e", small = true }, { text = "f", bold = true, small = true } } },
			{ prefix = "", label = "", glyph = "ggg", segments = { { text = "e", small = true } } },
			{ label = "^", segments = { { text = "ab" } } },
			{ text = "a" },
		}
		local _, size, metrics = painted((function()
			for _, row in ipairs(rows) do
				row.label_color = BLUE
				for _, segment in ipairs(row.segments or {}) do segment.color = BLUE end
			end
			return rows
		end)(), style_with())
		h.assert_eq(metrics[1], { text_w = 67, text_h = 20, label_w = 14, label_h = 14, height = 20, prefix_w = 10, line_limit = 67,
			segments = { { w = 20, h = 20 }, { w = 22, h = 20 }, { w = 0, h = 20 }, { w = 7, h = 14 }, { w = 8, h = 14 } } })
		h.assert_eq(metrics[2], { text_w = 7, text_h = 14, label_w = 0, label_h = 14, height = 14, prefix_w = 0, line_limit = 67,
			segments = { { w = 7, h = 14 } } })
		h.assert_eq({ metrics[3].height, metrics[3].text_h, metrics[3].label_h }, { 45, 20, 45 })
		h.assert_eq(metrics[4].text_x, 10, "the glyph of a prediction row opens no badge column")
		-- The widest line and the shortcut column: 67 + 8 + 14; the heights with three gaps.
		h.assert_eq(size, { w = 109, h = 20 + 14 + 45 + 20 + 6 + 12 })
	end)

	h.it("(preview-drawing) draw each piece in its colour on the row's bottom edge, the shortcut at the right", function()
		local rows = {
			{ prefix = ">", prefix_color = RED, label = "xy", label_color = GREEN, segments = {
				{ text = "ab", color = BLUE }, { color = BLUE }, { text = "e", small = true, color = RED },
				{ text = "cd", bold = true, color = GREEN } } },
			{ prefix = ">", segments = { { text = "ab", color = BLUE } } },
			{ prefix = "", prefix_color = RED, segments = { { text = "f", color = BLUE } } },
			{ text = "a" },
		}
		local ops = painted(rows, style_with())
		local bold = text("cd", 47, 6, 10, { 0, 1, 0, 1 })
		bold.font = "Sans Bold"
		h.assert_eq(ops, {
			text(">", 10, 6, 10, { 1, 0, 0, 1 }),
			text("ab", 20, 6, 10, { 0, 0, 1, 1 }),
			text("e", 40, 12, 7, { 1, 0, 0, 1 }),
			-- It ends exactly at the line's limit, so it is drawn whole.
			bold,
			text("xy", 77, 12, 7, { 0, 1, 0, 1 }),
			-- A prefix without a colour is spacing.
			text("ab", 20, 28, 10, { 0, 0, 1, 1 }),
			text("f", 10, 50, 10, { 0, 0, 1, 1 }),
			text("a", 10, 72, 10, { 1, 1, 1, 1 }),
		})
	end)

	h.it("(preview-drawing) take no room when empty, and are drawn from their first pixel", function()
		local _, size, metrics = painted({ { segments = {} } }, style_with())
		h.assert_eq({ size, metrics[1].height }, { { w = 20, h = 12 }, 0 })
		local ops = painted({ { prefix_color = RED, segments = { { text = "a", color = BLUE } } } }, style_with())
		h.assert_eq(ops, { text("a", 10, 6, 10, { 0, 0, 1, 1 }) }, "a colour without a prefix draws nothing")
		local style = style_with()
		style.sizes = { main = 1, hint = 1 }
		ops = painted({ { prefix = ">", prefix_color = RED, label = "x", label_color = GREEN,
			segments = { { text = "a", color = BLUE } } } }, style)
		h.assert_eq(ops, {
			text(">", 10, 6, 1, { 1, 0, 0, 1 }), text("a", 11, 6, 1, { 0, 0, 1, 1 }), text("x", 20, 6, 1, { 0, 1, 0, 1 }),
		})
	end)
end)

h.describe("the preview's prediction rows beside their shortcut column", function()
	h.it("(preview-drawing) cut a line that meets the shortcut column, and drop what is past it", function()
		local row = { prefix = ">", label = "xy", label_color = GREEN, segments = {
			{ text = "ab", color = BLUE }, { text = "cdef", color = RED }, { text = "gh", color = RED } } }
		-- 22 px of column leave 38 px of line and half a Pango unit: 8 px after "ab".
		local ops, size = painted({ row }, style_with({ llm_max_content_width = 60 + 1 / 2048 }))
		h.assert_eq(size.w, 80 + 1 / 2048)
		h.assert_eq(ops, {
			text("ab", 20, 6, 10, { 0, 0, 1, 1 }),
			text("cdef", 40, 6, 10, { 1, 0, 0, 1 }, { 8 * 1024, "END" }),
			text("xy", 56 + 1 / 2048, 12, 7, { 0, 1, 0, 1 }),
		})
		ops = painted({ row }, style_with({ llm_max_content_width = 52 }))
		h.assert_eq(ops, {
			text("ab", 20, 6, 10, { 0, 0, 1, 1 }),
			text("xy", 48, 12, 7, { 0, 1, 0, 1 }),
		}, "a piece without a pixel of room is not drawn")
		ops = painted({ row }, style_with({ llm_max_content_width = 53 }))
		h.assert_eq(ops[2], text("cdef", 40, 6, 10, { 1, 0, 0, 1 }, { 1024, "END" }), "one pixel of room is used")
	end)

	h.it("(preview-drawing) widen to the panel's widest row, their shortcut column kept", function()
		with_renderer(function(renderer)
			local metrics = {
				{ segments = {}, text_w = 50, label_w = 14 }, { segments = {}, text_w = 30, label_w = 20 }, { text_w = 900, label_w = 90 },
			}
			h.assert_eq(renderer.fit_prediction_rows(metrics, 200, style_with().layout), 200)
			h.assert_eq({ metrics[1].line_limit, metrics[2].line_limit, metrics[3].line_limit }, { 172, 172, nil })
			h.assert_eq(renderer.fit_prediction_rows(metrics, 10, style_with().layout), 78)
			h.assert_eq(metrics[1].line_limit, 50)
		end)
	end)
end)
