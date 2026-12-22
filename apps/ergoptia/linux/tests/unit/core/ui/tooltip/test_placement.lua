--- tests/unit/core/ui/tooltip/test_placement.lua

--- ==============================================================================
--- MODULE: Caret Placement (Linux)
--- DESCRIPTION:
--- The choice list opens where the preview does: under the caret with the shared
--- offsets, above it when it does not fit, and nowhere of its own when nothing on
--- screen could be located, so the window manager centres it.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The place of a 400 x 320 window for an anchor on a 1000 x 800 screen.
local function placed(anchor)
	local name = "core.ui.ui.tooltip.preview"
	local saved = package.loaded[name]
	package.loaded[name] = { resolve_anchor = function() return anchor end,
		screen_frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end }
	package.loaded["core.ui.ui.tooltip.placement"] = nil
	local ok, position = pcall(function() return require("core.ui.ui.tooltip.placement").at_caret({ w = 400, h = 320 }) end)
	package.loaded["core.ui.ui.tooltip.placement"] = nil
	package.loaded[name] = saved
	if not ok then error(position, 0) end
	return position
end

helpers.describe("caret placement (template-choices)", function()
	helpers.it("(template-choices) a window opens under the caret, or above it near the bottom", function()
		local offsets = require("core.ui.ui.tooltip.config").load().positioning
		local under = placed({ type = "caret", x = 100, y = 200, h = 20 })
		helpers.assert_eq(under, { x = 100 + offsets.caret_offset_x, y = 220 + offsets.caret_offset_y })
		local above = placed({ type = "caret", x = 100, y = 700, h = 20 })
		helpers.assert_eq(above.y, 700 - 320 - offsets.caret_offset_y)
	end)

	helpers.it("(template-choices) an unknown caret leaves the place to the window manager", function()
		helpers.assert_eq(placed(nil), nil)
	end)
end)
