--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_hotstring_hide_during_draw.lua

--- ==============================================================================
--- MODULE: Hotstring Rows Hidden While Drawn
--- DESCRIPTION:
--- A forced hide that ran from inside the native drawing of the rows was undone
--- by the end of that drawing: the stack was marked visible again, with no
--- watcher and no deadline left to dismiss it (stacked-hide-during-draw).
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")

local STACKS = {
	["one shared delay"] = { { text = "a", duration = 2, lease_token = "a" }, { text = "b", duration = 2 } },
	["a delay for each row"] = { { text = "a", duration = 1.25, lease_token = "a" }, { text = "b", duration = 3.25 } },
}

helpers.describe("hotstring tooltip rows (stacked-hide-during-draw)", function()
	for name, rows in pairs(STACKS) do
		helpers.it("stay hidden after a forced hide during their drawing, with " .. name, function()
			World.run(World.HOTSTRING, function(owner, world)
				World.once(world, "render_stacked", function() owner.hide_forced() end)
				helpers.assert_eq(owner.show_stacked(rows, true), false)
				helpers.assert_eq({ owner.is_visible(), owner.has_visible_rows(), owner.has_visible_lease("a") },
					{ false, false, false })
				helpers.assert_eq({ #world.listening(), #world.armed(), world.renderer.shown.stacked }, { 0, 0, nil })
				helpers.assert_eq(owner.show_stacked(rows, true), true, "the next stack is drawn as usual")
				helpers.assert_eq({ owner.is_visible(), owner.has_visible_lease("a") }, { true, true })
			end)
		end)

		helpers.it("stay hidden after a forced hide during a rebuild, with " .. name, function()
			World.run(World.HOTSTRING, function(owner, world)
				helpers.assert_eq(owner.show_stacked(rows, true), true)
				World.once(world, "render_stacked", function() owner.hide_forced() end)
				helpers.assert_eq(owner.show_stacked(world.drawn, true), false)
				helpers.assert_eq({ owner.is_visible(), #world.listening(), #world.armed() }, { false, 0, 0 })
			end)
		end)
	end
end)

return true
