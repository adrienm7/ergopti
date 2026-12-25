--- _shared/tests/lua/metrics/wpm_widget_geometry_contract.lua

--- ==============================================================================
--- MODULE: WPM Readout Geometry Contract
--- DESCRIPTION:
--- The frames, the tray digits, when the widget shows and where it sits, with
--- the figures the shipped canon gives.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers, env, Model

local function near(actual, expected, label)
	helpers.assert_true(math.abs(actual - expected) < 1e-9, (label or "") .. " " .. tostring(actual)
		.. " is not " .. tostring(expected))
end

local OPTS = { now_s = 10, hold_s = 2, use_colors = true, unit = "MPM",
	resolve = function() return "#102030" end }
local HELD = { wpm = 61.9, source_holds = { { source = "h", variant = "star", time = 10 } } }

local function plain(changes)
	local out = {}
	for key, value in pairs(OPTS) do out[key] = value end
	for key, value in pairs(changes) do out[key] = value end
	return out
end

local function frame_cases()
	helpers.it("(metrics-widget) builds the pill from the canon", function()
		local canon = env.canon()
		helpers.assert_eq(Model.compact_frame(canon, HELD, OPTS), {
			mode = "compact", width = 80, height = 68, radius = 10, number = "61", unit = "MPM", background = "#102030",
			strip = "#060d13", alpha = 220 / 255, text = "#ffffff", number_alpha = 1.0, unit_alpha = 0.9,
			number_font_size = 20, unit_font_size = 8, height_number = 44, strip_y = 48, height_unit = 20, source = "star",
		})
		local narrow = Model.compact_frame(canon, nil, plain({ width = 40, use_colors = false }))
		helpers.assert_eq({ narrow.width, narrow.number, narrow.background }, { 40, "0", canon.colors.bg_manual })
		helpers.assert_eq(Model.compact_frame(canon, HELD, plain({ use_colors = false })).background, canon.colors.bg_manual)
		helpers.assert_eq(Model.compact_frame(canon, { wpm = "x" }, OPTS).number, "0")
		helpers.assert_eq(Model.compact_frame(canon, {}, OPTS).background, canon.colors.bg_manual)
		canon.neutral_sources.none = false
		helpers.assert_eq(Model.compact_frame(canon, nil, OPTS).background, canon.colors.bg_manual, "nothing held")
	end)

	helpers.it("(metrics-widget) draws the curve inside the panel, capped at its scale", function()
		local canon = env.canon()
		local history = {}
		for _, wpm in ipairs({ 0, 60, 240 }) do Model.push_history(canon, history, wpm + 0.5, "star") end
		helpers.assert_eq(history[1], { wpm = 0, source = "star" })
		local frame = Model.graph_frame(canon, history, HELD, OPTS)
		helpers.assert_eq({ frame.mode, frame.width, frame.height, frame.radius, frame.padding, frame.bottom },
			{ "graph", 216, 72, 10, 5, 67 })
		helpers.assert_eq({ frame.background, frame.background_alpha, frame.border, frame.border_alpha,
			frame.border_width }, { "#000000", 0.8, "#ffffff", 0.4, 1 })
		helpers.assert_eq({ frame.line, frame.line_width, frame.line_alpha, frame.fill_alpha, frame.label, frame.text,
			frame.text_size, frame.source }, { "#102030", 2, 0.8, 0.2, "61 MPM", "#ffffff", 14, "star" })
		helpers.assert_eq(frame.points, { { x = 5, y = 67 }, { x = 108, y = 45 }, { x = 211, y = 23 } })
		local one = Model.graph_frame(canon, { { wpm = 120 } }, nil, plain({ width = 110 }))
		helpers.assert_eq({ one.width, one.points, one.label }, { 110, { { x = 5, y = 23 } }, "0 MPM" })
		helpers.assert_eq(Model.graph_frame(canon, { { wpm = 0 }, { wpm = 0 } }, nil, plain({ width = 110 })).points[2].x, 105)
	end)

	helpers.it("(metrics-widget) keeps only the canon\x27s history", function()
		local canon = env.canon()
		canon.graph.history_samples = 2
		local history = {}
		for index = 1, 4 do Model.push_history(canon, history, index, "s") end
		Model.push_history(canon, history, "x", "s")
		helpers.assert_eq(history, { { wpm = 4, source = "s" }, { wpm = 0, source = "s" } })
	end)

	helpers.it("(metrics-widget) labels the menu bar and colours it only for a held source", function()
		local canon = env.canon()
		helpers.assert_eq(Model.menubar_frame(canon, HELD, OPTS), {
			label = "61 MPM", number = "61", background = "#102030", background_alpha = 0.5,
			neutral_background = "#333344", text = "#ffffff", font_size = 16, source = "star",
		})
		helpers.assert_nil(Model.menubar_frame(canon, HELD, plain({ use_colors = false })).background)
		local quiet = Model.menubar_frame(canon, nil, OPTS)
		helpers.assert_eq({ quiet.background, quiet.number, quiet.label, quiet.source }, { nil, "0", "0 MPM", "none" })
		helpers.assert_eq(Model.readout_label("x", "u"), "0 u")
		for _, case in ipairs({ { { wpm = 1 }, "none", false, true }, { { wpm = 0 }, "none", false, false },
			{ nil, "none", true, true }, { nil, "star", false, true }, { nil, "none", "yes", false },
			{ { wpm = "x" }, "none", false, false } }) do
			helpers.assert_eq(Model.menubar_visible(case[1], case[2], case[3]), case[4])
		end
	end)
