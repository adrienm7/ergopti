--- tests/unit/core/ui/tooltip/test_layout_geometry.lua

--- ==============================================================================
--- MODULE: Tooltip Layout Boundaries (Linux)
--- DESCRIPTION:
--- Exact positions of the three anchor kinds on an offset screen: the flip
--- thresholds, the default caret height and the final clamp.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layout = require("core.ui.engine.tooltip.layout")

local frame = { x = 1000, y = 500, w = 800, h = 600 } -- right 1800, bottom 1100
local canvas = { w = 100, h = 40 }
local opts = { caret_offset_x = 3, caret_offset_y = 5, window_offset_y = 7, screen_margin = 10 }

local function at(anchor) return Layout.compute_position(anchor, canvas, frame, opts) end

helpers.describe("tooltip position", function()
	helpers.it("goes below and right of the caret, its height included", function()
		helpers.assert_eq(at({ type = "caret", x = 1200, y = 700, h = 20 }), { x = 1203, y = 725 })
		helpers.assert_eq(at({ type = "caret", x = 1200, y = 700 }), { x = 1203, y = 705 })
	end)

	helpers.it("flips above the caret only past the bottom margin", function()
		-- y = caret.y + 20 + 5; fits while y + 40 <= 1100 - 10, so y <= 1050.
		helpers.assert_eq(at({ type = "caret", x = 1200, y = 1025, h = 20 }), { x = 1203, y = 1050 })
		helpers.assert_eq(at({ type = "caret", x = 1200, y = 1026, h = 20 }), { x = 1203, y = 981 })
	end)

	helpers.it("centres under an input box and flips above past the screen bottom", function()
		helpers.assert_eq(at({ type = "input_box", x = 1200, y = 700 }), { x = 1150, y = 707 })
		-- y = 1053 + 7 = 1060: the box fits exactly, then the clamp keeps the margin.
		helpers.assert_eq(at({ type = "input_box", x = 1200, y = 1053 }), { x = 1150, y = 1050 })
		-- one unit lower it flips: 1054 - 40 - 7 = 1007.
		helpers.assert_eq(at({ type = "input_box", x = 1200, y = 1054 }), { x = 1150, y = 1007 })
	end)

	helpers.it("centres at the bottom without a usable anchor", function()
		local expected = { x = 1350, y = 1053 - 10 + 10 }
		expected.y = 1050
		for _, anchor in ipairs({ false, {}, { x = "3", y = 0, type = "caret" }, "anchor" }) do
			helpers.assert_eq(at(anchor or nil), expected)
		end
		local tall = { x = 1000, y = 500, w = 800, h = 600 }
		helpers.assert_eq(Layout.compute_position(nil, canvas, tall,
			{ window_offset_y = 100, screen_margin = 10 }), { x = 1350, y = 960 })
	end)

	helpers.it("clamps inside the margins on all four sides", function()
		helpers.assert_eq(at({ type = "caret", x = 0, y = 0, h = 1 }), { x = 1010, y = 510 })
		helpers.assert_eq(at({ type = "caret", x = 5000, y = 900, h = 1 }), { x = 1690, y = 906 })
		helpers.assert_eq(at({ type = "caret", x = 1200, y = 9000, h = 1 }), { x = 1203, y = 1050 })
	end)
end)
