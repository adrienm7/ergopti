--- tests/unit/ai/engine/prediction/check/test_perform_check_request.lua

--- ==============================================================================
--- MODULE: The Request A Prediction Check Sends
--- DESCRIPTION:
--- What perform_check hands to the prompt builder, the streaming handler and the
--- backend, and what it remembers of a request once it left: the text already
--- asked for, the time it went out, who asked and which request it replaced.
---
--- FEATURES & RATIONALE:
--- 1. Every setting is given a value no other one has, so two swapped arguments
---    or a default standing in for a setting cannot pass.
--- 2. The clock is fixed, so the request floor is checked to the millisecond.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")
local ApiCommon = require("ai.engine.api.common")

--- Gives every generation setting its own value.
--- @param fx table
local function configure(fx)
	local engine = fx.engine
	engine.set_llm_temperature(0.4)
	engine.set_llm_max_words(7)
	engine.set_llm_min_words(3)
	engine.set_llm_num_predictions(5)
	engine.set_llm_auto_raise_temp(true)
	engine.set_llm_context_length(120)
	engine.set_llm_sequential_mode(true)
	engine.set_llm_pred_indent(-2)
	engine.set_llm_val_modifiers("cmd")
	engine.set_llm_nav_modifiers({ "alt", "shift" })
end


helpers.describe("perform_check: the text it completes", function()
	for _, case in ipairs({
		{ name = "the AI buffer over the typed one", llm_buffer = "from the ai", buffer = "from the keys",
			expected = "from the ai" },
		{ name = "an empty AI buffer over the typed one", llm_buffer = "", buffer = "from the keys", expected = "" },
		{ name = "the typed buffer without an AI one", buffer = "from the keys", expected = "from the keys" },
		{ name = "the typed buffer when the AI one is not text", llm_buffer = {}, buffer = "from the keys",
			expected = "from the keys" },
		{ name = "nothing when neither is text", llm_buffer = false, buffer = 12, expected = "" },
	}) do
		helpers.it("is " .. case.name, function()
			Check.run({}, function(fx)
				fx.state.llm_buffer, fx.state.buffer = case.llm_buffer, case.buffer
				fx.engine.perform_check(true)
				helpers.assert_eq(fx.args.build[1], case.expected)
				helpers.assert_eq(fx.args.callbacks[1].buffer, case.expected,
					"the answer is judged against the same text")
				helpers.assert_eq(fx.fetches, 1)
			end)
		end)
	end
end)


helpers.describe("perform_check: the settings it sends", function()
	helpers.it("gives the prompt builder each setting under its own name", function()
		Check.run({}, function(fx)
			configure(fx)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.args.build[2], {
				temperature = 0.4, max_words = 7, min_words = 3, num_predictions = 5,
				auto_raise_temperature = true, context_window_chars = 120,
			})
			helpers.assert_eq(fx.args.build[4], true)
		end)
	end)

	helpers.it("gives the backend what the builder made, in the order of its contract", function()
		Check.run({}, function(fx)
			configure(fx)
			fx.engine.set_llm_streaming_multi(true)
			fx.answers.build = function()
				return { context_buffer = "CONTEXT", tail = "TAIL", req_temperature = 0.75,
					max_tokens = 33, num_preds = 4 }, nil, "SIGNATURE"
			end
			fx.engine.perform_check(true)
			local args = fx.args.fetch
			helpers.assert_eq(args.n, 14)
			helpers.assert_eq({ args[1], args[2], args[3], args[4], args[5], args[6] },
				{ "CONTEXT", "TAIL", "test-model", 0.75, 33, 4 })
			for _, index in ipairs({ 7, 8, 11, 12, 14 }) do helpers.assert_type(args[index], "function") end
			helpers.assert_eq(args[9], true, "sequential mode")
			helpers.assert_eq(args[10], true, "an explicit request")
			helpers.assert_eq(args[11](), fx.engine.current_request_revision(), "the request the backend answers")
			helpers.assert_eq(fx.logged("start",
				"request=" .. args[11]() .. " | model: 'test-model' | temp: 0.75 | 4 pred(s) | max tokens: 33"), 1)
		end)
	end)

	helpers.it("gives the backend no partial callback when answers are shown at once", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.fetch.n, 14)
			helpers.assert_nil(fx.args.fetch[12])
			helpers.assert_eq(fx.args.fetch[9], false)
			helpers.assert_eq(fx.args.fetch[10], false)
		end)
	end)