end

local function icon_cases()
	helpers.it("(metrics-widget) sizes the tray icon from the canon\x27s ratios", function()
		local geometry = Model.icon_geometry(env.canon(), 100)
		near(geometry.font_px, 80, "font")
		near(geometry.gap_px, 9.6, "gap")
		near(geometry.inset_px, 4, "inset")
		near(geometry.radius_px, 20, "radius")
		near(geometry.available_px, 92, "available")
		near(geometry.min_width_scale, 0.75, "scale")
	end)

	helpers.it("(metrics-widget) narrows a wide number before it shrinks it", function()
		helpers.assert_eq({ Model.icon_text_fit(10, 20, 10, 0.5) }, { 20, 1 })
		helpers.assert_eq({ Model.icon_text_fit(20, 20, 10, 0.5) }, { 20, 0.5 })
		helpers.assert_eq({ Model.icon_text_fit(40, 20, 10, 0.5) }, { 10, 0.5 })
	end)

	helpers.it("(metrics-widget) centres each digit on whole pixels", function()
		local function layout(widths, gap, height, side, available, scale)
			return Model.icon_digit_layout(widths, gap, height, side, available or side, scale or 0.5)
		end
		helpers.assert_eq(layout({ 4, 4 }, 2, 10, 16), { top = 3, height = 10, scale_y = 1, lefts = { 3, 9 },
			widths = { 4, 4 } })
		local odd = layout({ 4 }, 0, 9, 16)
		helpers.assert_eq({ odd.height, odd.top, odd.lefts, odd.widths }, { 8, 4, { 6 }, { 4 } })
		helpers.assert_eq(layout({ 4 }, 0, 9.5, 16).height, 10, "nearest of the two even heights")
		helpers.assert_eq(layout({ 4 }, 0, 40, 16).height, 14, "two pixels short of the side")
		helpers.assert_eq(layout({ 4 }, 0, 40, 15).height, 13)
		helpers.assert_eq(layout({ 1 }, 0, 0.2, 16).height, 2)
		helpers.assert_eq(layout({ 1 }, 0, 0.2, 15).height, 1)
		local thin = layout({ 0.01, 0.01 }, 0, 10, 16)
		helpers.assert_eq({ thin.widths, thin.lefts }, { { 1, 1 }, { 6, 8 } }, "a digit and a gap keep a column")
		local wide = layout({ 10, 10 }, 2, 10, 16, 12, 0.5)
		local row = wide.widths[1] + wide.widths[2] + (wide.lefts[2] - wide.lefts[1] - wide.widths[1])
		helpers.assert_true(row <= 12, "the row fits: " .. row)
		helpers.assert_eq(wide.height, 10)
		helpers.assert_eq(layout({ 4, 4 }, 2, 10, 16, 10), { top = 3, height = 10, scale_y = 1, lefts = { 3, 9 },
			widths = { 4, 4 } }, "a row that just fits is left alone")
		helpers.assert_eq(layout({ 10, 10 }, 2, 10, 16, 8), { top = 4, height = 8, scale_y = 0.8, lefts = { 4, 8 },
			widths = { 3, 3 } })
		local narrow = layout({ 100, 100 }, 20, 101, 160, 120)
		helpers.assert_eq({ narrow.height, narrow.top, narrow.widths, narrow.lefts }, { 100, 30, { 54, 54 }, { 20, 85 } })
		for _, bad in ipairs({ { {}, 0, 1 }, { { 1 }, -1, 1 }, { { 1 }, 0, 0 } }) do
			helpers.assert_eq(pcall(layout, bad[1], bad[2], bad[3], 16), false)
		end
		local ok, failure = pcall(layout, { 0 }, 0, 1, 16)
		helpers.assert_true(not ok and tostring(failure):find("a digit without ink", 1, true) ~= nil, tostring(failure))
		ok, failure = pcall(layout, {}, 0, 1, 16)
		helpers.assert_true(not ok and tostring(failure):find("invalid measures", 1, true) ~= nil, tostring(failure))
	end)
