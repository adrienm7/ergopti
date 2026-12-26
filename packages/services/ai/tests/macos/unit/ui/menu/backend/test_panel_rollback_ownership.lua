--- tests/unit/ai/ui/menu/backend/test_panel_rollback_ownership.lua

--- ==============================================================================
--- MODULE: Backend Rollback Ownership Across The Runtime Restore
--- DESCRIPTION:
--- A rollback reasserts the previous runtime first. When the MLX stop terminal
--- fires again from inside that setter and publishes, the newer publication owns
--- the outcome: the stale rollback once saved the old preference over it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.backend_panel_world")

helpers.describe("backend rollback after a lost runtime restore", function()
	helpers.it("leaves every later step to the publication that replaced it", function()
		World.run({ backend = "mlx" }, function(world, panel)
			world.build()
			helpers.assert_eq(world.click("api"), true)
			world.forget()
			-- The first publication fails at the menu refresh, so it rolls back.
			world.results.update_menu = { false }
			local published, length
			world.hooks.set_backend = function(value)
				if value ~= "mlx" or published ~= nil then return end
				published = false
				world.runtime = "api"
				published = world.terminal()
				length = #world.journal
			end
			world.terminal()
			helpers.assert_eq(published, true, "the nested publication must commit")
			-- The interrupted setter itself still returns; nothing may follow it.
			helpers.assert_eq(#world.journal, length)
			helpers.assert_eq(world.state.llm_backend, "api")
			helpers.assert_eq(world.persisted, "api")
			helpers.assert_eq(panel.scope_idle(), true)
		end)
	end)
end)
