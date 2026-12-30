--- tests/unit/core/ui/tooltip_behaviour/surface/test_renderer_repeated_rows.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Repeated Rows And Reports
--- DESCRIPTION:
--- Proves that a chip drawn by one stack is gone from the next one of the same
--- length, how each row of a stack rounds, and that a visibility status which
--- raises is reported as unread rather than as a wrong answer.
---
--- WHY:
--- The elements of the canvas are reused, so what one stack drew stays until the
--- next one takes it away: a leftover chip names the category of another row.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_renderer_world")

helpers.describe("tooltip renderer rows: two stacks of one length", function()
	helpers.it("takes the chip away with the glyph", function()
		World.run(nil, function(renderer, world)
			renderer.render_stacked({ { text = "out", glyph = "g" } }, {})
			local canvas = world.canvases[2]
			helpers.assert_eq({ canvas[3].action, canvas[4].action }, { "fill", "fill" })
			renderer.render_stacked({ { text = "out" } }, {})
			helpers.assert_eq({ canvas[3].action, canvas[4].action }, { "skip", "skip" })
		end)
	end)

	helpers.it("caps the inner corners of the end rows and no others", function()
		World.run(nil, function(renderer)
			helpers.assert_eq(renderer._row_corner_plan(1, 1), { rounded = true, cap = "none" })
			helpers.assert_eq(renderer._row_corner_plan(1, 3), { rounded = true, cap = "bottom" })
			helpers.assert_eq(renderer._row_corner_plan(2, 3), { rounded = false, cap = "none" })
			helpers.assert_eq(renderer._row_corner_plan(3, 3), { rounded = true, cap = "top" })
		end)
	end)
end)

helpers.describe("tooltip renderer surface: an unreadable status", function()
	helpers.it("is reported as unread, for a hide and for a show", function()
		World.run(nil, function(renderer, world)
			world.canvases[1].isShowing = function() error("native", 0) end
			helpers.assert_eq(renderer.hide(), false)
			helpers.assert_eq(world.errors[1][2], "Failed to verify hidden %s: %s.")
			world.errors = {}
			helpers.assert_eq(renderer.render({ preds = "text" }, {}), false)
			helpers.assert_eq(world.errors[1][2], "Failed to verify visible %s: %s.")
		end)
	end)
end)

return true
