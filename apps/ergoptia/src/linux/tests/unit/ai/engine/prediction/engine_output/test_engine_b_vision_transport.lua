--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_vision_transport.lua

--- ==============================================================================
--- MODULE: Screen Reading Request, Transport
--- DESCRIPTION:
--- One request is answered exactly once, whatever the transport, the probe or a
--- newer request does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.vision_request_world")
local Json = require("core.text.engine.json")
local with_module, remote_target, local_target, LOCAL_URL, MODULE = World.with_module, World.remote_target, World.local_target, World.LOCAL_URL, World.MODULE

helpers.describe("vision request: sending to a provider", function()
	helpers.it("completes the body, posts it under its own owner and returns the text", function()
		with_module(nil, function(Request, world)
			helpers.assert_eq(Request.send(remote_target(), { n = 1 }, world.on_done), true)
			local post = world.posts[1]
			helpers.assert_eq(world.completed.provider, "acme")
			helpers.assert_eq(world.completed.model, "acme-v")
			helpers.assert_eq(post.url, "https://acme.test/v1")
			helpers.assert_eq(post.headers.Key, "k")
			helpers.assert_eq(post.body.thinking, "off")
			helpers.assert_eq(post.options.owner, "llm_vision")
			helpers.assert_eq(post.options.timeout_ms, require("core.timing.engine.timings").ms("llm", "request_timeout_ms"))
			helpers.assert_eq(#world.probes, 0, "a provider's model is not probed locally")
			helpers.assert_eq(world.infos[1].tag, MODULE)
			post.callback({ ok = true, status = 200, body = "seen" })
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].text, "seen")
			helpers.assert_nil(world.done[1].err)
			post.callback({ ok = true, status = 200, body = "again" })
			helpers.assert_eq(#world.done, 1, "one answer per request")
			helpers.assert_eq(#world.cancels, 0)
		end)
	end)

	helpers.it("a transport that refuses the post is reported to the caller", function()
		with_module(nil, function(Request, world)
			world.post_result = false
			helpers.assert_eq(Request.send(remote_target(), {}, world.on_done), false)
		end)
	end)

	helpers.it("tells the status, the server's message or the transport's error", function()
		local cases = {
			{ { ok = false, status = 500 }, "HTTP 500" },
			{ { ok = false, status = 429, error_body = "slow" }, "HTTP 429: said slow" },
			{ { ok = false, status = 0, error = "timeout" }, "timeout" },
			{ { ok = false, status = 0 }, "transport failed" },
			{ "broken", "transport failed" },
			{ { status = 200, body = "text without ok" }, "HTTP 200" },
			{ { ok = true, status = 200, body = "" }, "the response holds no answer text" },
			{ { ok = true, status = 200 }, "the response holds no answer text" },
		}
		for index, case in ipairs(cases) do
			with_module(nil, function(Request, world)
				Request.send(remote_target(), {}, world.on_done)
				world.posts[1].callback(case[1])
				helpers.assert_eq(#world.done, 1, "case " .. index)
				helpers.assert_nil(world.done[1].text)
				helpers.assert_eq(world.done[1].err, case[2], "case " .. index)
			end)
		end
	end)

	helpers.it("sends once more without a refused thinking field, and only once", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), { n = 1 }, world.on_done)
			local refusal = { ok = false, status = 400, refuses_thinking = true }
			world.posts[1].callback(refusal)
			helpers.assert_eq(world.refusal_args.provider, "acme")
			helpers.assert_eq(world.refusal_args.model, "acme-v")
			helpers.assert_eq(world.refusal_args.result, refusal)
			helpers.assert_eq(world.refusal_args.added, world.added)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(#world.done, 0, "the first refusal is not an answer")
			local again = world.posts[2]
			helpers.assert_nil(again.body.thinking)
			helpers.assert_eq(again.body.n, 1)
			helpers.assert_eq(again.url, "https://acme.test/v1")
			helpers.assert_eq(again.headers.Key, "k")
			helpers.assert_eq(again.options.owner, "llm_vision")
			helpers.assert_eq(again.options.timeout_ms, world.posts[1].options.timeout_ms)
			again.callback(refusal)
			helpers.assert_eq(#world.posts, 2, "never a third request")
			helpers.assert_eq(world.done[1].err, "HTTP 400")
		end)
	end)
end)

helpers.describe("vision request: sending to a provider, part 2", function()
	helpers.it("answers with the refusal when the second request cannot leave", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			world.post_result = false
			world.posts[1].callback({ ok = false, status = 400, refuses_thinking = true })
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(world.done[1].err, "HTTP 400")
		end)
	end)

	helpers.it("a second request answered while its post is refused is told once", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			package.loaded["core.network.adapters.http_client"].post = function(_, _, _, callback)
				callback({ ok = true, status = 200, body = "seen" })
				return false
			end
			world.posts[1].callback({ ok = false, status = 400, refuses_thinking = true })
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].text, "seen")
		end)
	end)

	helpers.it("a body that cannot be encoded is refused before any request", function()
		with_module(nil, function(Request, world)
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, sent = pcall(Request.send, remote_target(), {}, world.on_done)
			Json.encode = original
			helpers.assert_eq(ok, true)
			helpers.assert_eq(sent, false)
			helpers.assert_eq(world.done[1].err, "request could not be encoded")
			helpers.assert_nil(world.done[1].text)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

	helpers.it("answers with the refusal when the shortened body cannot be encoded", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, err = pcall(world.posts[1].callback, { ok = false, status = 400, refuses_thinking = true })
			Json.encode = original
			helpers.assert_eq(ok, true, tostring(err))
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(world.done[1].err, "HTTP 400")
		end)
	end)
end)

