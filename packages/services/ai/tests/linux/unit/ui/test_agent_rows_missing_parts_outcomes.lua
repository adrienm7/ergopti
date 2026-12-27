--- tests/unit/ai/ui/test_agent_rows_missing_parts_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Tray Rows Missing Parts
--- DESCRIPTION:
--- Builds the agent submenu when the shared renderer cannot draw the « Off »
--- choice, and asks for a model with a sentence that has a gap nothing fills.
--- ==============================================================================

local helpers = require("tests.helpers")
local i18n = require("core.i18n.engine.i18n")
local with_world = require("tests.support.ai.ui.agent_rows_world").with

--- Runs body with one function of a module replaced.
local function replaced(owner, name, stand_in, body)
	local held = owner[name]
	owner[name] = function(...) return stand_in(held, ...) end
	local ok, failure = pcall(body)
	owner[name] = held
	if not ok then error(failure, 0) end
end

--- How many entries of the submenu open a list of their own.
local function lists(menu)
	local count = 0
	for _, row in ipairs(menu) do if row.menu then count = count + 1 end end
	return count
end

helpers.describe("agent rows: missing parts", function()
	helpers.it("shows no system whose Off choice cannot be drawn", function()
		with_world(function(w)
			w.build()
			local listed = lists(w.menu)
			local ManifestMenu = require("menu.engine.manifest_menu")
			replaced(ManifestMenu, "check_row", function(held, frame, ...)
				if frame == "agent_system_controls" then return nil end
				return held(frame, ...)
			end, function() w.build() end)
			helpers.assert_eq(lists(w.menu), listed - 2, "both systems are left out, never without their Off")
		end)
	end)

	helpers.it("leaves a gap of the model question empty when nothing fills it", function()
		with_world(function(w)
			replaced(i18n, "get", function(held, key, ...)
				if key == "dialog.agent.model_prompt" then return "Model of {1}{2}?" end
				return held(key, ...)
			end, function()
				w.build()
				w.system1.menu[#w.system1.menu].fn()
			end)
			helpers.assert_eq(w.prompts[1].text, "Model of Cloud?")
		end)
	end)
end)
