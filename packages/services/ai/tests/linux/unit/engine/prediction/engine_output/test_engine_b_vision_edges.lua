--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_vision_edges.lua

--- ==============================================================================
--- MODULE: Screen Reading Request, Withdrawn At The Edges
--- DESCRIPTION:
--- A request withdrawn while it is announced never leaves, and one forgotten by
--- a reset never answers in the place of the next one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.vision_request_world")
local with_module, remote_target = World.with_module, World.remote_target

helpers.describe("vision request: withdrawn at the edges", function()
	helpers.it("withdrawing when nothing is in flight succeeds", function()
		with_module(nil, function(Request, world)
			helpers.assert_eq(Request.cancel(), true)
			helpers.assert_eq(#world.done, 0)
		end)
	end)

	helpers.it("sends nothing for a request canceled while it is announced", function()
		with_module(nil, function(Request, world)
			package.loaded["core.logger.engine.shim"].info = function() Request.cancel() end
			helpers.assert_eq(Request.send(remote_target(), {}, world.on_done), false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 0)
		end)
	end)

	helpers.it("a first refusal that comes twice leaves the second try to answer", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			local refusal = { ok = false, status = 400, refuses_thinking = true }
			world.posts[1].callback(refusal)
			world.posts[1].callback(refusal)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(#world.done, 0)
			world.posts[2].callback({ ok = true, status = 200, body = "seen" })
			helpers.assert_eq(world.done[1].text, "seen")
		end)
	end)

	helpers.it("a request forgotten by a reset stays silent beside its successor", function()
		with_module(nil, function(Request, world)
			local old = 0
			Request.send(remote_target(), {}, function() old = old + 1 end)
			Request._reset_for_test()
			Request.send(remote_target(), {}, world.on_done)
			world.posts[1].callback({ ok = true, status = 200, body = "late" })
			helpers.assert_eq(old, 0)
			world.posts[2].callback({ ok = true, status = 200, body = "fresh" })
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].text, "fresh")
		end)
	end)
end)
