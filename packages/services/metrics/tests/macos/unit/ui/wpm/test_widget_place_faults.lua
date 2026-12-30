--- tests/unit/metrics/ui/wpm/test_widget_place_faults.lua

--- ==============================================================================
--- MODULE: WPM Widget, Where It Can And Cannot Be Drawn
--- DESCRIPTION:
--- A widget that lost its shared settings must say it did not start, not pretend
--- to run with nothing on screen. A widget the user placed on one of several
--- displays stays there, and the log explains the place it chose by itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local X, Y = "wpm_widget.pos_x", "wpm_widget.pos_y"

local function lines_of(level)
	local lines = {}
	package.loaded["core.logger.engine.logger"][level] = function(_, template, ...)
		lines[#lines + 1] = select("#", ...) > 0 and string.format(template, ...) or template
	end
	return lines
end

helpers.describe("WPM widget: without its shared settings", function()
	helpers.it("does not start, crashes on nothing and leaves nothing running", function()
		with_widget(function(_, state)
			package.loaded["core.fs.engine.paths"].shared = function() return nil end
			package.loaded["metrics.ui.wpm.widget"] = nil
			local widget = require("metrics.ui.wpm.widget")
			local errors = lines_of("error")
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq(errors, {}, "the missing file was already reported")
			helpers.assert_eq(widget.is_running(), false)
			helpers.assert_eq(#state.canvases, 0)
			helpers.assert_eq({ state.timers[1].active, state.taps[1].enabled }, { false, false })
			-- The rows of the menu that place the widget stay harmless.
			widget.reset_position()
			widget._save_placement()
			helpers.assert_eq({ state.stored, state.deleted }, { {}, {} })
		end)
	end)
end)

helpers.describe("WPM widget: on several displays", function()
	local DISPLAYS = { { x = 1600, y = 0, w = 1000, h = 800 }, { x = 2600, y = 0, w = 1000, h = 800 } }
	for _, place in ipairs({ { "2000", "100" }, { "3000", "100" }, { "400", "300" } }) do
		helpers.it("stays where it was put, at " .. place[1] .. "," .. place[2], function()
			with_widget(function(widget, state)
				state.screens = DISPLAYS
				helpers.assert_true(widget.start(false))
				local frame = state.canvases[1].current_frame
				helpers.assert_eq({ frame.x, frame.y }, { tonumber(place[1]), tonumber(place[2]) })
			end, { [X] = place[1], [Y] = place[2] })
		end)
	end

	helpers.it("is drawn when macOS lists no display", function()
		with_widget(function(widget, state)
			hs.screen.allScreens = function() return nil end
			helpers.assert_eq(widget.start(false), true)
			local frame = state.canvases[1].current_frame
			helpers.assert_eq({ frame.x, frame.y }, { 400, 300 })
		end, { [X] = "400", [Y] = "300" })
	end)
end)

helpers.describe("WPM widget: the place it chose by itself", function()
	local PLACE = "WPM widget default place: "
	for _, case in ipairs({
		{ name = "in the corner without a Dock", graph = false, said = "corner (no_dock_frame) at 1515,927, 80 x 68, compact mode — Dock frame: " },
		{ name = "in the corner with its graph", graph = true, said = "corner (no_dock_frame) at 1379,923, 216 x 72, graph mode — Dock frame: " },
	}) do
		helpers.it("is explained in the log: " .. case.name, function()
			with_widget(function(widget)
				local said = lines_of("info")
				helpers.assert_true(widget.start(case.graph))
				helpers.assert_eq(said[1]:sub(1, #PLACE + #case.said), PLACE .. case.said)
				helpers.assert_true(#said[1] > #PLACE + #case.said + 1, "the reason follows")
			end)
		end)
	end

	helpers.it("gives no reason when the Dock was read", function()
		with_widget(function(widget, state)
			state.visible_frame = { x = 0, y = 25, w = 1600, h = 895 }
			state.dock_frame = { x = 500, y = 920, w = 600, h = 80 }
			local said = lines_of("info")
			helpers.assert_true(widget.start(false))
			helpers.assert_contains(said[1], PLACE .. "dock_gap (bottom_dock) at ")
			helpers.assert_eq(said[1]:sub(-14), " compact mode.")
			helpers.assert_eq(state.canvases[1].current_frame.y, 920)
			helpers.assert_eq(state.canvases[1].current_frame.h, 80)
		end)
	end)

	-- 94 points are free beside this Dock, and a default widget takes four fifths of them.
	for _, case in ipairs({
		{ name = "is narrowed to leave room beside a long Dock", width = 75.2 },
		{ name = "keeps the size the user gave it, even beside a long Dock", width = 80, saved = { ["wpm_widget.scale"] = "1" } },
	}) do
		helpers.it(case.name, function()
			with_widget(function(widget, state)
				state.visible_frame = { x = 0, y = 25, w = 1600, h = 895 }
				state.dock_frame = { x = 100, y = 920, w = 1390, h = 80 }
				helpers.assert_true(widget.start(false))
				local canvas = state.canvases[1]
				helpers.assert_true(math.abs(canvas.current_frame.w - case.width) < 1e-6, tostring(canvas.current_frame.w))
				helpers.assert_eq(canvas.elements[1].frame.w, canvas.current_frame.w, "the drawing fills its window")
			end, case.saved)
		end)
	end

	helpers.it("is explained again each time it changes, and only then", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local said = lines_of("info")
			state.timers[1].run()
			helpers.assert_eq(#said, 0)
			state.full_frame = { x = 0, y = 0, w = 1200, h = 900 }
			for _ = 1, 3 do state.timers[1].run() end
			helpers.assert_eq(#said, 1)
			helpers.assert_true(widget.start(true))
			helpers.assert_eq(#said, 2, "the graph has its own place")
		end)
	end)
end)
