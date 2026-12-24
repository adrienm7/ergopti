--- tests/unit/ai/engine/prediction/test_engine_a_sequential.lua

--- ==============================================================================
--- MODULE: Prediction Variants One After Another
--- DESCRIPTION:
--- A backend that serves one call at a time: which call follows an answer, a
--- duplicate, an empty answer, a failure or a refused key, with what room, and
--- what stays on offer when the request ends early. Also the batch profile,
--- which asks once for every variant.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")
local Inference = require("ai.engine.local_servers.inference")

local TEXT = "Bonjour à tous "
local ANSWERS = { "et à toutes", "mes chers amis", "et bienvenue ici" }
local BASE_TEMPERATURE = 0.1

--- Options of an API request for `count` variants.
local function asks(count, changes)
	local preferences = { ["llm.models.selected"] = "api", ["llm.profiles.num_predictions"] = count,
		["llm.generation.temperature"] = BASE_TEMPERATURE, ["llm.generation.auto_raise_temp"] = true,
		["llm.display.streaming"] = true, ["llm.display.streaming_multi"] = true }
	for key, value in pairs(changes or {}) do preferences[key] = value end
	return { preferences = preferences }
end

--- The rows of the last drawing.
local function drawn(w) return w.shows[#w.shows].rows end

--- Asserts a chat's temperature within rounding.
local function assert_temperature(chat, expected)
	helpers.assert_true(math.abs(chat.opts.temperature - expected) < 1e-9,
		"temperature " .. chat.opts.temperature .. ", expected " .. expected)
end





-- ===============================
-- ===============================
-- ======== 1/ The Ladder ========
-- ===============================
-- ===============================

World.it("asks for the next variant once the previous one answered", asks(3), function(w)
	w.engine.predict(TEXT)
	for index, answer in ipairs(ANSWERS) do
		helpers.assert_eq(#w.chats, index)
		assert_temperature(w.last(), Inference.candidate_temperature(BASE_TEMPERATURE, index, true))
		helpers.assert_eq(w.last().opts.stream, true)
		helpers.assert_eq(w.last().opts.candidate, nil)
		helpers.assert_eq(w.engine.is_predicting(), true)
		w.last().done(answer, nil, { prompt_tokens = 10, completion_tokens = index, est_cost_usd = 0.5 })
	end
	helpers.assert_eq(#w.chats, 3)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.rows(), ANSWERS)
	helpers.assert_eq(#w.generations, 1, "one request is one generation")
	helpers.assert_eq(w.generations[1].info,
		{ prompt_tokens = 30, completion_tokens = 6, total_tokens = 36, est_cost_usd = 1.5, count = 3 })
	w.assert_logged("info", "Prediction request complete: ", 3)
end)

World.it("keeps every variant at the user's temperature when it is not raised",
	asks(2, { ["llm.generation.auto_raise_temp"] = false }), function(w)
		w.engine.predict(TEXT)
		w.last().done(ANSWERS[1])
		assert_temperature(w.chats[1], BASE_TEMPERATURE)
		assert_temperature(w.chats[2], BASE_TEMPERATURE)
	end)

World.it("shows each variant while the next one runs under progressive display", asks(2), function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWERS[1])
	helpers.assert_eq(drawn(w), { ANSWERS[1] })
	helpers.assert_eq(w.shows[#w.shows].loading, true)
	w.last().delta(ANSWERS[2])
	helpers.assert_eq(drawn(w), { ANSWERS[1], ANSWERS[2] })
	w.last().delta(" réunis")
	helpers.assert_eq(drawn(w), { ANSWERS[1], ANSWERS[2] .. " réunis" })
	w.last().done(ANSWERS[2])
	helpers.assert_eq(w.shows[#w.shows].loading, false)
end)

World.it("shows the variants together without progressive display",
	asks(2, { ["llm.display.streaming_multi"] = false }), function(w)
		w.engine.predict(TEXT)
		w.last().delta(ANSWERS[1])
		w.last().done(ANSWERS[1])
		helpers.assert_eq(#w.shows, 1, "only the wait was drawn")
		helpers.assert_eq(w.last().opts.stream, true)
		w.last().done(ANSWERS[2])
		helpers.assert_eq(drawn(w), { ANSWERS[1], ANSWERS[2] })
	end)

World.it("streams a single prediction whatever the display of several",
	asks(1, { ["llm.display.streaming_multi"] = false }), function(w)
		w.engine.predict(TEXT)
		w.last().delta(ANSWERS[1])
		helpers.assert_eq(drawn(w), { ANSWERS[1] })
	end)

World.it("draws no partial when streaming is off", asks(1, { ["llm.display.streaming"] = false }), function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(w.last().opts.stream, false)
	w.last().delta(ANSWERS[1])
	helpers.assert_eq(#w.shows, 1)
end)

World.it("hides the model's reasoning, streamed and final", asks(1), function(w)
	w.engine.predict(TEXT)
	w.last().delta("<think>voyons voir</think>")
	w.last().delta(ANSWERS[1])
	helpers.assert_eq(drawn(w), { ANSWERS[1] })
	w.last().done("<think>voyons voir</think>" .. ANSWERS[1])
	helpers.assert_eq(w.rows(), { ANSWERS[1] })
end)





-- ==================================
-- ==================================
-- =========== 2/ Retries ===========
-- ==================================
-- ==================================

--- Asserts that a chat had a retry's room over another, and was not streamed.
local function assert_retry(chat, before)
	local tokens, temperature = Inference.retry_budget(before.opts.max_tokens, before.opts.temperature)
	helpers.assert_eq(chat.opts.max_tokens, tokens)
	assert_temperature(chat, temperature)
	helpers.assert_eq(chat.opts.stream, false)
end

World.it("retries a failed variant with more room, unstreamed, and withdraws its partial", asks(1), function(w)
	w.engine.predict(TEXT)
	w.last().delta(ANSWERS[1])
	w.last().done(nil, "HTTP 500")
	helpers.assert_eq(drawn(w), {}, "a failed call's partial cannot be accepted")
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(#w.chats, 2)
	assert_retry(w.chats[2], w.chats[1])
	w.assert_logged("warn", "Prediction variant 1/2 failed: ")
	w.last().done(nil, "HTTP 500")
	helpers.assert_eq(#w.chats, 2, "the attempts are spent")
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.generations, {}, "a failed request generated nothing")
end)

World.it("draws nothing over a failure that streamed nothing", asks(1), function(w)
	w.engine.predict(TEXT)
	w.last().done(nil, "HTTP 500")
	helpers.assert_eq(#w.shows, 1)
end)

World.it("retries an empty answer with more room", asks(1), function(w)
	w.engine.predict(TEXT)
	w.last().delta("et à toutes")
	w.last().done("")
	helpers.assert_eq(drawn(w), {})
	assert_retry(w.chats[2], w.chats[1])
	w.last().done("")
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.generations[1].info.count, 0)
end)

World.it("draws nothing over an empty answer that streamed nothing", asks(1), function(w)
	w.engine.predict(TEXT)
	w.last().done("")
	helpers.assert_eq(#w.shows, 1)
end)

World.it("asks again for a duplicate, with the ladder's own room", asks(2), function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWERS[1])
	w.last().done(ANSWERS[1])
	helpers.assert_eq(#w.chats, 3)
	helpers.assert_eq(w.chats[3].opts.max_tokens, w.chats[1].opts.max_tokens)
	assert_temperature(w.chats[3], Inference.candidate_temperature(BASE_TEMPERATURE, 3, true))
	helpers.assert_eq(w.chats[3].opts.stream, true)
	w.last().done(ANSWERS[2])
	helpers.assert_eq(w.rows(), { ANSWERS[1], ANSWERS[2] })
end)

World.it("streams again after a retry that answered", asks(2), function(w)
	w.engine.predict(TEXT)
	w.last().done(nil, "HTTP 500")
	w.last().done(ANSWERS[1])
	helpers.assert_eq(w.last().opts.stream, true)
	helpers.assert_eq(w.last().opts.max_tokens, w.chats[1].opts.max_tokens)
end)

World.it("spends twice the count at most", asks(2), function(w)
	w.engine.predict(TEXT)
	for _ = 1, 6 do w.last().done(ANSWERS[1]) end
	helpers.assert_eq(#w.chats, 4)
	helpers.assert_eq(w.rows(), { ANSWERS[1] })
end)





-- =====================================
-- =====================================
-- ========== 3/ Ending Early ==========
-- =====================================
-- =====================================

World.it("stops at a refused key and keeps what arrived", asks(3), function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWERS[1])
	w.last().done(nil, "HTTP 401")
	helpers.assert_eq(#w.chats, 2, "a refused key is refused again")
	helpers.assert_eq(w.rows(), { ANSWERS[1] })
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.shows[#w.shows].loading, false)
	w.assert_logged("warn", "Prediction stopped: the credential was refused (no retry).")
end)

World.it("ends quietly when the transport was cancelled", asks(3), function(w)
	w.engine.predict(TEXT)
	w.last().done(nil, "cancelled")
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.logged("warn", ""), 0)
end)

World.it("gives up on a call the backend refuses, and keeps what arrived", asks(2), function(w)
	w.on.chat = function() if #w.chats == 2 then return false end end
	w.engine.predict(TEXT)
	w.last().done(ANSWERS[1])
	helpers.assert_eq(w.rows(), { ANSWERS[1] })
	helpers.assert_eq(w.shows[#w.shows].loading, false)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.assert_logged("warn", "Prediction could not be dispatched: backend unavailable.")
	w.engine.dismiss()
	helpers.assert_eq(w.cancels, {}, "there is no transport to stop")
end)

World.it("hides the wait when the first call is refused", asks(1), function(w)
	w.on.chat = function() return false end
	w.engine.predict(TEXT)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.engine.is_predicting(), false)
end)

World.it("takes an answer given before the call returns", asks(2), function(w)
	w.on.chat = function(chat) chat.done(ANSWERS[#w.chats]); return false end
	w.engine.predict(TEXT)
	helpers.assert_eq(w.rows(), { ANSWERS[1], ANSWERS[2] })
	w.assert_logged("warn", "could not be dispatched", 0)
end)

World.it("leaves a refused call alone once the user typed again", asks(1), function(w)
	w.on.chat = function() w.engine.dismiss(); return false end
	w.engine.predict(TEXT)
	w.assert_logged("warn", "could not be dispatched", 0)
end)





-- =================================
-- =================================
-- ======= 4/ Batch Profiles =======
-- =================================
-- =================================

local BATCH = { id = "user_batch", label = "Lot", batch = true, system_single = "Continue.",
	system_multi_template = "Donne {n} suites." }

World.it("asks a batch once for every variant", asks(3), function(w)
	w.profile_settings.resolve = function() return BATCH end
	w.engine.predict(TEXT)
	local opts = w.last().opts
	helpers.assert_contains(w.last().messages[1].content, "Donne 3 suites.")
	helpers.assert_eq(opts.line_mode, false)
	local single = require("ai.engine.prediction.prompt_builder_core").build_params(TEXT,
		{ max_words = require("ai.engine.settings.settings").get("max_words"), num_predictions = 3,
			temperature = BASE_TEMPERATURE, auto_raise_temp = true })
	helpers.assert_eq(opts.max_tokens, require("ai.engine.request_plan.token_budget").for_call(single.max_tokens, 3))
	assert_temperature(w.last(), single.temperature)
	w.last().delta(ANSWERS[1] .. "\n===\n" .. ANSWERS[2])
	helpers.assert_eq(drawn(w), { ANSWERS[2] }, "the block being written")
	w.last().done(table.concat({ ANSWERS[1], ANSWERS[1], ANSWERS[2] }, "\n===\n"))
	helpers.assert_eq(#w.chats, 1, "a batch is not topped up")
	helpers.assert_eq(w.rows(), { ANSWERS[1], ANSWERS[2] })
end)

World.it("does not retry a batch that failed", asks(3), function(w)
	w.profile_settings.resolve = function() return BATCH end
	w.engine.predict(TEXT)
	w.last().done(nil, "HTTP 500")
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.visible, false)
	w.assert_logged("warn", "Prediction variant 1/1 failed: ")
end)

World.it("asks a batch profile for one variant as any other", asks(1), function(w)
	w.profile_settings.resolve = function() return BATCH end
	w.engine.predict(TEXT)
	helpers.assert_eq(w.last().messages[1].content, "Continue.")
	helpers.assert_eq(w.last().opts.line_mode, true)
	w.last().done(nil, "HTTP 500")
	helpers.assert_eq(#w.chats, 2)
end)
