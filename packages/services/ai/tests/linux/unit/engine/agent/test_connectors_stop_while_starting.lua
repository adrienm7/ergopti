--- tests/unit/ai/engine/agent/test_connectors_stop_while_starting.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors, A Stop While A Program Starts
--- DESCRIPTION:
--- The daemon can stop between the last check of an action and the start of its
--- program, or while the system refuses that start. No tool runs then, and what
--- the system answered is left unread.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")
local World = require("tests.support.ai.agent_connectors_world")

local MAIL, TOOL = World.MAIL, World.TOOL
local config, with_connectors = World.config, World.with_connectors

--- A tools folder which calls back each time a tool's path is made from it.
local function folder(on_path)
	return setmetatable({}, { __concat = function(_, rest) on_path(); return World.TOOLS_DIR .. rest end })
end

helpers.describe("agent connectors: a stop just before a tool starts", function()
	helpers.it("runs no tool when it comes as the tool's path is made", function()
		local Connectors
		local deps, world = World.fakes({ tools_dir = function() return folder(function() Connectors.shutdown() end) end })
		with_connectors(deps, function(module, outcomes, done)
			Connectors = module
			helpers.assert_eq(module.run(config(), TOOL, done), false)
			helpers.assert_eq(#world.tools, 0)
			helpers.assert_eq(outcomes, {})
			helpers.assert_true(module.shutdown())
		end)
	end)

	helpers.it("makes no path when it comes as the start is logged", function()
		local Connectors
		local paths = 0
		local deps, world = World.fakes({ tools_dir = function() return folder(function() paths = paths + 1 end) end })
		with_connectors(deps, function(module, _, done)
			Connectors = module
			World.patched({ { Logger, "info", function() Connectors.shutdown() end } }, function()
				helpers.assert_eq(module.run(config(), TOOL, done), false)
			end)
			helpers.assert_eq({ paths, #world.tools }, { 0, 0 })
		end)
	end)
end)

helpers.describe("agent connectors: a start refused during a stop", function()
	for boundary, action in pairs({ run_tool = TOOL, run = MAIL }) do
		helpers.it("ends quietly even when the refusal cannot be read: " .. boundary, function()
			local Connectors
			local deps = World.fakes({ [boundary] = function()
				Connectors.shutdown()
				return nil, setmetatable({}, { __tostring = function() error("unreadable refusal", 0) end })
			end })
			with_connectors(deps, function(module, outcomes, done)
				Connectors = module
				helpers.assert_eq(module.run(config(), action, done), false)
				helpers.assert_eq(outcomes, {})
				helpers.assert_true(module.shutdown())
			end)
		end)
	end
end)
