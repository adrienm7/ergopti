--- tests/unit/metrics/ui/test_widget_painting.lua

--- ==============================================================================
--- MODULE: What The Speed Widget Paints (Linux)
--- DESCRIPTION:
--- The shapes and texts that reach the screen for the pill, the graph and the
--- edit bar.
--- ==============================================================================

local H = require("tests.helpers")
local Screen = require("tests.support.metrics.surface_world")

--- The tangent points of a rounded rectangle, clockwise from its top edge.
local function rounded(x, y, w, h, r)
	return { { x + w - r, y }, { x + w, y + r }, { x + w, y + h - r }, { x + w - r, y + h },
		{ x + r, y + h }, { x, y + h - r }, { x, y + r }, { x + r, y }, "closed" }
end

local function paint(frame)
	local cr
	Screen.with({}, function(_, surface)
		cr = Screen.context()
		surface.paint(cr, frame)
		H.assert_eq(cr:depth(), 0, "the context is left as it was found")
	end)
	return cr.ink
end

local function compact()
	return { mode = "compact", width = 80, height = 68, radius = 10, background = "#112233", alpha = 0.5,
		strip = "#445566", strip_y = 48, height_unit = 20, height_number = 44, text = "#ffffff",
		number_alpha = 1, unit_alpha = 0.9, number = "42", number_font_size = 20, unit = "MPM", unit_font_size = 8 }
end

local function graph(points)
	return { mode = "graph", width = 216, height = 72, radius = 10, background = "#000000", background_alpha = 0.8,
		border = "#ffffff", border_alpha = 0.4, border_width = 1, points = points, padding = 5, bottom = 67,
		line = "#0055cc", fill_alpha = 0.2, line_alpha = 0.8, line_width = 2, text = "#ffffff", label = "42 MPM",
		text_size = 14, scale = 2 }
end

