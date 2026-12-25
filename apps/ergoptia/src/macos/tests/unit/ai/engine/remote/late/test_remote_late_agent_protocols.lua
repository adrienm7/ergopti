--- tests/unit/ai/engine/remote/late/test_remote_late_agent_protocols.lua

--- ==============================================================================
--- MODULE: Remote API Backboard And Decisions Requests
--- DESCRIPTION:
--- The agent reaches Backboard and the decisions providers through their own
--- request shapes. These tests pin what each sends, the answer it hands over,
--- and the short reason its caller receives on every failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.configured
local assert_failed = Fixture.assert_failed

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

helpers.describe("remote Backboard request", function()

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
end)

helpers.describe("remote Backboard request (part 2)", function()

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

local QUESTIONS = { ok = { type = "noul" } }

local function decide(w, current)
	local outcome = {}
	local on_answers, on_fail
	outcome.answers, on_answers = Fixture.recorder()
	outcome.failures, on_fail = Fixture.recorder()
	outcome.returned = w.api.request_decisions("typesafe", "jev-1", "state", QUESTIONS, on_answers, on_fail, current)
	return outcome
end

helpers.describe("remote decisions request", function()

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
end)

helpers.describe("remote decisions request (part 2)", function()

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
