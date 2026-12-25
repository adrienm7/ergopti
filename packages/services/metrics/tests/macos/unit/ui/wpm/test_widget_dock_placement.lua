--- tests/unit/metrics/ui/wpm/test_widget_dock_placement.lua

--- ==============================================================================
--- MODULE: Regression — the WPM widget sits beside a bottom Dock, never over it
--- DESCRIPTION:
--- The default widget was sized from the whole bottom band (the full frame
--- against the visible frame) and pinned to the screen's right edge, with no
--- idea of where the Dock ends: on a 1512 x 982 MacBook with a centered Dock the
--- 216-wide graph, scaled to the band, ran over the Dock's right end and stood
--- taller than it (maintainer, 2026-12-20, v1.2.1-dev.7). The default is now
--- read from the Dock's own frame: exactly the Dock's height, its top and
--- bottom on the Dock's, inside the strip right of the Dock. A side, hidden or
--- other-screen Dock, or a strip too narrow, falls back to the visible frame's
--- corner, which no Dock covers.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local FULL = { x = 0, y = 0, w = 1600, h = 1000 }
-- A 25 px menu bar and a 70 px bottom Dock.
local DOCKED = { x = 0, y = 25, w = 1600, h = 905 }

-- A 1512 x 982 MacBook (notch menu bar 37 pt) with a centered bottom Dock, at
-- typical tile sizes: the visible frame stops at the Dock's reserved band.
local MACBOOK = { x = 0, y = 0, w = 1512, h = 982 }
local MACBOOK_DOCKS = {
	-- tile size → the Dock list's frame, centered, and the visible frame above it.
	{ tile = 36, dock = { x = 516, y = 930, w = 480, h = 50 }, visible = { x = 0, y = 37, w = 1512, h = 891 } },
	{ tile = 48, dock = { x = 381, y = 916, w = 750, h = 64 }, visible = { x = 0, y = 37, w = 1512, h = 877 } },
	{ tile = 64, dock = { x = 316, y = 898, w = 880, h = 82 }, visible = { x = 0, y = 37, w = 1512, h = 859 } },
	-- The field report: many apps, a 48 tile Dock leaving ~ 220 pt on its right.
	{ tile = 48, dock = { x = 290, y = 916, w = 1000, h = 64 }, visible = { x = 0, y = 37, w = 1512, h = 877 } },
}

local function overlaps(a, b)
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function inside(rect, outer)
	return rect.x >= outer.x - 0.5 and rect.y >= outer.y - 0.5
		and rect.x + rect.w <= outer.x + outer.w + 0.5 and rect.y + rect.h <= outer.y + outer.h + 0.5
end

local function load_canon()
	local canon
	with_widget(function(widget) canon = widget._load_shared_const().canon end)
	return canon
end