end

local function visibility_cases()
	helpers.it("(metrics-widget) shows the widget only inside a typing burst", function()
		local function visible(changes)
			local ctx = { now_s = 10, last_input_s = 9, idle_hide_s = 2 }
			for key, value in pairs(changes or {}) do ctx[key] = value end
			return Model.widget_visible(ctx)
		end
		helpers.assert_eq(visible(), true)
		helpers.assert_eq(visible({ last_input_s = 10 }), true)
		helpers.assert_eq(visible({ last_input_s = 10.5 }), false)
		helpers.assert_eq(visible({ last_input_s = 8 }), false)
		helpers.assert_eq(visible({ last_input_s = "9" }), false)
		helpers.assert_eq(visible({ last_mouse_s = 9 }), true)
		helpers.assert_eq(visible({ last_mouse_s = 9.5 }), false)
		helpers.assert_eq(visible({ last_break_s = 8.5 }), true)
		helpers.assert_eq(visible({ last_break_s = 9 }), false)
		helpers.assert_eq(visible({ last_input_s = 1, tooltip_visible = true }), true)
		helpers.assert_eq(visible({ last_input_s = 1, tooltip_visible = "yes" }), false)
	end)
end

local FULL = { x = 0, y = 0, w = 1000, h = 800 }
local VISIBLE = { x = 0, y = 20, w = 1000, h = 712 }

