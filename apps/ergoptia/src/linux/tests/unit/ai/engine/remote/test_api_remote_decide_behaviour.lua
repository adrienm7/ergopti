--- tests/unit/ai/engine/remote/test_api_remote_decide_behaviour.lua

--- ==============================================================================
--- MODULE: Typed Decisions, Key Test And Listings
--- DESCRIPTION:
--- Drives decide, the connectivity test, the local model listing and the model
--- selector's listing over a scripted HTTP client: requests sent, answers
--- accepted or refused and the owner each one uses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local OPENAI = { id = "o", provider = "openai", model = "gpt-4o-mini", token = "k" }
local JEV = { id = "j", provider = "typesafe", token = "jk" }
local QUESTIONS = { ok = { type = "noul", instructions = "?" } }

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

helpers.describe("api_remote decide: typed questions", function()

	helpers.it("posts the state and questions to Jev and returns its answers", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			helpers.assert_eq(remote.decide(JEV, "state", QUESTIONS, on_done), true)
			local sent = Json.decode(world.posts[1].body)
			helpers.assert_eq(sent.model, "jev-latest")
			helpers.assert_eq(sent.state, "state")
			helpers.assert_eq(sent.questions.ok.type, "noul")
			helpers.assert_eq(world.posts[1].options.owner, "llm_remote")
			answer(world.posts[1], { answers = { ok = { p = 0.9 } } })
			helpers.assert_eq(done[1][1].ok.p, 0.9)
			helpers.assert_nil(done[1][2])
		end)
	end)

	helpers.it("refuses answers it cannot use, naming only the keys", function()
		World.run(function(remote, world)
			local cases = {
				{ { zebra = "secret", alpha = 1 }, "the answer holds no answers (keys: alpha, zebra)" },
				{ Json.decode("{}"), "the answer holds no answers (keys: none)" },
			}
			for index, case in ipairs(cases) do
				local on_done, done = sink()
				remote.decide(JEV, "s", QUESTIONS, on_done)
				answer(world.posts[index], case[1])
				helpers.assert_nil(done[1][1])
				helpers.assert_eq(done[1][2], case[2])
			end
			local on_done, done = sink()
			remote.decide(JEV, "s", QUESTIONS, on_done)
			answer(world.posts[3], "not json")
			helpers.assert_eq(done[1][2], "the answer is not a JSON object")
			remote.decide(JEV, "s", QUESTIONS, on_done)
			answer(world.posts[4], { error = "no", answers = {} })
			helpers.assert_eq(done[2][2], "the provider returned an error envelope")
			remote.decide(JEV, "s", QUESTIONS, on_done)
			world.posts[5].callback({ ok = false, status = 500 })
			helpers.assert_eq(done[3][2], "HTTP 500")
		end)
	end)

	helpers.it("reports a transport that cannot send and an entry it cannot use", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			world.refuse = "post"
			remote.decide(JEV, "s", QUESTIONS, on_done)
			helpers.assert_eq(done[1][2], "HTTP transport unavailable")
			world.refuse = nil
			helpers.assert_eq(remote.decide({ provider = "nobody" }, "s", QUESTIONS, on_done), false)
			helpers.assert_eq(done[2][2], "unknown provider nobody")
			helpers.assert_eq(remote.decide(nil, "s", QUESTIONS, on_done), false)
			helpers.assert_eq(remote.decide(OPENAI, "s", QUESTIONS, on_done), false)
			helpers.assert_eq(done[4][2], remote.provider("openai").label .. " does not answer typed questions")
			helpers.assert_eq(remote.decide({ provider = "typesafe", token = "" }, "s", QUESTIONS, on_done), false)
			helpers.assert_eq(done[5][2], "the API key is missing or invalid")
		end)
	end)

	helpers.it("asks Jev through a Backboard message and reads its answers", function()
		World.run(function(remote, world)
			local entry = { provider = "backboard", model = "typesafe/jev-1", token = "bk" }
			local on_done, done = sink()
			helpers.assert_eq(remote.decide(entry, "state", QUESTIONS, on_done), true)
			answer(world.posts[1], { assistant_id = "a" })
			local message = Json.decode(world.posts[2].body)
			helpers.assert_eq(message.content, "state")
			helpers.assert_eq(message.system_prompt, "")
			helpers.assert_eq(message.system_one.questions.ok.type, "noul")
			answer(world.posts[2], { system_one = { answers = { ok = { p = 1 } } } })
			helpers.assert_eq(done[1][1].ok.p, 1)
			helpers.assert_true(World.logged(world, "info", "'system_one'"))
			remote.decide(entry, "state", QUESTIONS, on_done)
			answer(world.posts[3], { content = "no answers here" })
			helpers.assert_eq(done[2][2], "Backboard returned no Jev answers")
			helpers.assert_eq(remote.decide(entry, { a = 1 }, QUESTIONS, on_done), false)
			helpers.assert_eq(done[3][2], "a Backboard message carries a text state only")
		end)
	end)

end)

