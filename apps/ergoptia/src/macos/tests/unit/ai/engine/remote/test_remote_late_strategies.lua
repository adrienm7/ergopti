--- tests/unit/ai/engine/remote/test_remote_late_strategies.lua

--- ==============================================================================
--- MODULE: Remote API Fetch Strategies
--- DESCRIPTION:
--- The batch strategy asks once and splits the answer; the sequential strategy
--- asks per variant, with one quick retry per failure inside a shared budget.
--- These tests pin the request count, the sampling of each request, and what
--- the engine's callbacks receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local BATCH = { id = "b", batch = true, system_single = "Base.", system_multi_template = "Give {n} blocks." }
local SINGLE = { id = "s", batch = false, system_single = "Base." }

local function world_of(entry)
	local w = Fixture.new()
	w.load_engine()
	w.use(entry or Fixture.entry())
	return w
end

--- Records on_success with the texts it carried at that moment, since the
--- strategies hand over a table they keep filling.
local function success_recorder()
	local calls = {}
	return calls, function(results, ms, final, partial)
		local texts = {}
		for index, prediction in ipairs(results) do texts[index] = prediction.to_type end
		calls[#calls + 1] = { texts = table.concat(texts, "|"), ms = ms, final = final, partial = partial }
	end
end

--- Starts one batch.
local function batch(w, spec)
	local successes, on_success = success_recorder()
	local failures, on_fail = Fixture.recorder()
	w.api.fetch_batch(spec.full or "Hello", spec.tail or "Hello", "asked", spec.temperature, spec.tokens, spec.count or 2,
		spec.profile or BATCH, on_success, on_fail, spec.id_provider)
	return successes, failures
end

--- Starts one sequence. The ladder names each variant by its temperature.
local function sequence(w, spec)
	local successes, on_success = success_recorder()
	local failures, on_fail = Fixture.recorder()
	local tokens = spec.tokens or 20
	w.api.fetch_sequential("Hello", "Hello", "asked", 0.5, tokens, spec.count, SINGLE, on_success, on_fail,
		spec.id_provider, nil, nil, spec.ladder or function(variant) return variant / 10 end)
	return successes, failures
end

--- The sampling of a sent request.
local function sampling(request)
	local body = Fixture.body(request)
	return body.temperature, body.max_tokens
end

local function near(actual, expected) helpers.assert_true(math.abs(actual - expected) < 1e-9, "expected " .. expected .. ", got " .. tostring(actual)) end

helpers.describe("remote batch strategy", function()

	helpers.it("asks once for every prediction, with the budget of them all", function()
		local w = world_of()
		batch(w, { temperature = "0.4", tokens = "20" })
		helpers.assert_eq(#w.sent, 1)
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.model, "asked")
		helpers.assert_eq(body.temperature, 0.4)
		helpers.assert_eq(body.max_tokens, 2 * (20 + 5))
		helpers.assert_eq(body.messages[1].content, "Base.\n\nGive 2 blocks.")
	end)

	helpers.it("falls back to the default temperature and a 32-token base", function()
		local w = world_of()
		batch(w, { count = 1 })
		local temperature, tokens = sampling(w.sent[1])
		helpers.assert_eq(temperature, 0.1)
		helpers.assert_eq(tokens, 32)
	end)

	helpers.it("reveals the predictions one at a time and records the request", function()
		local w = world_of()
		local successes, failures = batch(w, {})
		w.clock = 1001.5
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta\n===\neta theta iota",
			{ prompt_tokens = 1000000, completion_tokens = 2000000, total_tokens = 3000000 }))
		helpers.assert_eq(#successes, 1)
		local first = successes[1]
		helpers.assert_eq(first.final, false)
		helpers.assert_eq(first.partial, true)
		helpers.assert_eq(first.ms, 1500)
		w.fire_timers()
		helpers.assert_eq(#successes, 2)
		helpers.assert_eq(successes[2].final, true)
		helpers.assert_eq(successes[2].texts:sub(1, #first.texts + 1), first.texts .. "|")
		helpers.assert_nil(successes[2].texts:find("eta theta", 1, true) and successes[2].texts:find("iota", 1, true),
			"no more predictions than asked")
		helpers.assert_eq(w.fire_timers(), 0)
		helpers.assert_eq(#failures, 0)
		w.assert_logged("info", "[batch]: demandées=2, candidates=2, doublons=0, retenues=2")
		w.assert_logged("debug", "[asked] #1 PARSED -> 2 result(s) in 1500ms")
		helpers.assert_eq(#w.metrics.ok, 1)
		local record = w.metrics.ok[1]
		helpers.assert_eq(record.input, "Hello")
		helpers.assert_eq(#record.results, 2)
		helpers.assert_eq(record.meta.backend, "api")
		helpers.assert_eq(record.meta.model, "asked")
		helpers.assert_eq(record.meta.system_prompt, "Base.\n\nGive 2 blocks.")
		helpers.assert_eq(record.meta.user_prompt, "Hello")
		helpers.assert_eq(record.meta.prompt_tokens, 1000000)
		helpers.assert_eq(record.meta.completion_tokens, 2000000)
		helpers.assert_eq(record.meta.total_tokens, 3000000)
		helpers.assert_eq(record.meta.elapsed_ms, 1500)
	end)

	helpers.it("records the price of a model the catalogue prices", function()
		local w = world_of()
		w.api.fetch_batch("Hello", "Hello", "gpt-4o-mini", 0, 20, 1, SINGLE, function() end, function() end)
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma",
			{ prompt_tokens = 1000000, completion_tokens = 2000000, total_tokens = 3000000 }))
		near(w.metrics.ok[1].meta.est_cost_usd, 0.15 + 2 * 0.6)
	end)

	helpers.it("hands a single prediction over at once, as final", function()
		local w = world_of()
		local successes = batch(w, { count = 1, profile = SINGLE })
		w.clock = 1000.75
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta"))
		helpers.assert_eq(#successes, 1)
		helpers.assert_eq(successes[1].final, true)
		helpers.assert_eq(successes[1].ms, 750)
		helpers.assert_nil(successes[1].partial, "a lone prediction is no reveal step")
		helpers.assert_eq(#w.timers, 0)
	end)

	helpers.it("reads the answer of a single-prediction profile whole", function()
		local w = world_of()
		local successes = batch(w, { count = 2, profile = SINGLE })
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta"))
		helpers.assert_eq(#successes, 1)
		helpers.assert_eq(successes[1].final, true)
	end)

	helpers.it("contains a callback that raises", function()
		local w = world_of()
		w.api.fetch_batch("Hello", "Hello", nil, 0, 20, 1, SINGLE, Fixture.raiser(), Fixture.raiser())
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
		w.assert_logged("error", "Callback 'on_success' raised: ")
		w.api.fetch_batch("Hello", "Hello", nil, 0, 20, 1, SINGLE, Fixture.raiser(), Fixture.raiser())
		w.sent[2].answer(Fixture.chat_answer("NEXT_WORDS:"))
		w.assert_logged("error", "Callback 'on_fail' raised: ")
	end)

	helpers.it("drops a repeated prediction", function()
		local w = world_of()
		local successes = batch(w, {})
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\nalpha beta gamma"))
		helpers.assert_eq(#successes, 1)
		helpers.assert_eq(successes[1].final, true)
		w.assert_logged("info", "candidates=2, doublons=1, retenues=1")
	end)

	helpers.it("records and reports an answer the parser rejects", function()
		local w = world_of()
		local successes, failures = batch(w, { count = 1, profile = SINGLE })
		w.clock = 1000.5
		w.sent[1].answer(Fixture.chat_answer("NEXT_WORDS:"))
		helpers.assert_eq(#successes, 0)
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(failures[1].n, 0)
		helpers.assert_eq(#w.metrics.ok, 0)
		local record = w.metrics.failed[1]
		helpers.assert_eq(record.input, "Hello")
		helpers.assert_eq(record.meta.backend, "api")
		helpers.assert_eq(record.meta.model, "asked")
		helpers.assert_eq(record.meta.system_prompt, "Base.")
		helpers.assert_eq(record.meta.user_prompt, "Hello")
		helpers.assert_eq(record.meta.failure_reason, "parser_no_blocks")
		helpers.assert_eq(record.meta.elapsed_ms, 500)
	end)

	helpers.it("works with a ledger that records nothing", function()
		for _, ledger in ipairs({ false, true }) do
			local w = world_of()
			package.loaded["metrics.engine"].log_llm = ledger or nil
			package.loaded["metrics.engine"].log_llm_failed = ledger or nil
			local successes, failures = batch(w, { count = 1, profile = SINGLE })
			w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
			helpers.assert_eq(#successes, 1)
			batch(w, { count = 1, profile = SINGLE })
			w.sent[2].answer(Fixture.chat_answer("NEXT_WORDS:"))
			helpers.assert_eq(#failures, 0)
			helpers.assert_eq(w.logged("error", ""), 0)
		end
	end)

	helpers.it("drops an answer older than the typed text", function()
		local w = world_of()
		local id = 7
		local successes, failures = batch(w, { id_provider = function() return id end })
		id = 8
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta"))
		helpers.assert_eq(#successes, 0)
		helpers.assert_eq(#failures, 0)
		w.assert_logged("debug", "Batch response discarded (request id changed).")
	end)

	helpers.it("stops revealing once the text or the entry changed", function()
		for _, change in ipairs({
			function(w) w.request_id = 8 end,
			function(w) w.api.set_entries({ Fixture.entry() }) end,
		}) do
			local w = world_of()
			w.request_id = 7
			local successes = batch(w, { id_provider = function() return w.request_id end })
			w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta"))
			helpers.assert_eq(#successes, 1)
			change(w)
			w.fire_timers()
			helpers.assert_eq(#successes, 1)
		end
	end)

	helpers.it("reveals everything when no request id was known at the start", function()
		for _, id_provider in ipairs({ "no function", (function()
			local id
			return function() local current = id; id = 5; return current end
		end)() }) do
			local w = world_of()
			local successes = batch(w, { id_provider = id_provider })
			w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta"))
			w.fire_timers()
			helpers.assert_eq(#successes, 2)
		end
	end)

	helpers.it("reveals everything while the request id stays the same", function()
		local w = world_of()
		local successes = batch(w, { id_provider = function() return 7 end })
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\ndelta epsilon zeta"))
		w.fire_timers()
		helpers.assert_eq(#successes, 2)
	end)

	helpers.it("hands the failure of its request over", function()
		local w = world_of()
		local successes, failures = batch(w, {})
		w.sent[1].answer({ ok = false, status = 500 })
		helpers.assert_eq(#successes, 0)
		helpers.assert_eq(failures[1][1].status, 500)
		helpers.assert_eq(#w.sent, 1, "a batch is never retried here")
	end)
end)

helpers.describe("remote sequential strategy", function()

	helpers.it("asks for one prediction, whatever the profile and its verbatim prompt say", function()
		local w = world_of()
		local ladder = function() return 0 end
		w.api.fetch_sequential("Hello", "Hello", nil, 0, 20, 2, BATCH, function() end, function() end, nil, nil, nil, ladder)
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[1].content, "Base.")
		w.api.fetch_sequential("Hello", "Hello", nil, 0, 20, 2, { id = "r", raw_prompt = "Give {n}." }, function() end,
			function() end, nil, nil, nil, ladder)
		helpers.assert_eq(Fixture.body(w.sent[2]).messages[1].content, "Give 1.")
	end)

	helpers.it("contains a callback that raises, and goes on", function()
		local w = world_of()
		local ladder = function() return 0 end
		w.api.fetch_sequential("Hello", "Hello", nil, 0, 20, 2, SINGLE, Fixture.raiser(), nil, nil, nil, nil, ladder)
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
		w.assert_logged("error", "Callback 'on_success' raised: ")
		helpers.assert_eq(#w.sent, 2)
		w.sent[2].answer(Fixture.chat_answer("delta epsilon zeta"))
		helpers.assert_eq(w.logged("error", "Callback 'on_success' raised: "), 3)
		w.api.fetch_sequential("Hello", "Hello", nil, 0, 20, 1, SINGLE, nil, Fixture.raiser(), nil, nil, nil, ladder)
		w.sent[3].answer({ ok = false, status = 401 })
		w.assert_logged("error", "Callback 'on_fail' raised: ")
	end)

	helpers.it("needs the temperature ladder", function()
		local w = world_of()
		Fixture.assert_raises(function()
			w.api.fetch_sequential("a", "b", nil, 0, 1, 1, SINGLE, function() end, function() end)
		end, "fetch_sequential needs the candidate temperature ladder")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("is the parallel strategy too", function()
		local w = world_of()
		helpers.assert_eq(w.api.fetch_parallel, w.api.fetch_sequential)
	end)

	helpers.it("asks each variant after the previous answer, on its own temperature", function()
		local w = world_of()
		local successes, failures = sequence(w, { count = 2 })
		helpers.assert_eq(#w.sent, 1)
		local temperature, tokens = sampling(w.sent[1])
		near(temperature, 0.1)
		helpers.assert_eq(tokens, 20)
		helpers.assert_eq(Fixture.body(w.sent[1]).model, "asked")
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[1].content, "Base.")
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[2].content, "Hello")
		w.clock = 1001
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma\n===\nnot split here"))
		helpers.assert_eq(#successes, 1)
		helpers.assert_eq(successes[1].final, false)
		helpers.assert_eq(successes[1].ms, 1000)
		helpers.assert_eq(#w.sent, 2)
		near((sampling(w.sent[2])), 0.2)
		w.clock = 1003
		w.sent[2].answer(Fixture.chat_answer("delta epsilon zeta"))
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(#successes, 3)
		helpers.assert_eq(successes[2].final, false)
		helpers.assert_eq(successes[2].ms, 3000)
		helpers.assert_eq(successes[3].final, true)
		helpers.assert_eq(successes[3].ms, 3000)
		helpers.assert_eq(successes[3].texts, successes[2].texts)
		helpers.assert_eq(#failures, 0)
		w.assert_logged("info", "[sequential]: demandées=2, ")
		helpers.assert_eq(w.logged("info", "retenues=2"), 1)
	end)

	helpers.it("reads a missing, zero or fractional count as whole predictions, at least one", function()
		for _, case in ipairs({ { count = nil, sent = 1 }, { count = 0, sent = 1 }, { count = 2.7, sent = 2 }, { count = "2", sent = 2 } }) do
			local w = world_of()
			local successes = sequence(w, { count = case.count })
			local texts = { "alpha beta gamma", "delta epsilon zeta", "eta theta iota" }
			for index, text in ipairs(texts) do
				if w.sent[index] then w.sent[index].answer(Fixture.chat_answer(text)) end
			end
			helpers.assert_eq(#w.sent, case.sent)
			helpers.assert_eq(successes[#successes].final, true)
		end
	end)

	helpers.it("retries a failure once, warmer and with more tokens, inside the budget", function()
		local w = world_of()
		local successes, failures = sequence(w, { count = 1 })
		w.sent[1].answer({ ok = false, status = 500 })
		helpers.assert_eq(#w.sent, 2)
		local temperature, tokens = sampling(w.sent[2])
		near(temperature, 0.1 + 0.18)
		helpers.assert_eq(tokens, 25)
		helpers.assert_eq(#failures, 0, "the first failure is not the caller's")
		w.sent[2].answer({ ok = false, status = 500 })
		helpers.assert_eq(#w.sent, 2, "one prediction costs two requests at most")
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(#successes, 0)
	end)

	helpers.it("starts the next variant after a failed retry, up to twice the asked count", function()
		local w = world_of()
		local successes, failures = sequence(w, { count = 2 })
		local expected = { 0.1, 0.28, 0.3, 0.48 }
		for index = 1, 4 do
			near((sampling(w.sent[index])), expected[index])
			w.sent[index].answer({ ok = false, status = 500 })
		end
		helpers.assert_eq(#w.sent, 4)
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(#successes, 0)
	end)

	helpers.it("does not retry a failure once the budget is spent", function()
		local w = world_of()
		local successes, failures = sequence(w, { count = 2 })
		-- Three answers repeat one prediction; the fourth and last request fails
		for index = 1, 3 do w.sent[index].answer(Fixture.chat_answer("alpha beta gamma")) end
		w.sent[4].answer({ ok = false, status = 500 })
		helpers.assert_eq(#w.sent, 4)
		helpers.assert_eq(#failures, 0)
		helpers.assert_eq(successes[#successes].final, true)
		helpers.assert_eq(successes[#successes].texts:find("|", 1, true), nil)
		w.assert_logged("info", "doublons=2, retenues=1")
	end)

	helpers.it("caps the retry's temperature and starts it from the default when none is given", function()
		for _, case in ipairs({ { given = 1.2, sent = 1.30 }, { given = 1.05, sent = 1.23 }, { given = nil, sent = 0.28 } }) do
			local w = world_of()
			sequence(w, { count = 1, ladder = function() return case.given end })
			w.sent[1].answer({ ok = false, status = 500 })
			near((sampling(w.sent[2])), case.sent)
		end
	end)

	helpers.it("stops at a refused key, without a retry or another variant", function()
		local w = world_of()
		local successes, failures = sequence(w, { count = 3 })
		w.sent[1].answer({ ok = false, status = 401 })
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(#successes, 0)
		w.assert_logged("warn", "[asked] Variant 1/6 stopped: the credential was refused (no retry).")
	end)

	helpers.it("delivers what it has when the key is refused midway", function()
		local w = world_of()
		local successes, failures = sequence(w, { count = 3 })
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
		w.sent[2].answer({ ok = false, status = 403 })
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(#failures, 0)
		helpers.assert_eq(successes[#successes].final, true)
	end)

	helpers.it("ends silently once the typed text changed", function()
		for _, response in ipairs({ Fixture.chat_answer("alpha beta gamma"), { ok = false, status = 500 }, { ok = false, status = 401 } }) do
			local w = world_of()
			local id = 7
			local successes, failures = sequence(w, { count = 2, id_provider = function() return id end })
			id = 8
			w.sent[1].answer(response)
			helpers.assert_eq(#w.sent, 1)
			helpers.assert_eq(#successes, 0)
			helpers.assert_eq(#failures, 0)
			helpers.assert_true(w.logged("debug", "Sequential batch cancelled (id changed).") >= 1)
		end
	end)

	helpers.it("ends silently when a callback changes the text or the entry", function()
		for _, change in ipairs({
			function(w) w.request_id = 8 end,
			function(w) w.api.set_entries({ Fixture.entry() }) end,
		}) do
			local w = world_of()
			w.request_id = 7
			local calls = 0
			w.api.fetch_sequential("Hello", "Hello", "asked", 0.5, 20, 2, SINGLE, function()
				calls = calls + 1
				change(w)
			end, nil, function() return w.request_id end, nil, nil, function() return 0 end)
			w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(#w.sent, 1)
		end
	end)

	helpers.it("goes on when no request id was known at the start", function()
		local w = world_of()
		local id
		local successes = sequence(w, { count = 1, id_provider = function() local current = id; id = 5; return current end })
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
		helpers.assert_eq(#successes, 2)
		helpers.assert_eq(successes[2].final, true)
	end)
end)

helpers.describe("remote thinking-model heuristic", function()

	helpers.it("knows each reasoning name, whatever its case, and nothing else", function()
		local w = Fixture.new()
		for _, name in ipairs({ "Qwen3-8b", "DeepSeek-V3", "distill-R1", "model:r1", "GLM-Thinking", "magistral-reasoning" }) do
			helpers.assert_eq(w.api.is_thinking_model(name), true, name)
		end
		for _, name in ipairs({ "gpt-4o-mini", "qwen2.5", "r1", "xr1", "" }) do
			helpers.assert_eq(w.api.is_thinking_model(name), false, name)
		end
		helpers.assert_eq(w.api.is_thinking_model(nil), false)
	end)
end)
