--- tests/unit/ai/engine/remote/test_api_remote_transport_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Request Lifecycle
--- DESCRIPTION:
--- Drives chat, Backboard messages, typed decisions, the model listing of a
--- local server, the key test and cancellation over a scripted HTTP client:
--- what is posted, what each callback receives and which lifetime is retired.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "system", content = "SYS" }, { role = "user", content = "USER" } }
local OPENAI = { id = "o", provider = "openai", model = "gpt-4o-mini", token = "k" }
local BACKBOARD = { id = "b", provider = "backboard", token = "bk" }
local REPLY = '{"choices":[{"message":{"content":"Bonjour"}}],'
	.. '"usage":{"prompt_tokens":1000000,"completion_tokens":2000000,"total_tokens":3000000}}'

--- A callback that records every call with its argument count.
--- @return function, table
local function sink()
	local calls = {}
	return function(...) calls[#calls + 1] = { n = select("#", ...), ... } end, calls
end

--- Answers one scripted request with a successful JSON body.
--- @param request table
--- @param body string|table
local function answer(request, body)
	request.callback({ ok = true, status = 200, body = type(body) == "table" and Json.encode(body) or body })
end

helpers.describe("api_remote chat: one request, one answer", function()

	helpers.it("delivers the text, the priced usage and the whole chunk once", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			local on_chunk, chunks = sink()
			helpers.assert_eq(remote.chat(OPENAI, "ignored", MESSAGES, nil, on_chunk, on_done), true)
			helpers.assert_eq(remote.is_active(), true)
			local post = world.posts[1]
			helpers.assert_eq(post.options.owner, "llm_remote")
			helpers.assert_eq(post.options.failure_log_level, "info")
			helpers.assert_eq(post.options.timeout_ms,
				require("core.timing.engine.timings").sec("llm", "request_timeout_ms") * 1000)
			answer(post, REPLY)
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(done[1][1], "Bonjour")
			helpers.assert_nil(done[1][2])
			helpers.assert_eq(done[1][3].prompt_tokens, 1000000)
			helpers.assert_true(math.abs(done[1][3].est_cost_usd - 1.35) < 1e-9)
			helpers.assert_eq(#chunks, 1)
			helpers.assert_eq(chunks[1][1], "Bonjour")
			helpers.assert_eq(remote.is_active(), false)
		end)
	end)

	helpers.it("answers 'empty reply' for an answer without text, with no chunk", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			local on_chunk, chunks = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, on_chunk, on_done)
			answer(world.posts[1], '{"choices":[{"message":{"content":""}}]}')
			helpers.assert_eq(done[1][1], "")
			helpers.assert_eq(done[1][2], "empty reply")
			helpers.assert_eq(#chunks, 0)
		end)
	end)

	helpers.it("describes a transport failure and an HTTP refusal with the server's words", function()
		World.run(function(remote, world)
			local cases = {
				{ { ok = false, status = 0, error = "curl 28" }, "curl 28" },
				{ { ok = false, status = 0 }, "transport failed" },
				{ { ok = false, status = 503, error_body = "<html>" }, "HTTP 503" },
				{ { ok = false, status = 401, error_body = '{"error":{"message":"bad key"}}' }, "HTTP 401: bad key" },
			}
			for index, case in ipairs(cases) do
				local on_done, done = sink()
				remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
				world.posts[index].callback(case[1])
				helpers.assert_eq(done[1][1], "")
				helpers.assert_eq(done[1][2], case[2])
				helpers.assert_eq(done[1].n, 2, "no receipt without transport evidence")
			end
		end)
	end)

	helpers.it("passes a transport failure's receipt beside the reason", function()
		World.run(function(remote, world)
			local receipt = { kind = "curl", code = 6 }
			local on_done, done = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
			world.posts[1].callback({ ok = false, status = 0, error = "x", failure_receipt = receipt })
			helpers.assert_eq(done[1][3], receipt)
		end)
	end)

	helpers.it("refuses before dispatch and reports a client that cannot send", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			helpers.assert_eq(remote.chat({ provider = "openai", token = "" }, nil, MESSAGES, nil, nil, on_done), false)
			helpers.assert_eq(done[1][2], "the API key is missing or invalid")
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(remote.is_active(), false)
			world.refuse = "post"
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done), false)
			helpers.assert_eq(done[2][2], "HTTP transport unavailable")
			helpers.assert_eq(remote.is_active(), false)
		end)
	end)

	helpers.it("resends once without a refused thinking field, then reports the second refusal", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			local refused = { ok = false, status = 400,
				error_body = '{"error":{"message":"Unsupported parameter: reasoning_effort"}}' }
			remote.chat({ provider = "openai", model = "gpt-oss-20b", token = "k" }, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_true(Json.decode(world.posts[1].body).reasoning_effort ~= nil)
			world.posts[1].callback(refused)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_nil(Json.decode(world.posts[2].body).reasoning_effort)
			helpers.assert_eq(world.posts[2].url, world.posts[1].url)
			helpers.assert_eq(world.posts[2].options.owner, "llm_remote")
			world.posts[2].callback(refused)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(done[1][2], "HTTP 400: Unsupported parameter: reasoning_effort")
		end)
	end)

	helpers.it("reports the refusal when the resend cannot be sent", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.chat({ provider = "openai", model = "gpt-oss-20b", token = "k" }, nil, MESSAGES, nil, nil, on_done)
			world.refuse = "post"
			world.posts[1].callback({ ok = false, status = 400,
				error_body = '{"error":{"message":"Unsupported parameter: reasoning_effort"}}' })
			helpers.assert_eq(done[1][2], "HTTP 400: Unsupported parameter: reasoning_effort")
		end)
	end)

