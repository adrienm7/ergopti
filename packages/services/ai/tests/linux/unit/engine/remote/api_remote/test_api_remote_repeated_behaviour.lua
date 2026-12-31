--- tests/unit/ai/engine/remote/api_remote/test_api_remote_repeated_behaviour.lua

--- ==============================================================================
--- MODULE: A Reply That Comes Twice
--- DESCRIPTION:
--- The transport may call back again with a reply already handled, or with one of
--- a request that is gone: the text is delivered once, nothing is sent again and
--- nothing more is logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")

local MESSAGES = { { role = "user", content = "u" } }
local OPENAI = { id = "o", provider = "openai", model = "gpt-4o-mini", token = "k" }
local BACKBOARD = { id = "b", provider = "backboard", token = "bk", model = "openai/gpt-4o" }
local REPLY = { choices = { { message = { content = "Bonjour" } } } }

helpers.describe("api_remote: a repeated reply", function()

	helpers.it("streams and ends a chat once", function()
		World.run(function(remote, world)
			local on_chunk, chunks = World.sink()
			local on_done, done = World.sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, on_chunk, on_done)
			World.answer(world.posts[1], REPLY)
			local lines = #world.logs
			World.answer(world.posts[1], REPLY)
			world.posts[1].callback({ ok = false, status = 500 })
			helpers.assert_eq(#chunks, 1)
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(#world.logs, lines, "a repeated reply is no event")
		end)
	end)

	helpers.it("sends one Backboard message for one created assistant", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done)
			World.answer(world.posts[1], { assistant_id = "a" })
			World.answer(world.posts[1], { assistant_id = "a" })
			helpers.assert_eq(#world.posts, 2, "the creation and one message")
			helpers.assert_eq(#done, 0)
		end)
	end)

	helpers.it("sends a request again once for a refused thinking field", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.chat({ provider = "openai", model = "gpt-oss-20b", token = "k" }, nil, MESSAGES, nil, nil, on_done)
			local refused = { ok = false, status = 400,
				error_body = '{"error":{"message":"Unsupported parameter: reasoning_effort"}}' }
			world.posts[1].callback(refused)
			world.posts[1].callback(refused)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(#done, 0, "the second request still decides")
			World.answer(world.posts[2], REPLY)
			helpers.assert_eq(done[1][1], "Bonjour")
		end)
	end)

	helpers.it("streams nothing of a chat forgotten by a reset into its successor", function()
		World.run(function(remote, world)
			local on_old, old = World.sink()
			local on_done, done = World.sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, on_old, on_old)
			remote._reset_for_test(world.refused_file)
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
			World.answer(world.posts[1], REPLY)
			helpers.assert_eq(#old, 0)
			World.answer(world.posts[2], REPLY)
			helpers.assert_eq(#done, 1)
		end)
	end)

end)
