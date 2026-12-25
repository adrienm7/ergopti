--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_paused_accept.lua

--- ==============================================================================
--- MODULE: Accepting An Agent Action While Paused
--- DESCRIPTION:
--- A paused app acts on nothing: an agent action offered before the pause is
--- refused when accepted, and its connector never runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")

helpers.describe("Agent action offered before a pause", function()
	helpers.it("is refused once the app is paused, and its connector does not run", function()
		World.with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(World.MAIL)
			world.paused = true
			helpers.assert_eq(world.engine.accept(1), false)
			helpers.assert_eq(#world.runs, 0)
		end)
	end)
end)