end)


helpers.describe("perform_check: the temperature of each candidate", function()
	helpers.it("raises each candidate from the user's temperature, not the count-raised one", function()
		Check.run({}, function(fx)
			configure(fx)
			fx.engine.perform_check(true)
			local candidate = fx.args.fetch[14]
			helpers.assert_true(fx.args.fetch[4] > 0.4, "the request itself was raised for its count")
			helpers.assert_eq(candidate(1), 0.4)
			helpers.assert_eq(candidate(3), ApiCommon.candidate_temperature(0.4, 3, true))
			helpers.assert_true(candidate(3) > candidate(2) and candidate(2) > candidate(1))
		end)
	end)

	helpers.it("keeps one temperature for every candidate when the raise is off", function()
		Check.run({}, function(fx)
			configure(fx)
			fx.engine.set_llm_auto_raise_temp(false)
			fx.engine.perform_check(true)
			helpers.assert_eq({ fx.args.fetch[14](1), fx.args.fetch[14](4) }, { 0.4, 0.4 })
		end)
	end)
end)


helpers.describe("perform_check: what the streaming handler receives", function()
	helpers.it("gives the streaming handler the display settings and the request's identity", function()
		Check.run({}, function(fx)
			configure(fx)
			fx.engine.set_llm_streaming(false)
			fx.engine.set_llm_streaming_multi(true)
			fx.engine.set_llm_show_info_bar(true)
			fx.engine.perform_check(true)
			local context = fx.args.callbacks[1]
			helpers.assert_eq(context.tail, "hello world")
			helpers.assert_eq(context.my_fetch_id, fx.engine.current_request_revision())
			helpers.assert_eq(context.get_fetch_id(), context.my_fetch_id)
			helpers.assert_eq(context.is_streaming_enabled, false)
			helpers.assert_eq(context.is_streaming_multi_enabled, true)
			helpers.assert_eq(context.num_predictions, 5)
			helpers.assert_eq(context.show_info_bar, true)
			helpers.assert_eq(context.prediction_indent, -2)
			helpers.assert_eq(context.validation_mods, { "cmd" })
			helpers.assert_eq(context.navigation_mods, { "alt", "shift" })
			helpers.assert_eq(context.model_to_use, "test-model")
			helpers.assert_eq(context.is_ai_preview_enabled, true)
			helpers.assert_eq(context.build_info_bar_text("M", 12, context.resolve_backend_label(), "P"),
				"M — Ollama 🦙 — P")
			helpers.assert_eq(context.runtime_available(), true)
			fx.engine.set_runtime_guard(function() return false end)
			helpers.assert_eq(context.runtime_available(), false, "the handler reads the live runtime guard")
		end)
	end)

	helpers.it("lets the handler restart the countdown with the delay in force by then", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			fx.state.DELAYS.llm_prediction = 9
			local restarts = 0
			fx.tooltip.reset_llm_timer = function() restarts = restarts + 1; return true end
			helpers.assert_eq(fx.args.callbacks[1].reset_llm_dismiss_timer(), true)
			helpers.assert_eq(fx.args.timeout[1], 9)
			helpers.assert_eq(restarts, 1)
		end)
	end)
end)


helpers.describe("perform_check: a text already asked for", function()
	helpers.it("is not asked again by typing until it changes", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			helpers.assert_nil(fx.args.build[3], "nothing was asked before")
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 1)
			helpers.assert_eq(fx.stages[#fx.stages], "build")
			fx.state.buffer = "hello world again"
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 2)
		end)
	end)

	helpers.it("is asked again when the user asks for it", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.fetches, 2)
			helpers.assert_eq(fx.engine.ai_activity(), "explicit")
		end)
	end)

	for _, value in ipairs({ "yes", 1 }) do
		helpers.it("is not forced by the truthy value " .. tostring(value), function()
			Check.run({}, function(fx)
				fx.engine.perform_check(value)
				helpers.assert_eq(fx.args.fetch[10], false, "the backend receives a strict boolean")
				helpers.assert_eq(fx.engine.ai_activity(), "automatic")
				fx.engine.perform_check(value)
				helpers.assert_eq(fx.fetches, 1)
			end)
		end)
	end

	helpers.it("stays askable when the backend call was retired while it was made", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_min_request_interval(60)
			fx.hooks.fetch = function() fx.engine.reset() end
			fx.engine.perform_check(false)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 2, "neither the same text nor the floor holds it")
			helpers.assert_eq(#fx.armed_timers(), 0)
		end)
	end)

	helpers.it("stays askable when the check lost its timer during the backend call", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_min_request_interval(60)
			local current = true
			fx.hooks.fetch = function() current = false end
			fx.engine.perform_check(false, nil, function() return current end)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 2)
		end)
	end)
