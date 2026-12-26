--- tests/unit/ai/ui/menu/backend/test_panel_overtaken_label.lua

--- ==============================================================================
--- MODULE: Backend Label Retry Overtaken By The Stop Terminal
--- DESCRIPTION:
--- The label is the last thing a rollback still owes. The MLX stop terminal fires
--- again while the next selection retries it, and publishes: that selection must
--- stop there instead of switching the backend a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.backend_panel_world")

helpers.describe("backend panel label retry", function()
	helpers.it("does not start the next selection once the terminal published", function()
		World.run({ backend = "mlx" }, function(world, panel)
			world.build()
			helpers.assert_eq(world.click("api"), true)
			world.results.update_menu = { false }
			world.results.set_label = { "ok", false }
			helpers.assert_eq(world.terminal(), false)
			helpers.assert_eq(panel.scope_idle(), false, "the label is still owed")
			world.forget()
			local published, length
			world.hooks.set_label = function()
				if published ~= nil then return end
				published = false
				world.runtime = "api"
				published = world.terminal()
				length = #world.journal
			end
			helpers.assert_eq(world.click("ollama"), false)
			helpers.assert_eq(published, true)
			helpers.assert_eq(#world.journal, length, "nothing follows the publication")
			helpers.assert_eq(world.state.llm_backend, "api")
			helpers.assert_eq(panel.scope_idle(), true)
		end)
	end)
end)
