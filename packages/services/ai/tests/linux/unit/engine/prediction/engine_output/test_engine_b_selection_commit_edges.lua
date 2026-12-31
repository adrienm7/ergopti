--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_selection_commit_edges.lua

--- ==============================================================================
--- MODULE: Engine Offers, The Edges Of A Commit
--- DESCRIPTION:
--- The physical commit of an accepted offer can bring back a settings
--- transaction, a shutdown or a newer offer. The accepted text went out once;
--- what follows belongs to whoever holds the engine then.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Agent = require("tests.support.ai.engine.output.agent_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, accept = World.with_engine, World.accept

helpers.describe("engine offers: the edges of a commit", function()
	helpers.it("leaves the buffer to a transaction begun by the output observer", function()
		with_engine(nil, function(world)
			world.offer_translation()
			world.on_output = function()
				local owner = Core.settled_owner()
				world.engine.acquire_configuration(owner)
				world.overlay.hide = function() return false end
				helpers.assert_eq(world.engine.quiesce_configuration(owner), false)
			end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.completed, { { true } })
			helpers.assert_eq({ #world.replaces, #world.resets }, { 1, 0 })
		end)
	end)

	helpers.it("resets nothing when hiding the accepted translation starts something newer", function()
		with_engine(nil, function(world)
			world.offer_translation()
			local hide = world.overlay.hide
			world.overlay.hide = function()
				world.overlay.hide = hide
				world.engine.dismiss()
				return hide()
			end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.resets, 0)
		end)
	end)

	helpers.it("accepts no action whose connector raised, whatever it raised", function()
		Agent.with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(Agent.MAIL)
			package.loaded["ai.engine.agent.connectors"].run = function() error(true) end
			helpers.assert_eq(world.engine.accept(1), false)
			helpers.assert_true(world.logged("error: Prediction acceptance failed"))
		end)
	end)

	helpers.it("checks nothing for a translation answered after the engine lost its authority", function()
		for _, close in ipairs(Core.CLOSINGS) do
			with_engine(nil, function(world)
				world.engine.translate_selection("de")
				close(world)
				local checks = 0
				world.on_guard = function() checks = checks + 1 end
				world.chats[1].on_done("OUT: Übersetzt")
				helpers.assert_eq({ checks, world.offered(), world.engine.is_predicting() }, { 0, "", true })
			end)
		end
	end)
end)
