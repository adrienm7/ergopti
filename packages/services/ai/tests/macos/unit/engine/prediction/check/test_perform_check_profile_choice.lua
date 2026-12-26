--- tests/unit/ai/engine/prediction/check/test_perform_check_profile_choice.lua

--- ==============================================================================
--- MODULE: Which Prompt A Prediction Check Runs
--- DESCRIPTION:
--- Order of precedence between a request's own prompt, live mode, the prompt
--- mapped to the focused application and the menu's active prompt, with the
--- prediction count, word floor and info-bar label that go with each. Also
--- covers inline mode, which only types a continuation of one prediction.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")
local AppProfileOverrides = require("ai.engine.policy.app_profile_overrides")
local Rewrite = require("ai.engine.prediction.rewrite")

-- The application the pipeline fixture has in front.
local FOCUSED_APP = "test.fixture"

local PROFILES = {
	menu = { id = "menu", label = "Menu prompt" },
	mapped = { id = "mapped", label = "Mapped prompt" },
	live = { id = "live", label = "Live prompt" },
	own = { id = "own", label = "Own prompt" },
	rewrite = { id = "rewrite", label = "Rewrite prompt", system_single = "Answer with " .. Rewrite.OUTPUT_TAG },
}

--- Runs a body with the profiles above and the menu's one active.
--- @param body function
--- @param options table|nil Extra pipeline options.
local function run(body, options)
	local merged = { profiles = PROFILES, active_profile = PROFILES.menu }
	for key, value in pairs(options or {}) do merged[key] = value end
	Check.run(merged, body)
end

--- Maps applications to profile ids.
--- @param fx table
--- @param overrides table
local function map_apps(fx, overrides)
	helpers.assert_eq(fx.engine.set_llm_app_profile_overrides(assert(AppProfileOverrides.encode(overrides))), true)
end


helpers.describe("perform_check: a request's own prompt", function()
	helpers.it("runs it with its own count, without asking for the menu's", function()
		run(function(fx)
			fx.engine.set_llm_num_predictions(2)
			map_apps(fx, { [FOCUSED_APP] = "mapped" })
			fx.engine.perform_check(true, nil, nil, { profile = PROFILES.own, num_predictions = 4 })
			helpers.assert_true(rawequal(fx.args.fetch[13], PROFILES.own))
			helpers.assert_eq(fx.args.build[2].num_predictions, 4)
			helpers.assert_eq(fx.count("profile"), 0)
			helpers.assert_eq(fx.count("lookup"), 0, "the application's prompt does not replace it")
			helpers.assert_eq(fx.logged("debug", "'own'"), 1)
		end)
	end)

	helpers.it("takes the menu's count when it names none", function()
		run(function(fx)
			fx.engine.set_llm_num_predictions(3)
			fx.engine.perform_check(true, nil, nil, { profile = PROFILES.own })
			helpers.assert_eq(fx.args.build[2].num_predictions, 3)
		end)
	end)

	helpers.it("leaves the active prompt to the backend when nothing overrides it", function()
		run(function(fx)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.fetch.n, 14)
			helpers.assert_nil(fx.args.fetch[13])
			helpers.assert_eq(fx.logged("debug", "runs profile"), 0)
		end)
	end)
end)


