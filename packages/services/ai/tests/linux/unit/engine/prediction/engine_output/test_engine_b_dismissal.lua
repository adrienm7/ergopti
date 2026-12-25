--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_dismissal.lua

--- ==============================================================================
--- MODULE: Engine Offers, Test Prediction And Dismissal
--- DESCRIPTION:
--- The menu's test prediction over the engine's ports, and what withdrawing,
--- cancelling, dismissing and user activity each take away.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, WORDS = World.with_engine, World.WORDS
local CLOSINGS, settled_owner = Core.CLOSINGS, Core.settled_owner

helpers.describe("engine offers: the menu's test prediction", function()
	helpers.it("sends one hot, unstreamed request and hands back the answer without its thinking", function()
		with_engine({ prefs = { ["llm.generation.max_words"] = 7, ["llm.generation.min_words"] = 3 } }, function(world)
			local answers, failures = {}, {}
			local Bridge = require("ai.engine.bridge")
			world.engine._send_test_prediction("Exemple", function(text) answers[#answers + 1] = text end,
				function(reason) failures[#failures + 1] = reason end)
			local chat = world.chats[1]
			helpers.assert_eq(chat.target, "http://ollama")
			helpers.assert_eq(chat.model, "text-model")
			helpers.assert_eq(chat.opts.temperature, Bridge.TEST_PREDICTION_TEMPERATURE)
			helpers.assert_eq(chat.opts.stream, false)
			helpers.assert_eq(chat.opts.verify_local_model, false)
			helpers.assert_eq(type(chat.opts.runtime_response), "table")
			local system = chat.messages[1].content
			helpers.assert_contains(chat.messages[#chat.messages].content, "Exemple")
			helpers.assert_eq(system:find("{", 1, true), nil, "every placeholder is filled")
			chat.on_done("<think>hmm</think>Bien")
			chat.on_done(nil)
			helpers.assert_eq(table.concat(answers, "|"), "Bien|")
			chat.on_done("text", "HTTP 500")
			helpers.assert_eq(#answers, 2, "a failure hands back no text")
			helpers.assert_eq(failures[1], "HTTP 500")
		end)
	end)

	helpers.it("asks for one prediction at the test's temperature, with the user's own limits", function()
		with_engine({ prefs = { ["llm.generation.max_words"] = 7, ["llm.generation.min_words"] = 3,
			["llm.generation.context_length"] = 450 } }, function(world)
			local Builder = require("ai.engine.prediction.prompt_builder_core")
			local Selector = require("ai.engine.settings.profile_selector")
			local build, resolve = Builder.build_params, Selector.resolve_system_prompt
			local sample, given, count
			Builder.build_params = function(text, options) sample, given = text, options; return build(text, options) end
			Selector.resolve_system_prompt = function(profile, values) count = values.n; return resolve(profile, values) end
			local ok, err = pcall(world.engine._send_test_prediction, "Exemple", function() end, function() end)
			Builder.build_params, Selector.resolve_system_prompt = build, resolve
			helpers.assert_eq(ok, true, tostring(err))
			helpers.assert_eq(sample, "Exemple")
			helpers.assert_eq(given.num_predictions, 1)
			helpers.assert_eq(count, 1)
			helpers.assert_eq(given.temperature, require("ai.engine.bridge").TEST_PREDICTION_TEMPERATURE)
			helpers.assert_eq(given.auto_raise_temp, false)
			helpers.assert_eq(given.max_words, 7)
			helpers.assert_eq(given.min_words, 3)
			helpers.assert_eq(given.language, "fr")
			helpers.assert_eq(given.context_window_chars, 450)
			helpers.assert_eq(world.chats[1].opts.max_tokens, build("Exemple", given).max_tokens)
		end)
	end)

	helpers.it("raises, sending nothing, without a backend or a profile", function()
		with_engine(nil, function(world)
			world.model = nil
			local ok, err = pcall(world.engine._send_test_prediction, "Exemple")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "the backend is not ready")
			world.model = "text-model"
			local Profiles = require("ai.engine.settings.profile_settings")
			local resolve = Profiles.resolve
			local asked
			Profiles.resolve = function(model) asked = model; return nil end
			ok, err = pcall(world.engine._send_test_prediction, "Exemple")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "the prediction profile catalogue is unavailable")
			helpers.assert_eq(asked, "text-model")
			Profiles.resolve = function() return { id = "broken" } end
			ok, err = pcall(world.engine._send_test_prediction, "Exemple")
			Profiles.resolve = resolve
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "the active prompt has no usable system prompt")
			helpers.assert_eq(#world.chats, 0)
		end)
	end)
end)

helpers.describe("engine offers: the menu's test prediction, part 2", function()
	helpers.it("builds its owner once, over the engine's own ports", function()
		with_engine(nil, function(world)
			local ports, runs, built = nil, 0, 0
			package.loaded["ai.engine.prediction.test_prediction"] = { new = function(given)
				ports, built = given, built + 1
				return { run = function() runs = runs + 1; return "sent" end }
			end }
			helpers.assert_eq(world.engine.test_prediction(), "sent")
			helpers.assert_eq(world.engine.test_prediction(), "sent")
			helpers.assert_eq(built, 1)
			helpers.assert_eq(runs, 2)
			helpers.assert_eq(ports.text("some.key"), "<some.key>")
			helpers.assert_eq(ports.send, world.engine._send_test_prediction)
			world.scheduler.now = 3
			helpers.assert_eq(ports.now_ms(), 3000)
			helpers.assert_nil(ports.refusal(), "an empty typing buffer refuses nothing")
			world.paused = true
			helpers.assert_eq(ports.refusal(), "llm.manual_prediction.paused")
			helpers.assert_eq(ports.may_publish(), false)
			world.paused = false
			helpers.assert_eq(ports.may_publish(), true)
			world.model = nil
			helpers.assert_eq(ports.refusal(), "llm.manual_prediction.backend_not_ready")
			world.model = "text-model"
			local resolve = world.engine.resolve_backend
			world.engine.resolve_backend = function() return nil end
			helpers.assert_eq(ports.refusal(), "llm.manual_prediction.backend_not_ready")
			world.engine.resolve_backend = resolve
			ports.show("text")
			helpers.assert_eq(world.notices[1], "text")
			helpers.assert_eq(world.logged("A test prediction notice was not shown."), false)
			world.notify_result = false
			ports.show("text")
			helpers.assert_true(world.logged("warn: A test prediction notice was not shown."))
			ports.info("info %d", 4)
			helpers.assert_true(world.logged("info: info 4"))
			ports.warn("test %d: %s", 5, "HTTP 401: key")
			helpers.assert_true(world.logged("warn: test 5: HTTP 401"))
			helpers.assert_eq(world.logged("key"), false)
			for _, close in ipairs(CLOSINGS) do
				with_engine(nil, function(other)
					package.loaded["ai.engine.prediction.test_prediction"] = { new = function(given)
						return { run = function() return given.may_publish() end }
					end }
					helpers.assert_eq(other.engine.test_prediction(), true)
					close(other)
					helpers.assert_eq(other.engine.test_prediction(), false, "nothing is shown once closed")
				end)
			end
		end)
		with_engine({ enabled = false, init = { notify = false } }, function(world)
			local ports
			package.loaded["ai.engine.prediction.test_prediction"] = { new = function(given)
				ports = given
				return { run = function() return given.may_publish() end }
			end }
			helpers.assert_eq(world.engine.test_prediction(), false, "the AI is off")
			ports.show("text")
			helpers.assert_true(world.logged("error: No notice surface injected: the test prediction is only logged."))
			helpers.assert_eq(world.logged("was not shown"), false)
		end)
	end)
end)

helpers.describe("engine offers: withdrawing and dismissing", function()
	helpers.it("a dismissal hides the offer and cancels the request in flight only", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			local hides = world.hides
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(world.hides, hides + 1)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 1)
			world.cancel_result = false
			world.engine.translate_selection("de")
			world.engine.dismiss()
			helpers.assert_true(world.logged("error: Dismissed prediction transport", "termination refused"))
			world.on_cancel = function() error("broken pipe") end
			world.engine.translate_selection("de")
			world.engine.dismiss()
			helpers.assert_true(world.logged("error: Dismissed prediction transport", "broken pipe"))
		end)
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.engine.dismiss()
			helpers.assert_eq(world.logged("Dismissed prediction transport"), false)
		end)
	end)

	helpers.it("a request the cancellation itself started keeps its tooltip", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.on_cancel = function()
				world.on_cancel = nil
				world.engine.translate_selection("fr")
			end
			world.engine.dismiss()
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.engine.is_predicting(), true)
		end)
	end)

	helpers.it("a dismissed offer is reported to the metrics, and teaches the agent nothing", function()
		with_engine(nil, function(world)
			world.offer(2)
			world.engine.dismiss()
			helpers.assert_eq(world.dismissed[1], WORDS[1] .. "|" .. WORDS[2])
			helpers.assert_eq(#world.dismissed, 1)
			helpers.assert_eq(#world.learned, 0)
		end)
	end)

	helpers.it("withdrawing drops every kind of work with its cause, and the pending trigger", function()
		with_engine(nil, function(world)
			local reasons = {}
			world.buffer = "Bonjour "
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			for _, name in ipairs({ "tone", "vision", "agent_triage" }) do
				world.engine["drop_" .. name] = function(reason) reasons[#reasons + 1] = name .. ":" .. reason end
			end
			world.engine.withdraw()
			helpers.assert_eq(table.concat(reasons, "|"), "tone:withdrawn|vision:withdrawn|agent_triage:withdrawn")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
	end)

	helpers.it("withdrawing and cancelling both take the offer off the screen", function()
		for _, name in ipairs({ "withdraw", "cancel" }) do
			with_engine(nil, function(world)
				world.offer(1)
				world.engine[name]()
				helpers.assert_eq(world.engine.has_suggestions(), false, name)
				helpers.assert_nil(world.shown)
			end)
		end
	end)
end)

helpers.describe("engine offers: withdrawing and dismissing, part 2", function()
	helpers.it("an emptied text forgets its field, a kept one keeps it", function()
		for _, kept in ipairs({ true, false }) do
			with_engine(nil, function(world)
				world.engine.on_char("a", "a", { focus = "win-1" })
				world.buffer = kept and "a" or ""
				world.engine.withdraw()
				world.focus = "win-2"
				world.engine.predict("Bonjour ", nil, { num_predictions = 1 })
				helpers.assert_eq(#world.chats, kept and 0 or 1, tostring(kept))
			end)
		end
	end)

	helpers.it("cancelling resets the typing buffer, forgets its field and moves the revision", function()
		with_engine(nil, function(world)
			world.engine.on_char("a", "a", { focus = "win-1" })
			world.buffer = "a"
			local revision = world.engine.streaming_revision()
			world.engine.cancel()
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(#world.resets, 1)
			world.focus = "win-2"
			world.engine.predict("Bonjour ", nil, { num_predictions = 1 })
			helpers.assert_eq(#world.chats, 1, "the new field is read afresh")
		end)
		with_engine({ init = { engine = {} } }, function(world)
			world.engine.cancel()
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
		with_engine({ init = { engine = false } }, function(world)
			local revision = world.engine.streaming_revision()
			world.engine.cancel()
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
		end)
	end)

	helpers.it("a configuration change refuses to withdraw, cancel or dismiss", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.engine.acquire_configuration(settled_owner())
			local revision = world.engine.streaming_revision()
			helpers.assert_eq(world.engine.withdraw(), false)
			helpers.assert_eq(world.engine.cancel(), false)
			helpers.assert_eq(world.engine.dismiss(), false)
			helpers.assert_eq(world.offered(), WORDS[1])
			helpers.assert_eq(world.engine.streaming_revision(), revision)
			helpers.assert_eq(#world.resets, 0)
		end)
	end)
end)

helpers.describe("engine offers: withdrawing and dismissing, part 3", function()
	helpers.it("user activity cancels each kind of pending work, and costs nothing when idle", function()
		with_engine(nil, function(world)
			local hides = world.hides
			helpers.assert_eq(world.engine.note_user_activity("scroll"), false)
			helpers.assert_eq(world.hides, hides)
			world.offer(1)
			helpers.assert_eq(world.engine.note_user_activity("scroll"), true)
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_true(world.logged("User activity (scroll)"))
			world.engine.translate_selection("de")
			helpers.assert_eq(world.engine.note_user_activity("click"), true, "a request in flight")
			helpers.assert_eq(world.cancels, 1)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_eq(world.engine.note_user_activity("click"), true, "a pending trigger")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.offer(1)
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_eq(world.engine.note_user_activity("click"), false)
			helpers.assert_eq(world.offered(), WORDS[1])
		end)
		with_engine(nil, function(world)
			world.offer(1)
			world.engine.shutdown_runtime()
			local hides = world.hides
			helpers.assert_eq(world.engine.note_user_activity("click"), false)
			helpers.assert_eq(world.hides, hides)
		end)
		with_engine({ prefs = { ["llm.trigger.min_request_interval_ms"] = 5000 } }, function(world)
			world.offer(1)
			world.engine.dismiss()
			world.engine.predict("Bonjour ")
			helpers.assert_eq(world.scheduler.activeCount(), 1, "a request waiting its interval")
			helpers.assert_eq(world.engine.note_user_activity("click"), true)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.chats, 1)
		end)
	end)
end)
