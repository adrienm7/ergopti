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
		local done, count = {}, 0
		for name, action in pairs(Pointer.ACTIONS) do
			count = count + 1
			done[name] = action.wheel and ("wheel " .. action.wheel) or (action.button .. " x" .. action.count)
		end
		helpers.assert_eq(count, 8)
		helpers.assert_eq(done.left_click, "left x1")
		helpers.assert_eq(done.middle_click, "middle x1")
		helpers.assert_eq(done.right_click, "right x1")
		helpers.assert_eq(done.double_click, "left x2")
		for _, direction in ipairs({ "up", "down", "left", "right" }) do
			helpers.assert_eq(done["scroll_" .. direction], "wheel " .. direction)
		end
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
		-- A screen origin between two pixels, as a scaled display reports it.
		x, y = Zones.center({ x = 0.5, y = 0.5, w = 10, h = 10 }, 20, 20)
		helpers.assert_eq({ x, y }, { 0, 0 })
	end)
end)