helpers.describe("perform_check: live mode", function()
	helpers.it("runs the live prompt with its count and the live word floor", function()
		run(function(fx)
			fx.engine.set_llm_num_predictions(2)
			fx.engine.set_llm_min_words(3)
			map_apps(fx, { [FOCUSED_APP] = "mapped" })
			helpers.assert_eq(fx.engine.start_live_prompt("live|5"), true)
			fx.forget()
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages[1], "lookup")
			helpers.assert_eq(fx.args.lookup[1], "live")
			helpers.assert_eq(fx.count("lookup"), 1, "the application's prompt does not replace the live one")
			helpers.assert_true(rawequal(fx.args.fetch[13], PROFILES.live))
			helpers.assert_eq(fx.args.build[2].num_predictions, 5)
			helpers.assert_eq(fx.args.build[2].min_words, 0, "live.json shows from the first word")
			helpers.assert_eq(fx.engine.ai_activity(), "explicit", "the user asked for live answers")
			helpers.assert_eq(fx.args.fetch[10], false, "a live keystroke is still throttled as typing")
		end)
	end)

	helpers.it("takes the menu's count when the live prompt names none", function()
		run(function(fx)
			fx.engine.set_llm_num_predictions(3)
			fx.engine.start_live_prompt("live")
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.build[2].num_predictions, 3)
		end)
	end)

	helpers.it("leaves an explicit request its own prompt and word floor", function()
		run(function(fx)
			fx.engine.set_llm_min_words(3)
			fx.engine.start_live_prompt("live|5")
			fx.forget()
			fx.engine.perform_check(true)
			helpers.assert_nil(fx.args.fetch[13])
			helpers.assert_eq(fx.count("lookup"), 0)
			helpers.assert_eq(fx.args.build[2].min_words, 3)
			helpers.assert_eq(fx.args.build[2].num_predictions, 1)
		end)
	end)
end)


helpers.describe("perform_check: the live prompt looked up at each request", function()
	helpers.it("reads the live prompt again at every request", function()
		run(function(fx)
			fx.engine.start_live_prompt("live")
			local edited = { id = "live", label = "Edited" }
			fx.answers.lookup = function() return edited end
			fx.engine.perform_check(false)
			helpers.assert_true(rawequal(fx.args.fetch[13], edited))
		end)
	end)

	for name, answer in pairs({
		["is gone"] = function() return nil end,
		["is unreadable"] = function() return "live" end,
	}) do
		helpers.it("turns live mode off in silence when its prompt " .. name, function()
			run(function(fx)
				fx.engine.start_live_prompt("live")
				fx.forget()
				local notices, hides = #fx.notices, fx.hides
				fx.answers.lookup = answer
				fx.engine.perform_check(false)
				helpers.assert_eq(fx.stages, { "lookup" }, "the menu's prompt must not run in its place")
				helpers.assert_nil(fx.engine.get_live_prompt())
				helpers.assert_eq(fx.logged("warn", "'live'"), 1)
				helpers.assert_eq(fx.logged("info", "prompt deleted"), 1)
				helpers.assert_eq(#fx.notices, notices, "typing must not raise a notice")
				helpers.assert_eq(fx.hides, hides)
			end)
		end)
	end

	helpers.it("keeps live mode on, sending nothing, when the lookup raises", function()
		run(function(fx)
			fx.engine.start_live_prompt("live")
			fx.forget()
			fx.answers.lookup = function() error("profiles locked") end
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages, { "lookup" })
			helpers.assert_eq(fx.logged("error", "profiles locked"), 1)
			helpers.assert_eq(fx.engine.get_live_prompt().profile_id, "live")
		end)
	end)

	helpers.it("stops when a reset lands during the lookup", function()
		run(function(fx)
			fx.engine.start_live_prompt("live")
			fx.forget()
			fx.answers.lookup = function() return nil end
			fx.hooks.lookup = function() fx.engine.reset() end
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages, { "lookup" })
			helpers.assert_eq(fx.engine.get_live_prompt().profile_id, "live",
				"a retired check must not act on what it looked up")
		end)
	end)
end)


helpers.describe("perform_check: a live translation", function()
	helpers.it("builds a free-language translation from its target, not from a stored profile", function()
		run(function(fx)
			local asked = {}
			local Json = require("core.text.engine.json")
			local function read(relative)
				local file = assert(io.open(helpers.shared(relative), "r"))
				local text = file:read("a")
				file:close()
				return assert(Json.decode(text))
			end
			package.loaded["ai.engine.prediction.selection_translation"] = {
				config = function() asked.config = true; return read("ai/data/translate.json") end,
				locale_names = function() asked.names = true; return read("core/i18n/data/locale_names.json") end,
			}
			helpers.assert_eq(fx.engine.start_live_prompt("translate|2|Esperanto"), true)
			fx.forget()
			asked = {}
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.count("lookup"), 0)
			helpers.assert_eq(asked, { config = true, names = true }, "the current translation settings are read")
			helpers.assert_contains(fx.args.fetch[13].system_single, "Translate TAIL into Esperanto")
			helpers.assert_eq(fx.args.fetch[6], 2)
		end)
	end)
