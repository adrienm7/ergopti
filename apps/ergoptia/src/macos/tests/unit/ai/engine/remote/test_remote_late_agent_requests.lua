--- tests/unit/ai/engine/remote/test_remote_late_agent_requests.lua

--- ==============================================================================
--- MODULE: Remote API Agent And Screenshot Requests
--- DESCRIPTION:
--- The agent and screen reading name their own provider, whatever the AI menu
--- uses. These tests pin which entry and key each request runs with, what the
--- body carries, and which short reason its caller receives on every failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

local function world_of(...)
	local w = Fixture.new()
	w.api.set_entries({ ... })
	return w
end

--- Sends one chat request and records its outcome.
--- @return table outcome { texts, failures, returned }
local function chat(w, spec)
	spec = spec or {}
	local outcome = {}
	local on_text, on_fail
	outcome.texts, on_text = Fixture.recorder()
	outcome.failures, on_fail = Fixture.recorder()
	outcome.returned = w.api[spec.call or "request_chat"](spec.provider or "openai", spec.model or "m1",
		spec.body or { model = "m1", messages = {} }, on_text, on_fail, spec.use, spec.current)
	return outcome
end

--- Asserts the only failure of a request.
local function assert_failed(outcome, reason)
	helpers.assert_eq(#outcome.failures, 1)
	helpers.assert_eq(outcome.failures[1][1], reason)
	helpers.assert_eq(#(outcome.texts or {}), 0)
end

local function local_entry(fields)
	local entry = { id = "l1", provider = "lmstudio", token = "", model = "", base_url = "http://127.0.0.1:9999/v1" }
	for key, value in pairs(fields or {}) do entry[key] = value end
	return entry
end

helpers.describe("remote provider status", function()

	helpers.it("names what a request misses", function()
		local w = world_of(Fixture.entry({ token = "" }), Fixture.entry({ id = "t", provider = "typesafe" }))
		for _, case in ipairs({
			{ {}, "system2", false, "unknown_provider" },
			{ "ghost", "system2", false, "unknown_provider" },
			{ "typesafe", "system2", false, "unsupported" },
			{ "anthropic", "system2", false, "no_entry" },
			{ "openai", "system2", false, "missing_token" },
			{ "typesafe", "system1", true, nil },
			{ "lmstudio", "vision", true, nil },
		}) do
			local ready, reason = w.api.provider_status(case[1], case[2])
			helpers.assert_eq(ready, case[3])
			helpers.assert_eq(reason, case[4])
		end
	end)

	helpers.it("reads the vision use for a screenshot", function()
		local w = world_of(Fixture.entry({ id = "p", provider = "perplexity" }), Fixture.entry())
		helpers.assert_eq(w.api.provider_status("perplexity", "system2"), true)
		local ready, reason = w.api.vision_provider_status("perplexity")
		helpers.assert_eq(ready, false)
		helpers.assert_eq(reason, "unsupported")
		helpers.assert_eq(w.api.vision_provider_status("openai"), true)
	end)

	helpers.it("names a provider's format", function()
		local w = Fixture.new()
		helpers.assert_eq(w.api.provider_format("anthropic"), "anthropic")
		helpers.assert_nil(w.api.provider_format("ghost"))
	end)
end)

helpers.describe("remote agent request: whose key", function()

	helpers.it("prefers the active entry of the provider, else its first one", function()
		local w = world_of(Fixture.entry({ id = "a", provider = "anthropic", token = "ka" }),
			Fixture.entry({ id = "o1", token = "k1" }), Fixture.entry({ id = "o2", token = "k2" }))
		w.api.set_active_entry_id("a")
		chat(w)
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer k1")
		w.api.set_active_entry_id("o2")
		chat(w)
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer k2")
	end)

	helpers.it("sends a local server without an entry to its default or pending address", function()
		local w = Fixture.new()
		chat(w, { provider = "lmstudio" })
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:1234/v1/chat/completions")
		helpers.assert_nil(w.sent[1].headers.Authorization)
		w.servers.set_pending("lmstudio", { base_url = "http://127.0.0.1:7777/v1", token = "typed" })
		chat(w, { provider = "lmstudio" })
		helpers.assert_eq(w.sent[2].url, "http://127.0.0.1:7777/v1/chat/completions")
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer typed")
	end)

	helpers.it("names the server when its pending address is invalid", function()
		local w = Fixture.new()
		w.servers.set_pending("lmstudio", { base_url = "ftp://x.test" })
		assert_failed(chat(w, { provider = "lmstudio" }), "invalid_endpoint")
		w.assert_logged("error", "for provider 'lmstudio' (entry 'local:lmstudio'): ")
	end)

	helpers.it("borrows the key of a local server's own settings", function()
		local w = Fixture.new()
		w.servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4242/v1", api_key = "file-key",
			pids = { 1 }, source = "config" } })
		helpers.assert_eq(chat(w, { provider = "lmstudio" }).returned, true)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:4242/v1/chat/completions")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer file-key")
	end)

	helpers.it("waits for a stored key", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local outcome = chat(w)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(#w.sent, 0)
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-stored")
	end)

	helpers.it("fails on a key the Keychain does not give", function()
		for _, case in ipairs({ { false, "sk" }, { true, "" }, { true, nil }, { false, nil } }) do
			local w = world_of(Fixture.entry({ token = STORED }))
			local outcome = chat(w)
			w.reads[1].finish(case[1], case[2], "locked")
			assert_failed(outcome, "missing_token")
			helpers.assert_eq(#w.sent, 0)
			w.assert_logged("error", "Agent request for provider 'openai' has no usable key (entry 'e1'): locked.")
			helpers.assert_eq(w.api.provider_status("openai", "system2"), true)
		end
	end)

	helpers.it("remembers a key the Keychain no longer holds", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		chat(w)
		w.reads[1].finish(false, nil, "absent")
		local _, reason = w.api.provider_status("openai", "system2")
		helpers.assert_eq(reason, "missing_token")
	end)

	helpers.it("drops a key whose entry changed while it was read", function()
		local changes = {
			function(w) w.api.set_entries({ w.api.get_entries()[1] }) end,
			function(w) w.api.set_entries({}) end,
			function(w) table.remove(w.api.get_entries()) end,
			function(w) w.api.get_entries()[1].id = "other" end,
			function(w) w.api.get_entries()[1].token = "sk-other" end,
			function(w) w.api.get_entries()[1].base_url = "https://other.test/v1" end,
			function(w) w.api.get_entries()[1].model = "other" end,
		}
		for index, change in ipairs(changes) do
			local w = world_of(Fixture.entry({ token = STORED }))
			local outcome = chat(w)
			change(w)
			w.reads[1].finish(true, "sk-stored")
			assert_failed(outcome, "stale_identity")
			helpers.assert_eq(#w.sent, 0, "change " .. index)
		end
	end)

	helpers.it("names an invalid endpoint by what was asked", function()
		for _, case in ipairs({ { call = "request_chat", label = "agent" }, { call = "request_vision", label = "vision" } }) do
			local w = world_of(Fixture.entry({ base_url = "ftp://x.test" }))
			assert_failed(chat(w, { call = case.call }), "invalid_endpoint")
			w.assert_logged("error", "Remote " .. case.label .. " refused invalid endpoint")
			helpers.assert_eq(#w.sent, 0)
		end
	end)
end)

helpers.describe("remote agent request: an exchanged key", function()

	local WATSONX = { provider = "watsonx", base_url = "https://us-south.ml.cloud.ibm.com/ml/gateway/v1", token = "ibm-key" }

	--- Starts a request and returns its pending token exchange.
	local function exchange()
		local w = world_of(Fixture.entry(WATSONX))
		local outcome = chat(w, { provider = "watsonx" })
		while #w.timers > 0 do w.fire_timers() end
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].client, "access")
		return w, outcome
	end

	helpers.it("sends the access token, never the key", function()
		local w, outcome = exchange()
		w.sent[1].answer(Fixture.json_answer({ access_token = "short", expires_in = 3600 }))
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer short")
		helpers.assert_eq(#outcome.failures, 0)
	end)

	helpers.it("exchanges no key of an entry that is gone", function()
		local w = world_of(Fixture.entry({ provider = "watsonx", base_url = WATSONX.base_url, token = STORED }))
		local outcome = chat(w, { provider = "watsonx" })
		w.api.set_entries({})
		w.reads[1].finish(true, "ibm-key")
		while #w.timers > 0 do w.fire_timers() end
		assert_failed(outcome, "stale_identity")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("fails when the exchange is refused", function()
		local w, outcome = exchange()
		w.sent[1].answer({ ok = false, status = 500, body = "" })
		assert_failed(outcome, "access_token_unavailable")
		helpers.assert_eq(w.logged("error", "Agent request for provider 'watsonx' has no access token: "), 1)
		helpers.assert_eq(#w.sent, 1)
	end)

	helpers.it("drops a token whose entry changed during the exchange", function()
		local w, outcome = exchange()
		w.api.set_entries({})
		w.sent[1].answer(Fixture.json_answer({ access_token = "short", expires_in = 3600 }))
		assert_failed(outcome, "stale_identity")
		helpers.assert_eq(#w.sent, 1)
	end)
end)

helpers.describe("remote agent request: the body", function()

	helpers.it("posts the body on the agent's own client and hands the text over", function()
		local w = world_of(Fixture.entry())
		local outcome = chat(w)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(w.sent[1].client, "vision")
		helpers.assert_eq(w.sent[1].method, "post")
		helpers.assert_eq(w.sent[1].url, "https://api.openai.com/v1/chat/completions")
		helpers.assert_eq(Fixture.body(w.sent[1]).model, "m1")
		w.assert_logged("info", ("Agent request to provider 'openai' (model m1, %d byte(s)) -> https://api.openai.com/v1/chat/completions.")
			:format(#w.sent[1].body))
		w.clock = 1002
		w.sent[1].answer(Fixture.chat_answer("<think>x</think>Yes"))
		helpers.assert_eq(#outcome.texts, 1)
		helpers.assert_eq(outcome.texts[1][1], "Yes")
		helpers.assert_eq(#outcome.failures, 0)
		w.assert_logged("info", "Agent answer of provider 'openai' received in 2000ms (3 char(s)).")
		helpers.assert_eq(w.logged("warn", "Over budget"), 0)
	end)

	helpers.it("reports an answer slower than the budget", function()
		local w = world_of(Fixture.entry())
		chat(w)
		w.clock = 1003.5
		w.sent[1].answer(Fixture.chat_answer("Yes"))
		w.assert_logged("warn", "Over budget: llm.remote took 3500 ms (budget 3000 ms).")
	end)

	helpers.it("adds the model's catalogue fields under the body's own", function()
		for _, call in ipairs({ "request_chat", "request_vision" }) do
			local w = world_of(Fixture.entry())
			w.api.PROVIDERS.openai.model_extras = { m1 = { top_k = 7, seed = 1 }, m2 = { top_p = 1 } }
			chat(w, { call = call, body = { model = "m1", seed = 5 } })
			local body = Fixture.body(w.sent[1])
			helpers.assert_eq(body.top_k, 7)
			helpers.assert_eq(body.seed, 5)
			helpers.assert_nil(body.top_p)
			w.api.PROVIDERS.openai.model_extras = nil
			chat(w, { call = call, body = { model = "m1" } })
			helpers.assert_nil(Fixture.body(w.sent[2]).top_k)
		end
	end)

	helpers.it("adds a local server's own fields, and none to another format", function()
		local w = Fixture.new()
		chat(w, { provider = "lmstudio" })
		helpers.assert_eq(Fixture.body(w.sent[1]).chat_template_kwargs.enable_thinking, false)
		w.api.set_entries({ Fixture.entry({ provider = "anthropic" }) })
		w.api.PROVIDERS.anthropic.model_extras = { m1 = { top_k = 7 } }
		w.api.PROVIDERS.anthropic.request_fields = { seed = 1 }
		chat(w, { provider = "anthropic" })
		local body = Fixture.body(w.sent[2])
		helpers.assert_nil(body.top_k)
		helpers.assert_nil(body.seed)
		helpers.assert_eq(w.sent[2].headers["x-api-key"], "sk-one")
	end)

	helpers.it("asks the provider's capability listing beside the request", function()
		local w = world_of(Fixture.entry({ provider = "openrouter" }))
		chat(w, { provider = "openrouter" })
		helpers.assert_eq(#w.sent, 1)
		w.fire_timers()
		helpers.assert_eq(w.sent[2].url, "https://openrouter.ai/api/v1/models")
	end)

	helpers.it("requires its callbacks, its model, its body and a callable authority", function()
		local w = world_of(Fixture.entry())
		local noop = function() end
		local api = w.api
		for _, case in ipairs({
			{ function() api.request_chat("openai", "m", {}, nil, noop) end, "api_remote.Agent request: on_text and on_fail must be functions" },
			{ function() api.request_chat("openai", "m", {}, noop, nil) end, "api_remote.Agent request: on_text and on_fail must be functions" },
			{ function() api.request_vision("openai", "m", {}, noop, nil) end,  "api_remote.Vision request: on_text and on_fail must be functions" },
			{ function() api.request_chat("openai", "m", {}, noop, noop, nil, true) end, "api_remote.Agent request: current must be a function" },
			{ function() api.request_chat("openai", "", {}, noop, noop) end, "api_remote.Agent request: a model and a body are required" },
			{ function() api.request_chat("openai", nil, {}, noop, noop) end, "a model and a body are required" },
			{ function() api.request_chat("openai", "m", nil, noop, noop) end, "a model and a body are required" },
		}) do
			Fixture.assert_raises(case[1], case[2])
		end
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("refuses a wrong authority before it reads the key", function()
		local w = world_of(Fixture.entry({ token = STORED }), Fixture.entry({ id = "b", provider = "backboard", token = STORED }),
			Fixture.entry({ id = "t", provider = "typesafe", token = STORED }))
		local noop = function() end
		for _, call in ipairs({
			function() w.api.request_chat("openai", "m", {}, noop, noop, nil, true) end,
			function() w.api.request_backboard("backboard", { model = "a/b" }, noop, noop, nil, true) end,
			function() w.api.request_decisions("typesafe", "m", "s", {}, noop, noop, true) end,
		}) do Fixture.assert_raises(call, "current must be a function") end
		helpers.assert_eq(#w.reads, 0)
	end)

	helpers.it("names an authority it cannot read, and contains a callback that raises", function()
		local broken = function() error("no state") end
		local w = world_of(Fixture.entry(), Fixture.entry({ id = "t", provider = "typesafe" }))
		assert_failed(chat(w, { current = broken }), "cancelled")
		helpers.assert_eq(w.logged("error", "Agent request authority check failed: "), 1)
		w.api.request_decisions("typesafe", "m", "s", { ok = {} }, function() end, Fixture.raiser(), broken)
		helpers.assert_eq(w.logged("error", "Decisions request authority check failed: "), 1)
		w.assert_logged("error", "Callback 'on_fail' raised: ")
		w.api.request_chat("openai", "m1", { model = "m1" }, Fixture.raiser(), function() end)
		w.sent[1].answer(Fixture.chat_answer("Yes"))
		w.assert_logged("error", "Callback 'on_text' raised: ")
	end)

	helpers.it("answers false with the reason when nothing can be sent", function()
		for _, case in ipairs({
			{ provider = "ghost", reason = "unknown_provider", line = "Agent request refused for provider 'ghost': unknown_provider." },
			{ provider = "typesafe", reason = "unsupported", line = "Agent request refused for provider 'typesafe': unsupported." },
			{ provider = "typesafe", use = "system1", reason = "unsupported",
				line = "Agent request refused for provider 'typesafe': a decisions provider takes no prebuilt body." },
			{ provider = "backboard", reason = "unsupported",
				line = "Agent request refused for provider 'backboard': a backboard provider takes no prebuilt body." },
			{ provider = "perplexity", call = "request_vision", reason = "unsupported",
				line = "Vision request refused for provider 'perplexity': unsupported." },
		}) do
			local w = world_of(Fixture.entry({ id = "t", provider = "typesafe" }), Fixture.entry({ id = "b", provider = "backboard" }),
				Fixture.entry({ id = "p", provider = "perplexity" }))
			local outcome = chat(w, case)
			helpers.assert_eq(outcome.returned, false)
			assert_failed(outcome, case.reason)
			w.assert_logged("error", case.line)
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("fails on a model that makes no address, or a body that does not encode", function()
		local w = world_of(Fixture.entry({ provider = "gemini" }))
		assert_failed(chat(w, { provider = "gemini", model = "models/" }), "invalid_endpoint")
		w.assert_logged("error", "Remote agent refused invalid endpoint configuration for provider 'gemini' (entry 'e1'): Gemini model name is empty")
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		assert_failed(chat(w, { provider = "gemini" }), "encode_failed")
		w.assert_logged("error", "Agent request body encode failed: bad value.")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("sends nothing once its action was revoked", function()
		for _, call in ipairs({ "request_chat", "request_vision" }) do
			local w = world_of(Fixture.entry())
			local failures, on_fail = Fixture.recorder()
			local arguments = { "openai", "m1", { model = "m1" }, function() end, on_fail }
			local position = call == "request_chat" and 7 or 6
			arguments[position] = function() return false end
			w.api[call](table.unpack(arguments, 1, position))
			helpers.assert_eq(#w.sent, 0)
			helpers.assert_eq(#failures, 1)
			helpers.assert_eq(failures[1][1], "cancelled")
		end
	end)
end)

helpers.describe("remote agent request: a failed answer", function()

	helpers.it("names the status, and logs the provider's own message", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 500, body = '{"message":"overloaded"}', error = "e" }, reason = "http_500",
				line = "failed in 1000ms: HTTP 500 (overloaded)." },
			{ response = { ok = false, error = "no route" }, reason = "http_unknown", line = "failed in 1000ms: HTTP nil (no route)." },
			{ response = { ok = false, status = 0 }, reason = "http_0", line = "failed in 1000ms: HTTP 0 ()." },
		}) do
			local w = world_of(Fixture.entry())
			local outcome = chat(w)
			w.clock = 1001
			w.sent[1].answer(case.response)
			assert_failed(outcome, case.reason)
			w.assert_logged("error", "Agent request to provider 'openai' " .. case.line)
		end
	end)

	helpers.it("fails on an answer without text", function()
		local w = world_of(Fixture.entry())
		local outcome = chat(w)
		w.sent[1].answer(Fixture.chat_answer("<think>only</think>"))
		assert_failed(outcome, "empty_answer")
		w.assert_logged("warn", "Agent answer of provider 'openai' holds no text (0ms).")
	end)

	helpers.it("reports a local server's failure until it answers", function()
		local w = world_of(local_entry())
		local reports, on_report = Fixture.recorder()
		w.servers.set_failure_handler(on_report)
		chat(w, { provider = "lmstudio" })
		w.sent[1].answer({ ok = false, status = 404, body = '{"message":"no such model"}' })
		chat(w, { provider = "lmstudio" })
		w.sent[2].answer(Fixture.chat_answer("Yes"))
		chat(w, { provider = "lmstudio" })
		w.sent[3].answer({ ok = false, status = 404 })
		helpers.assert_eq(#reports, 2)
		helpers.assert_eq(reports[1][1], "lmstudio")
		helpers.assert_eq(reports[1][3].status, 404)
		helpers.assert_eq(reports[1][3].message, "no such model")
		helpers.assert_eq(reports[1][3].model, "m1")
	end)

	local REFUSED = { ok = false, status = 400, body = '{"error":{"message":"Unknown parameter: reasoning_effort"}}' }

	helpers.it("sends the body once more without a refused thinking field", function()
		local w = world_of(Fixture.entry())
		local outcome = chat(w, { model = "gpt-6", body = { model = "gpt-6" } })
		helpers.assert_eq(type(Fixture.body(w.sent[1]).reasoning_effort), "string")
		w.sent[1].answer(REFUSED)
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.sent[2].client, "vision")
		helpers.assert_eq(w.sent[2].url, w.sent[1].url)
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer sk-one")
		helpers.assert_nil(Fixture.body(w.sent[2]).reasoning_effort)
		helpers.assert_eq(#outcome.failures, 0)
		w.sent[2].answer(REFUSED)
		helpers.assert_eq(#w.sent, 2, "never a third time")
		assert_failed(outcome, "http_400")
	end)

	helpers.it("does not send it again when it no longer encodes or its action was revoked", function()
		local w = world_of(Fixture.entry())
		local outcome = chat(w, { model = "gpt-6", body = { model = "gpt-6" } })
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		w.sent[1].answer(REFUSED)
		helpers.assert_eq(#w.sent, 1)
		assert_failed(outcome, "http_400")

		local revoked = world_of(Fixture.entry())
		local allowed = true
		local cancelled = chat(revoked, { model = "gpt-6", body = { model = "gpt-6" }, current = function() return allowed end })
		allowed = false
		revoked.sent[1].answer(REFUSED)
		helpers.assert_eq(#revoked.sent, 1)
		helpers.assert_eq(cancelled.failures[1][1], "cancelled")
	end)
end)

helpers.describe("remote Backboard request", function()

	local SPEC = { model = "openai/gpt-x", system = "Sys", text = "Hi", questions = { ok = { type = "noul" } } }

	local function backboard(w, spec, use, current)
		local outcome = {}
		local on_answer, on_fail
		outcome.answers, on_answer = Fixture.recorder()
		outcome.failures, on_fail = Fixture.recorder()
		outcome.returned = w.api.request_backboard("backboard", spec or SPEC, on_answer, on_fail, use, current)
		return outcome
	end

	--- A request whose assistant exists already.
	local function sent_message(w, spec)
		local outcome = backboard(w, spec)
		w.sent[1].answer(Fixture.json_answer({ assistant_id = "as-1" }))
		helpers.assert_eq(#w.sent, 2)
		return outcome
	end

	helpers.it("sends the message on the agent's client and hands the decoded answer over", function()
		local w = world_of(Fixture.entry({ provider = "backboard" }))
		local outcome = sent_message(w)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(w.sent[2].client, "vision")
		helpers.assert_eq(w.sent[2].headers["X-API-Key"], "sk-one")
		local body = Fixture.body(w.sent[2])
		helpers.assert_eq(body.content, "Hi")
		helpers.assert_eq(body.system_prompt, "Sys")
		helpers.assert_eq(body.system_one.questions.ok.type, "noul")
		w.assert_logged("info", "Agent request to provider 'backboard' (model openai/gpt-x, 2 byte(s)).")
		w.clock = 1004
		w.sent[2].answer(Fixture.json_answer({ content = "Yes" }))
		helpers.assert_eq(#outcome.answers, 1)
		helpers.assert_eq(outcome.answers[1][1].content, "Yes")
		helpers.assert_eq(#outcome.failures, 0)
		w.assert_logged("info", "Agent answer of provider 'backboard' received in 4000ms.")
		w.assert_logged("warn", "Over budget: llm.remote took 4000 ms (budget 3000 ms).")
	end)

	helpers.it("contains a callback that raises", function()
		local w = world_of(Fixture.entry({ provider = "backboard" }))
		w.api.request_backboard("backboard", SPEC, Fixture.raiser(), function() end)
		w.sent[1].answer(Fixture.json_answer({ assistant_id = "as-1" }))
		w.sent[2].answer(Fixture.json_answer({ content = "Yes" }))
		w.assert_logged("error", "Callback 'on_answer' raised: ")
	end)

	helpers.it("counts no bytes for a missing text", function()
		local w = world_of(Fixture.entry({ provider = "backboard" }))
		backboard(w, { model = "openai/gpt-x" })
		w.assert_logged("info", "(model openai/gpt-x, 0 byte(s)).")
	end)

	helpers.it("names a refused message and an answer that is no JSON", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 500, body = '{"message":"down"}' }, reason = "http_500", level = "error",
				line = "Agent request to provider 'backboard' failed in 1000ms: HTTP 500 (down)." },
			{ response = { ok = false, error = "no route" }, reason = "http_unknown", level = "error",
				line = "failed in 1000ms: HTTP nil (no route)." },
			{ response = { ok = false, status = 0 }, reason = "http_0", level = "error", line = "HTTP 0 ()." },
			{ response = { ok = true, status = 200, body = "<html>" }, reason = "empty_answer", level = "warn",
				line = "Agent answer of provider 'backboard' is not JSON (1000ms)." },
		}) do
			local w = world_of(Fixture.entry({ provider = "backboard" }))
			local outcome = sent_message(w)
			w.clock = 1001
			w.sent[2].answer(case.response)
			helpers.assert_eq(#outcome.answers, 0)
			assert_failed(outcome, case.reason)
			w.assert_logged(case.level, case.line)
		end
	end)

	helpers.it("hands over a failed assistant and a revoked action", function()
		local w = world_of(Fixture.entry({ provider = "backboard" }))
		local outcome = backboard(w)
		w.sent[1].answer({ ok = false, status = 401 })
		assert_failed(outcome, "assistant_http_401")
		helpers.assert_eq(outcome.failures[1].n, 1, "the caller receives a short reason only")
		assert_failed(backboard(w, nil, nil, function() return false end), "cancelled")
		helpers.assert_eq(#w.sent, 1)
	end)

	helpers.it("refuses another provider, and a use Backboard does not serve", function()
		local w = world_of(Fixture.entry())
		local failures, on_fail = Fixture.recorder()
		helpers.assert_eq(w.api.request_backboard("openai", SPEC, function() end, on_fail), false)
		helpers.assert_eq(failures[1][1], "unsupported")
		w.assert_logged("error", "Backboard request refused: provider 'openai' is not a Backboard provider.")
		helpers.assert_eq(#w.sent, 0)

		local board = world_of(Fixture.entry({ provider = "backboard" }))
		local outcome = backboard(board, nil, "vision")
		helpers.assert_eq(outcome.returned, false)
		assert_failed(outcome, "unsupported")
		-- Not the spec's own use, but the one the request serves by default
		local asked
		board.api.provider_status = function(_, use) asked = use; return false, "no_entry" end
		assert_failed(backboard(board), "no_entry")
		board.assert_logged("error", "Agent request refused for provider 'backboard': no_entry.")
		helpers.assert_eq(asked, "system2")
	end)

	helpers.it("requires its arguments", function()
		local w = world_of(Fixture.entry({ provider = "backboard" }))
		local noop = function() end
		for _, call in ipairs({
			function() w.api.request_backboard("backboard", SPEC, nil, noop) end,
			function() w.api.request_backboard("backboard", SPEC, noop, nil) end,
			function() w.api.request_backboard("backboard", "spec", noop, noop) end,
		}) do Fixture.assert_raises(call, "api_remote.request_backboard: a spec, on_answer and on_fail are required") end
		Fixture.assert_raises(function() w.api.request_backboard("backboard", SPEC, noop, noop, nil, true) end,
			"api_remote.request_backboard: current must be a function")
		helpers.assert_eq(#w.sent, 0)
	end)
end)

helpers.describe("remote decisions request", function()

	local QUESTIONS = { ok = { type = "noul" } }

	local function decide(w, current)
		local outcome = {}
		local on_answers, on_fail
		outcome.answers, on_answers = Fixture.recorder()
		outcome.failures, on_fail = Fixture.recorder()
		outcome.returned = w.api.request_decisions("typesafe", "jev-1", "state", QUESTIONS, on_answers, on_fail, current)
		return outcome
	end

	helpers.it("posts the questions to the endpoint itself and hands the answers over", function()
		local w = world_of(Fixture.entry({ provider = "typesafe" }))
		local outcome = decide(w)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(w.sent[1].client, "vision")
		helpers.assert_eq(w.sent[1].url, "https://api.typesafe.ai/v1/systemone")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-one")
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.model, "jev-1")
		helpers.assert_eq(body.state, "state")
		helpers.assert_eq(body.questions.ok.type, "noul")
		w.assert_logged("info", ("Decisions request to provider 'typesafe' (model jev-1, %d byte(s)) -> https://api.typesafe.ai/v1/systemone.")
			:format(#w.sent[1].body))
		w.clock = 1004
		w.sent[1].answer(Fixture.json_answer({ answers = { ok = { value = true } } }))
		helpers.assert_eq(#outcome.answers, 1)
		helpers.assert_eq(outcome.answers[1].n, 1)
		helpers.assert_eq(outcome.answers[1][1].ok.value, true)
		helpers.assert_eq(#outcome.failures, 0)
		w.assert_logged("info", "Decisions answer of provider 'typesafe' received in 4000ms.")
		w.assert_logged("warn", "Over budget: llm.remote took 4000 ms (budget 3000 ms).")
	end)

	helpers.it("names each failure with a short reason only", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 500, body = '{"message":"down"}' }, reason = "http_500", level = "error",
				line = "Decisions request to provider 'typesafe' failed in 1000ms: HTTP 500 (down)." },
			{ response = { ok = false, error = "no route" }, reason = "http_unknown", level = "error", line = "HTTP nil (no route)." },
			{ response = { ok = false, status = 0 }, reason = "http_0", level = "error", line = "HTTP 0 ()." },
			{ response = Fixture.json_answer({ other = 1 }), reason = "no_answers", level = "warn",
				line = "Decisions answer of provider 'typesafe' holds no answers (keys: other)." },
		}) do
			local w = world_of(Fixture.entry({ provider = "typesafe" }))
			local outcome = decide(w)
			w.clock = 1001
			w.sent[1].answer(case.response)
			helpers.assert_eq(#outcome.answers, 0)
			assert_failed(outcome, case.reason)
			helpers.assert_eq(outcome.failures[1].n, 1)
			w.assert_logged(case.level, case.line)
		end
	end)

	helpers.it("refuses a missing entry, and contains a callback that raises", function()
		local missing = Fixture.new()
		assert_failed(decide(missing), "no_entry")
		missing.assert_logged("error", "Agent request refused for provider 'typesafe': no_entry.")
		local w = world_of(Fixture.entry({ provider = "typesafe" }))
		w.api.request_decisions("typesafe", "m", "s", QUESTIONS, Fixture.raiser(), function() end)
		w.sent[1].answer(Fixture.json_answer({ answers = { ok = true } }))
		w.assert_logged("error", "Callback 'on_answers' raised: ")
	end)

	helpers.it("sends nothing without an encodable body or an authority", function()
		local w = world_of(Fixture.entry({ provider = "typesafe" }))
		assert_failed(decide(w, function() return false end), "cancelled")
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		assert_failed(decide(w), "encode_failed")
		w.assert_logged("error", "Decisions request body encode failed: bad value.")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("refuses another provider and wrong arguments", function()
		local w = world_of(Fixture.entry())
		local noop = function() end
		local failures, on_fail = Fixture.recorder()
		helpers.assert_eq(w.api.request_decisions("openai", "m", "s", QUESTIONS, noop, on_fail), false)
		helpers.assert_eq(failures[1][1], "unsupported")
		w.assert_logged("error", "Decisions request refused: provider 'openai' is not a decisions provider.")
		Fixture.assert_raises(function() w.api.request_decisions("typesafe", "m", "s", QUESTIONS, nil, noop) end,
			"api_remote.request_decisions: on_answers and on_fail must be functions")
		Fixture.assert_raises(function() w.api.request_decisions("typesafe", "m", "s", QUESTIONS, noop, nil) end,
			"on_answers and on_fail must be functions")
		Fixture.assert_raises(function() w.api.request_decisions("typesafe", "m", "s", QUESTIONS, noop, noop, true) end,
			"api_remote.request_decisions: current must be a function")
		helpers.assert_eq(#w.sent, 0)
	end)
end)