H.describe("speed widget painting", function()
	H.it("clears to transparent, then paints the pill, its strip and both texts (paint-compact)", function()
		local ink = paint(compact())
		H.assert_eq({ ink[1].kind, ink[1].colour, ink[1].operator }, { "paint", "0.000,0.000,0.000,0.000", "SOURCE" })
		H.assert_eq({ ink[2].kind, ink[2].colour, ink[2].operator }, { "paint", Screen.colour("#112233", 0.5), "OVER" })
		H.assert_eq(ink[2].clip, rounded(0, 0, 80, 68, 10))
		H.assert_eq({ ink[3].kind, ink[3].colour }, { "fill", Screen.colour("#445566", 0.5) })
		H.assert_eq(ink[3].path, { { 0, 48 }, { 80, 68 } })
		local number, unit = ink[4], ink[5]
		H.assert_eq({ number.text, number.colour, number.px, number.font }, { "42", Screen.colour("#ffffff", 1), 20, "Sans" })
		H.assert_eq({ number.x, number.y }, { (80 - 20) / 2, (44 - 20) / 2 })
		H.assert_eq(number.antialias, "GRAY")
		H.assert_eq({ unit.text, unit.colour, unit.px }, { "MPM", Screen.colour("#ffffff", 0.9), 8 })
		H.assert_eq({ unit.x, unit.y }, { (80 - 12) / 2, 48 + (20 - 8) / 2 })
		H.assert_eq(#ink, 5)
	end)

	H.it("paints the graph's panel, border, area, curve and label (paint-graph)", function()
		local ink = paint(graph({ { x = 5, y = 60 }, { x = 100, y = 30 }, { x = 211, y = 40 } }))
		H.assert_eq({ ink[2].kind, ink[2].colour }, { "fill", Screen.colour("#000000", 0.8) })
		H.assert_eq(ink[2].path, rounded(0, 0, 216, 72, 10))
		H.assert_eq({ ink[3].kind, ink[3].colour, ink[3].width }, { "stroke", Screen.colour("#ffffff", 0.4), 1 })
		H.assert_eq(ink[3].path, rounded(0, 0, 216, 72, 10))
		H.assert_eq({ ink[4].kind, ink[4].colour }, { "fill", Screen.colour("#0055cc", 0.2) })
		H.assert_eq(ink[4].path, { { 5, 67 }, { 5, 60 }, { 100, 30 }, { 211, 40 }, { 211, 67 }, "closed" })
		H.assert_eq({ ink[5].kind, ink[5].colour, ink[5].width }, { "stroke", Screen.colour("#0055cc", 0.8), 2 })
		H.assert_eq(ink[5].path, { { 5, 60 }, { 100, 30 }, { 211, 40 } })
		H.assert_eq({ ink[6].text, ink[6].px, ink[6].colour }, { "42 MPM", 14, Screen.colour("#ffffff", 1) })
		H.assert_eq({ ink[6].x, ink[6].y }, { (216 - 42) / 2, 5 + (14 + 12 - 14) / 2 })
	end)

	H.it("a graph without samples keeps its panel and label (paint-graph-empty)", function()
		local frame = graph({})
		frame.scale = nil
		local ink = paint(frame)
		H.assert_eq(#ink, 4)
		H.assert_eq({ ink[4].y }, { 5 + (14 + 6 - 14) / 2 })
		H.assert_eq(#paint(graph({ { x = 5, y = 60 } })), 6)
	end)

	H.it("an edited pill sits under its bar with outline, grip and done button (paint-edit)", function()
		local frame = compact()
		frame.edit = { width = 100, height = 90, frame_x = 20, frame_y = 22, label = "OK",
			bar = { x = 0, y = 0, w = 100, h = 22 }, button = { x = 2, y = 3, w = 96, h = 18 },
			grip = { x = 86, y = 76, w = 14, h = 14 },
			style = { outline_color = "#aa0000", outline_width = 2, bar_background = "#000000",
				bar_background_alpha = 0.85, button_radius = 5, button_background = "#00aa00",
				text_color = "#0000aa", bar_font_size = 11 } }
		local ink = paint(frame)
		H.assert_eq(ink[2].clip, rounded(20, 22, 80, 68, 10))
		local outline, grip, bar, button, label = ink[6], ink[7], ink[8], ink[9], ink[10]
		H.assert_eq({ outline.kind, outline.colour, outline.width }, { "stroke", Screen.colour("#aa0000", 1), 2 })
		H.assert_eq(outline.path, rounded(20, 22, 80, 68, 10))
		H.assert_nil(outline.clip, "outside the pill's own clip")
		H.assert_eq({ grip.kind, grip.colour }, { "fill", Screen.colour("#aa0000", 1) })
		H.assert_eq(grip.path, { { 100, 76 }, { 100, 90 }, { 86, 90 }, "closed" })
		H.assert_eq({ bar.colour, bar.path }, { Screen.colour("#000000", 0.85), rounded(0, 0, 100, 22, 5) })
		H.assert_eq({ button.colour, button.path }, { Screen.colour("#00aa00", 1), rounded(2, 3, 96, 18, 5) })
		H.assert_eq({ label.text, label.colour, label.px }, { "OK", Screen.colour("#0000aa", 1), 11 })
		H.assert_eq({ label.x, label.y }, { 2 + (96 - 11) / 2, 3 + (18 - 11) / 2 })
		H.assert_eq(#ink, 10)
	end)

	H.it("a color that is not one is refused by name (paint-color)", function()
		local frame = compact()
		frame.background = "purple"
		local ok, why = pcall(paint, frame)
		H.assert_eq(ok, false)
		H.assert_contains(tostring(why), "not a #rrggbb")
	end)
end)

H.describe("speed widget painting, continued", function()
	H.it("paints nothing without a toolkit (paint-nothing)", function()
		Screen.with({}, function(_, surface)
			surface._set_binding_for_test(false)
			local cr = Screen.context()
			surface.paint(cr, compact())
			H.assert_eq(#cr.ink, 0)
		end)
	end)
end)