end)


helpers.describe("perform_check: the prompt mapped to the focused application", function()
	helpers.it("runs it instead of the menu's", function()
		run(function(fx)
			map_apps(fx, { [FOCUSED_APP] = "mapped" })
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.lookup[1], "mapped")
			helpers.assert_true(rawequal(fx.args.fetch[13], PROFILES.mapped))
			helpers.assert_eq(fx.args.callbacks[1].profile_name, "Mapped prompt")
		end)
	end)

	helpers.it("keeps the menu's in an application nobody mapped", function()
		run(function(fx)
			map_apps(fx, { ["com.example.other"] = "mapped" })
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.count("lookup"), 0)
			helpers.assert_nil(fx.args.fetch[13])
			helpers.assert_eq(fx.fetches, 1)
		end)
	end)

	helpers.it("does not read the focused application when nothing is mapped", function()
		run(function(fx)
			local reads = 0
			package.loaded["ai.engine.prediction.app_filter"].focused_app_id = function()
				reads = reads + 1
				return FOCUSED_APP
			end
			fx.engine.perform_check(false)
			helpers.assert_eq(reads, 0)
			map_apps(fx, { [FOCUSED_APP] = "mapped" })
			fx.engine.perform_check(true)
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("falls back to the menu's when it is gone, and says so once per prompt", function()
		run(function(fx)
			map_apps(fx, { [FOCUSED_APP] = "deleted" })
			fx.engine.perform_check(true)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.fetches, 2)
			helpers.assert_nil(fx.args.fetch[13])
			helpers.assert_eq(fx.logged("warn", "no longer exists"), 1)
			map_apps(fx, { [FOCUSED_APP] = "deleted too" })
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.logged("warn", "no longer exists"), 2)
		end)
	end)

	helpers.it("sends nothing when its lookup raises", function()
		run(function(fx)
			map_apps(fx, { [FOCUSED_APP] = "mapped" })
			fx.answers.lookup = function() error("registry broken") end
			fx.forget()
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages, { "lookup" })
			helpers.assert_eq(fx.logged("error", "registry broken"), 1)
		end)
	end)
end)


helpers.describe("perform_check: the prompt named in the info bar", function()
	for _, case in ipairs({
		{ name = "the caller's label over the override's", label = "Given", request = PROFILES.own,
			expected = "Given", passed = "Given" },
		{ name = "the override's label", request = PROFILES.own, expected = "Own prompt", passed = "Own prompt" },
		{ name = "the active prompt", expected = "Menu prompt", passed = nil },
	}) do
		helpers.it("shows " .. case.name, function()
			run(function(fx)
				fx.engine.set_llm_show_info_bar(true)
				fx.engine.perform_check(true, case.label, nil, case.request and { profile = case.request } or nil)
				local context = fx.args.callbacks[1]
				helpers.assert_eq(context.profile_name, case.passed)
				helpers.assert_eq(context.streaming_info_bar, "test-model — Ollama 🦙 — " .. case.expected)
			end)
		end)
	end

	helpers.it("shows no prompt when none is active", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_show_info_bar(true)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.callbacks[1].streaming_info_bar, "test-model — Ollama 🦙")
		end)
	end)

	helpers.it("shows the names the menu gave the model and the backend", function()
		run(function(fx)
			fx.engine.set_llm_show_info_bar(true)
			fx.engine.set_llm_display_model_name("Pretty model")
			fx.engine.set_llm_backend_name("Cloud")
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.callbacks[1].streaming_info_bar, "Pretty model — Cloud — Menu prompt")
			helpers.assert_eq(fx.args.callbacks[1].llm_display_name, "Pretty model")
		end)
	end)

	helpers.it("builds no info bar while it is hidden", function()
		run(function(fx)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.callbacks[1].show_info_bar, false)
			helpers.assert_nil(fx.args.callbacks[1].streaming_info_bar)
			helpers.assert_eq(fx.count("backend"), 0)
		end)
	end)
