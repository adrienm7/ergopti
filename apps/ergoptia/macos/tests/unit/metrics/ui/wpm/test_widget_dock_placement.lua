--- tests/unit/metrics/ui/wpm/test_widget_dock_placement.lua

--- ==============================================================================
--- MODULE: Regression — the WPM widget's default place matches a bottom Dock
--- DESCRIPTION:
--- The default pill sat edge_margin above the screen's bottom at its canon
--- height, so a bottom Dock rose above it (maintainer, 2026-12-19). Its default
--- is now as tall as the Dock: its bottom on the Dock's bottom, its top on the
--- Dock's top, read from the screen's full frame against its visible frame. A
--- side or hidden Dock leaves no band, and the canon size applies.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local FULL = { x = 0, y = 0, w = 1600, h = 1000 }
-- A 25 px menu bar and a 70 px bottom Dock.
local DOCKED = { x = 0, y = 25, w = 1600, h = 905 }

helpers.describe("WPM widget: default place against the Dock", function()
	helpers.it("lines the pill's top and bottom up with a bottom Dock", function()
		with_widget(function(widget, state)
			local canon = widget._load_shared_const().canon
			state.full_frame, state.visible_frame = FULL, DOCKED
			helpers.assert_true(widget.start(false))
			local frame = state.canvases[1].current_frame
			helpers.assert_eq(frame.y, DOCKED.y + DOCKED.h, "the pill's top is the Dock's top")
			helpers.assert_eq(frame.y + frame.h, FULL.y + FULL.h, "the pill's bottom is the Dock's bottom")
			helpers.assert_eq(frame.x + frame.w, DOCKED.x + DOCKED.w - canon.compact.edge_margin,
				"it stays at the bottom-right, edge_margin from the side")
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("keeps the canon size inside the visible frame beside a side Dock", function()
		with_widget(function(widget, state)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			local pill_w, pill_h = Model.pill_size(canon)
			-- A 70 px Dock on the right: the visible frame stops short of it.
			local right_dock = { x = 0, y = 25, w = 1530, h = 975 }
			state.full_frame, state.visible_frame = FULL, right_dock
			helpers.assert_true(widget.start(false))
			local frame = state.canvases[1].current_frame
			helpers.assert_eq(frame.w, pill_w, "no bottom band: the canon width")
			helpers.assert_eq(frame.h, pill_h, "and the canon height")
			helpers.assert_eq(frame.x + frame.w, 1530 - canon.compact.edge_margin, "clear of the side Dock")
			helpers.assert_eq(frame.y + frame.h, 1000 - canon.compact.edge_margin)
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("treats an auto-hidden Dock's trigger strip as no Dock", function()
		local Model = require("metrics.engine.wpm_widget_model")
		with_widget(function(widget)
			local canon = widget._load_shared_const().canon
			local strip = { x = 0, y = 25, w = 1600, h = 971 } -- 4 px left by a hidden Dock
			helpers.assert_nil(Model.dock_band(canon, FULL, strip))
			local _, _, scale = Model.default_placement(canon, FULL, strip)
			helpers.assert_eq(scale, 1)
			helpers.assert_type(Model.dock_band(canon, FULL, DOCKED), "table")
		end)
	end)

	helpers.it("draws the edit chrome in colours the widget already has", function()
		local Model = require("metrics.engine.wpm_widget_model")
		with_widget(function(widget)
			local canon = widget._load_shared_const().canon
			local style = Model.edit_style(canon)
			helpers.assert_eq(style.bar_background, canon.graph.background)
			helpers.assert_eq(style.button_background, canon.colors.bg_manual)
			helpers.assert_eq(style.text_color, canon.colors.text_active)
			helpers.assert_eq(style.outline_color, canon.colors.text_active)
			helpers.assert_nil(canon.edit.bar_background, "the canon's [edit] holds no colour of its own")
			helpers.assert_eq(style.grip_size, canon.edit.grip_size)
		end)
	end)

	helpers.it("brings a place saved on an unplugged display back onto a screen", function()
		with_widget(function(widget, state)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			local pill_w, pill_h = Model.pill_size(canon)
			helpers.assert_true(widget.start(false))
			local frame = state.canvases[1].current_frame
			helpers.assert_true(frame.x >= 0 and frame.x + pill_w <= FULL.w, "x on the main screen")
			helpers.assert_true(frame.y >= 0 and frame.y + pill_h <= FULL.h, "y on the main screen")
			helpers.assert_true(widget.stop())
		end, { ["wpm_widget.pos_x"] = "3400", ["wpm_widget.pos_y"] = "200" })
	end)
end)
