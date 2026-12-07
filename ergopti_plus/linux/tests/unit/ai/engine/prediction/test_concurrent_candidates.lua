--- tests/unit/ai/engine/prediction/test_concurrent_candidates.lua

--- ==============================================================================
--- MODULE: Concurrent Ollama Candidates (Linux)
--- DESCRIPTION:
--- The candidates of one prediction reach Ollama at once
--- (_shared/ai/data/inference.json candidates): the real engine and the real
--- Ollama transport run, only the HTTP client is scripted. Each candidate has
--- its own HTTP owner and its own ladder temperature, streams into its own row,
--- and every cancellation terminates all of them, so the server stops decoding
--- sequences nobody reads.
---
--- ROOT CAUSE ENCODED:
--- dispatch() chained the candidates (the next one left after the previous
--- answered) and api_ollama.chat cancelled the request in flight before
--- sending another, so three candidates cost three full latencies in a row.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local Json = require("core.text.engine.json")
local ProfilesFixture = require("tests.support.llm_profiles_fixture")

local ORIGIN = "http://127.0.0.1:11434"
local CANDIDATE_OWNER = "ollama_prediction_candidate_"
local ANSWERS = { " que tout le monde aille bien", " et que la journée soit belle", " avec toute l'équipe ce matin" }





-- ===========================
-- ===========================
-- ======= 1/ Harness ========
-- ===========================
-- ===========================