end)

helpers.describe("api_remote chat: supersession and admission", function()

	helpers.it("cancels the previous request and drops its late answer", function()
		World.run(function(remote, world)
			local first, first_calls = sink()
			local second, second_calls = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, first)
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, second)
			helpers.assert_eq(world.cancels[1], "llm_remote")
			answer(world.posts[1], REPLY)
			helpers.assert_eq(#first_calls, 0)
			answer(world.posts[2], REPLY)
			helpers.assert_eq(#second_calls, 1)
		end)
	end)

	helpers.it("keeps the running request when its cancellation is refused", function()
		World.run(function(remote, world)
			local first, first_calls = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, first)
			world.cancel_result = false
			local second, second_calls = sink()
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, nil, nil, second), false)
			helpers.assert_eq(remote.cancel(), false)
			helpers.assert_eq(#world.posts, 1)
			answer(world.posts[1], REPLY)
			helpers.assert_eq(#first_calls, 1)
			helpers.assert_eq(#second_calls, 0)
		end)
	end)

	helpers.it("sends nothing when the caller is not authorized and drops a withdrawn answer", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, { authorized = function() return false end }, nil, on_done), false)
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, { authorized = "yes" }, nil, on_done), false)
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, { authorized = function() error("x") end }, nil, on_done), false)
			helpers.assert_eq(#world.posts, 0)
			local allowed = true
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, { authorized = function() return allowed end }, nil, on_done), true)
			helpers.assert_eq(world.posts[1].options.authorized(), true)
			allowed = false
			answer(world.posts[1], REPLY)
			helpers.assert_eq(#done, 0)
			helpers.assert_eq(remote.is_active(), false)
		end)
	end)

	helpers.it("cancel() retires the request so its answer is silent", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_eq(remote.cancel(), true)
			helpers.assert_eq(remote.is_active(), false)
			helpers.assert_eq(#world.cancels, 1)
			answer(world.posts[1], REPLY)
			helpers.assert_eq(#done, 0)
		end)
	end)

end)

helpers.describe("api_remote chat: Backboard", function()

	helpers.it("creates the assistant once per key, then sends each message to it", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			helpers.assert_eq(remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done), true)
			helpers.assert_eq(world.posts[1].url, "https://app.backboard.io/api/assistants")
			helpers.assert_eq(world.posts[1].headers["X-API-Key"], "bk")
			answer(world.posts[1], { assistant_id = "as-1" })
			local message = Json.decode(world.posts[2].body)
			helpers.assert_eq(world.posts[2].url, "https://app.backboard.io/api/threads/messages")
			helpers.assert_eq(message.assistant_id, "as-1")
			helpers.assert_eq(message.content, "USER")
			helpers.assert_eq(message.system_prompt, "SYS")
			helpers.assert_eq(message.llm_provider, "openai")
			helpers.assert_eq(message.model_name, "gpt-4o-mini")
			helpers.assert_eq(remote.is_active(), true)
			answer(world.posts[2], { content = "Salut" })
			helpers.assert_eq(done[1][1], "Salut")
			remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_eq(#world.posts, 3)
			helpers.assert_eq(world.posts[3].url, "https://app.backboard.io/api/threads/messages")
			remote.chat({ provider = "backboard", token = "other" }, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_eq(world.posts[4].url, "https://app.backboard.io/api/assistants")
		end)
	end)

	helpers.it("reports a failed creation with its status first and caches nothing", function()
		World.run(function(remote, world)
			local cases = {
				{ { ok = false, status = 401, error_body = '{"message":"bad key"}' },
					"HTTP 401: the Backboard assistant could not be created: bad key" },
				{ { ok = false, status = 500 }, "HTTP 500: the Backboard assistant could not be created" },
				{ { ok = false, status = 0, error = "timeout" }, "the Backboard assistant could not be created: timeout" },
				{ { ok = true, status = 200, body = "{}" },
					"the Backboard assistant could not be created: no assistant_id in the answer" },
			}
			for index, case in ipairs(cases) do
				local on_done, done = sink()
				remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done)
				helpers.assert_eq(world.posts[index].url, "https://app.backboard.io/api/assistants")
				world.posts[index].callback(case[1])
				helpers.assert_eq(done[1][2], case[2])
			end
		end)
	end)

	helpers.it("refuses a model that names no provider", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			local bare = { provider = "backboard", model = "bare-model", token = "bk" }
			helpers.assert_eq(remote.chat(bare, nil, MESSAGES, nil, nil, on_done), false)
			helpers.assert_eq(done[1][2], "the Backboard model 'bare-model' names no provider (<llm_provider>/<model_name>)")
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

end)