helpers.describe("WPM widget: placement beside the Dock (wpm-dock-gap-2026-12-20)", function()
	local Model = require("metrics.engine.wpm_widget_model")

	helpers.it("fills the strip right of a centered bottom Dock at its exact height", function()
		local canon = load_canon()
		for _, case in ipairs(MACBOOK_DOCKS) do
			for _, mode in ipairs({ "compact", "graph" }) do
				local p = Model.dock_placement(canon, { full = MACBOOK, visible = case.visible, dock = case.dock }, mode)
				local label = string.format("tile %d, %s", case.tile, mode)
				helpers.assert_eq(p.placement, "dock_gap", label .. ": beside the Dock")
				helpers.assert_true(math.abs(p.h - case.dock.h) <= 1, label .. ": as tall as the Dock")
				helpers.assert_true(math.abs(p.y - case.dock.y) <= 1, label .. ": its top on the Dock's top")
				helpers.assert_true(math.abs((p.y + p.h) - (case.dock.y + case.dock.h)) <= 1,
					label .. ": its bottom on the Dock's bottom")
				helpers.assert_eq(overlaps(p, case.dock), false, label .. ": never over the Dock")
				helpers.assert_true(p.x >= case.dock.x + case.dock.w + canon.dock.gap_margin,
					label .. ": the margin kept from the Dock")
				helpers.assert_true(inside(p, MACBOOK), label .. ": on the screen")
				local gap = MACBOOK.w - (case.dock.x + case.dock.w) - 2 * canon.dock.gap_margin
				helpers.assert_true(p.w <= gap * canon.dock.max_gap_fraction + 0.001,
					label .. ": no wider than its share of the strip")
				helpers.assert_true(p.w >= canon.dock.min_width, label .. ": at least the minimum width")
				helpers.assert_true(math.abs(p.base_width * p.scale - p.w) < 0.001, label .. ": the frame drawn fills it")
			end
		end
	end)

	helpers.it("falls back to the visible corner when the strip is too narrow", function()
		local canon = load_canon()
		local dock = { x = 20, y = 916, w = 1460, h = 64 }
		local visible = { x = 0, y = 37, w = 1512, h = 877 }
		for _, mode in ipairs({ "compact", "graph" }) do
			local p = Model.dock_placement(canon, { full = MACBOOK, visible = visible, dock = dock }, mode)
			helpers.assert_eq(p.placement, "corner")
			helpers.assert_eq(p.reason, "gap_too_small")
			helpers.assert_eq(overlaps(p, dock), false, mode .. ": never over the Dock")
			helpers.assert_true(inside(p, visible), mode .. ": inside the visible frame")
		end
	end)

	helpers.it("falls back to the visible corner beside a left Dock", function()
		local canon = load_canon()
		local dock = { x = 0, y = 166, w = 64, h = 650 }
		local visible = { x = 68, y = 37, w = 1444, h = 945 }
		local p = Model.dock_placement(canon, { full = MACBOOK, visible = visible, dock = dock }, "graph")
		helpers.assert_eq(p.placement, "corner")
		helpers.assert_eq(p.reason, "no_bottom_dock")
		helpers.assert_eq(p.scale, 1, "no Dock height to match: the canon size")
		helpers.assert_eq(overlaps(p, dock), false)
		helpers.assert_true(inside(p, visible))
		helpers.assert_eq(p.x + p.w, visible.x + visible.w - canon.compact.edge_margin)
		helpers.assert_eq(p.y + p.h, visible.y + visible.h - canon.compact.edge_margin)
	end)

	helpers.it("falls back to the visible corner with an auto-hidden Dock", function()
		local canon = load_canon()
		-- Hidden: the Dock reserves only its 4 pt trigger strip and sits below the screen.
		local dock = { x = 381, y = 982, w = 750, h = 64 }
		local visible = { x = 0, y = 37, w = 1512, h = 941 }
		helpers.assert_nil(Model.dock_band(canon, MACBOOK, visible))
		local p = Model.dock_placement(canon, { full = MACBOOK, visible = visible, dock = dock }, "compact")
		helpers.assert_eq(p.placement, "corner")
		helpers.assert_eq(p.scale, 1)
		helpers.assert_true(inside(p, visible))
		-- Even read on screen while hidden, the frame gives no band: still the corner.
		local shown = { x = 381, y = 914, w = 750, h = 64 }
		local q = Model.dock_placement(canon, { full = MACBOOK, visible = visible, dock = shown }, "compact")
		helpers.assert_eq(q.placement, "corner")
		helpers.assert_eq(q.reason, "no_bottom_dock")
	end)

	helpers.it("places beside the Dock only on the screen that holds it", function()
		local canon = load_canon()
		local dock = MACBOOK_DOCKS[2].dock
		local external = { x = 1512, y = -98, w = 1920, h = 1080 }
		local external_visible = { x = 1512, y = -73, w = 1920, h = 1055 }
		local p = Model.dock_placement(canon, { full = external, visible = external_visible, dock = dock }, "graph")
		helpers.assert_eq(p.placement, "corner")
		helpers.assert_eq(p.reason, "dock_on_other_screen")
		helpers.assert_true(inside(p, external_visible), "on the external screen")
		helpers.assert_eq(overlaps(p, dock), false)
		local q = Model.dock_placement(canon, { full = MACBOOK, visible = MACBOOK_DOCKS[2].visible, dock = dock }, "graph")
		helpers.assert_eq(q.placement, "dock_gap", "the MacBook's screen keeps the strip")
	end)

	helpers.it("falls back without a Dock frame and never uses the whole band", function()
		local canon = load_canon()
		local p = Model.dock_placement(canon, { full = MACBOOK, visible = MACBOOK_DOCKS[2].visible }, "graph")
		helpers.assert_eq(p.placement, "corner")
		helpers.assert_eq(p.reason, "no_dock_frame")
		helpers.assert_true(inside(p, MACBOOK_DOCKS[2].visible), "above the Dock's band")
	end)

	helpers.it("draws the widget in the strip, exactly as tall as the Dock, and logs the choice", function()
		local case = MACBOOK_DOCKS[4]
		for _, graph in ipairs({ false, true }) do
			with_widget(function(widget, state)
				local canon = widget._load_shared_const().canon
				state.full_frame, state.visible_frame, state.dock_frame = MACBOOK, case.visible, case.dock
				helpers.assert_true(widget.start(graph))
				local frame = state.canvases[1].current_frame
				helpers.assert_true(math.abs(frame.h - case.dock.h) <= 1, "as tall as the Dock")
				helpers.assert_true(math.abs(frame.y - case.dock.y) <= 1, "aligned on the Dock's top")
				helpers.assert_eq(overlaps(frame, case.dock), false, "never over the Dock")
				helpers.assert_true(inside(frame, MACBOOK))
				helpers.assert_eq(state.dock_timeout, widget._load_shared_const().dock_ax_timeout_s)
				local logged = false
				for _, entry in ipairs(state.logs) do
					if entry.level == "info" and entry.message:find("WPM widget default place", 1, true) then logged = true end
				end
				helpers.assert_true(logged, "the placement is logged")
				helpers.assert_true(canon.dock.gap_margin >= 0)
				helpers.assert_true(widget.stop())
			end)
		end
	end)

	helpers.it("reads the Dock again when the screen geometry changes, not on every refresh", function()
		with_widget(function(widget, state)
			state.full_frame, state.visible_frame, state.dock_frame = MACBOOK, MACBOOK_DOCKS[2].visible, MACBOOK_DOCKS[2].dock
			helpers.assert_true(widget.start(false))
			local reads = state.dock_reads
			state.timers[1].run()
			helpers.assert_eq(state.dock_reads, reads, "the same screen reuses the frame")
			-- The Dock grew (tile size 64): the visible frame changed.
			state.visible_frame, state.dock_frame = MACBOOK_DOCKS[3].visible, MACBOOK_DOCKS[3].dock
			state.timers[1].run()
			helpers.assert_eq(state.dock_reads, reads + 1, "a new geometry reads the Dock again")
			local frame = state.canvases[1].current_frame
			helpers.assert_true(math.abs(frame.h - MACBOOK_DOCKS[3].dock.h) <= 1, "and follows its height")
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("keeps the canon size in the visible corner beside a side Dock", function()
		with_widget(function(widget, state)
			local pill_w, pill_h = Model.pill_size(widget._load_shared_const().canon)
			local canon = widget._load_shared_const().canon
			-- A 70 px Dock on the right: the visible frame stops short of it.
			local right_dock = { x = 0, y = 25, w = 1530, h = 975 }
			state.full_frame, state.visible_frame = FULL, right_dock
			state.dock_frame = { x = 1534, y = 200, w = 64, h = 600 }
			helpers.assert_true(widget.start(false))
			local frame = state.canvases[1].current_frame
			helpers.assert_eq(frame.w, pill_w, "no bottom band: the canon width")
			helpers.assert_eq(frame.h, pill_h, "and the canon height")
			helpers.assert_eq(frame.x + frame.w, 1530 - canon.compact.edge_margin, "clear of the side Dock")
			helpers.assert_eq(frame.y + frame.h, 1000 - canon.compact.edge_margin)
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("keeps a pill with no Dock frame above the bottom band", function()
		with_widget(function(widget, state)
			state.full_frame, state.visible_frame = FULL, DOCKED
			helpers.assert_true(widget.start(false))
			local frame = state.canvases[1].current_frame
			helpers.assert_true(frame.y + frame.h <= DOCKED.y + DOCKED.h, "never down in the Dock's band")
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("draws the edit chrome in colors the widget already has", function()
		local Model = require("metrics.engine.wpm_widget_model")
		with_widget(function(widget)
			local canon = widget._load_shared_const().canon
			local style = Model.edit_style(canon)
			helpers.assert_eq(style.bar_background, canon.graph.background)
			helpers.assert_eq(style.button_background, canon.colors.bg_manual)
			helpers.assert_eq(style.text_color, canon.colors.text_active)
			helpers.assert_eq(style.outline_color, canon.colors.text_active)
			helpers.assert_nil(canon.edit.bar_background, "the canon's [edit] holds no color of its own")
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

do
	local function canon()
		local path = require("core.fs.engine.paths").shared("metrics/data/wpm_widget/constants.toml")
		local handle = assert(io.open(path, "rb"), "cannot open " .. path)
		local text = handle:read("*a")
		handle:close()
		return require("core.text.engine.toml_codec").decode(text)
	end
	require("tests.lua.metrics.wpm_widget_canon_contract").register(require("tests.helpers"), { canon = canon })
	require("tests.lua.metrics.wpm_widget_geometry_contract").register(require("tests.helpers"), { canon = canon })
end
