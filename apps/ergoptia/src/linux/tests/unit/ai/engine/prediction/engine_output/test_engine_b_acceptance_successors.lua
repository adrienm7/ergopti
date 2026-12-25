--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_acceptance_successors.lua

--- ==============================================================================
--- MODULE: Engine Offers, What Acceptance Leaves To A Successor
--- DESCRIPTION:
--- Accepting closes the accepted offer and no other: an offer published while
--- the commit ran stays, and the log says why nothing was typed when it was not.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Agent = require("tests.support.ai.engine.output.agent_world")
local with_engine, accept = World.with_engine, World.accept

helpers.describe("engine offers: what acceptance leaves to a successor", function()
	helpers.it("says nothing failed about an observer that succeeded", function()
		with_engine(nil, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.logged("observer failed"), false)
		end)
	end)

	helpers.it("names a changed window and a private field", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.focus = "win-2"
			accept(world, 1)
			helpers.assert_true(world.logged("Prediction not inserted: the native typing target is unavailable or changed."))
		end)
		with_engine(nil, function(world)
			world.offer(1)
			world.private = true
			accept(world, 1)
			helpers.assert_true(world.logged("AI offer withdrawn: global text privacy no longer admits output."))
		end)
	end)

	helpers.it("resets nothing when hiding the accepted offer published another", function()
		with_engine(nil, function(world)
			world.offer(1)
			local hide = world.overlay.hide
			world.overlay.hide = function()
				world.overlay.hide = hide
				world.engine.dismiss()
				return hide()
			end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq({ #world.replaced, #world.text_resets }, { 0, 0 })
		end)
	end)

	helpers.it("refuses an agent action while paused, and says so", function()
		Agent.with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(Agent.MAIL)
			world.paused = true
			helpers.assert_eq(world.engine.accept(1), false)
			helpers.assert_eq(#world.runs, 0)
			helpers.assert_true(world.logged("Agent action refused (paused)."))
		end)
	end)

	helpers.it("leaves the request an accepted action started", function()
		Agent.with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(Agent.MAIL)
			package.loaded["ai.engine.agent.connectors"].run = function() world.engine.agent_selection() end
			helpers.assert_eq(world.engine.accept(1), true)
			helpers.assert_eq(world.engine.is_predicting(), true)
			world.system2.chats[2].on_done(Agent.MAIL)
			helpers.assert_eq(#world.engine.get_suggestions(), 1)
		end)
	end)
end)
