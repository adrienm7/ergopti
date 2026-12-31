--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_concurrent.lua

--- ==============================================================================
--- MODULE: Prediction Candidates Sent Together
--- DESCRIPTION:
--- The engine's side of concurrent candidates over a scripted backend: one group
--- per request, one row per candidate in sending order, a lone replacement for
--- what failed or repeated, and an end only when the last call settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Inference = require("ai.engine.local_servers.inference")

local TEXT = "Bonjour à tous "
local ANSWERS = { "et à toutes", "mes chers amis", "et bienvenue ici" }

--- Options of an Ollama request for `count` candidates.
local function asks(count, changes)
	local preferences = { ["llm.profiles.num_predictions"] = count, ["llm.generation.temperature"] = 0.1,
		["llm.display.streaming"] = true, ["llm.display.streaming_multi"] = true }
	for key, value in pairs(changes or {}) do preferences[key] = value end
	return { preferences = preferences }
end

local QUIET = { ["llm.display.streaming_multi"] = false }

--- The rows of the last drawing.
local function drawn(w) return w.shows[#w.shows].rows end

--- Asserts that a chat had a retry's room over another, and was not streamed.
local function assert_retry(chat, before)
	local tokens, temperature = Inference.retry_budget(before.opts.max_tokens, before.opts.temperature)
	helpers.assert_eq(chat.opts.max_tokens, tokens)
	helpers.assert_true(math.abs(chat.opts.temperature - temperature) < 1e-9)
	helpers.assert_eq(chat.opts.stream, false)
end





-- ==================================
-- ==================================
-- ======== 1/ Sent Together ========
-- ==================================
-- ==================================

World.it("sends every candidate at once, in one group of its own", asks(3), function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 3)
	local group = w.chats[1].opts.candidate.group
	for index, chat in ipairs(w.chats) do
		helpers.assert_eq(chat.opts.candidate.index, index)
		helpers.assert_true(rawequal(chat.opts.candidate.group, group))
		helpers.assert_eq(chat.opts.stream, true)
	end
	w.engine.dismiss()
	w.engine.predict(TEXT)
	helpers.assert_true(not rawequal(w.last().opts.candidate.group, group), "the next request is another group")
end)