helpers.describe("api_remote: the key test", function()

	helpers.it("sends the shared probe as a chat and times the reply", function()
		World.run(function(remote, world)
			local spec = remote.test_request_spec()
			local on_done, done = sink()
			helpers.assert_eq(remote.test(OPENAI, on_done), true)
			local sent = Json.decode(world.posts[1].body)
			helpers.assert_eq(sent.messages[1].content, spec.system_prompt)
			helpers.assert_eq(sent.messages[2].content, spec.user_text)
			helpers.assert_eq(sent.temperature, spec.temperature)
			helpers.assert_eq(sent.max_tokens, spec.max_tokens)
			world.now = world.now + 2
			answer(world.posts[1], '{"choices":[{"message":{"content":"OK"}}]}')
			helpers.assert_eq(done[1][1], true)
			helpers.assert_eq(done[1][2], "OK")
			helpers.assert_eq(done[1][3], 2000)
			helpers.assert_eq(done[1].n, 3)
			remote.test(OPENAI, on_done)
			local receipt = { kind = "curl" }
			world.posts[2].callback({ ok = false, status = 0, error = "down", failure_receipt = receipt })
			helpers.assert_eq(done[2][1], false)
			helpers.assert_eq(done[2][2], "down")
			helpers.assert_eq(done[2][4], receipt)
		end)
	end)

	helpers.it("tests a decisions provider on its own owner, leaving a prediction alone", function()
		World.run(function(remote, world)
			local chat_done, chats = sink()
			remote.chat(OPENAI, nil, { { role = "user", content = "u" } }, nil, nil, chat_done)
			local on_done, done = sink()
			helpers.assert_eq(remote.test(JEV, on_done), true)
			helpers.assert_eq(#world.cancels, 0)
			helpers.assert_eq(world.posts[2].options.owner, "llm_remote_probe")
			helpers.assert_eq(Json.decode(world.posts[2].body).state, "ping")
			world.now = world.now + 1
			answer(world.posts[2], { answers = { ok = 1 } })
			helpers.assert_eq(done[1][1], true)
			helpers.assert_eq(Json.decode(done[1][2]).ok, 1)
			helpers.assert_eq(done[1][3], 1000)
			helpers.assert_eq(remote.is_active(), true, "the prediction is still in flight")
			remote.test(JEV, on_done)
			helpers.assert_eq(remote.cancel(), true)
			helpers.assert_eq(remote.is_active(), false)
			helpers.assert_eq(world.cancels[#world.cancels], "llm_remote_probe")
		end)
	end)

	helpers.it("sends nothing to a caller that is not authorized", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			helpers.assert_eq(remote.test(OPENAI, on_done, function() return false end), false)
			helpers.assert_eq(remote.test(JEV, on_done, "yes"), false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#done, 0)
		end)
	end)

end)

helpers.describe("api_remote: local model listing", function()

	local LOCAL = { id = "l", provider = "openai_compat", base_url = "http://127.0.0.1:1234/v1", token = "", model = "m" }

	--- A copy of the local entry.
	--- @return table
	local function local_entry()
		local copy = {}
		for key, value in pairs(LOCAL) do copy[key] = value end
		return copy
	end

	helpers.it("reads <base>/models without following redirects", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			helpers.assert_eq(remote.models(local_entry(), on_done), true)
			local get = world.gets[1]
			helpers.assert_eq(get.url, "http://127.0.0.1:1234/v1/models")
			helpers.assert_eq(get.options.follow_redirects, false)
			helpers.assert_eq(get.options.owner, "llm_remote")
			helpers.assert_eq(get.options.timeout_ms,
				require("core.timing.engine.timings").ms("llm", "local_server_probe_timeout_ms"))
			answer(get, { data = { { id = "b" }, { id = "a" } } })
			helpers.assert_eq(table.concat(done[1][1], ","), "b,a")
			helpers.assert_nil(done[1][2])
		end)
	end)

	helpers.it("refuses a changed entry, a bad answer and a non-OpenAI format", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			local entry = local_entry()
			remote.models(entry, on_done)
			entry.model = "changed"
			answer(world.gets[1], { data = { { id = "a" } } })
			helpers.assert_eq(done[1][2], "identity_changed")
			helpers.assert_eq(#done, 1)
			remote.models(local_entry(), on_done)
			world.gets[2].callback({ ok = false, status = 401 })
			helpers.assert_eq(done[2][2], "http_failure")
			helpers.assert_eq(remote.models({ provider = "anthropic", token = "k" }, on_done), false)
			helpers.assert_eq(done[3][2], "unsupported_models")
			helpers.assert_eq(remote.models({ provider = "nobody" }, on_done), false)
			helpers.assert_eq(done[4][2], "unknown provider nobody")
			world.refuse = "get"
			helpers.assert_eq(remote.models(local_entry(), on_done), false)
			helpers.assert_eq(done[5][2], "HTTP transport unavailable")
		end)
	end)

end)

--- The listing state one entry ends with after its provider answers.
--- @param remote table
--- @param world table
--- @param entry table
--- @param result table|nil Nil leaves the request unanswered.
--- @return table states, table|nil get
local function listing(remote, world, entry, result)
	local states = {}
	remote.list_models(entry, function(state) states[#states + 1] = state end)
	local get = world.gets[#world.gets]
	if result and get then get.callback(result) end
	return states, get
end

helpers.describe("api_remote: model selector listing", function()

	helpers.it("asks each format's listing address with its key", function()
		World.run(function(remote, world)
			local urls = {
				openai = "https://api.openai.com/v1/models",
				anthropic = "https://api.anthropic.com/v1/models",
				gemini = "https://generativelanguage.googleapis.com/v1beta/models?key=k%26y",
				perplexity = "https://api.perplexity.ai/v1/models",
			}
			for id, url in pairs(urls) do
				local _, get = listing(remote, world, { provider = id, token = "k&y" })
				helpers.assert_eq(get.url, url, id)
				helpers.assert_eq(get.options.owner, "llm_remote_listing")
				helpers.assert_eq(get.options.follow_redirects, false)
				helpers.assert_eq(get.options.timeout_ms,
					require("core.timing.engine.timings").ms("llm", "request_timeout_ms"))
			end
		end)
	end)

	helpers.it("lists ids, or says why it cannot", function()
		World.run(function(remote, world)
			local entry = { provider = "openai", token = "k" }
			local listed = listing(remote, world, entry, { ok = true, body = '{"data":[{"id":"b"},{"id":"a"}]}' })
			helpers.assert_eq(listed[1].state, "listed")
			helpers.assert_eq(table.concat(listed[1].ids, ","), "a,b")
			local gemini = listing(remote, world, { provider = "gemini", token = "k" },
				{ ok = true, body = '{"models":[{"name":"models/g1"}]}' })
			helpers.assert_eq(gemini[1].ids[1], "g1")
			helpers.assert_eq(listing(remote, world, entry, { ok = false, status = 403 })[1].reason, "refused")
			helpers.assert_eq(listing(remote, world, entry, { ok = false, status = 0 })[1].reason, "unavailable")
			helpers.assert_eq(listing(remote, world, entry, { ok = true, body = "{}" })[1].reason, "unreadable")
			helpers.assert_eq(listing(remote, world, entry, { ok = true, body = "nope" })[1].reason, "unreadable")
			helpers.assert_eq(listing(remote, world, { provider = "typesafe", token = "k" })[1].reason, "unsupported")
			helpers.assert_eq(listing(remote, world, { provider = "openai", token = "" })[1].reason, "unsupported")
			world.refuse = "get"
			local refused = listing(remote, world, entry)
			helpers.assert_eq(refused[1].state, "failed")
			helpers.assert_eq(refused[1].reason, "unavailable")
			local ok = pcall(remote.list_models, entry)
			helpers.assert_eq(ok, false, "a callback is required")
		end)
	end)

end)

helpers.describe("api_remote: capability listing fetch", function()

	local ENTRY = { provider = "anthropic", model = "claude-x", token = "k" }

	helpers.it("schedules one fetch with the largest page and its own owner", function()
		World.run(function(remote, world)
			helpers.assert_eq(remote.refresh_capabilities(ENTRY), true)
			helpers.assert_eq(#world.gets, 0, "nothing is sent before the next tick")
			helpers.assert_eq(remote.refresh_capabilities(ENTRY), false, "a pending fetch is not repeated")
			world.deferred[1]()
			local get = world.gets[1]
			helpers.assert_eq(get.url, "https://api.anthropic.com/v1/models?limit=1000")
			helpers.assert_eq(get.options.owner, "llm_remote_capabilities")
			helpers.assert_eq(get.options.follow_redirects, false)
			helpers.assert_eq(remote.refresh_capabilities({ provider = "openai", token = "k" }), false)
			helpers.assert_eq(remote.refresh_capabilities(nil), false)
		end)
	end)

	helpers.it("appends the page to a gemini address that already has a query", function()
		World.run(function(remote, world)
			remote.refresh_capabilities({ provider = "gemini", token = "k" })
			world.deferred[1]()
			helpers.assert_eq(world.gets[1].url,
				"https://generativelanguage.googleapis.com/v1beta/models?key=k&pageSize=1000")
		end)
	end)

	helpers.it("ends the attempt when it cannot be scheduled, sent or read", function()
		World.run(function(remote, world)
			local cache = remote._capabilities_for_test()
			world.defer_result = false
			helpers.assert_eq(remote.refresh_capabilities(ENTRY), false)
			helpers.assert_nil(cache.anthropic.pending)
			helpers.assert_true(cache.anthropic.at ~= nil)
			world.defer_result = nil
			cache.anthropic.at = 0
			remote.refresh_capabilities(ENTRY)
			world.refuse = "get"
			world.deferred[#world.deferred]()
			helpers.assert_nil(cache.anthropic.pending)
			world.refuse = nil
			for _, result in ipairs({ { ok = false, status = 500 }, { ok = true, body = "nope" }, { ok = true, body = "{}" } }) do
				cache.anthropic.at = 0
				remote.refresh_capabilities(ENTRY)
				world.deferred[#world.deferred]()
				world.gets[#world.gets].callback(result)
				helpers.assert_nil(cache.anthropic.pending)
				helpers.assert_nil(cache.anthropic.records)
			end
		end)
	end)

end)
