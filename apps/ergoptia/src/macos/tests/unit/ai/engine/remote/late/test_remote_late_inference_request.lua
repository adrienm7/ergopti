--- tests/unit/ai/engine/remote/late/test_remote_late_inference_request.lua

--- ==============================================================================
--- MODULE: Remote API Inference Request And Answer
--- DESCRIPTION:
--- One prediction request over HTTP: which model and prompt it carries, which
--- failure its caller and the metrics ledger receive, and how an answer that
--- lost its entry or its caller's authority is dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active
local assert_failure = Fixture.assert_failure
local ask = Fixture.ask

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

helpers.describe("remote inference: the request", function()

	helpers.it("posts the system prompt, the text, the sampling and the key", function()
		local w = world_of()
		ask(w)
		helpers.assert_eq(#w.sent, 1)
		local request = w.sent[1]
		helpers.assert_eq(request.client, "infer")
		helpers.assert_eq(request.method, "post")
		helpers.assert_eq(request.url, "https://api.openai.com/v1/chat/completions")
		helpers.assert_eq(request.headers.Authorization, "Bearer sk-one")
		local body = Fixture.body(request)
		helpers.assert_eq(body.model, "plain-model")
		helpers.assert_eq(#body.messages, 2)
		helpers.assert_eq(body.messages[1].content, "Be brief.")
		helpers.assert_eq(body.messages[2].content, "Hello")
		helpers.assert_eq(body.temperature, 0.3)
		helpers.assert_eq(body.max_tokens, 50)
		w.assert_logged("debug", "[plain-model] #1 POST -> https://api.openai.com/v1/chat/completions (provider=openai, 5 chars prompt)")
		ask(w)
		helpers.assert_eq(w.logged("debug", "[plain-model] #2 POST -> "), 1, "each request has its own number")
	end)

	helpers.it("puts Gemini's model and key in the address", function()
		local w = world_of(Fixture.entry({ provider = "gemini", model = "g-1" }))
		ask(w)
		helpers.assert_eq(w.sent[1].url,
			"https://generativelanguage.googleapis.com/v1beta/models/g-1:generateContent?key=sk-one")
		helpers.assert_nil(w.sent[1].headers.Authorization)
	end)

	helpers.it("prefers the asked model, then the entry's, then the provider's default", function()
		for _, case in ipairs({
			{ asked = "asked", entry = "own", sent = "asked" },
			{ asked = nil, entry = "own", sent = "own" },
			{ asked = "", entry = "own", sent = "own" },
			{ asked = "", entry = "", sent = "gpt-4o-mini" },
		}) do
			local w = world_of(Fixture.entry({ model = case.entry }))
			ask(w, { model = case.asked })
			helpers.assert_eq(Fixture.body(w.sent[1]).model, case.sent)
		end
		local entry = Fixture.entry()
		entry.model = nil
		local w = world_of(entry)
		ask(w)
		helpers.assert_eq(Fixture.body(w.sent[1]).model, "gpt-4o-mini")
	end)

	helpers.it("fails without a request when no model is known", function()
		local w = world_of(Fixture.entry({ provider = "openai_compat", base_url = "https://x.test/v1", model = "" }))
		local _, failures = ask(w)
		assert_failure(failures, 0)
		helpers.assert_eq(#w.sent, 0)
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
		helpers.assert_eq(w.logged("error", ""), 0, "a caller without a failure callback raises nothing")
	end)

	helpers.it("quotes the prefix and the tail only for a prompt that names both", function()
		for _, case in ipairs({
			{ system = "Use PREFIX and TAIL.", user = 'PREFIX: "Hello"\nTAIL: "lo"' },
			{ system = "Use PREFIX.", user = "Hello" },
			{ system = "Use TAIL.", user = "Hello" },
		}) do
			local w = world_of()
			ask(w, { system = case.system })
			local body = Fixture.body(w.sent[1])
			helpers.assert_eq(body.messages[1].content, case.system)
			helpers.assert_eq(body.messages[2].content, case.user)
		end
	end)
end)

helpers.describe("remote inference: the request (part 2)", function()

	helpers.it("sends empty text for a missing prefix, tail or context", function()
		local w = world_of()
		w.api.request_raw(nil, "PREFIX TAIL", nil, nil, 0, 1, function() end, function() end)
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[2].content, 'PREFIX: ""\nTAIL: ""')
		w.api.request_raw(nil, "Plain", nil, nil, 0, 1, function() end, function() end)
		helpers.assert_eq(Fixture.body(w.sent[2]).messages[2].content, "")
	end)

	helpers.it("fills the count and empties the context of the instructions", function()
		local w = world_of()
		ask(w, { system = "Give {n} for [{context}] and {n}." })
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.messages[1].content, "Give 1 for [] and 1.")
		helpers.assert_eq(body.messages[2].content, "Hello")
	end)

	helpers.it("empties a context that opens the instructions", function()
		local w = world_of()
		ask(w, { system = "{context}Go." })
		helpers.assert_eq(Fixture.body(w.sent[1]).messages[1].content, "Go.")
	end)

	helpers.it("sends no system message without a system prompt", function()
		local w = world_of()
		w.api.request_raw(nil, nil, "Hello", "lo", 0, 1, function() end, function() end)
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(#body.messages, 1)
		helpers.assert_eq(body.messages[1].content, "Hello")
	end)

	helpers.it("adds the catalogue's fields for the model, and a local server's own fields", function()
		local w = Fixture.new()
		w.api.PROVIDERS.openai.model_extras = { ["plain-model"] = { top_k = 7 }, other = { top_k = 9 } }
		w.use(Fixture.entry())
		ask(w)
		helpers.assert_eq(Fixture.body(w.sent[1]).top_k, 7)
		helpers.assert_nil(Fixture.body(w.sent[1]).chat_template_kwargs)
		w.api.PROVIDERS.openai.model_extras = nil
		ask(w)
		helpers.assert_nil(Fixture.body(w.sent[2]).top_k)

		local server = world_of(Fixture.entry({ provider = "lmstudio", token = "", base_url = "http://127.0.0.1:9999/v1" }))
		ask(server)
		helpers.assert_eq(Fixture.body(server.sent[1]).chat_template_kwargs.enable_thinking, false)
		helpers.assert_nil(server.sent[1].headers.Authorization)
	end)

	helpers.it("asks a provider's capability listing beside the request, with the same key", function()
		local w = world_of(Fixture.entry({ provider = "openrouter" }))
		ask(w)
		helpers.assert_eq(#w.sent, 1, "the listing never delays the request")
		w.fire_timers()
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.sent[2].url, "https://openrouter.ai/api/v1/models")
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer sk-one")
	end)

	helpers.it("requires its callbacks and options to have their types", function()
		local w = world_of()
		local noop = function() end
		Fixture.assert_raises(function() w.api.request_raw(nil, "s", "f", "t", 0, 1, nil, noop) end, "api_remote.request_raw: on_raw must be a function")
		Fixture.assert_raises(function() w.api.request_raw(nil, "s", "f", "t", 0, 1, noop, noop, "chat") end,
			"api_remote.request_raw: options must be a table or nil")
		Fixture.assert_raises(function() w.api.request_raw(nil, "s", "f", "t", 0, 1, noop, noop, { current = true }) end,
			"api_remote.request_raw: current must be a function or nil")
		helpers.assert_eq(#w.sent, 0)
	end)
end)

helpers.describe("remote inference: refusals before the network", function()

	helpers.it("names a missing credential", function()
		local w = world_of(Fixture.entry({ token = "" }))
		local _, failures = ask(w)
		assert_failure(failures, 1)
		helpers.assert_eq(failures[1][1].reason, "no_credential")
		helpers.assert_eq(failures[1][1].status, 0)
		helpers.assert_eq(failures[1][1].message, "")
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, nil)
		helpers.assert_eq(w.logged("error", ""), 0)
	end)

	helpers.it("names the missing credential of a resolution that failed or lost its entry", function()
		for _, case in ipairs({ { false, Fixture.entry() }, { true, nil } }) do
			local w = world_of()
			w.api.resolve_active_entry = function(callback) callback(case[1], case[2], "why") end
			local _, failures = ask(w)
			assert_failure(failures, 1)
			helpers.assert_eq(failures[1][1].reason, "no_credential")
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("fails for a retired provider, an invalid endpoint, a missing use and an empty model path", function()
		for _, case in ipairs({
			{ entry = { provider = "ghost" }, level = "warn", line = "names provider 'ghost'" },
			{ entry = { base_url = "ftp://x.test" }, level = "error", line = "Remote inference refused invalid endpoint" },
			{ entry = { provider = "typesafe" }, level = "error",
				line = "[plain-model] #1 refused: provider 'typesafe' serves the agent's System 1 only" },
			{ entry = { provider = "gemini", model = "models/" }, level = "error",
				line = "Remote inference refused invalid endpoint configuration for provider 'gemini' (entry 'e1'): Gemini model name is empty" },
		}) do
			local w = world_of(Fixture.entry(case.entry))
			local _, failures = ask(w)
			assert_failure(failures, 0)
			w.assert_logged(case.level, case.line)
			helpers.assert_eq(w.logged("error", ""), case.level == "error" and 1 or 0, "nothing follows the refusal")
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("fails when the payload cannot be encoded", function()
		local w = world_of()
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		local _, failures = ask(w)
		assert_failure(failures, 0)
		w.assert_logged("error", "[plain-model] #1 Payload encode failed — bad value")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("sends nothing once its caller lost its authority", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local allowed = true
		local _, failures = ask(w, { options = { current = function() return allowed end } })
		allowed = false
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(#w.sent, 0)
		assert_failure(failures, 1, "cancelled")

		local granted = world_of()
		ask(granted, { options = { current = function() return true end } })
		helpers.assert_eq(#granted.sent, 1)
	end)
end)