end)


helpers.describe("perform_check: inline mode", function()
	--- Loads a bridge that records what is typed, and turns inline mode on.
	--- @param fx table
	--- @return table typed Indices accepted.
	local function inline(fx)
		local typed = {}
		package.loaded["ai.engine.bridge"] = {
			apply_prediction = function(index) typed[#typed + 1] = index; return true end,
		}
		fx.engine.set_llm_num_predictions(3)
		fx.engine.set_llm_inline_autotype(true)
		return typed
	end

	--- Fires every deferred call waiting for the next run-loop turn.
	--- @param fx table
	local function next_turn(fx)
		for _, timer in ipairs(fx.armed_timers()) do timer:fire() end
	end

	helpers.it("asks for one prediction and types it once it is final", function()
		run(function(fx)
			local typed = inline(fx)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.fetch[6], 1)
			fx.answer(" next words")
			next_turn(fx)
			helpers.assert_eq(typed, { 1 })
		end)
	end)

	helpers.it("only offers the predictions while inline mode is off", function()
		run(function(fx)
			local typed = inline(fx)
			fx.engine.set_llm_inline_autotype(false)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.fetch[6], 3)
			helpers.assert_nil(fx.args.callbacks[1].on_final_predictions)
			fx.answer(" next words")
			next_turn(fx)
			helpers.assert_eq(typed, {})
			helpers.assert_eq(#fx.engine.get_predictions(), 1)
		end)
	end)

	helpers.it("keeps the live offer: live mode rewrites what is typed", function()
		run(function(fx)
			local typed = inline(fx)
			fx.engine.start_live_prompt("live|2")
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.fetch[6], 2)
			fx.answer(" next words")
			next_turn(fx)
			helpers.assert_eq(typed, {})
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.args.fetch[6], 1, "an explicit request beside live mode is inline again")
		end)
	end)

	helpers.it("never types a rewrite without the user's accept", function()
		run(function(fx)
			local typed = inline(fx)
			fx.engine.perform_check(true, nil, nil, { profile = PROFILES.rewrite, num_predictions = 2 })
			helpers.assert_eq(fx.args.fetch[6], 1)
			helpers.assert_nil(fx.args.callbacks[1].on_final_predictions)
			fx.on_success({ { to_type = "Hello world.", deletes = 0, rewrite = true, chunks = {}, nw = "" } }, 5, true)
			next_turn(fx)
			helpers.assert_eq(typed, {})
			helpers.assert_eq(#fx.engine.get_predictions(), 1, "it stays on offer")
		end)
	end)
end)


helpers.describe("perform_check: rewrite prompts", function()
	helpers.it("reads the active prompt to know it rewrites", function()
		run(function(fx)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.args.fetch[2], "ok pr jd", "the tail is the sentence to replace")
			helpers.assert_eq(fx.args.fetch[5], Rewrite.max_tokens("ok pr jd"))
		end, { active_profile = PROFILES.rewrite, buffer = "Bonjour. ok pr jd" })
	end)

	helpers.it("sends nothing when no sentence is left to rewrite", function()
		run(function(fx)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.stages[#fx.stages], "profile")
			helpers.assert_eq(fx.fetches, 0)
			helpers.assert_eq(fx.logged("debug", "no sentence to rewrite"), 1)
			helpers.assert_eq(fx.logged("error"), 0)
		end, { active_profile = PROFILES.rewrite, buffer = "   " })
	end)

	helpers.it("reports parameters it cannot turn into a rewrite", function()
		run(function(fx)
			-- A byte cut out of a character: the sentence cannot be measured.
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.stages[#fx.stages], "profile")
			helpers.assert_eq(fx.fetches, 0)
			helpers.assert_eq(fx.logged("error", "Rewrite request parameters raised"), 1)
		end, { active_profile = PROFILES.rewrite, buffer = "caf\195" })
	end)
end)
