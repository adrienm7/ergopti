--- tests/unit/menu/renderer/test_renderer_survivors_boundaries_mut.lua

--- ==============================================================================
--- MODULE: Renderer Boundary and Folding Rules
--- DESCRIPTION:
--- The top-level boundary reader refuses a declaration it cannot compare with
--- itself, and a tall menu keeps a greyed row in one submenu with the line that
--- says why.
--- ==============================================================================

local h = require("tests.helpers")
local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

h.describe("renderer survivors: top-level boundaries", function()
	h.it("hands a reader over for a declaration it can compare", function()
		local renderer = Fixture.bind({ top_level = { { id = "---" }, { id = "about", weight = 1 } } })
		h.assert_type(renderer.top_level_separator_receiver(), "function")
	end)

	h.it("refuses a declaration holding a value that never equals itself", function()
		local renderer = Fixture.bind({ top_level = { { id = "---" }, { id = "about", weight = 0 / 0 } } })
		h.assert_nil(renderer.top_level_separator_receiver())
	end)
end)

h.describe("renderer survivors: folding a greyed row", function()
	h.it("folds the row together with its reason line", function()
		local Renderer = require("menu.engine.renderer")
		local greyed = { title = "Sound — Off", disabled = true }
		local reason = { title = "    Turn it on", disabled = true }
		local folded = Renderer.fold_tall_menus({ greyed, reason, { title = "-" }, { title = "B" } }, 3)
		h.assert_eq(#folded, 3, "the list is brought within its bound")
		h.assert_eq(folded[1].menu, { greyed, reason })
		h.assert_eq(folded[3], { title = "B" })
	end)

	h.it("draws a run it cannot split, a row followed by more reason lines than the bound", function()
		local Renderer = require("menu.engine.renderer")
		local rows = { { title = "Sound — Off", disabled = true } }
		for line = 1, 3 do rows[#rows + 1] = { title = "    reason " .. line, disabled = true } end
		local folded = Renderer.fold_tall_menus(rows, 2)
		h.assert_eq(#folded, 1)
		h.assert_eq(folded[1].menu, rows)
	end)
end)
