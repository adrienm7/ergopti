--- tests/unit/ai/engine/agent/test_runner_run_numbers.lua

--- ==============================================================================
--- MODULE: AI Agent Runner, the numbers its log gives the runs
--- DESCRIPTION:
--- The log names every run by its number (« Agent run 2 requested »). A request
--- of the automatic mode and each event that retires the runs count for one,
--- so a gap in the log says how many runs were retired in between.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agent_runner_fixture")
local World = require("tests.support.ai.agent_world")

--- Reads the numbers of the runs whose request was logged, oldest first.
--- @param world table
--- @return table numbers
local function requested_runs(world)
	local numbers = {}
	for _, line in ipairs(world.logs) do
		local number = line.level == "info" and line.text:match("^Agent run (%d+) requested")
		if number then numbers[#numbers + 1] = tonumber(number) end
	end
	return numbers
end

helpers.describe("AI agent runner: the number of a run", function()
	helpers.it("follows the previous one when the automatic mode asks", function()
		Fixture.with_paused_typing(function(world, _, port)
			for _, sentence in ipairs({ Fixture.SENTENCE, "Envoie le compte rendu à Claire vendredi" }) do
				port.type(sentence)
				port.triage({ intent = "reminder", probability = 0.95 })
			end
			local numbers = requested_runs(world)
			helpers.assert_eq(#numbers, 2)
			helpers.assert_eq(numbers[2], numbers[1] + 1)
		end)
	end)

	helpers.it("counts the AI switched off once", function()
		Fixture.with_world(nil, function(world, runner)
			Fixture.hold_transports(runner)
			helpers.assert_eq(runner.run_selection(), true)
			World.settle(world)
			world.engine.set_llm_enabled(false)
			world.engine.set_llm_enabled(true)
			helpers.assert_eq(runner.run_selection(), true)
			World.settle(world)
			local numbers = requested_runs(world)
			helpers.assert_eq(#numbers, 2)
			helpers.assert_eq(numbers[2], numbers[1] + 2)
		end)
	end)

	helpers.it("counts a fresh start once", function()
		Fixture.with_world(nil, function(world, runner)
			Fixture.hold_transports(runner)
			local backend = select(2, runner.get_runtime_setting("llm_agent_system2"))
			local mode = select(2, runner.get_runtime_setting("llm_agent_mode"))
			helpers.assert_eq(runner.run_selection(), true)
			World.settle(world)
			runner.reset()
			-- The fresh start forgot the settings; choosing System 2 again retires the runs once more
			helpers.assert_eq(runner.set_system2(backend), true)
			helpers.assert_eq(runner.set_mode(mode), true)
			helpers.assert_eq(runner.run_selection(), true)
			World.settle(world)
			local numbers = requested_runs(world)
			helpers.assert_eq(#numbers, 2)
			helpers.assert_eq(numbers[2], numbers[1] + 3)
		end)
	end)
end)