local function place_cases()
	helpers.it("(metrics-widget) bounds a saved size", function()
		local canon = env.canon()
		helpers.assert_eq({ Model.pill_size(canon) }, { 80, 68 })
		helpers.assert_eq({ Model.base_size(canon, "compact") }, { 80, 68 })
		helpers.assert_eq({ Model.base_size(canon, "graph") }, { 216, 72 })
		for _, case in ipairs({ { 1, 1 }, { "2", 2 }, { 0.1, 0.5 }, { 9, 3 } }) do
			helpers.assert_eq(Model.clamp_scale(canon, case[1]), case[2])
		end
		for _, bad in ipairs({ "x", 0 / 0, math.huge, -math.huge, true, {} }) do
			helpers.assert_nil(Model.clamp_scale(canon, bad))
		end
		helpers.assert_nil(Model.clamp_scale(canon, nil))
	end)

	helpers.it("(metrics-widget) sees a bottom band only when a pill would fit it", function()
		local canon = env.canon()
		local function band(height) return Model.dock_band(canon, FULL, { x = 0, y = 0, w = 1000, h = height }) end
		helpers.assert_eq(band(766), { top = 766, bottom = 800 })
		helpers.assert_nil(band(767))
		helpers.assert_nil(Model.dock_band(canon, nil, VISIBLE))
		helpers.assert_nil(Model.dock_band(canon, FULL, nil))
		local moved = Model.dock_band(canon, { x = 0, y = 100, w = 10, h = 800 }, { x = 0, y = 120, w = 10, h = 700 })
		helpers.assert_eq(moved, { top = 820, bottom = 900 })
	end)

	helpers.it("(metrics-widget) falls back to the inset corner of the visible frame", function()
		local canon = env.canon()
		canon.edit.min_scale = 2
		helpers.assert_eq(Model.corner_placement(canon, VISIBLE, "compact", "why"), { placement = "corner", reason = "why",
			x = 835, y = 591, w = 160, h = 136, scale = 2, base_width = 80 })
		canon.edit.min_scale = 0.5
		local x, y, scale = Model.default_placement(canon, FULL, VISIBLE)
		helpers.assert_eq({ x, y, scale }, { 915, 659, 1 })
		helpers.assert_eq({ Model.default_placement(canon, FULL) }, { 915, 727, 1 })
		helpers.assert_eq({ Model.default_anchor(canon, { x = 100, y = 50, w = 500, h = 400 }) }, { 515, 377 })
	end)
end

