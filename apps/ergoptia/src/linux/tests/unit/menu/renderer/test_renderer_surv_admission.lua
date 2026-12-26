--- tests/unit/menu/renderer/test_renderer_surv_admission.lua

--- ==============================================================================
--- MODULE: Renderer Admission Refusals (Linux)
--- DESCRIPTION:
--- Declarations the shared renderer must refuse outright: one that cannot be
--- verified again, one replaced under a retained composer, and native rows
--- under keys that are not positions.
--- ==============================================================================

local h = require("tests.helpers")
local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

h.describe("renderer admission", function()
	h.it("hands out no separator receiver for a declaration that never verifies", function()
		-- A value unequal to itself can never match the captured snapshot.
		local renderer = Fixture.bind({ top_level = { { id = "---" }, { id = "x", weight = 0 / 0 } } })
		local receive, declared = renderer.top_level_separator_receiver()
		h.assert_nil(receive)
		h.assert_nil(declared)
	end)

	h.it("refuses to compose once the declaration list was replaced, even by the same records", function()
		local record = { type = "native_content", id = "rows", kind = "rows", target = true }
		local root = { menu = { record } }
		local renderer = Fixture.bind(root)
		local compose = renderer.native_composition("menu")
		root.menu = { record }
		h.assert_eq(compose({ rows = {} }), false)
	end)

	h.it("refuses native child rows under a name instead of a position, without raising", function()
		local renderer = Fixture.bind({})
		local ok, rows = pcall(renderer.native_child_rows, { first = { title = "X" } })
		h.assert_true(ok)
		h.assert_nil(rows)
	end)
end)
