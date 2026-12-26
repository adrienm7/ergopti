--- tests/unit/gestures/engine/actions/test_pointer_and_zone_actions.lua

--- ==============================================================================
--- MODULE: Pointer Actions And Window Zones
--- DESCRIPTION:
--- What each pointer action clicks or scrolls, and the rectangle each window
--- action gives the window on a screen that does not start at the origin.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pointer = require("shortcuts.engine.actions.pointer_actions")
local Zones = require("shortcuts.engine.actions.window_zones")

helpers.describe("pointer actions (pointer-and-zones)", function()
	helpers.it("each action clicks its button that many times, or turns the wheel its way", function()
		helpers.assert_eq(Pointer.ACTIONS, {
			left_click = { button = "left", count = 1 },
			middle_click = { button = "middle", count = 1 },
			right_click = { button = "right", count = 1 },
			double_click = { button = "left", count = 2 },
			scroll_up = { wheel = "up" },
			scroll_down = { wheel = "down" },
			scroll_left = { wheel = "left" },
			scroll_right = { wheel = "right" },
		})
	end)
end)

helpers.describe("window zones (pointer-and-zones)", function()
	local AREA = { x = 100, y = 40, w = 1001, h = 601 }

	helpers.it("each zone covers its part of the screen, neighbors sharing an edge", function()
		local expected = {
			snap_top = { x = 100, y = 40, w = 1001, h = 300 },
			snap_bottom = { x = 100, y = 340, w = 1001, h = 301 },
			snap_top_left = { x = 100, y = 40, w = 500, h = 300 },
			snap_top_right = { x = 600, y = 40, w = 501, h = 300 },
			snap_bottom_left = { x = 100, y = 340, w = 500, h = 301 },
			snap_bottom_right = { x = 600, y = 340, w = 501, h = 301 },
		}
		local count = 0
		for name, zone in pairs(Zones.ZONES) do
			count = count + 1
			helpers.assert_eq(Zones.place(AREA, zone), expected[name], name)
		end
		helpers.assert_eq(count, 6)
	end)

	helpers.it("centers a window, and keeps a larger one at the screen's corner", function()
		local x, y = Zones.center(AREA, 500, 300)
		helpers.assert_eq({ x, y }, { 350, 190 })
		x, y = Zones.center(AREA, 2000, 900)
		helpers.assert_eq({ x, y }, { 100, 40 })
	end)
end)
