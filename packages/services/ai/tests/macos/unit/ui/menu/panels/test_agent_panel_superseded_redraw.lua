--- tests/unit/ai/ui/menu/panels/test_agent_panel_superseded_redraw.lua

--- ==============================================================================
--- MODULE: AI Agent Choice Replaced While Its Menu Redraws
--- DESCRIPTION:
--- A verdict redraws the menu before it offers the download. A redraw that
--- replaces the choice ends that verdict: nothing is offered, and no warning
--- claims the offer failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.ui.agent_panel_fixture")

local with_panel, base_state, row_starting = fixture.with_panel, fixture.base_state, fixture.row_starting

helpers.describe("AI agent choice replaced while its menu redraws", function()
	helpers.it("offers nothing and reports no failed offer", function()
		local state = base_state()
		with_panel(state, function(_, world)
			local warnings = {}
			local logger = helpers.make_logger_stub()
			logger.warn = function(_, message) warnings[#warnings + 1] = message end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["ai.engine.ollama.local_model_offer"] = nil
			require("ai.engine.ollama.local_model_offer").set_installer(function() return true end)

			local Panel = require("ai.ui.menu.panels.agent_panel")
			local ctx = { state = state, settings_mgr = {
				apply_setting_transaction = function(options)
					state[options.key] = options.value
					return true
				end,
			} }
			ctx.update_menu = function()
				world.menu_updates = world.menu_updates + 1
				state.llm_agent_system2 = "cerebras"
			end
			local function choose(label)
				local system = row_starting(Panel.build(ctx).submenu, "🧠")
				return row_starting(system.menu, label).fn()
			end

			world.listed = { ["qwen2.5:7b"] = true }
			helpers.assert_eq(choose("Local"), true)
			world.verifications[1].on_result(false)

			helpers.assert_eq(world.menu_updates, 1)
			helpers.assert_eq(#world.alerts, 0)
			helpers.assert_eq(warnings, {})
		end)
	end)
end)