end)


helpers.describe("perform_check: the request floor", function()
	helpers.it("waits exactly what is left since the previous request went out", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_min_request_interval(2)
			-- The backend call itself takes three seconds: the floor starts after it.
			fx.hooks.fetch = function() fx.now = fx.now + 3 end
			fx.engine.perform_check(false)
			fx.now = fx.now + 0.5
			fx.state.buffer = "hello world again"
			fx.engine.perform_check(false, "Kept label")
			helpers.assert_eq(fx.fetches, 1)
			local armed = fx.armed_timers()
			helpers.assert_eq(#armed, 1)
			helpers.assert_eq(armed[1].delay, 1.5)
			helpers.assert_eq(fx.logged("debug", "Request floor (2000ms) — deferring 1500ms."), 1)
			fx.now = fx.now + 1.5
			armed[1]:fire()
			helpers.assert_eq(fx.fetches, 2)
			helpers.assert_eq(fx.args.callbacks[1].profile_name, "Kept label")
		end)
	end)

	helpers.it("leaves the request in flight current while the next one waits", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_min_request_interval(2)
			fx.engine.perform_check(false)
			local revision = fx.engine.current_request_revision()
			fx.state.buffer = "hello world again"
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.engine.current_request_revision(), revision)
			fx.answer(" next words")
			helpers.assert_eq(#fx.engine.get_predictions(), 1)
		end)
	end)

	helpers.it("names the deferral when its timer cannot be armed", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_min_request_interval(2)
			fx.engine.perform_check(false)
			fx.state.buffer = "hello world again"
			fx.hs.timer.new = function() return nil end
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.logged("error", "Rate-limit deferral timer did not commit"), 1)
		end)
	end)

	helpers.it("does not hold an explicit request", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_min_request_interval(60)
			fx.engine.perform_check(false)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.fetches, 2)
			helpers.assert_eq(#fx.armed_timers(), 0)
		end)
	end)
end)


helpers.describe("perform_check: the request it replaces", function()
	helpers.it("logs the one in flight as superseded and stops accepting its answer", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			local first_answer, first_id = fx.on_success, fx.args.fetch[11]()
			fx.state.buffer = "hello world again"
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.logged("info",
				"LLM request cancelled (request=" .. first_id .. ", reason=supersede)."), 1)
			first_answer({ { to_type = " late", deletes = 0, chunks = {}, nw = " late" } }, 5, true)
			helpers.assert_eq(#fx.engine.get_predictions(), 0)
			helpers.assert_eq(fx.cancels, 0, "typing leaves the backend stream to its own fence")
		end)
	end)

	helpers.it("cancels the one in flight at the backend when the user asks again", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			local first_id = fx.args.fetch[11]()
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.cancels, 1)
			helpers.assert_eq(fx.logged("info", "Prediction requested again"), 1)
			helpers.assert_eq(fx.logged("info", "(request=" .. first_id .. ", reason=supersede)"), 1)
			helpers.assert_eq(fx.fetches, 2)
		end)
	end)

	helpers.it("does not cancel an answered request when the user asks again", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			fx.answer(" next words")
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.cancels, 0)
			helpers.assert_eq(fx.logged("info", "reason=supersede"), 0)
			helpers.assert_eq(fx.logged("info", "superseded"), 0)
		end)
	end)

	helpers.it("stops when a reset lands while the replaced request is reported", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			fx.state.buffer = "hello world again"
			fx.forget()
			fx.log_hook = function(record)
				if not record.message:find("reason=supersede", 1, true) then return false end
				fx.engine.reset()
				return true
			end
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages[#fx.stages], "clock", "a retired request reads no settings")
			helpers.assert_eq(fx.fetches, 1)
			helpers.assert_eq(fx.loading_calls, 1)
		end)
	end)
end)