local function dock_cases()
	helpers.it("(metrics-widget) sits in the gap right of a bottom Dock, as tall as it", function()
		local canon = env.canon()
		local dock = { x = 200, y = 732, w = 600, h = 68 }
		local function place(changes, mode)
			local geometry = { full = FULL, visible = VISIBLE, dock = dock }
			for key, value in pairs(changes or {}) do geometry[key] = value end
			return Model.dock_placement(canon, geometry, mode or "compact")
		end
		helpers.assert_eq(place(), { placement = "dock_gap", reason = "bottom_dock", x = 912, y = 732, w = 80, h = 68,
			scale = 1, base_width = 80 })
		local graph = place(nil, "graph")
		near(graph.scale, 68 / 72)
		near(graph.w, 184 * 0.8)
		near(graph.x, 1000 - 8 - 184 * 0.8)
		near(graph.base_width, 184 * 0.8 / (68 / 72))
		local function reason(changes) return place(changes).reason end
		helpers.assert_eq(reason({ dock = false }), "no_dock_frame")
		for _, key in ipairs({ "x", "y", "w", "h" }) do
			for _, value in ipairs({ "1", 0 / 0, math.huge, -math.huge }) do
				local broken = { x = 200, y = 732, w = 600, h = 68, [key] = value }
				helpers.assert_eq(reason({ dock = broken }), "no_dock_frame", key)
			end
		end
		helpers.assert_eq(reason({ dock = { x = 200, y = 732, w = 0, h = 68 } }), "no_dock_frame")
		helpers.assert_eq(reason({ dock = { x = 200, y = 732, w = 600, h = 0 } }), "no_dock_frame")
		for _, away in ipairs({ { -301, 732 }, { 700, 732 }, { 200, -35 }, { 200, 766 } }) do
			helpers.assert_eq(reason({ dock = { x = away[1], y = away[2], w = 600, h = 68 } }), "dock_on_other_screen")
		end
		for _, edge in ipairs({ { -300, 732 }, { 200, -34 } }) do
			helpers.assert_true(reason({ dock = { x = edge[1], y = edge[2], w = 600, h = 68 } }) ~= "dock_on_other_screen")
		end
		helpers.assert_eq(reason({ dock = { x = 200, y = 732, w = 1, h = 68 } }), "bottom_dock")
		helpers.assert_eq(reason({ dock = { x = 200, y = 732, w = 600, h = 1 } }), "dock_height_out_of_range")
		helpers.assert_eq(reason({ visible = FULL }), "no_bottom_dock")
		helpers.assert_eq(place({ visible = false }).reason, "no_bottom_dock")
		helpers.assert_eq(reason({ dock = { x = 200, y = 595, w = 600, h = 205 } }), "dock_height_out_of_range")
		helpers.assert_eq(reason({ dock = { x = 200, y = 750, w = 600, h = 33 } }), "dock_height_out_of_range")
		for _, case in ipairs({ { 36, "graph" }, { 216, "graph" }, { 204, "compact" } }) do
			local placed = place({ dock = { x = 100, y = 800 - case[1], w = 500, h = case[1] } }, case[2])
			helpers.assert_eq({ placed.reason, placed.h }, { "bottom_dock", case[1] })
		end
		helpers.assert_eq(reason({ dock = { x = 200, y = 732, w = 725, h = 68 } }), "gap_too_small")
		near(place({ dock = { x = 200, y = 732, w = 724, h = 68 } }).w, 48)
	end)

	helpers.it("(metrics-widget) brings a saved place back onto a screen", function()
		local canon = env.canon()
		local screens = { { x = 0, y = 0, w = 1000, h = 800 }, { x = 1000, y = 100, w = 500, h = 400 } }
		local function clamp(x, y, scale) return { Model.clamp_anchor(canon, x, y, scale or 1, screens) } end
		helpers.assert_eq(clamp(10, 20), { 10, 20 })
		helpers.assert_eq(clamp(-500, -500), { 0, 0 })
		helpers.assert_eq(clamp(5000, 5000), { 920, 732 })
		helpers.assert_eq(clamp(5000, 5000, 2), { 840, 664 })
		helpers.assert_eq(clamp(960, 100), { 1000, 100 }, "the centre is on the second screen")
		helpers.assert_eq(clamp(959, 66), { 920, 66 }, "the centre on its left edge is out")
		helpers.assert_eq(clamp(960, 66), { 1000, 100 }, "its top-left corner is on it")
		helpers.assert_eq(clamp(1460, 100), { 920, 100 }, "its right edge is out")
		helpers.assert_eq(clamp(1100, 466), { 920, 466 }, "its bottom edge is out")
		helpers.assert_eq(clamp(1100, 465), { 1100, 432 })
		helpers.assert_eq({ Model.clamp_anchor(canon, -5, -6, 1, {}) }, { -5, -6 })
		helpers.assert_eq({ Model.clamp_anchor(canon, -5, -6, 1) }, { -5, -6 })
	end)
end

