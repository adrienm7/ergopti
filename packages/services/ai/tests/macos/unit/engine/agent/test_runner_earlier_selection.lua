--- tests/unit/ai/engine/agent/test_runner_earlier_selection.lua

--- ==============================================================================
--- MODULE: AI Agent Runner, a selection read that ends late
--- DESCRIPTION:
--- Two runs wait for their selection and the second replaced the first. What
--- retires the second (a fresh start, the automatic mode's own request) never
--- gives the first its authority back: its selection is dropped unread.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agent_runner_fixture")
local World = require("tests.support.ai.agent_world")

--- Starts two runs whose selections are still being read.
--- @return table reads The callbacks of each read, oldest first.
local function two_pending_reads(runner)
	local reads = {}
	package.loaded["shortcuts.engine.actions.text"].read_copied_selection = function(_, on_selection)
		reads[#reads + 1] = on_selection
		return true
	end
	helpers.assert_eq(runner.run_selection(), true)
	helpers.assert_eq(runner.run_selection(), true)
	return reads
end

helpers.describe("AI agent runner: the selection of a replaced run", function()
	helpers.it("stays dropped after a fresh start", function()
		Fixture.with_world(nil, function(world, runner)
			local _, system2 = Fixture.hold_transports(runner)
			local reads = two_pending_reads(runner)
			runner.reset()
			reads[1]("the first text")
			World.settle(world)
			helpers.assert_eq(#system2, 0)
			helpers.assert_eq(Fixture.count(world, "info", "Agent selection dropped"), 1)
		end)
	end)

	helpers.it("stays dropped after the automatic mode asked for its own actions", function()
		Fixture.with_paused_typing(function(world, runner, port)
			local reads = two_pending_reads(runner)
			port.type(Fixture.SENTENCE)
			port.triage({ intent = "reminder", probability = 0.95 })
			helpers.assert_eq(#port.system2, 1, "the typed sentence is asked about")
			reads[1]("the first text")
			helpers.assert_eq(#port.system2, 1)
			helpers.assert_eq(Fixture.count(world, "info", "Agent selection dropped"), 1)
		end)
	end)
end)
