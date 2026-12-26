--- tests/unit/ai/ui/test_ai_menu_logged_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu, What Its Log Names
--- DESCRIPTION:
--- A model removal and a submenu that cannot load its settings leave a line
--- naming what happened, and only when it happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local with_menu = World.with_menu
local with_log = World.with_log

--- Builds the menu and returns the removal the model page is handed.
local function page_delete(world)
	world.build()
	return world.bound[1].options.delete_model
end

helpers.describe("AI submenu (linux): what a model removal logs", function()
	helpers.it("warns only about a notice that was not delivered, and errors on a failed removal", function()
		local calls = {}
		local llm = { delete_model = function(_, done) calls[#calls + 1] = done; return true end }
		with_log(function(logged)
			with_menu({ llm = llm }, function(world)
				page_delete(world)("qwen:4b")
				calls[1](true, "qwen:4b")
				helpers.assert_eq({ logged("was not delivered"), logged("was not deleted") }, { false, false })
				world.delivered = false
				calls[1](false, "qwen:4b", "HTTP 500")
				helpers.assert_true(logged("error: The model 'qwen:4b' was not deleted: HTTP 500."))
				helpers.assert_true(logged("warn: The model-deletion notice for 'qwen:4b' was not delivered."))
			end)
		end)
	end)

	helpers.it("names the model an engine without removal keeps", function()
		with_log(function(logged)
			with_menu({ without = { "delete_model" } }, function(world)
				helpers.assert_eq(page_delete(world)("qwen:4b"), false)
				helpers.assert_true(logged("error: The AI engine cannot delete models — 'qwen:4b' was kept."))
			end)
		end)
	end)
end)

helpers.describe("AI submenu (linux): a submenu without its settings", function()
	for name, expected in pairs({
		["ai.engine.settings.profile_settings"] = "LLM profile settings unavailable",
		["ai.engine.settings.settings"] = "LLM settings unavailable",
	}) do
		helpers.it("still builds, and says what is missing: " .. name, function()
			local preload = package.preload[name]
			local ok, err = pcall(with_log, function(logged)
				with_menu({ before = function()
					package.loaded[name] = nil
					package.preload[name] = function() error("absent in this case") end
				end }, function(world)
					helpers.assert_not_nil(world.build())
					helpers.assert_true(logged(expected), expected)
				end)
			end)
			package.preload[name] = preload
			if not ok then error(err, 0) end
		end)
	end
end)