local function edit_cases()
	helpers.it("(metrics-widget) scales every length and keeps the input", function()
		local input = { width = 2, height = 3, radius = 4, number_font_size = 5, unit_font_size = 6, height_number = 7,
			strip_y = 8, height_unit = 9, padding = 10, bottom = 11, border_width = 12, line_width = 13, text_size = 14,
			alpha = 0.5, points = { { x = 1, y = 2 } } }
		local out = Model.scale_frame(input, 2)
		for key, value in pairs(input) do
			if type(value) == "number" and key ~= "alpha" then helpers.assert_eq(out[key], value * 2, key) end
		end
		helpers.assert_eq({ out.alpha, out.scale, out.points, input.points, input.width },
			{ 0.5, 2, { { x = 2, y = 4 } }, { { x = 1, y = 2 } }, 2 })
		helpers.assert_eq(Model.scale_frame(out, 3).scale, 6)
		helpers.assert_nil(Model.scale_frame({ width = "x" }, 2).points)
	end)

	helpers.it("(metrics-widget) anchors the graph by the pill\x27s bottom-right corner", function()
		local canon = env.canon()
		local graph = { mode = "graph", width = 216, height = 72, scale = 2 }
		helpers.assert_eq({ Model.frame_origin(canon, graph, 500, 400) }, { 444, 464 })
		helpers.assert_eq({ Model.anchor_from_origin(canon, graph, 444, 464) }, { 500, 400 })
		local bare = { mode = "graph", width = 216, height = 72 }
		helpers.assert_eq({ Model.frame_origin(canon, bare, 500, 400) }, { 364, 396 })
		helpers.assert_eq({ Model.anchor_from_origin(canon, bare, 364, 396) }, { 500, 400 })
		local pill = { mode = "compact", width = 40, height = 68 }
		helpers.assert_eq({ Model.frame_origin(canon, pill, 1, 2) }, { 1, 2 })
		helpers.assert_eq({ Model.anchor_from_origin(canon, pill, 3, 4) }, { 3, 4 })
	end)

	helpers.it("(metrics-widget) swings a simulated speed inside the canon", function()
		local canon = env.canon()
		for _, case in ipairs({ { 0, 1 }, { 1.3, 2 }, { 4, 3 }, { 7.7, 4 } }) do
			local phase = 2 * math.pi * case[1] / 9
			local wave = 0.6 * math.sin(phase) + 0.3 * math.sin(phase * 2.7 + 1) + 0.1 * math.sin(phase * 7.3 + 2)
			helpers.assert_eq(Model.simulated_wpm(canon, case[1]), math.floor(60 + 25 * wave + 0.5), tostring(case[2]))
		end
		canon.edit.simulation_center_wpm = -100
		helpers.assert_eq(Model.simulated_wpm(canon, 0), 0)
	end)

	helpers.it("(metrics-widget) lays out the placing surface and its hits", function()
		local canon = env.canon()
		local style = Model.edit_style(canon)
		helpers.assert_eq({ style.bar_background, style.button_background, style.text_color, style.outline_color,
			style.bar_height }, { "#000000", "#0055cc", "#ffffff", "#ffffff", 22 })
		style.bar_height = 1
		helpers.assert_eq(canon.edit.bar_height, 22)
		local layout = Model.edit_layout(canon, { width = 40, height = 68 })
		helpers.assert_eq(layout, { width = 72, height = 90, frame_x = 32, frame_y = 22,
			bar = { x = 0, y = 0, w = 72, h = 22 }, button = { x = 2, y = 2, w = 68, h = 18 },
			grip = { x = 58, y = 76, w = 14, h = 14 } })
		for _, case in ipairs({ { 2, 2, "done" }, { 69, 19, "done" }, { 1, 2, "move" }, { 2, 1, "move" }, { 70, 2, "move" },
			{ 2, 20, "move" }, { 58, 76, "resize" }, { 71, 89, "resize" }, { 57, 76, "move" }, { 72, 76, "move" },
			{ 58, 90, "move" } }) do
			helpers.assert_eq(Model.edit_hit(layout, case[1], case[2]), case[3], case[1] .. "," .. case[2])
		end
	end)

	helpers.it("(metrics-widget) grows the pill by the larger move of the grip", function()
		local canon = env.canon()
		near(Model.resize_scale(canon, 1, 40, 0), 1.5)
		near(Model.resize_scale(canon, 1, 0, 34), 1.5)
		near(Model.resize_scale(canon, 2, -40, -68), 1.5)
		near(Model.resize_scale(canon, 2, -100, 0), 2)
		near(Model.resize_scale(canon, 1, 900, 0), 3)
		near(Model.resize_scale(canon, 1, -900, -900), 0.5)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { canon = function() -> a fresh decoded wpm_widget constants }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Model = require("metrics.engine.wpm_widget_model")
	helpers.describe("WPM readout geometry (metrics-widget)", function()
		frame_cases()
		icon_cases()
		visibility_cases()
		place_cases()
		dock_cases()
		edit_cases()
	end)
end

return M