helpers.describe("vision request: sending to the local server", function()
	helpers.it("probes the model first, then posts and reads the message content", function()
		with_module(nil, function(Request, world)
			helpers.assert_eq(Request.send(local_target(), { model = "eye" }, world.on_done), true)
			helpers.assert_eq(#world.posts, 0, "nothing leaves before the model is known")
			helpers.assert_nil(world.completed, "the provider rules do not apply")
			helpers.assert_eq(world.probes[1].base_url, LOCAL_URL)
			helpers.assert_eq(world.probes[1].model, "eye")
			helpers.assert_eq(world.probes[1].owner, "llm_vision")
			world.probes[1].callback(true)
			helpers.assert_eq(world.posts[1].url, LOCAL_URL .. "/api/chat")
			world.posts[1].callback({ ok = true, status = 200, body = '{"message":{"content":"seen"}}' })
			helpers.assert_eq(world.done[1].text, "seen")
		end)
	end)

	helpers.it("an unreadable answer holds no text", function()
		for _, body in ipairs({ "not json", "12", "{}", '{"message":"x"}', '{"message":{"content":7}}',
			'{"message":{"content":""}}', false }) do
			with_module(nil, function(Request, world)
				Request.send(local_target(), { model = "eye" }, world.on_done)
				world.probes[1].callback(true)
				world.posts[1].callback({ ok = true, status = 200, body = body or nil })
				helpers.assert_eq(#world.done, 1)
				helpers.assert_nil(world.done[1].text)
				helpers.assert_eq(world.done[1].err, "the response holds no answer text")
			end)
		end
	end)

	helpers.it("a missing model is named, before the request or when the server says so", function()
		with_module(nil, function(Request, world)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			world.probes[1].callback(false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].err.reason, "model_missing")
			helpers.assert_eq(world.done[1].err.model, "eye")
			helpers.assert_eq(world.done[1].err.base_url, LOCAL_URL)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			world.probes[2].callback(true)
			world.posts[1].callback({ ok = false, status = 404, error_body = '{"error":"model \'eye\' not found"}' })
			helpers.assert_eq(#world.done, 2)
			helpers.assert_eq(world.done[2].err.reason, "model_missing")
			helpers.assert_eq(world.done[2].err.base_url, LOCAL_URL)
			helpers.assert_nil(world.refusals, "no provider rule judges a local refusal")
		end)
	end)

	helpers.it("a provider's 404 is never a missing local model", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			world.posts[1].callback({ ok = false, status = 404, error_body = '{"error":"model \'eye\' not found"}' })
			helpers.assert_eq(type(world.done[1].err), "string")
			helpers.assert_contains(world.done[1].err, "HTTP 404")
		end)
	end)

	helpers.it("an unknown model list is a failure, not a request", function()
		with_module(nil, function(Request, world)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			world.probes[1].callback(nil, "model_list_unavailable")
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 1)
			helpers.assert_nil(world.done[1].text)
			helpers.assert_eq(world.done[1].err, "model_list_unavailable")
		end)
	end)
end)

helpers.describe("vision request: one request at a time", function()
	helpers.it("a newer request withdraws the one in flight, whose answers are dropped", function()
		with_module(nil, function(Request, world)
			local old = {}
			Request.send(remote_target(), { n = 1 }, function(text) old[#old + 1] = text end)
			helpers.assert_eq(Request.send(remote_target(), { n = 2 }, world.on_done), true)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_eq(world.cancels[1], "llm_vision")
			world.posts[1].callback({ ok = true, status = 200, body = "late" })
			helpers.assert_eq(#old, 0)
			helpers.assert_eq(#world.done, 0)
			world.posts[2].callback({ ok = true, status = 200, body = "fresh" })
			helpers.assert_eq(world.done[1].text, "fresh")
		end)
	end)

	helpers.it("a refused cancellation keeps the request in flight and sends nothing new", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			world.cancel_result = false
			helpers.assert_eq(Request.cancel(), false)
			helpers.assert_eq(Request.send(remote_target(), {}, world.on_done), false)
			helpers.assert_eq(#world.posts, 1)
			world.posts[1].callback({ ok = true, status = 200, body = "kept" })
			helpers.assert_eq(world.done[1].text, "kept")
		end)
	end)

	helpers.it("a cancelled request answers nobody, neither from its probe nor from its post", function()
		with_module(nil, function(Request, world)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			helpers.assert_eq(Request.cancel(), true)
			world.probes[1].callback(true)
			world.probes[1].callback(false)
			world.probes[1].callback(nil, "late")
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 0)
			Request.send(remote_target(), {}, world.on_done)
			helpers.assert_eq(#world.cancels, 1, "a settled cancellation leaves nothing to withdraw")
			Request.cancel()
			world.posts[1].callback({ ok = false, status = 400, refuses_thinking = true })
			helpers.assert_eq(#world.posts, 1, "a withdrawn request is never sent again")
			helpers.assert_eq(#world.done, 0)
		end)
	end)

	helpers.it("a request may be sent from the answer of the previous one", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, function()
				world.nested = Request.send(remote_target(), {}, world.on_done)
			end)
			world.posts[1].callback({ ok = true, status = 200, body = "one" })
			helpers.assert_eq(world.nested, true)
			helpers.assert_eq(#world.cancels, 0, "the finished request is not cancelled")
			world.posts[2].callback({ ok = true, status = 200, body = "two" })
			helpers.assert_eq(world.done[1].text, "two")
		end)
	end)
end)
