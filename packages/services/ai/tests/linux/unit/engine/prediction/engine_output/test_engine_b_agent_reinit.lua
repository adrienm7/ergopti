--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_reinit.lua

--- ==============================================================================
--- MODULE: Engine Agent, A Second Start
--- DESCRIPTION:
--- A rebuilt engine withdraws the agent's triage in flight and forgets which
--- sentences it had triaged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")

helpers.describe("engine agent: a second start", function()
	helpers.it("withdraws the triage in flight and says why", function()
		World.with_engine({ mode = "auto" }, function(world)
			world.type(World.SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			world.engine.init(world.options)
			helpers.assert_eq(world.system1.cancels, 1)
			helpers.assert_eq(world.logged("info: Agent request withdrawn (engine reinitialised)."), true)
		end)
	end)

	helpers.it("triages a sentence again after it", function()
		World.with_engine({ mode = "auto" }, function(world)
			world.type(World.SENTENCE)
			world.pause()
			world.system1.chats[1].on_done("INTENT: none\nPROBABILITY: 0.1")
			world.scheduler.test.advance(1)
			world.type(World.SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "already triaged")
			world.engine.init(world.options)
			world.type(World.SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 2)
		end)
	end)
end)
