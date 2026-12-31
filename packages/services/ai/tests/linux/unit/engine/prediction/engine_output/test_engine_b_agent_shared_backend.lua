--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_shared_backend.lua

--- ==============================================================================
--- MODULE: Engine Agent, A Backend Shared With The Predictions
--- DESCRIPTION:
--- A backend serves one request at a time. A prediction withdraws the agent's
--- request on its own backend and no other, a restart withdraws what the agent
--- began during it, and the log sizes what System 2 is asked.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local with_engine, SENTENCE, TRIAGE = World.with_engine, World.SENTENCE, World.TRIAGE

local AUTO = { mode = "auto", prefs = { ["llm.models.selected"] = "ollama" } }

helpers.describe("engine agent: a backend shared with the predictions", function()
	helpers.it("a prediction withdraws the triage of its own backend, and leaves another's", function()
		for _, case in ipairs({ { shared = true, cancels = 1 }, { shared = false, cancels = 0 } }) do
			with_engine(AUTO, function(world)
				if case.shared then world.targets.system1.module = world.text end
				local module = world.targets.system1.module
				world.type(SENTENCE)
				world.pause()
				helpers.assert_eq(#module.chats, 1)
				helpers.assert_eq(world.engine.trigger_now({ app_id = "mailer" }), true)
				helpers.assert_eq(module.cancels, case.cancels)
				helpers.assert_eq(world.logged("Agent request withdrawn (a prediction needs the backend)."), case.shared)
			end)
		end
	end)

	helpers.it("a restart withdraws the triage begun during it", function()
		with_engine(AUTO, function(world)
			package.loaded["ai.engine.local_servers.warmup"].stop = function()
				package.loaded["ai.engine.local_servers.warmup"].stop = function() return true end
				world.type(SENTENCE)
				world.pause()
				return true
			end
			world.engine.init(world.options)
			helpers.assert_eq({ #world.system1.chats, world.system1.cancels }, { 1, 1 })
			helpers.assert_true(world.logged("Agent request withdrawn (engine initialised)."))
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.system2.chats, 0)
		end)
	end)

	helpers.it("sizes what it asks System 2 of a typed sentence, and says why", function()
		with_engine(AUTO, function(world)
			World.reach_system2(world)
			helpers.assert_true(world.logged("info: Agent triage: mail at 0.80 (threshold 0.70); asking System 2."))
			helpers.assert_true(world.logged("info: Sending agent request (source=typing, backend=b2, model=smart, "
				.. #SENTENCE .. " byte(s), 2 tool(s))."))
			helpers.assert_eq(world.logged(SENTENCE), false)
		end)
	end)
end)
