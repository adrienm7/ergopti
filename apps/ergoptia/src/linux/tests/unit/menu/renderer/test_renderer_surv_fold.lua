--- tests/unit/menu/renderer/test_renderer_surv_fold.lua

--- ==============================================================================
--- MODULE: Tall Menu Folding With Reason Rows (Linux)
--- DESCRIPTION:
--- A reason row stays in the chunk of the row it explains. That makes a chunk
--- longer than its share, which the fold has to handle: a run of two can still
--- shrink, and a long chunk is folded again without folding itself for ever.
--- ==============================================================================

local h = require("tests.helpers")
local Renderer = require("menu.engine.renderer")

local function row(title) return { title = title } end
local function reason(text) return { title = "    " .. text, disabled = true } end

h.describe("folding a tall menu whose rows carry reasons", function()
	h.it("folds a run of two when the second row is the reason of the first", function()
		local first, why, bar, last = row("Aa"), reason("why"), row("-"), row("Bb")
		h.assert_eq(Renderer.fold_tall_menus({ first, why, bar, last }, 2),
			{ { title = "Aa … why", menu = { first, why } }, bar, last })
	end)

	h.it("folds a chunk its reasons made too long, and stops once a chunk is the whole list", function()
		local a, r1, r2, b, c = row("Aa"), reason("one"), reason("two"), row("Bb"), row("Cc")
		h.assert_eq(Renderer.fold_tall_menus({ a, r1, r2, b, c }, 2), {
			{ title = "Aa … two", menu = { { title = "Aa … two", menu = { a, r1, r2 } } } },
			{ title = "Bb … Cc", menu = { b, c } },
		})
	end)
end)