World.it("draws one row per candidate, in sending order", asks(3), function(w)
	w.engine.predict(TEXT)
	w.chats[3].delta(ANSWERS[3])
	helpers.assert_eq(drawn(w), { ANSWERS[3] })
	w.chats[1].delta(ANSWERS[1])
	helpers.assert_eq(drawn(w), { ANSWERS[1], ANSWERS[3] })
	w.chats[3].done(ANSWERS[3])
	helpers.assert_eq(drawn(w), { ANSWERS[3], ANSWERS[1] }, "an answer comes before what still streams")
	w.chats[1].done(ANSWERS[1])
	helpers.assert_eq(w.generations, {})
	helpers.assert_eq(w.shows[#w.shows].loading, true)
	w.chats[2].done(ANSWERS[2], nil, { prompt_tokens = 1, completion_tokens = 2, est_cost_usd = 0 })
	helpers.assert_eq(w.rows(), { ANSWERS[3], ANSWERS[1], ANSWERS[2] })
	helpers.assert_eq(w.shows[#w.shows].loading, false)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(#w.generations, 1)
	helpers.assert_eq(w.generations[1].info.count, 3)
	helpers.assert_eq(#w.chats, 3)
	w.assert_logged("info", "Prediction candidate 2 complete: 14 chars, 3 candidates.")
end)

World.it("draws the candidates together without progressive display", asks(2, QUIET), function(w)
	w.engine.predict(TEXT)
	w.chats[1].delta(ANSWERS[1])
	w.chats[1].done(ANSWERS[1])
	helpers.assert_eq(#w.shows, 1)
	w.chats[2].done(ANSWERS[2])
	helpers.assert_eq(drawn(w), { ANSWERS[1], ANSWERS[2] })
end)

World.it("sends one candidate as a single request", asks(1), function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.last().opts.candidate, nil)
end)

World.it("sends one after another in sequential mode", asks(2, { ["llm.generation.sequential_mode"] = true }), function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.last().opts.candidate, nil)
end)





-- ===================================
-- ===================================
-- ========= 2/ Replacements =========
-- ===================================
-- ===================================

World.it("replaces a failed candidate alone, with more room, and withdraws its partial", asks(2), function(w)
	w.engine.predict(TEXT)
	w.chats[1].delta(ANSWERS[1])
	w.chats[1].done(nil, "HTTP 500")
	helpers.assert_eq(#w.chats, 3)
	helpers.assert_eq(drawn(w), {})
	assert_retry(w.chats[3], w.chats[1])
	helpers.assert_eq(w.chats[3].opts.candidate.index, 3)
	w.assert_logged("warn", "Prediction candidate 1/4 failed: ")
	w.chats[2].done(ANSWERS[2])
	helpers.assert_eq(w.engine.is_predicting(), true)
	w.chats[3].done(ANSWERS[1])
	helpers.assert_eq(w.rows(), { ANSWERS[2], ANSWERS[1] })
	helpers.assert_eq(#w.chats, 3)
end)

World.it("replaces a failed candidate without drawing it under a quiet display", asks(2, QUIET), function(w)
	w.engine.predict(TEXT)
	w.chats[1].done(nil, "HTTP 500")
	helpers.assert_eq(#w.chats, 3)
	helpers.assert_eq(#w.shows, 1)
end)

World.it("replaces an empty answer with more room and a duplicate with the ladder's", asks(3), function(w)
	w.engine.predict(TEXT)
	w.chats[1].done("")
	assert_retry(w.chats[4], w.chats[1])
	w.chats[2].done(ANSWERS[2])
	w.chats[3].done(ANSWERS[2])
	helpers.assert_eq(#w.chats, 5)
	helpers.assert_eq(w.chats[5].opts.max_tokens, w.chats[1].opts.max_tokens)
	helpers.assert_eq(w.chats[5].opts.stream, true)
	helpers.assert_true(math.abs(w.chats[5].opts.temperature
		- Inference.candidate_temperature(0.1, 5, require("ai.engine.settings.settings").get("auto_raise_temp"))) < 1e-9)
end)

World.it("ends when every attempt failed", asks(2), function(w)
	w.engine.predict(TEXT)
	for index = 1, 4 do w.chats[index].done(nil, "HTTP 500") end
	helpers.assert_eq(#w.chats, 4)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.generations, {})
end)

World.it("keeps what answered when the attempts are spent", asks(2), function(w)
	w.engine.predict(TEXT)
	w.chats[1].done(ANSWERS[1])
	for index = 2, 4 do w.chats[index].done(nil, "HTTP 500") end
	helpers.assert_eq(#w.chats, 4)
	helpers.assert_eq(w.rows(), { ANSWERS[1] })
	helpers.assert_eq(w.shows[#w.shows].loading, false)
	helpers.assert_eq(#w.generations, 1)
end)

for name, failure in pairs({ ["a refused key"] = "HTTP 401", ["a canceled transport"] = "cancelled" }) do
	World.it("replaces nothing after " .. name .. ", and waits for the others", asks(3), function(w)
		w.engine.predict(TEXT)
		w.chats[1].delta(ANSWERS[1])
		w.chats[1].done(nil, failure)
		helpers.assert_eq(#w.chats, 3)
		helpers.assert_eq(drawn(w), {}, "its partial is withdrawn")
		w.chats[2].done(nil, "HTTP 500")
		helpers.assert_eq(#w.chats, 3)
		helpers.assert_eq(w.engine.is_predicting(), true)
		w.chats[3].done(ANSWERS[3])
		helpers.assert_eq(w.rows(), { ANSWERS[3] })
		helpers.assert_eq(w.engine.is_predicting(), false)
		w.assert_logged("warn", "Prediction stopped: the credential was refused (no retry).", failure == "HTTP 401" and 1 or 0)
		w.assert_logged("warn", "Prediction candidate 1/6 failed: ", failure == "HTTP 401" and 1 or 0)
	end)
end





-- ==================================
-- ==================================
-- ======== 3/ Refused Calls ========
-- ==================================
-- ==================================

World.it("ends when the backend refuses every candidate", asks(2), function(w)
	w.on.chat = function() return false end
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	w.assert_logged("warn", "Prediction candidate 1 could not be dispatched: backend unavailable.")
	w.engine.dismiss()
	helpers.assert_eq(w.cancels, {})
end)

World.it("waits for the candidates that left when a later one is refused", asks(2), function(w)
	w.on.chat = function() if #w.chats == 2 then return false end end
	w.engine.predict(TEXT)
	helpers.assert_eq(w.engine.is_predicting(), true)
	w.chats[1].done(ANSWERS[1])
	helpers.assert_eq(#w.chats, 3, "the refused one is replaced once there is room")
	w.chats[3].done(ANSWERS[2])
	helpers.assert_eq(w.rows(), { ANSWERS[1], ANSWERS[2] })
end)

World.it("ends with what answered when the last replacement is refused", asks(2), function(w)
	w.on.chat = function() if #w.chats == 3 then return false end end
	w.engine.predict(TEXT)
	w.chats[1].done(ANSWERS[1])
	w.chats[2].done(nil, "HTTP 500")
	helpers.assert_eq(w.rows(), { ANSWERS[1] })
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(#w.generations, 1)
end)

World.it("takes answers given before the call returns", asks(2), function(w)
	w.on.chat = function(chat) chat.done(ANSWERS[#w.chats]) return false end
	w.engine.predict(TEXT)
	helpers.assert_eq(w.rows(), { ANSWERS[1], ANSWERS[2] })
	helpers.assert_eq(#w.chats, 2)
	w.assert_logged("warn", "could not be dispatched", 0)
end)

World.it("sends no other candidate once the user typed again", asks(3), function(w)
	w.on.chat = function() if #w.chats == 1 then w.engine.dismiss() end end
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	w.chats[1].done(ANSWERS[1])
	w.chats[1].delta(ANSWERS[1])
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(#w.chats, 1)
end)





-- ====================================
-- ====================================
-- ======= 4/ Failing At Launch =======
-- ====================================
-- ====================================

--- Makes a backend answer some of its chats with a failure before it returns.
local function fail_at_once(w, failure, which)
	w.on.chat = function(chat)
		if not which or which(#w.chats) then chat.done(nil, failure) end
	end
end

World.it("spends no more than the budget when every candidate fails at once", asks(3), function(w)
	fail_at_once(w, "HTTP 500")
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 6)
	helpers.assert_eq(w.engine.is_predicting(), false)
end)

World.it("replaces a candidate that failed at once beside its siblings", asks(3), function(w)
	fail_at_once(w, "HTTP 500", function(count) return count == 1 end)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 4, "the replacement and the two siblings")
	for index = 2, 4 do w.chats[index].done(ANSWERS[index - 1]) end
	helpers.assert_eq(#w.rows(), 3)
	helpers.assert_eq(#w.chats, 4)
end)

World.it("sends no other candidate once the key is refused at once", asks(3), function(w)
	fail_at_once(w, "HTTP 401")
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
end)
