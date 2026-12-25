--- tests/unit/ai/engine/remote/late/test_remote_late_batch.lua

--- ==============================================================================
--- MODULE: Remote API Batch Strategy
--- DESCRIPTION:
--- The batch strategy asks once and splits the answer. These tests pin its
--- sampling, the gradual reveal, and what the callbacks and ledger receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.with_engine
local near = Fixture.near
local sampling = Fixture.sampling
local success_recorder = Fixture.success_recorder

local BATCH, SINGLE = Fixture.BATCH_PROFILE, Fixture.SINGLE_PROFILE

--- Starts one batch.
local function batch(w, spec)
	local successes, on_success = success_recorder()
	local failures, on_fail = Fixture.recorder()
	w.api.fetch_batch(spec.full or "Hello", spec.tail or "Hello", "asked", spec.temperature, spec.tokens, spec.count or 2,
		spec.profile or BATCH, on_success, on_fail, spec.id_provider)
	return successes, failures
end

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
end)

helpers.describe("remote batch strategy (part 2)", function()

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
		w.assert_logged("debug", "[asked] #1 PARSED -> 0 result (parser failure)")
		helpers.assert_eq(record.meta.elapsed_ms, 500)
	end)
end)

helpers.describe("remote batch strategy (part 3)", function()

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
		id = 7
		successes = batch(w, { count = 1, profile = SINGLE, id_provider = function() return id end })
		id = 8
		w.sent[2].answer(Fixture.chat_answer("alpha beta gamma"))
		helpers.assert_eq(#successes, 0)
	end)

	helpers.it("contains a request id that cannot be read any more", function()
		local w = world_of()
		local asked = 0
		local successes = batch(w, { id_provider = function()
			asked = asked + 1
			if asked > 1 then error("no id") end
			return 7
		end })
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
		helpers.assert_eq(#successes, 0)
		w.assert_logged("error", "Callback 'on_success' raised: ")
	end)

	helpers.it("prices a model through the catalogue", function()
		local w = Fixture.new()
		near(w.api.__estimate_cost_for_test("gpt-4o-mini", 1000000, 1000000), 0.75)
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
end)

helpers.describe("remote batch strategy (part 4)", function()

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