--- Runs body against the real engine and Ollama transport over a scripted HTTP client.
--- @param stored table|nil Preferences over the defaults below.
--- @param body function Receives the scenario's world.
local function scenario(stored, body)
	local names = {
		"platform.focus.secure_field_detector", "core.network.adapters.http_client", "ai.engine.api.api_ollama",
		"ai.engine.settings.profiles", "ai.engine.settings.profile_settings", "ai.engine.preferences",
		"ai.engine.settings.settings", "ai.engine.settings.trigger_settings", "ai.engine.settings.display_settings",
		"ai.engine.prediction.engine",
	}
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name]; package.loaded[name] = nil end
	local world = { posts = {}, cancelled = {} }
	package.loaded["platform.focus.secure_field_detector"] = {
		isSecureField = function() return false end,
		isSecureApp = function() return false end,
		isUrlBar = function() return false end,
	}
	package.loaded["core.network.adapters.http_client"] = {
		postStream = function(url, _, body_json, options, on_chunk, on_done)
			world.posts[#world.posts + 1] = { url = url, body = Json.decode(body_json), owner = options.owner,
				chunk = on_chunk, done = on_done }
			return true
		end,
		cancel = function(owner)
			world.cancelled[#world.cancelled + 1] = owner or "default"
			return true
		end,
		isActive = function() return false end,
	}
	local profiles = ProfilesFixture.without_inventory({
		init = function() return true end,
		is_enabled = function() return true end,
		get_current_model = function() return "ollama-model" end,
		get_base_url = function() return ORIGIN end,
	})
	package.loaded["ai.engine.settings.profiles"] = profiles
	package.loaded["ai.engine.settings.profile_settings"] = {
		get = function(key) if key == "num_predictions" then return 3 end end,
		resolve_for_app = function() return nil end,
		resolve = function() return { id = "raw", system_single = "{context}" } end,
	}
	local preferences = {
		["llm.models.selected"] = "ollama",
		["llm.generation.temperature"] = 0.1,
		["llm.generation.auto_raise_temp"] = true,
		["llm.display.streaming"] = true,
		["llm.display.streaming_multi"] = true,
		["llm.trigger.min_request_interval_ms"] = 0,
	}
	for key, value in pairs(stored or {}) do preferences[key] = value end
	package.loaded["ai.engine.preferences"] = require("tests.support.llm_preferences_fixture").new({ initial = preferences })
	local scheduler = Fakes.timer_scheduler()
	local engine = require("ai.engine.prediction.engine")
	engine.init({
		scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end,
		focus_id = function() return "x11:fixture:1" end,
		engine = { reset = function() end },
		context = { text = function() return "Bonjour à tous" end, replaced = function() end },
		overlay = {
			show = function(candidates) world.shown = #candidates; return true end,
			hide = function() world.shown = 0; return true end,
			is_showing = function() return (world.shown or 0) > 0 end,
		},
	})
	world.engine, world.scheduler = engine, scheduler

	--- Streams one chunk of a candidate's answer.
	function world.stream(index, text)
		world.posts[index].chunk(Json.encode({ message = { content = text }, done = false }) .. "\n")
	end

	--- Ends a candidate's answer with Ollama's terminal record and the HTTP completion.
	function world.finish(index, text)
		local post = world.posts[index]
		if text then post.chunk(Json.encode({ message = { content = text }, done = false }) .. "\n") end
		post.chunk(Json.encode({ message = { content = "" }, done = true, prompt_eval_count = 10, eval_count = 5 }) .. "\n")
		post.done({ ok = true, status = 200 })
	end

	local ok, err = pcall(body, world)
	engine.dismiss()
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
	profiles.assert_no_inventory()
end





-- =====================================
-- =====================================
-- ======= 2/ Candidates at once =======
-- =====================================
-- =====================================

helpers.describe("Ollama candidates: sent together, settled separately", function()

	helpers.it("sends the three candidates before any answer, each on its own owner and ladder temperature", function()
		scenario(nil, function(world)
			world.engine.predict("Bonjour à tous")
			helpers.assert_eq(#world.posts, 3, "every candidate leaves before the first answers")
			local Inference = require("ai.engine.local_servers.inference")
			for index, post in ipairs(world.posts) do
				helpers.assert_eq(post.owner, CANDIDATE_OWNER .. index, "a candidate never replaces another on one owner")
				-- Through JSON, so compared to the shared ladder within rounding.
				local expected = Inference.candidate_temperature(0.1, index, true)
				helpers.assert_true(math.abs(post.body.options.temperature - expected) < 1e-9,
					"candidate " .. index .. " runs at its own ladder temperature " .. expected)
				helpers.assert_eq(post.body.stream, true)
			end
			helpers.assert_true(world.posts[2].body.options.temperature > world.posts[1].body.options.temperature)
			helpers.assert_true(world.posts[3].body.options.temperature > world.posts[2].body.options.temperature)
		end)
	end)

	helpers.it("offers the first candidate as it streams and ends with the last one", function()
		scenario(nil, function(world)
			world.engine.predict("Bonjour à tous")
			world.stream(2, ANSWERS[2])
			helpers.assert_eq(#world.engine.get_suggestions(), 1, "the second candidate shows before the first answers")
			world.finish(2)
			world.finish(3, ANSWERS[3])
			helpers.assert_true(world.engine.is_predicting(), "a candidate is still running")
			world.finish(1, ANSWERS[1])
			helpers.assert_eq(world.engine.is_predicting(), false, "the request ends with its last candidate")
			helpers.assert_eq(#world.engine.get_suggestions(), 3)
			helpers.assert_eq(#world.posts, 3, "no candidate was asked twice")
		end)
	end)

	helpers.it("replaces a failed candidate alone, unstreamed, while the others run", function()
		scenario(nil, function(world)
			world.engine.predict("Bonjour à tous")
			world.posts[1].done({ ok = false, status = 500, error = "HTTP 500" })
			helpers.assert_eq(#world.posts, 4, "the failed candidate is retried within the attempt budget")
			helpers.assert_eq(world.posts[4].body.stream, false, "a retry is not streamed")
			helpers.assert_eq(world.posts[4].owner, CANDIDATE_OWNER .. 4)
			helpers.assert_eq(#world.cancelled, 0, "the other candidates keep running")
			world.finish(2, ANSWERS[2])
			world.finish(3, ANSWERS[3])
			world.finish(4, ANSWERS[1])
			helpers.assert_eq(#world.engine.get_suggestions(), 3)
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
	end)

	helpers.it("terminates every candidate's request on a dismissal, and a late answer never paints", function()
		scenario(nil, function(world)
			world.engine.predict("Bonjour à tous")
			world.stream(1, ANSWERS[1])
			helpers.assert_eq(#world.engine.get_suggestions(), 1)
			world.engine.dismiss()
			table.sort(world.cancelled)
			helpers.assert_eq(world.cancelled, { CANDIDATE_OWNER .. 1, CANDIDATE_OWNER .. 2, CANDIDATE_OWNER .. 3 },
				"each candidate's curl process is terminated")
			helpers.assert_eq(require("ai.engine.api.api_ollama").is_active(), false)
			world.stream(2, ANSWERS[2])
			world.finish(3, ANSWERS[3])
			helpers.assert_eq(#world.engine.get_suggestions(), 0, "a cancelled candidate's answer is inert")
			helpers.assert_eq(world.shown, 0)
		end)
	end)

	helpers.it("terminates every candidate when the user types again", function()
		scenario(nil, function(world)
			world.engine.predict("Bonjour à tous")
			world.engine.on_char("e", "Bonjour à tous e", { app_id = "editor" })
			helpers.assert_eq(#world.cancelled, 3, "the keystroke stops all three sequences")
			world.finish(1, ANSWERS[1])
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
		end)
	end)

	helpers.it("keeps one candidate at a time in sequential mode", function()
		scenario({ ["llm.generation.sequential_mode"] = true }, function(world)
			world.engine.predict("Bonjour à tous")
			helpers.assert_eq(#world.posts, 1, "sequential mode sends one request")
			helpers.assert_eq(world.posts[1].owner, nil, "on the transport's single owner")
			world.finish(1, ANSWERS[1])
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.posts, 2, "the next leaves once the previous answered")
		end)
	end)
end)

helpers.describe("Ollama transport: a candidate joins its group, anything else replaces it", function()

	helpers.it("a request outside the group cancels every candidate first", function()
		scenario(nil, function(world)
			local api = require("ai.engine.api.api_ollama")
			local group, terminals = {}, {}
			for index = 1, 2 do
				helpers.assert_true(api.chat(ORIGIN, "ollama-model", {}, { candidate = { group = group, index = index } },
					function() end, function(_, err) terminals[#terminals + 1] = err end))
			end
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(#world.cancelled, 0, "candidates of one group run together")
			helpers.assert_true(api.chat(ORIGIN, "ollama-model", {}, {}, function() end, function() end))
			helpers.assert_eq(terminals, { "cancelled", "cancelled" }, "each candidate ends once, cancelled")
			helpers.assert_eq(#world.posts, 3)
			helpers.assert_eq(world.posts[3].owner, nil)
			helpers.assert_eq(api.chat(ORIGIN, "ollama-model", {}, { candidate = { group = {}, index = 1 } },
				function() end, function() end), true, "a new group replaces the lone request")
			helpers.assert_eq(world.cancelled[#world.cancelled], "default")
		end)
	end)
end)
