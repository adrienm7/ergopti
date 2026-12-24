--- tests/unit/ai/engine/remote/test_remote_late_inference.lua

--- ==============================================================================
--- MODULE: Remote API Inference Request And Answer
--- DESCRIPTION:
--- One prediction request over HTTP: which model and prompt it carries, which
--- failure its caller and the metrics ledger receive, and how an answer that
--- lost its entry or its caller's authority is dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

local function world_of(entry)
	local w = Fixture.new()
	w.use(entry or Fixture.entry())
	return w
end

--- Sends one raw request.
--- @param w table World.
--- @param spec table|nil { model, system, full, tail, options }.
--- @return table answers, table failures Recorded callback calls.
local function ask(w, spec)
	spec = spec or {}
	local answers, on_raw = Fixture.recorder()
	local failures, on_fail = Fixture.recorder()
	w.api.request_raw(spec.model, spec.system or "Be brief.", spec.full or "Hello", spec.tail or "lo", 0.3, 50,
		on_raw, on_fail, spec.options)
	return answers, failures
end

--- Asserts a single failure call and its arguments.
local function assert_failure(failures, arguments, first)
	helpers.assert_eq(#failures, 1)
	helpers.assert_eq(failures[1].n, arguments)
	if first ~= nil then helpers.assert_eq(failures[1][1], first) end
end

helpers.describe("remote inference: the request", function()

	helpers.it("posts the system prompt, the text, the sampling and the key", function()
		local w = world_of()
		ask(w)
		helpers.assert_eq(#w.sent, 1)
		local request = w.sent[1]
		helpers.assert_eq(request.client, "infer")
		helpers.assert_eq(request.method, "post")
		helpers.assert_eq(request.url, "https://api.openai.com/v1/chat/completions")
		helpers.assert_eq(request.headers.Authorization, "Bearer sk-one")
		local body = Fixture.body(request)
		helpers.assert_eq(body.model, "plain-model")
		helpers.assert_eq(#body.messages, 2)
		helpers.assert_eq(body.messages[1].content, "Be brief.")
		helpers.assert_eq(body.messages[2].content, "Hello")
		helpers.assert_eq(body.temperature, 0.3)
		helpers.assert_eq(body.max_tokens, 50)
		w.assert_logged("debug", "[plain-model] #1 POST -> https://api.openai.com/v1/chat/completions (provider=openai, 5 chars prompt)")
		ask(w)
		helpers.assert_eq(w.logged("debug", "[plain-model] #2 POST -> "), 1, "each request has its own number")
	end)

	helpers.it("puts Gemini's model and key in the address", function()
		local w = world_of(Fixture.entry({ provider = "gemini", model = "g-1" }))
		ask(w)
		helpers.assert_eq(w.sent[1].url,
			"https://generativelanguage.googleapis.com/v1beta/models/g-1:generateContent?key=sk-one")
		helpers.assert_nil(w.sent[1].headers.Authorization)
	end)

	helpers.it("prefers the asked model, then the entry's, then the provider's default", function()
		for _, case in ipairs({
			{ asked = "asked", entry = "own", sent = "asked" },
			{ asked = nil, entry = "own", sent = "own" },
			{ asked = "", entry = "own", sent = "own" },
			{ asked = "", entry = "", sent = "gpt-4o-mini" },
		}) do
			local w = world_of(Fixture.entry({ model = case.entry }))
			ask(w, { model = case.asked })
			helpers.assert_eq(Fixture.body(w.sent[1]).model, case.sent)
		end
		local entry = Fixture.entry()
		entry.model = nil
		local w = world_of(entry)
		ask(w)
		helpers.assert_eq(Fixture.body(w.sent[1]).model, "gpt-4o-mini")
	end)

	helpers.it("fails without a request when no model is known", function()
		local w = world_of(Fixture.entry({ provider = "openai_compat", base_url = "https://x.test/v1", model = "" }))
		local _, failures = ask(w)
		assert_failure(failures, 0)
		helpers.assert_eq(#w.sent, 0)
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
		helpers.assert_eq(w.logged("error", ""), 0, "a caller without a failure callback raises nothing")
	end)

	helpers.it("quotes the prefix and the tail only for a prompt that names both", function()
		for _, case in ipairs({
			{ system = "Use PREFIX and TAIL.", user = 'PREFIX: "Hello"\nTAIL: "lo"' },
			{ system = "Use PREFIX.", user = "Hello" },
			{ system = "Use TAIL.", user = "Hello" },
		}) do
			local w = world_of()
			ask(w, { system = case.system })
			local body = Fixture.body(w.sent[1])
			helpers.assert_eq(body.messages[1].content, case.system)
			helpers.assert_eq(body.messages[2].content, case.user)
		end
	end)

	helpers.it("sends empty text for a missing prefix, tail or context", function()
		local w = world_of()
		w.api.request_raw(nil, "PREFIX TAIL", nil, nil, 0, 1, function() end, function() end)
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[2].content, 'PREFIX: ""\nTAIL: ""')
		w.api.request_raw(nil, "Plain", nil, nil, 0, 1, function() end, function() end)
		helpers.assert_eq(Fixture.body(w.sent[2]).messages[2].content, "")
	end)

	helpers.it("fills the count and empties the context of the instructions", function()
		local w = world_of()
		ask(w, { system = "Give {n} for [{context}] and {n}." })
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.messages[1].content, "Give 1 for [] and 1.")
		helpers.assert_eq(body.messages[2].content, "Hello")
	end)

	helpers.it("empties a context that opens the instructions", function()
		local w = world_of()
		ask(w, { system = "{context}Go." })
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[1].content, "Go.")
	end)

	helpers.it("sends no system message without a system prompt", function()
		local w = world_of()
		w.api.request_raw(nil, nil, "Hello", "lo", 0, 1, function() end, function() end)
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(#body.messages, 1)
		helpers.assert_eq(body.messages[1].content, "Hello")
	end)

	helpers.it("adds the catalogue's fields for the model, and a local server's own fields", function()
		local w = Fixture.new()
		w.api.PROVIDERS.openai.model_extras = { ["plain-model"] = { top_k = 7 }, other = { top_k = 9 } }
		w.use(Fixture.entry())
		ask(w)
		helpers.assert_eq(Fixture.body(w.sent[1]).top_k, 7)
		helpers.assert_nil(Fixture.body(w.sent[1]).chat_template_kwargs)
		w.api.PROVIDERS.openai.model_extras = nil
		ask(w)
		helpers.assert_nil(Fixture.body(w.sent[2]).top_k)

		local server = world_of(Fixture.entry({ provider = "lmstudio", token = "", base_url = "http://127.0.0.1:9999/v1" }))
		ask(server)
		helpers.assert_eq(Fixture.body(server.sent[1]).chat_template_kwargs.enable_thinking, false)
		helpers.assert_nil(server.sent[1].headers.Authorization)
	end)

	helpers.it("asks a provider's capability listing beside the request, with the same key", function()
		local w = world_of(Fixture.entry({ provider = "openrouter" }))
		ask(w)
		helpers.assert_eq(#w.sent, 1, "the listing never delays the request")
		w.fire_timers()
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.sent[2].url, "https://openrouter.ai/api/v1/models")
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer sk-one")
	end)

	helpers.it("requires its callbacks and options to have their types", function()
		local w = world_of()
		local noop = function() end
		Fixture.assert_raises(function() w.api.request_raw(nil, "s", "f", "t", 0, 1, nil, noop) end, "api_remote.request_raw: on_raw must be a function")
		Fixture.assert_raises(function() w.api.request_raw(nil, "s", "f", "t", 0, 1, noop, noop, "chat") end,
			"api_remote.request_raw: options must be a table or nil")
		Fixture.assert_raises(function() w.api.request_raw(nil, "s", "f", "t", 0, 1, noop, noop, { current = true }) end,
			"api_remote.request_raw: current must be a function or nil")
		helpers.assert_eq(#w.sent, 0)
	end)
end)

helpers.describe("remote inference: refusals before the network", function()

	helpers.it("names a missing credential", function()
		local w = world_of(Fixture.entry({ token = "" }))
		local _, failures = ask(w)
		assert_failure(failures, 1)
		helpers.assert_eq(failures[1][1].reason, "no_credential")
		helpers.assert_eq(failures[1][1].status, 0)
		helpers.assert_eq(failures[1][1].message, "")
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
		helpers.assert_eq(w.logged("error", ""), 0)
	end)

	helpers.it("names the missing credential of a resolution that failed or lost its entry", function()
		for _, case in ipairs({ { false, Fixture.entry() }, { true, nil } }) do
			local w = world_of()
			w.api.resolve_active_entry = function(callback) callback(case[1], case[2], "why") end
			local _, failures = ask(w)
			assert_failure(failures, 1)
			helpers.assert_eq(failures[1][1].reason, "no_credential")
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("fails for a retired provider, an invalid endpoint, a missing use and an empty model path", function()
		for _, case in ipairs({
			{ entry = { provider = "ghost" }, level = "warn", line = "names provider 'ghost'" },
			{ entry = { base_url = "ftp://x.test" }, level = "error", line = "Remote inference refused invalid endpoint" },
			{ entry = { provider = "typesafe" }, level = "error",
				line = "[plain-model] #1 refused: provider 'typesafe' serves the agent's System 1 only" },
			{ entry = { provider = "gemini", model = "models/" }, level = "error",
				line = "Remote inference refused invalid endpoint configuration for provider 'gemini' (entry 'e1'): Gemini model name is empty" },
		}) do
			local w = world_of(Fixture.entry(case.entry))
			local _, failures = ask(w)
			assert_failure(failures, 0)
			w.assert_logged(case.level, case.line)
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("fails when the payload cannot be encoded", function()
		local w = world_of()
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		local _, failures = ask(w)
		assert_failure(failures, 0)
		w.assert_logged("error", "[plain-model] #1 Payload encode failed — bad value")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("sends nothing once its caller lost its authority", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local allowed = true
		local _, failures = ask(w, { options = { current = function() return allowed end } })
		allowed = false
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(#w.sent, 0)
		assert_failure(failures, 1, "cancelled")

		local granted = world_of()
		ask(granted, { options = { current = function() return true end } })
		helpers.assert_eq(#granted.sent, 1)
	end)
end)

helpers.describe("remote inference: a callback that raises", function()

	--- Asserts that the failure callback raised once, contained and named.
	local function assert_contained(w)
		w.assert_logged("error", "Callback 'on_fail' raised: ")
		helpers.assert_eq(w.logged("error", "Exception"), 0)
	end

	--- Sends a request whose failure callback raises.
	local function fail_loudly(w, options)
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, Fixture.raiser(), options)
	end

	helpers.it("is contained on every refusal", function()
		for _, fields in ipairs({ { token = "" }, { provider = "ghost" }, { base_url = "ftp://x.test" }, { provider = "typesafe" },
			{ provider = "gemini", model = "models/" }, { provider = "openai_compat", base_url = "https://x.test/v1", model = "" } }) do
			local w = world_of(Fixture.entry(fields))
			fail_loudly(w)
			assert_contained(w)
		end
		local w = world_of()
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		fail_loudly(w)
		assert_contained(w)
	end)

	helpers.it("is contained on every failed answer", function()
		for _, response in ipairs({ { ok = false, status = 500 }, Fixture.chat_answer("") }) do
			local w = world_of()
			fail_loudly(w)
			w.sent[1].answer(response)
			assert_contained(w)
		end
		local w = world_of(Fixture.entry({ provider = "backboard", model = "openai/x" }))
		fail_loudly(w)
		w.sent[1].answer({ ok = false, status = 401 })
		assert_contained(w)
	end)

	helpers.it("is contained when the authority is refused or cannot be read", function()
		local w = world_of()
		fail_loudly(w, { current = function() return false end })
		assert_contained(w)

		local broken = world_of(Fixture.entry({ model = "gpt-6" }))
		local readable = true
		fail_loudly(broken, { current = function() if readable then return true end error("no state") end })
		readable = false
		broken.sent[1].answer({ ok = false, status = 400, body = '{"message":"Unknown parameter: reasoning_effort"}' })
		helpers.assert_eq(#broken.sent, 1)
		helpers.assert_eq(broken.logged("error", "Raw text request authority check failed: "), 1)
		helpers.assert_true(broken.logged("error", "Callback 'on_fail' raised: ") >= 1)
		fail_loudly(broken, { current = function() error("no state") end })
		helpers.assert_eq(broken.logged("error", "Raw text request authority check failed: "), 2)
	end)

	helpers.it("is contained for the answer itself", function()
		local w = world_of()
		w.api.request_raw(nil, "s", "f", "t", 0, 1, Fixture.raiser(), function() end)
		w.sent[1].answer(Fixture.chat_answer("Done"))
		w.assert_logged("error", "Callback 'on_raw' raised: ")
	end)
end)

helpers.describe("remote inference: a failed answer", function()

	helpers.it("hands over the status and the provider's message, and records the failure", function()
		local w = world_of()
		local answers, failures = ask(w, { system = "Give {n}." })
		w.clock = 1002.5
		w.sent[1].answer({ ok = false, status = 429, body = '{"error":{"message":"slow down"}}' })
		assert_failure(failures, 1)
		helpers.assert_eq(failures[1][1].reason, "http_429")
		helpers.assert_eq(failures[1][1].status, 429)
		helpers.assert_eq(failures[1][1].message, "slow down")
		helpers.assert_eq(#answers, 0)
		w.assert_logged("error", "[plain-model] #1 HTTP_ERROR status=429 (response body withheld).")
		helpers.assert_eq(#w.metrics.failed, 1)
		local record = w.metrics.failed[1]
		helpers.assert_eq(record.input, "Hello")
		helpers.assert_eq(record.meta.backend, "api")
		helpers.assert_eq(record.meta.model, "plain-model")
		helpers.assert_eq(record.meta.system_prompt, "Give {n}.")
		helpers.assert_eq(record.meta.user_prompt, "Hello")
		helpers.assert_eq(record.meta.failure_reason, "http_429")
		helpers.assert_eq(record.meta.elapsed_ms, 2500)
	end)

	helpers.it("names an answer without a status", function()
		local w = world_of()
		local _, failures = ask(w)
		w.sent[1].answer({ ok = false })
		helpers.assert_eq(failures[1][1].reason, "http_unknown")
		helpers.assert_eq(failures[1][1].status, 0)
		helpers.assert_eq(failures[1][1].message, "")
		helpers.assert_eq(w.metrics.failed[1].meta.failure_reason, "http_unknown")
	end)

	helpers.it("works without a metrics ledger or a failure callback", function()
		for _, ledger in ipairs({ {}, { log_llm_failed = true, log_llm = true } }) do
			local w = world_of()
			package.loaded["metrics.engine"].log_llm_failed = ledger.log_llm_failed
			package.loaded["metrics.engine"].log_llm = ledger.log_llm
			w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
			w.sent[1].answer({ ok = false, status = 500 })
			w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
			w.sent[2].answer(Fixture.chat_answer(""))
			helpers.assert_eq(w.logged("error", "Exception"), 0)
		end
	end)

	helpers.it("records an answer without text", function()
		local w = world_of()
		local answers, failures = ask(w)
		w.clock = 1000.25
		w.sent[1].answer(Fixture.chat_answer(""))
		assert_failure(failures, 0)
		helpers.assert_eq(#answers, 0)
		w.assert_logged("warn", "[plain-model] #1 empty completion (could not parse).")
		local record = w.metrics.failed[1]
		helpers.assert_eq(record.input, "Hello")
		helpers.assert_eq(record.meta.backend, "api")
		helpers.assert_eq(record.meta.model, "plain-model")
		helpers.assert_eq(record.meta.system_prompt, "Be brief.")
		helpers.assert_eq(record.meta.user_prompt, "Hello")
		helpers.assert_eq(record.meta.failure_reason, "parse_empty")
		helpers.assert_eq(record.meta.elapsed_ms, 250)
	end)

	helpers.it("reports a local server's failure until it answers again", function()
		local w = world_of(Fixture.entry({ provider = "lmstudio", token = "", base_url = "http://127.0.0.1:9999/v1" }))
		local reports, on_report = Fixture.recorder()
		w.servers.set_failure_handler(on_report)
		ask(w)
		w.sent[1].answer({ ok = false, status = 404, body = '{"error":{"message":"no such model"}}' })
		ask(w)
		w.sent[2].answer({ ok = false, status = 404 })
		helpers.assert_eq(#reports, 1)
		helpers.assert_eq(reports[1][1], "lmstudio")
		helpers.assert_eq(reports[1][2], "model_missing")
		helpers.assert_eq(reports[1][3].status, 404)
		helpers.assert_eq(reports[1][3].message, "no such model")
		helpers.assert_eq(reports[1][3].model, "plain-model")
		ask(w)
		w.sent[3].answer(Fixture.chat_answer("fine"))
		ask(w)
		w.sent[4].answer({ ok = false, status = 404 })
		helpers.assert_eq(#reports, 2)
	end)
end)

helpers.describe("remote inference: the raw answer", function()

	helpers.it("hands over the text without its thinking block", function()
		local w = world_of()
		local answers, failures = ask(w)
		w.clock = 1001
		w.sent[1].answer(Fixture.chat_answer("<think>plan</think>Done"))
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1][1], "Done")
		helpers.assert_eq(#failures, 0)
		helpers.assert_eq(#w.metrics.ok, 0, "a raw answer is no prediction")
		w.assert_logged("debug", "[plain-model] #1 RAW answer in 1000ms (4 chars).")
	end)

	helpers.it("drops an answer whose entry changed", function()
		for _, change in ipairs({
			function(w) w.api.set_entries({ Fixture.entry() }) end,
			function(w) w.api.get_entries()[1] = Fixture.entry({ token = "sk-other" }) end,
		}) do
			local w = world_of()
			local answers, failures = ask(w)
			change(w)
			w.sent[1].answer(Fixture.chat_answer("Done"))
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(#failures, 0)
			w.assert_logged("debug", "[plain-model] #1 response discarded after remote identity changed.")
		end
	end)
end)

helpers.describe("remote inference: a refused thinking field", function()

	--- Sends a request whose model has a reasoning control.
	local function thinking_world(options)
		local w = world_of(Fixture.entry({ model = "gpt-6" }))
		local answers, failures = ask(w, { options = options })
		helpers.assert_eq(type(Fixture.body(w.sent[1]).reasoning_effort), "string", "the fixture model has a control")
		return w, answers, failures
	end
	local REFUSED = { ok = false, status = 400, body = '{"error":{"message":"Unknown parameter: reasoning_effort"}}' }

	helpers.it("is sent once more without the field, to the same address with the same key", function()
		local w, answers, failures = thinking_world()
		w.sent[1].answer(REFUSED)
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.sent[2].client, "infer")
		helpers.assert_eq(w.sent[2].url, w.sent[1].url)
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer sk-one")
		helpers.assert_nil(Fixture.body(w.sent[2]).reasoning_effort)
		helpers.assert_eq(#failures, 0)
		w.sent[2].answer(Fixture.chat_answer("Done"))
		helpers.assert_eq(answers[1][1], "Done")
	end)

	helpers.it("is not sent a third time", function()
		local w, _, failures = thinking_world()
		w.sent[1].answer(REFUSED)
		w.sent[2].answer(REFUSED)
		helpers.assert_eq(#w.sent, 2)
		assert_failure(failures, 1)
		helpers.assert_eq(failures[1][1].reason, "http_400")
	end)

	helpers.it("is not sent again when its body no longer encodes", function()
		local w, _, failures = thinking_world()
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		w.sent[1].answer(REFUSED)
		helpers.assert_eq(#w.sent, 1)
		assert_failure(failures, 1)
	end)

	helpers.it("is not sent again once its caller lost its authority", function()
		local allowed = true
		local w, _, failures = thinking_world({ current = function() return allowed end })
		allowed = false
		w.sent[1].answer(REFUSED)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(failures[1][1], "cancelled")
	end)
end)

helpers.describe("remote inference: Backboard", function()

	local function backboard_world(fields)
		local entry = Fixture.entry({ provider = "backboard", model = "openai/gpt-x" })
		for key, value in pairs(fields or {}) do entry[key] = value end
		return world_of(entry)
	end

	helpers.it("creates the assistant, then sends the message and reads its answer", function()
		local w = backboard_world()
		local answers = ask(w)
		helpers.assert_eq(w.sent[1].client, "infer")
		helpers.assert_eq(w.sent[1].url, "https://app.backboard.io/api/assistants")
		w.sent[1].answer(Fixture.json_answer({ assistant_id = "as-1" }))
		helpers.assert_eq(w.sent[2].url, "https://app.backboard.io/api/threads/messages")
		helpers.assert_eq(w.sent[2].headers["X-API-Key"], "sk-one")
		local body = Fixture.body(w.sent[2])
		helpers.assert_eq(body.system_prompt, "Be brief.")
		helpers.assert_eq(body.content, "Hello")
		helpers.assert_eq(body.model_name, "gpt-x")
		w.sent[2].answer(Fixture.json_answer({ content = "Done" }))
		helpers.assert_eq(answers[1][1], "Done")
		helpers.assert_eq(#w.sent, 2, "no chat completion follows")
		w.assert_logged("debug", "[openai/gpt-x] #1 Backboard message (5 chars prompt)")
	end)

	helpers.it("sends an empty system prompt when none is given", function()
		local w = backboard_world()
		w.api.request_raw(nil, nil, "Hello", "", 0, 1, function() end, function() end)
		w.sent[1].answer(Fixture.json_answer({ assistant_id = "as-1" }))
		helpers.assert_eq(Fixture.body(w.sent[2]).system_prompt, "")
	end)

	helpers.it("hands over a refused assistant", function()
		local w = backboard_world()
		local _, failures = ask(w)
		w.sent[1].answer({ ok = false, status = 401, body = '{"message":"bad key"}' })
		assert_failure(failures, 1)
		helpers.assert_eq(failures[1][1].reason, "assistant_http_401")
		helpers.assert_eq(failures[1][1].status, 401)
		helpers.assert_eq(failures[1][1].message, "bad key")
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
		w.sent[2].answer({ ok = false, status = 401 })
		helpers.assert_eq(w.logged("error", "raised"), 0)
		helpers.assert_eq(w.logged("error", "Exception"), 0)
	end)

	helpers.it("says cancelled when its caller lost its authority", function()
		local w = backboard_world()
		local allowed = true
		local _, failures = ask(w, { options = { current = function() return allowed end } })
		allowed = false
		w.sent[1].answer(Fixture.json_answer({ assistant_id = "as-1" }))
		helpers.assert_eq(#w.sent, 1)
		assert_failure(failures, 1, "cancelled")
	end)

	helpers.it("says nothing of a failure whose entry changed", function()
		for _, change in ipairs({
			function(w) w.api.set_entries({ Fixture.entry() }) end,
			function(w) w.api.get_entries()[1] = Fixture.entry({ token = "sk-other" }) end,
		}) do
			local w = backboard_world()
			local _, failures = ask(w)
			change(w)
			w.sent[1].answer({ ok = false, status = 401 })
			helpers.assert_eq(#failures, 0)
		end
	end)
end)
