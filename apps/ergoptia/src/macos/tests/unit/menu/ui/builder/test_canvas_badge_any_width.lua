--- tests/unit/menu/ui/builder/test_canvas_badge_any_width.lua

--- ==============================================================================
--- MODULE: Canvas Badge In A Menu Of Any Width
--- DESCRIPTION:
--- Sweeps the measured widths a real menu can have, whatever its rows were
--- estimated at: the header pill stands in the middle, inside its own image, and
--- the image never widens the menu.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.canvas_badge"

--- Runs a body over a fresh badge that only computes.
--- @param body function Receives (badge, take), take returning the log lines.
local function with_badge(body)
	local recorder = Recorder.new("canvas_badge")
	Recorder.with_modules({ MODULE }, { ["core.logger.engine.logger"] = recorder.logger },
		function() body(require(MODULE), recorder.take) end)
end

helpers.describe("canvas badge: a menu of any width", function()
	-- Issue 122: a 459-point menu whose rows were estimated at 206 points kept
	-- a 227-point image, and its pill stood 18 points left of the middle.
	helpers.it("issue-122: reaches the middle of a menu of any measured width without widening the menu", function()
		with_badge(function(badge, take)
			local columns = badge.menu_columns()
			for menu_w = 160, 2000, 13.5 do
				for _, widest in ipairs({ 0, 40, 100 }) do
					local g = badge.layout(widest, true, 58, menu_w)
					local offset = columns.left + g.pill_x + g.pill_w / 2 - menu_w / 2
					helpers.assert_true(math.abs(offset) < 1e-9, "centered at " .. menu_w)
					helpers.assert_true(g.pill_x + g.pill_w <= g.canvas_w, "the image holds the pill at " .. menu_w)
					helpers.assert_true(columns.left + g.canvas_w + columns.trailing <= menu_w + 1,
						"the image stays inside the title column at " .. menu_w)
				end
			end
			helpers.assert_eq(take(), {})
		end)
	end)
end)
