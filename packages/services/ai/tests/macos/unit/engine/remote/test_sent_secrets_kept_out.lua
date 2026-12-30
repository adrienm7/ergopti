--- tests/unit/ai/engine/remote/test_sent_secrets_kept_out.lua

--- ==============================================================================
--- MODULE: A Service That Repeats What It Was Sent (macOS)
--- DESCRIPTION:
--- A provider or a token service may quote the key it refuses. The key reaches
--- neither the log nor the detail the Test-API notification shows; the rest of
--- the sentence stays, so the refusal is still explained.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json    = require("core.text.engine.json")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local KEY = "FAKE%KEY/1234567890"
local QUESTIONS = { q = { type = "boolean" } }

--- The refusal of a service that repeats a secret.
--- @param secret string
--- @param status integer|nil
--- @return table response
local function refusal(secret, status)
	return { ok = false, status = status or 401, headers = {},
		body = Json.encode({ error = { message = "Provided key " .. secret .. " could not be found" } }) }
end

--- Checks that the log explains the refusal without the secret.
--- @param w table World.
--- @param secret string
local function log_explains_without(w, secret)
	local lines = {}
	for _, line in ipairs(w.logs) do lines[#lines + 1] = line.text end
	local log = table.concat(lines, "\n")
	helpers.assert_contains(log, "Provided key <secret> could not be found")
	for _, spelling in ipairs({ secret, secret:sub(1, 10), "FAKE%25KEY" }) do
		helpers.assert_nil(log:find(spelling, 1, true), "the log holds the key")
	end
end

--- Loads a backend with one entry holding the invented key.
--- @param provider string
--- @param base_url string|nil
--- @return table world
local function with_key(provider, base_url)
	return Fixture.active(Fixture.entry({ provider = provider, token = KEY, base_url = base_url or "" }))
end

helpers.describe("a service that repeats the key it was sent", function()

	helpers.it("a refused prediction hands on the sentence without the key", function()
		local w = with_key("openai")
		local _, failures = Fixture.ask(w)
		w.sent[1].answer(refusal(KEY))
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(failures[1][1].message, "Provided key <secret> could not be found")
		helpers.assert_eq(failures[1][1].status, 401)
		helpers.assert_eq(w.logged("error", "FAKE"), 0)
	end)

	helpers.it("a refused agent request, chat or Backboard, is logged without the key", function()
		local w = with_key("gemini")
		local noop = function() end
		w.api.request_chat("gemini", "m1", { contents = {} }, noop, noop)
		w.sent[1].answer(refusal(KEY))
		log_explains_without(w, KEY)
		w = with_key("backboard")
		local spec = { model = "openai/gpt-4o", system = "", text = "u" }
		w.api.request_backboard("backboard", spec, noop, noop)
		w.sent[1].answer(refusal(KEY))
		log_explains_without(w, KEY)
		w = with_key("backboard")
		w.api.request_backboard("backboard", spec, noop, noop)
		w.sent[1].answer(Fixture.json_answer({ assistant_id = "a1" }))
		w.sent[2].answer(refusal(KEY))
		log_explains_without(w, KEY)
	end)

	helpers.it("a refused decision is logged and tested without the key", function()
		local w = with_key("typesafe")
		local noop = function() end
		w.api.request_decisions("typesafe", "m", "s", QUESTIONS, noop, noop)
		w.sent[1].answer(refusal(KEY))
		log_explains_without(w, KEY)
		local failures, on_fail = Fixture.recorder()
		w.api.test_request(Fixture.entry({ provider = "typesafe", token = KEY }), nil, noop, on_fail)
		w.sent[2].answer(refusal(KEY))
		while #failures == 0 and #w.sent > 2 do table.remove(w.sent).answer({ ok = false, status = 0 }) end
		helpers.assert_eq(failures[1][2].message, "Provided key <secret> could not be found")
	end)

	helpers.it("a transport error that quotes the address is logged without the key", function()
		local w = with_key("gemini")
		local noop = function() end
		w.api.request_chat("gemini", "m1", { contents = {} }, noop, noop)
		w.sent[1].answer({ ok = false, status = 0, error = "bad URL " .. w.sent[1].url })
		helpers.assert_eq(w.logged("error", "?key=<secret>"), 1)
	end)

	helpers.it("a refused token exchange is logged without the key", function()
		local w = with_key("watsonx", "https://us-south.ml.cloud.ibm.com/ml/gateway/v1")
		w.api.prepare_access("watsonx", KEY, function() end)
		while #w.sent == 0 and #w.timers > 0 do w.fire_timers() end
		helpers.assert_eq(#w.sent, 1, "the exchange")
		w.sent[1].answer({ ok = false, status = 400, headers = {},
			body = Json.encode({ errorMessage = "Provided key " .. KEY .. " could not be found" }) })
		log_explains_without(w, KEY)
	end)

end)
