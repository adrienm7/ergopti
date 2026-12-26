--- tests/unit/ai/engine/remote/late/test_remote_late_sequential.lua

--- ==============================================================================
--- MODULE: Remote API Sequential Strategy
--- DESCRIPTION:
--- The sequential strategy asks per variant, with one quick retry per failure
--- inside a shared budget. These tests pin the request count, the sampling of
--- each request, and what the callbacks receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.with_engine
local near = Fixture.near
local sampling = Fixture.sampling
local success_recorder = Fixture.success_recorder

local BATCH, SINGLE = Fixture.BATCH_PROFILE, Fixture.SINGLE_PROFILE

--- Starts one sequence. The ladder names each variant by its temperature.
local function sequence(w, spec)
	local successes, on_success = success_recorder()
	local failures, on_fail = Fixture.recorder()
	local tokens = spec.tokens or 20
	w.api.fetch_sequential("Hello", "Hello", "asked", 0.5, tokens, spec.count, SINGLE, on_success, on_fail,
		spec.id_provider, nil, nil, spec.ladder or function(variant) return variant / 10 end)
	return successes, failures
end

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

	helpers.it("reads each variant's answer whole, never as a batch", function()
		local w = world_of()
		local successes = sequence(w, { count = 1 })
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma === delta epsilon zeta"))
		helpers.assert_true(successes[1].texts:find("delta epsilon zeta", 1, true) ~= nil, successes[1].texts)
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
		end, "test_remote_late_sequential.lua")
		Fixture.assert_raises(function()
			w.api.fetch_sequential("a", "b", nil, 0, 1, 1, SINGLE, function() end, function() end)
		end, "fetch_sequential needs the candidate temperature ladder")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("keeps each request's state to itself", function()
		local w = world_of()
		Fixture.assert_no_new_global(function()
			sequence(w, { count = 1 })
			w.sent[1].answer({ ok = false, status = 500 })
			w.sent[2].answer(Fixture.chat_answer("alpha beta gamma"))
		end)
	end)

	helpers.it("is the parallel strategy too", function()
		local w = world_of()
		helpers.assert_eq(w.api.fetch_parallel, w.api.fetch_sequential)
	end)
end)

helpers.describe("remote sequential strategy (part 2)", function()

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
end)

helpers.describe("remote sequential strategy (part 3)", function()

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
end)

helpers.describe("remote sequential strategy (part 4)", function()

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
