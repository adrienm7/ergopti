--- tests/unit/ai/ui/menu/panels/test_agent_panel_row_states.lua

--- ==============================================================================
--- MODULE: AI Agent Menu Row States And Stale Verdicts
--- DESCRIPTION:
--- What a System shows when its model is installed, when it was never stored and
--- when its Off row is refused, and what a verdict for a replaced choice does.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.ui.agent_panel_fixture")

local with_panel, base_state, row_starting = fixture.with_panel, fixture.base_state, fixture.row_starting

local function system(build, icon) return row_starting(build().submenu, icon) end

helpers.describe("AI agent menu row states", function()
	helpers.it("keeps the model row of an installed model enabled and named", function()
		local state = base_state()
		state.llm_agent_system2 = "local|a1"
		with_panel(state, function(build, world)
			world.listed = { a1 = true }
			local row = row_starting(system(build, "🧠").menu, "Model")
			helpers.assert_true(row.disabled ~= true)
			helpers.assert_contains(row.title, "a1")
		end)
	end)

	helpers.it("shows a System never stored as Off", function()
		local state = base_state()
		state.llm_agent_system2 = nil
		with_panel(state, function(build)
			helpers.assert_eq(system(build, "🧠").title, "🧠 System 2 (thorough): Off")
		end)
	end)

	helpers.it("offers no choice of a System whose Off row is refused", function()
		with_panel(base_state(), function(build)
			local Manifest = require("menu.engine.manifest_menu")
			local real = Manifest.check_row
			Manifest.check_row = function(key, ...)
				if key == "agent_system_controls" then return nil end
				return real(key, ...)
			end
			local ok, row = pcall(system, build, "🧠")
			Manifest.check_row = real
			helpers.assert_true(ok, tostring(row))
			helpers.assert_true(row == nil or row.menu == nil or #row.menu == 0)
		end)
	end)

	helpers.it("does not redraw the menu for a verdict on a replaced choice", function()
		with_panel(base_state(), function(build, world)
			world.listed = { ["qwen2.5:7b"] = true }
			helpers.assert_eq(row_starting(system(build, "🧠").menu, "Local").fn(), true)
			helpers.assert_eq(row_starting(system(build, "🧠").menu, "Cerebras").fn(), true)
			world.verifications[1].on_result(false)
			helpers.assert_eq(world.menu_updates, 0)
			helpers.assert_eq(#world.alerts, 0)
		end)
	end)
end)
