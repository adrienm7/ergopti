--- tests/unit/ai/engine/remote/late/test_remote_late_test_request.lua

--- ==============================================================================
--- MODULE: Remote API Test Action
--- DESCRIPTION:
--- The « test this key » action sends one minimal request for an explicit
--- entry. These tests pin its refusals, the reply and time it reports, and the
--- detail its caller shows when a provider refused, for a chat provider, a
--- decisions provider and one that exchanges its key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"
local SPEC = { system_prompt = "Reply OK", user_text = "ping", temperature = 0, max_tokens = 16 }

--- Runs the test action over an entry.
--- @return table outcome { oks, failures, returned }
local function test(w, entry, spec)
	local outcome = {}
	local on_ok, on_fail
	outcome.oks, on_ok = Fixture.recorder()
	outcome.failures, on_fail = Fixture.recorder()
	outcome.returned = w.api.test_request(entry, spec, on_ok, on_fail)
	return outcome
end

local function assert_failed(outcome, reason)
	helpers.assert_eq(#outcome.failures, 1)
	helpers.assert_eq(outcome.failures[1][1], reason)
	helpers.assert_eq(#outcome.oks, 0)
end

helpers.describe("remote API test: a chat provider", function()

	helpers.it("sends the probe with the entry's model and key, and reports the trimmed reply", function()
		local w = Fixture.new()
		local outcome = test(w, Fixture.entry(), SPEC)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(w.sent[1].client, "infer")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-one")
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.model, "plain-model")
		helpers.assert_eq(body.messages[1].content, "Reply OK")
		helpers.assert_eq(body.messages[2].content, "ping")
		helpers.assert_eq(body.temperature, 0)
		helpers.assert_eq(body.max_tokens, 16)
		w.clock = 1002
		w.sent[1].answer(Fixture.chat_answer("  OK \n"))
		helpers.assert_eq(#outcome.oks, 1)
		helpers.assert_eq(outcome.oks[1][1], "OK")
		helpers.assert_eq(outcome.oks[1][2], 2000)
		helpers.assert_eq(#outcome.failures, 0)
	end)

	helpers.it("never reports a negative time", function()
		local w = Fixture.new()
		local outcome = test(w, Fixture.entry(), SPEC)
		w.clock = 990
		w.sent[1].answer(Fixture.chat_answer("OK"))
		helpers.assert_eq(outcome.oks[1][2], 0)
		w = Fixture.new()
		outcome = test(w, Fixture.entry(), SPEC)
		w.sent[1].answer(Fixture.chat_answer("OK"))
		helpers.assert_eq(outcome.oks[1][2], 0)
	end)

	helpers.it("falls back to the provider's default model", function()
		for _, model in ipairs({ "", 5 }) do
			local w = Fixture.new()
			local entry = Fixture.entry({ model = model })
			test(w, entry, SPEC)
			-- A stored model of another type is not sent as the asked one
			if model == "" then helpers.assert_eq(Fixture.body(w.sent[1]).model, "gpt-4o-mini")
			else helpers.assert_eq(#w.sent, 0) end
		end
	end)

	helpers.it("sends an empty key as no header, or an empty parameter", function()
		local w = Fixture.new()
		local entry = Fixture.entry()
		entry.token = nil
		test(w, entry, SPEC)
		helpers.assert_nil(w.sent[1].headers.Authorization)
		entry.provider, entry.model = "gemini", "g"
		test(w, entry, SPEC)
		helpers.assert_eq(w.sent[2].url:match("%?key=(.*)$"), "")
		entry.provider, entry.model = "backboard", "openai/x"
		test(w, entry, SPEC)
		helpers.assert_eq(w.sent[3].url, "https://app.backboard.io/api/assistants")
		helpers.assert_nil(w.sent[3].headers["X-API-Key"])
		entry.provider, entry.model = "openrouter", "m"
		test(w, entry, SPEC)
		w.fire_timers()
		for _, request in ipairs(w.sent) do
			helpers.assert_nil(request.headers.Authorization)
			helpers.assert_nil(request.url:find("mutant", 1, true))
		end
		helpers.assert_eq(w.sent[#w.sent].url, "https://openrouter.ai/api/v1/models")
	end)
end)

helpers.describe("remote API test: a chat provider (part 2)", function()

	helpers.it("asks for one prediction with an empty tail", function()
		local w = Fixture.new()
		test(w, Fixture.entry(), { system_prompt = "Give {n}: PREFIX, TAIL", user_text = "ping", temperature = 0, max_tokens = 16 })
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.messages[1].content, "Give 1: PREFIX, TAIL")
		helpers.assert_eq(body.messages[2].content, 'PREFIX: "ping"\nTAIL: ""')
	end)

	helpers.it("contains a callback that raises, and names it", function()
		local function run(spec, response)
			local w = Fixture.new()
			w.api.test_request(Fixture.entry(), spec, Fixture.raiser(), Fixture.raiser())
			if response then w.sent[1].answer(response) end
			return w
		end
		run("none").assert_logged("error", "Callback 'test_request_fail' raised: ")
		run(SPEC, { ok = false, status = 500 }).assert_logged("error", "Callback 'test_request_fail' raised: ")
		run(SPEC, Fixture.chat_answer(" ")).assert_logged("error", "Callback 'test_request_fail' raised: ")
		run(SPEC, Fixture.chat_answer("OK")).assert_logged("error", "Callback 'test_request_ok' raised: ")
	end)

	helpers.it("refuses a missing entry and an incomplete probe", function()
		local function without(field, value)
			local spec = {}
			for key, kept in pairs(SPEC) do spec[key] = kept end
			spec[field] = value
			return spec
		end
		for _, case in ipairs({
			{ entry = "none", spec = SPEC, reason = "no entry" },
			{ spec = "none", reason = "no shared probe spec" },
			{ spec = without("system_prompt", ""), reason = "invalid probe text" },
			{ spec = without("system_prompt", 5), reason = "invalid probe text" },
			{ spec = without("user_text", ""), reason = "invalid probe text" },
			{ spec = without("user_text", nil), reason = "invalid probe text" },
			{ spec = without("temperature", "0"), reason = "invalid probe sampling" },
			{ spec = without("max_tokens", "16"), reason = "invalid probe sampling" },
		}) do
			local w = Fixture.new()
			local outcome = test(w, case.entry or Fixture.entry(), case.spec)
			helpers.assert_eq(outcome.returned, false)
			assert_failed(outcome, case.reason)
			w.assert_logged("error", "API test probe refused: " .. case.reason)
			helpers.assert_eq(#w.sent, 0)
		end
		helpers.assert_eq(Fixture.new().api.test_request(nil, SPEC), false)
	end)

	helpers.it("reports a refusal with its status and message, an empty reply and a lost answer", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 402, body = '{"message":"pay"}' }, reason = "request_failed", status = 402 },
			{ response = Fixture.chat_answer(""), reason = "request_failed" },
			{ response = Fixture.chat_answer("  \n"), reason = "empty_reply" },
		}) do
			local w = Fixture.new()
			local outcome = test(w, Fixture.entry(), SPEC)
			w.sent[1].answer(case.response)
			assert_failed(outcome, case.reason)
			if case.status then
				helpers.assert_eq(outcome.failures[1][2].status, case.status)
				helpers.assert_eq(outcome.failures[1][2].message, "pay")
			else
				helpers.assert_nil(outcome.failures[1][2])
			end
		end
	end)
end)

helpers.describe("remote API test: a chat provider (part 3)", function()

	helpers.it("needs no callback", function()
		local w = Fixture.new()
		w.api.test_request(Fixture.entry(), SPEC)
		w.sent[1].answer(Fixture.chat_answer("OK"))
		w.sent[1].answer(Fixture.chat_answer("  "))
		w.sent[1].answer({ ok = false, status = 500 })
		helpers.assert_eq(w.logged("error", "raised"), 0)
		helpers.assert_eq(w.logged("error", "Exception"), 0)
	end)

	helpers.it("reports a dispatch that raised", function()
		local w = Fixture.new()
		w.clients.infer.raise = "socket gone"
		local outcome = test(w, Fixture.entry(), SPEC)
		helpers.assert_eq(outcome.returned, false)
		helpers.assert_eq(#outcome.failures, 1)
		helpers.assert_eq(outcome.failures[1][1]:find("dispatch_raised: socket gone", 1, true), 1)
	end)

	helpers.it("asks the entry's own endpoint why nothing answered", function()
		local w = Fixture.new()
		local asked = {}
		package.loaded["core.network.adapters.managed_http_worker"] = {
			new = function(options)
				helpers.assert_eq(options.timeout_sec, 30)
				return { get = function(url, _, callback)
					asked[#asked + 1] = url
					callback({ ok = true, status = 404, body = "" })
					return true
				end }
			end,
		}
		local outcome = test(w, Fixture.entry({ base_url = "https://my.test/v1" }), SPEC)
		Fixture.assert_no_new_global(function() w.sent[1].answer({ ok = false, status = 0 }) end)
		package.loaded["core.network.adapters.managed_http_worker"] = nil
		helpers.assert_eq(#asked, 1)
		helpers.assert_eq(asked[1], "https://my.test/")
		assert_failed(outcome, "request_failed")
		helpers.assert_eq(outcome.failures[1][2].status, 0)
	end)

	helpers.it("reports an unknown provider", function()
		local w = Fixture.new()
		local outcome = test(w, Fixture.entry({ provider = "ghost" }), SPEC)
		assert_failed(outcome, "request_failed")
		helpers.assert_eq(#w.sent, 0)
	end)
end)

local function start()
	local w = Fixture.new()
	local entry = Fixture.entry({ provider = "watsonx", base_url = "https://us-south.ml.cloud.ibm.com/ml/gateway/v1", token = "ibm-key" })
	local outcome = test(w, entry, SPEC)
	while #w.timers > 0 do w.fire_timers() end
	helpers.assert_eq(outcome.returned, true)
	helpers.assert_eq(#w.sent, 1)
	helpers.assert_eq(w.sent[1].client, "access")
	return w, outcome, entry
end

helpers.describe("remote API test: a provider that exchanges its key", function()

	helpers.it("probes with the access token and leaves the entry its key", function()
		local w, outcome, entry = start()
		w.sent[1].answer(Fixture.json_answer({ access_token = "short", expires_in = 3600 }))
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.sent[2].headers.Authorization, "Bearer short")
		helpers.assert_eq(Fixture.body(w.sent[2]).model, "plain-model")
		helpers.assert_eq(entry.token, "ibm-key")
		w.sent[2].answer(Fixture.chat_answer("OK"))
		helpers.assert_eq(outcome.oks[1][1], "OK")
	end)

	helpers.it("reports a refused exchange", function()
		local w, outcome = start()
		w.sent[1].answer({ ok = false, status = 500, body = "" })
		helpers.assert_eq(#outcome.failures, 1)
		helpers.assert_true(outcome.failures[1][1]:find("500", 1, true) ~= nil, outcome.failures[1][1])
		helpers.assert_eq(#w.sent, 1)
	end)
end)

local function decisions_entry(fields)
	local entry = Fixture.entry({ provider = "typesafe", model = "jev-1" })
	for key, value in pairs(fields or {}) do entry[key] = value end
	return entry
end

helpers.describe("remote API test: a decisions provider", function()

	helpers.it("sends the shared questions on its own client and reports the answers", function()
		local w = Fixture.new()
		local outcome = test(w, decisions_entry())
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(w.sent[1].client, "probe")
		helpers.assert_eq(w.sent[1].url, "https://api.typesafe.ai/v1/systemone")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-one")
		local body = Fixture.body(w.sent[1])
		helpers.assert_eq(body.model, "jev-1")
		helpers.assert_eq(body.state, w.api.DECISIONS_TEST.state)
		helpers.assert_eq(body.questions.ok.type, w.api.DECISIONS_TEST.questions.ok.type)
		w.assert_logged("info", "Decisions request to provider 'typesafe' (model jev-1, ")
		w.clock = 1000.5
		w.sent[1].answer(Fixture.json_answer({ answers = { ok = true } }))
		helpers.assert_eq(#outcome.oks, 1)
		helpers.assert_eq(outcome.oks[1][1], '{"ok":true}')
		helpers.assert_eq(outcome.oks[1][2], 500)
	end)

	helpers.it("falls back to the default model, and to a word when the answers do not encode", function()
		for _, model in ipairs({ "", 5 }) do
			local w = Fixture.new()
			local outcome = test(w, decisions_entry({ model = model }))
			helpers.assert_eq(Fixture.body(w.sent[1]).model, "jev-latest")
			require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
			w.sent[1].answer(Fixture.json_answer({ answers = { ok = true } }))
			helpers.assert_eq(outcome.oks[1][1], "answers")
		end
	end)

	helpers.it("reports each refusal", function()
		for _, case in ipairs({
			{ entry = { base_url = "ftp://x.test" }, reason = "invalid_endpoint" },
			{ entry = { token = "" }, reason = "missing_token" },
			{ entry = { token = 5 }, reason = "missing_token" },
			{ no_probe = true, reason = "no shared decisions probe" },
		}) do
			local w = Fixture.new()
			if case.no_probe then w.api.DECISIONS_TEST = nil end
			local outcome = test(w, decisions_entry(case.entry))
			helpers.assert_eq(outcome.returned, false)
			assert_failed(outcome, case.reason)
			w.assert_logged("error", "API test probe failed: " .. case.reason)
			helpers.assert_eq(#w.sent, 0)
			helpers.assert_eq(w.api.test_request(decisions_entry(case.entry)), false, "the failure callback is optional")
		end
		local w = Fixture.new()
		test(w, decisions_entry({ base_url = "ftp://x.test" }))
		w.assert_logged("error", "Remote test refused invalid endpoint")
	end)
end)

helpers.describe("remote API test: a decisions provider (part 2)", function()

	helpers.it("reads a stored key, and remembers one the Keychain lost", function()
		local w = Fixture.new()
		local entry = decisions_entry({ token = STORED })
		local outcome = test(w, entry)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(#w.sent, 0)
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-stored")

		for _, case in ipairs({ { false, "sk", "locked", false }, { true, "", "locked", false }, { true, nil, "locked", false },
			{ false, nil, "absent", true } }) do
			local lost = Fixture.new()
			local failed = test(lost, entry)
			lost.reads[1].finish(case[1], case[2], case[3])
			assert_failed(failed, "missing_token: " .. case[3])
			helpers.assert_eq(#lost.sent, 0)
			helpers.assert_eq(lost.api.entry_key_absent(entry), case[4])
		end
	end)

	helpers.it("reports a refusal with its status and message", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 402, body = '{"message":"pay"}' }, reason = "http_402", status = 402, message = "pay" },
			{ response = Fixture.json_answer({ other = 1 }), reason = "no_answers", status = 0, message = "" },
		}) do
			local w = Fixture.new()
			package.loaded["core.network.adapters.managed_http_worker"] = {
				new = function() return { get = function(_, _, callback) callback({ ok = true, status = 200 }); return true end } end,
			}
			local outcome = test(w, decisions_entry())
			w.sent[1].answer(case.response)
			package.loaded["core.network.adapters.managed_http_worker"] = nil
			assert_failed(outcome, case.reason)
			helpers.assert_eq(outcome.failures[1][2].reason, case.reason)
			helpers.assert_eq(outcome.failures[1][2].status, case.status)
			helpers.assert_eq(outcome.failures[1][2].message, case.message)
		end
	end)

	helpers.it("names a body that does not encode", function()
		local w = Fixture.new()
		package.loaded["core.network.adapters.managed_http_worker"] = {
			new = function() return { get = function(_, _, callback) callback({ ok = true, status = 200 }); return true end } end,
		}
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		local outcome = test(w, decisions_entry())
		package.loaded["core.network.adapters.managed_http_worker"] = nil
		assert_failed(outcome, "encode_failed")
		helpers.assert_eq(outcome.failures[1][2].reason, "encode_failed")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("contains a callback that raises, and names it", function()
		local w = Fixture.new()
		w.api.test_request(decisions_entry(), nil, Fixture.raiser(), Fixture.raiser())
		w.sent[1].answer(Fixture.json_answer({ answers = { ok = true } }))
		w.assert_logged("error", "Callback 'test_request_ok' raised: ")
		w.api.test_request(decisions_entry({ token = "" }), nil, Fixture.raiser(), Fixture.raiser())
		w.assert_logged("error", "Callback 'test_request_fail' raised: ")
	end)

	helpers.it("needs no success callback", function()
		local w = Fixture.new()
		w.api.test_request(decisions_entry())
		w.sent[1].answer(Fixture.json_answer({ answers = { ok = true } }))
		helpers.assert_eq(w.logged("error", ""), 0)
	end)
end)
