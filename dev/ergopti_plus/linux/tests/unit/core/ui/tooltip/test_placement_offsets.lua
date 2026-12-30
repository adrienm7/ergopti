--- tests/unit/core/ui/tooltip/test_placement_offsets.lua

--- ==============================================================================
--- MODULE: Caret Placement Offsets (Linux)
--- DESCRIPTION:
--- Each of the four configured distances reaches the shared geometry under its
--- own name: the two caret offsets, the one under a window and the screen margin.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.ui.tooltip.placement"

-- Four different distances, so one read in another's place moves the window.
local STYLE = { positioning = { caret_offset_x = 3, caret_offset_y = 7, window_offset_y = 19 },
	layout = { screen_margin = 41 } }

--- Places a 400 x 300 window on a 1000 x 800 screen that starts at (100, 50).
--- @param anchor table
--- @return table position
local function placed(anchor)
	local restore = helpers.keep_loaded({ MODULE, "core.ui.ui.tooltip.preview", "core.ui.ui.tooltip.config" })
	package.loaded["core.ui.ui.tooltip.preview"] = {
		resolve_anchor = function() return anchor end,
		screen_frame = function() return { x = 100, y = 50, w = 1000, h = 800 } end,
	}
	package.loaded["core.ui.ui.tooltip.config"] = { load = function() return STYLE end }
	package.loaded[MODULE] = nil
	local ok, position = pcall(function() return require(MODULE).at_caret({ w = 400, h = 300 }) end)
	restore()
	if not ok then error(position, 0) end
	return position
end

helpers.describe("caret placement offsets", function()
	for name, case in pairs({
		["under a caret"] = { { type = "caret", x = 300, y = 200, h = 20 }, { x = 303, y = 227 } },
		["under a window's anchor, centred on it"] = { { type = "window", x = 600, y = 300, h = 0 }, { x = 400, y = 319 } },
		["inside the margin at the top left"] = { { type = "window", x = 100, y = 40, h = 0 }, { x = 141, y = 91 } },
		["inside the margin at the right"] = { { type = "caret", x = 1090, y = 200, h = 20 }, { x = 659, y = 227 } },
	}) do
		helpers.it("opens " .. name, function()
			helpers.assert_eq(placed(case[1]), case[2])
		end)
	end
end)
