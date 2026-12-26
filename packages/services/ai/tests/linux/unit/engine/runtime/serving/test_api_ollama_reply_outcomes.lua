--- tests/unit/ai/engine/runtime/serving/test_api_ollama_reply_outcomes.lua

--- ==============================================================================
--- MODULE: Linux Ollama Reply Outcomes
--- DESCRIPTION:
--- What one chat request and one warmup of the real Ollama backend send, and
--- how each reports its stream, its failures and its load.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Timings = require("core.timing.engine.timings")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")
local World = require("tests.support.ai.engine.ollama_outcomes_world")

local URL = World.URL
local OK = World.OK
local begin = World.begin
local record = World.record
local case = World.case

helpers.describe("Ollama stream outcomes", function()
	case("accepts a call without options and streams by default", function(api, world)
		helpers.assert_true(api.chat(URL, "m", {}, nil, nil, nil))
		helpers.assert_eq(Json.decode(world.posts[1].body).stream, true)
		helpers.assert_eq(world.posts[1].headers["Content-Type"], "application/json")
		api.cancel()
		begin(api, { stream = false, max_tokens = 7, temperature = 0.3 })
		local body = Json.decode(world.posts[2].body)
		helpers.assert_eq(body.stream, false)
		helpers.assert_eq(body.options.num_predict, 7)
		helpers.assert_eq(body.options.temperature, 0.3)
	end)

	case("tolerates an empty transport callback", function(api, world)
		local seen = begin(api)
		world.posts[1].chunk(nil)
		world.posts[1].chunk(record("a", true))
		world.posts[1].done(OK)
		helpers.assert_eq(seen.terminals[1].text, "a")
	end)

	case("delivers no content that follows an invalid record in the same chunk", function(api, world)
		local seen = begin(api)
		world.posts[1].chunk("not json\n" .. record("after", true))
		helpers.assert_eq(#seen.chunks, 0)
	end)

	case("reports token counts only from the terminal record, as numbers", function(api, world)
		local cases = {
			{ early = { prompt_eval_count = 9, eval_count = 9 }, final = nil, usage = nil },
			{ final = { prompt_eval_count = "11", eval_count = "3" }, usage = { 11, 3 } },
			{ final = { prompt_eval_count = 11 }, usage = nil },
			{ final = { eval_count = 3 }, usage = nil },
		}
		for index, expected in ipairs(cases) do
			local seen = begin(api)
			local post = world.posts[#world.posts]
			post.chunk(record("a", false, expected.early))
			post.chunk(record("", true, expected.final))
			post.done(OK)
			local usage = seen.terminals[1].usage
			if expected.usage then
				helpers.assert_eq(usage.prompt_tokens, expected.usage[1], "case " .. index)
				helpers.assert_eq(usage.completion_tokens, expected.usage[2], "case " .. index)
			else
				helpers.assert_nil(usage, "case " .. index)
			end
		end
	end)
end)

helpers.describe("Ollama reply failures", function()
	case("contains a raising chunk observer and terminal callback, and logs the latter", function(api, world)
		helpers.assert_true(api.chat(URL, "m", {}, {}, function() error("chunk boom") end,
			function() error("terminal boom") end))
		world.posts[1].chunk(record("a", true))
		world.posts[1].done(OK)
		helpers.assert_eq(api.is_active(), false)
		helpers.assert_eq(#world.errors, 1)
		helpers.assert_contains(world.errors[1], "terminal boom")
	end)

	case("reports the transport's own error, else a generic one", function(api, world)
		local seen = begin(api)
		world.posts[1].done({ ok = false, error = "curl exploded" })
		helpers.assert_eq(seen.terminals[1].err, "curl exploded")
		local again = begin(api)
		world.posts[2].done(nil)
		helpers.assert_eq(again.terminals[1].err, "HTTP transport failed")
	end)

	case("reports an empty completion as a failure", function(api, world)
		local seen = begin(api)
		world.posts[1].chunk(record("", true))
		world.posts[1].done(OK)
		helpers.assert_eq(seen.terminals[1].err, "no response from Ollama")
	end)

	case("reports an invalid origin to the caller, containing a raising callback", function(api, world)
		local got
		api.chat("nonsense", "m", {}, {}, nil, function(text, err) got = { text, err } end)
		helpers.assert_eq(got[1], "")
		helpers.assert_eq(got[2], "invalid Ollama origin")
		local raised = 0
		-- A raise escaping here fails the case
		api.chat("nonsense", "m", {}, {}, nil, function() raised = raised + 1; error("boom") end)
		helpers.assert_eq(raised, 1)
		helpers.assert_eq(#world.posts, 0)
		helpers.assert_eq(api.is_active(), false)
	end)
end)

--- Starts one warmup and records its answers.
local function warm(api, model, url, receipt)
	local answers = {}
	local operation = api.warmup(url or URL, model or "m", receipt or "warm-receipt",
		function(loaded, failure) answers[#answers + 1] = { loaded = loaded, failure = failure } end)
	return operation, answers
end

helpers.describe("Ollama warmup outcomes", function()
	case("refuses without sending for a missing callback, model, origin or authority", function(api, world)
		helpers.assert_eq(api.warmup(URL, "m", nil, nil).started, false)
		helpers.assert_eq(warm(api, "").started, false)
		helpers.assert_eq(warm(api, 5).started, false)
		helpers.assert_eq(warm(api, "m", "nonsense").started, false)
		world.current = false
		helpers.assert_eq(warm(api).started, false)
		helpers.assert_eq(#world.warmups, 0)
	end)

	case("loads with no message, its own owner and the warmup timeout", function(api, world)
		package.loaded["ai.engine.api.api_remote"], world.remote = { ollama_think = function() return "low" end },
			package.loaded["ai.engine.api.api_remote"]
		local ok, err = pcall(warm, api)
		package.loaded["ai.engine.api.api_remote"] = world.remote
		assert(ok, err)
		local sent = world.warmups[1]
		helpers.assert_eq(sent.url, URL .. "/api/chat")
		helpers.assert_contains(sent.body, '"messages":[]')
		local body = Json.decode(sent.body)
		helpers.assert_eq(body.think, "low")
		helpers.assert_eq(body.stream, false)
		helpers.assert_eq(sent.opts.owner, "ollama_model_warmup")
		helpers.assert_eq(sent.opts.timeout_ms, Timings.ms("llm", "warmup_post_timeout_ms"))
		helpers.assert_eq(sent.opts.authorized(), true)
		world.current = false
		helpers.assert_eq(sent.opts.authorized(), false)
	end)

	case("answers once on success and not at all when stale", function(api, world)
		local _, answers = warm(api)
		world.warmups[1].done(OK)
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].loaded, true)
		local _, stale = warm(api)
		world.current = false
		world.warmups[2].done(OK)
		helpers.assert_eq(#stale, 0)
	end)
end)

helpers.describe("Ollama warmup answers", function()
	case("reads a load failure from the error body, or else the body", function(api, world)
		local text
		for _, candidate in ipairs({ "unable to load model", "llama runner process has terminated",
			"error loading model" }) do
			if LocalModelPolicy.load_failed(500, candidate) then text = candidate end
		end
		assert(text, "no sample matches the shared load-failure policy")
		local expected = Json.encode(LocalModelPolicy.load_failure("m", URL))
		for index, field in ipairs({ "error_body", "body" }) do
			local _, answers = warm(api)
			world.warmups[index].done({ ok = false, status = 500, [field] = text })
			helpers.assert_eq(#answers, 1, field)
			helpers.assert_eq(answers[1].loaded, false, field)
			helpers.assert_eq(Json.encode(answers[1].failure), expected, field)
		end
	end)

	case("reports the transport's text error, else a generic one, never a success", function(api, world)
		local results = {
			{ { ok = false, status = 418, error = "teapot" }, "teapot" },
			{ { ok = false, status = 418, error = { code = 1 } }, "HTTP transport failed" },
			{ { status = 418 }, "HTTP transport failed" },
		}
		for index, expected in ipairs(results) do
			local _, answers = warm(api)
			world.warmups[index].done(expected[1])
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].loaded, false)
			helpers.assert_eq(answers[1].failure, expected[2], "case " .. index)
		end
	end)
end)
