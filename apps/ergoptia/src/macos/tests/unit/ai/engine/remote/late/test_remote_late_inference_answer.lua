--- tests/unit/ai/engine/remote/late/test_remote_late_inference_answer.lua

--- ==============================================================================
--- MODULE: Remote API Inference Answer
--- DESCRIPTION:
--- What one prediction answer becomes: the failure its caller and the metrics
--- ledger receive, the raw text, the single retry without a refused thinking
--- field, and the Backboard round trip.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active
local assert_failure = Fixture.assert_failure
local ask = Fixture.ask


--- Asserts that the failure callback raised once, contained and named.
local function assert_contained(w)
	w.assert_logged("error", "Callback 'on_fail' raised: ")
	helpers.assert_eq(w.logged("error", "Exception"), 0)
end

--- Sends a request whose failure callback raises.
local function fail_loudly(w, options)
	w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, Fixture.raiser(), options)
end

helpers.describe("remote inference: a callback that raises", function()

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
		broken.assert_logged("error", "Callback 'on_fail' raised: ")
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
end)

helpers.describe("remote inference: a failed answer (part 2)", function()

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

--- Sends a request whose model has a reasoning control.
local function thinking_world(options)
	local w = world_of(Fixture.entry({ model = "gpt-6" }))
	local answers, failures = ask(w, { options = options })
	helpers.assert_eq(type(Fixture.body(w.sent[1]).reasoning_effort), "string", "the fixture model has a control")
	return w, answers, failures
end

local REFUSED = { ok = false, status = 400, body = '{"error":{"message":"Unknown parameter: reasoning_effort"}}' }

helpers.describe("remote inference: a refused thinking field", function()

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
		assert_failure(failures, 1, "cancelled")
	end)
end)

local function backboard_world(fields)
	local entry = Fixture.entry({ provider = "backboard", model = "openai/gpt-x" })
	for key, value in pairs(fields or {}) do entry[key] = value end
	return world_of(entry)
end

helpers.describe("remote inference: Backboard", function()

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
