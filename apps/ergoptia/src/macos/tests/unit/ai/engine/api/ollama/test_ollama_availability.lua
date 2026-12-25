--- tests/unit/ai/engine/api/ollama/test_ollama_availability.lua

--- ==============================================================================
--- MODULE: Ollama Availability Name Match
--- DESCRIPTION:
--- Pins that the availability check compares model names as plain text: the
--- dots and dashes of a model name are no pattern.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

helpers.describe("Ollama availability name match", function()
	helpers.it("takes no other separator for a dot", function()
		World.run(nil, function(world)
			local available, missing = World.recorder(), World.recorder()
			world.api.check_availability("mistral.7b", available.fn, missing.fn)
			world.check.answer(World.tags("mistral:7b"))
			helpers.assert_eq({ #available.calls, missing.calls[1][1] }, { 0, false })
			world.api.check_availability("mistral:7b", available.fn, missing.fn)
			world.check.answer(World.tags("mistral:7b"))
			helpers.assert_eq({ #available.calls, #missing.calls }, { 1, 1 })
		end)
	end)
end)
