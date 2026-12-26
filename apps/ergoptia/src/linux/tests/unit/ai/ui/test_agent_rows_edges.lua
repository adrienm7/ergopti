--- tests/unit/ai/ui/test_agent_rows_edges.lua

--- ==============================================================================
--- MODULE: AI Agent Tray Rows Edges
--- DESCRIPTION:
--- Clicks the rows of the agent submenu in states that leave them nothing to do:
--- a system that is off, an unusable stored application, an engine without the
--- mode switch and a blank typed application.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.ui.agent_rows_world").with

helpers.describe("agent rows: nothing to do", function()
	helpers.it("asks no model name for a system that is off", function()
		with_world(function(w)
			w.build()
			local model_row = w.system2.menu[#w.system2.menu]
			model_row.fn()
			helpers.assert_eq(w.prompts, {})
			helpers.assert_eq(w.errors, {})
		end)
	end)

	helpers.it("still builds over a stored application that names nothing", function()
		with_world(function(w)
			w.apps = { "" }
			helpers.assert_true(w.build() ~= nil)
		end)
	end)

	helpers.it("answers false to a mode an engine cannot switch", function()
		with_world(function(w)
			w.llm.set_agent_mode = nil
			w.build()
			helpers.assert_eq(w.mode_row.menu[1].fn(), false)
			helpers.assert_eq(w.redraws, 0)
		end)
	end)

	helpers.it("offers no removal while nothing is excluded", function()
		with_world(function(w)
			w.apps = {}
			w.build()
			local listed = #w.excluded.menu
			w.apps = { "editor" }
			w.build()
			helpers.assert_true(#w.excluded.menu > listed)
		end)
	end)
end)
