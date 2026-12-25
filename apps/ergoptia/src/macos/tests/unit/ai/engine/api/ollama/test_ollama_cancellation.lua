--- tests/unit/ai/engine/api/ollama/test_ollama_cancellation.lua

--- ==============================================================================
--- MODULE: Ollama Stream Cancellation Receipts
--- DESCRIPTION:
--- Pins which exact combination of a termination's answer and the task's own
--- settlement releases a stream: any missing part keeps it owned for a retry.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

helpers.describe("Ollama stream termination", function()
	helpers.it("releases a stream only on an accepted, settled and observed termination", function()
		local cases = {
			{ accepted = true, state = "settled", settled = true, released = true },
			{ accepted = false, state = "settled", settled = true },
			{ accepted = "yes", state = "settled", settled = true },
			{ accepted = true, state = "pending", settled = true },
			{ accepted = true, settled = true },
			{ accepted = true, state = "settled", settled = false },
			{ raises = true, settled = true },
		}
		for index, case in ipairs(cases) do
			for _, strategy in ipairs({ "fetch_batch", "fetch_parallel" }) do
				World.run(nil, function(world)
					world.api[strategy]("typed", "typed", "phi", 0.1, 8, 1, { system = "x" }, nil, nil, nil, true, nil,
						function() return 0.1 end)
					local task = world.tasks[1]
					task.on_terminate = function()
						task.settled = case.settled
						if case.raises then error("native") end
						return case.accepted, case.state
					end
					local label = strategy .. " case " .. index
					helpers.assert_eq(world.api.cancel_streaming(), case.released == true, label)
					helpers.assert_eq(world.api.migration_idle(), case.released == true, label)
				end)
			end
		end
	end)
end)
