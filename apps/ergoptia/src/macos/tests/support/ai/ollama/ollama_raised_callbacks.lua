--- tests/support/ai/ollama/ollama_raised_callbacks.lua

--- ==============================================================================
--- MODULE: Ollama Raised Callbacks
--- DESCRIPTION:
--- Runs a scenario over the Ollama world and lists the callbacks the client
--- reported as having raised, under the names it gave them.
--- ==============================================================================

local World = require("tests.unit.ai.engine.api.ollama.world")

local M = {}

M.World = World

--- A callback that always raises.
function M.raising() error("SCRIPTED_CALLBACK") end

--- Runs one scenario and returns the reported names, in call order.
--- @param scenario function Receives the world.
--- @return table names
function M.names(scenario)
	local names = {}
	World.run(nil, function(world)
		world.on_log = function(_, text)
			names[#names + 1] = text:match("^Callback '(.-)' raised")
		end
		scenario(world)
	end)
	return names
end

return M
