--- tests/unit/ai/engine/remote/test_token_exchange_request_mutation.lua

--- ==============================================================================
--- MODULE: Token Exchange Requests, Jobs and Answers (Linux)
--- DESCRIPTION:
--- Pins _shared/ai/engine/api/token_exchange.lua after parse(): the exact form
--- of a stored key, the signed assertion and its claims, the steps of a job,
--- drive() over a scripted scheduler, the answer read and the refresh decision.
---
--- FEATURES & RATIONALE:
--- 1. The JWT header and claims are compared with base64url literals made by
---    Python, never rebuilt here from the module's own format string.
--- 2. The signer is replaced only where its failure is the subject; every
---    accepted signature comes from the real one and the corpus's test key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Json = require("core.text.engine.json")
local Rsa = require("core.crypto.engine.rsa_pkcs1")
local Exchange = require("ai.engine.api.token_exchange")

local THIS_FILE = "test_token_exchange_request_mutation.lua:"
local TOKEN_URL = "https://token.example/v1"

-- {"alg":"RS256","typ":"JWT"}
local HEADER = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9"
-- {"alg":"RS256","typ":"JWT","kid":"k\"1\\"}
local HEADER_WITH_KEY_ID = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6ImtcIjFcXCJ9"
-- {"iss":"sa\"x@p1.example","scope":"https://scope.example/all","aud":"https://token.example/v1","iat":0,"exp":600}
local CLAIMS_AT_ZERO = "eyJpc3MiOiJzYVwieEBwMS5leGFtcGxlIiwic2NvcGUiOiJodHRwczovL3Njb3BlLmV4YW1wbGUvYWxsIiwi"
	.. "YXVkIjoiaHR0cHM6Ly90b2tlbi5leGFtcGxlL3YxIiwiaWF0IjowLCJleHAiOjYwMH0"

--- A parsed auth block.
--- @param body table
--- @param assertion table|nil
--- @return table auth
local function parsed(body, assertion)
	return assert(Exchange.parse({
		kind = "token_exchange", token_url = TOKEN_URL, body = body,
		token_field = "access_token", expires_field = "expires_in",
		default_expires_seconds = 1800, refresh_margin_seconds = 300, assertion = assertion,
	}))
end

--- A parsed auth block that signs service_account keys.
--- @return table auth
local function signing_auth()
	return parsed({ id = "{key.client_id}" }, {
		key_type = "service_account", body = { assertion = "{assertion}", grant_type = "a b" },
		issuer_field = "client_email", private_key_field = "private_key", key_id_field = "private_key_id",
		scope = "https://scope.example/all", lifetime_seconds = 600,
	})
end

--- The PEM of the corpus's 2048-bit throwaway key.
--- @return string
local function test_pem()
	local fh = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/crypto/rs256_vectors.json", "r"))
	local spec = Json.decode(fh:read("*a")).keys.rsa2048_pkcs8
	fh:close()
	return "-----BEGIN PRIVATE KEY-----\n" .. spec.body:gsub(("."):rep(64), "%0\n") .. "\n-----END PRIVATE KEY-----\n"
end

--- A service-account key file.
--- @param set table|nil Fields to add or replace.
--- @return string key
local function signing_key(set)
	local file = { type = "service_account", client_email = 'sa"x@p1.example', private_key = test_pem() }
	for name, value in pairs(set or {}) do file[name] = value end
	return Json.encode(file)
end

--- Runs body with Rsa.sign_sha256 replaced, then puts the signer back.
--- @param signer function
--- @param body function
local function with_signer(signer, body)
	local original = Rsa.sign_sha256
	Rsa.sign_sha256 = signer
	local ok, err = pcall(body)
	Rsa.sign_sha256 = original
	if not ok then error(err, 0) end
end

--- The body of a request that must succeed.
--- @param auth table
--- @param key string
--- @return string body
local function body_of(auth, key)
	local request, reason = Exchange.request(auth, key, 1)
	helpers.assert_type(request, "table", tostring(reason))
	helpers.assert_nil(reason)
	return request.body
end

--- Asserts that a call raises a contract error blamed on its caller's line.
--- @param fn function
--- @param message string
--- @param label string
local function assert_contract_error(fn, message, label)
	local raised = helpers.assert_throws(fn, label)
	helpers.assert_eq(raised:match(": (.*)$"), message, label)
	helpers.assert_contains(raised, THIS_FILE, label)
end




-- =========================================
-- =========================================
-- ======= 1/ The form =====================
-- =========================================
-- =========================================

helpers.describe("Token exchange request: the form of a stored key", function()
	helpers.it("sends one sorted, encoded form to the token address", function()
		local request, reason = Exchange.request(parsed({ zed = "a b", secret = "x{key}y", mid = "" }), "k%1&=é", 1)
		helpers.assert_nil(reason)
		helpers.assert_eq(request, {
			url = TOKEN_URL,
			headers = { ["Content-Type"] = "application/x-www-form-urlencoded", Accept = "application/json" },
			body = "mid=&secret=xk%251%26%3D%C3%A9y&zed=a%20b",
		})
	end)

	helpers.it("fills the key and its JSON fields in the same body", function()
		local key = ' \n{"a":"1","b_2":"two"}'
		helpers.assert_eq(body_of(parsed({ all = "{key}", some = "{key.a}-{key.b_2}" }), key),
			"all=%20%0A%7B%22a%22%3A%221%22%2C%22b_2%22%3A%22two%22%7D&some=1-two")
	end)

	helpers.it("names the first missing field, in form order then in reading order", function()
		local auth = parsed({ b = "{key.late}", a = "{key.first}{key.second}" })
		local request, reason = Exchange.request(auth, "{}", 1)
		helpers.assert_nil(request)
		helpers.assert_eq(reason, "the key holds no first field")
		request, reason = Exchange.request(auth, '{"first":"1","second":"2"}', 1)
		helpers.assert_nil(request)
		helpers.assert_eq(reason, "the key holds no late field")
	end)

	helpers.it("a field that is empty, no string, or outside a JSON object is missing", function()
		local auth = parsed({ id = "{key.id}" })
		for _, key in ipairs({ '{"id":""}', '{"id":5}', '{"id":true}', '{"id":{}}', '{"id":', '["id"]', '"id"', "id", "x{\"id\":\"1\"}" }) do
			local request, reason = Exchange.request(auth, key, 1)
			helpers.assert_nil(request, key)
			helpers.assert_eq(reason, "the key holds no id field", key)
		end
	end)

	helpers.it("a key that is no string or empty is refused before the body is read", function()
		for _, key in ipairs({ "", 5, true, {} }) do
			local request, reason = Exchange.request(parsed({ secret = "{key}" }), key, 1)
			helpers.assert_nil(request, tostring(key))
			helpers.assert_eq(reason, "the key is empty", tostring(key))
		end
		helpers.assert_eq({ Exchange.request(parsed({ secret = "{key}" }), nil, 1) }, { nil, "the key is empty" })
		helpers.assert_eq(body_of(parsed({ secret = "{key}" }), " "), "secret=%20", "a space is a key")
	end)

	helpers.it("the first step settles a key needing no signature, and later steps repeat it", function()
		local job = Exchange.begin(parsed({ secret = "{key}" }), "k", 0)
		local settled, request = job.step()
		helpers.assert_eq(settled, true)
		helpers.assert_eq(request.body, "secret=k", "the epoch itself is a valid time")
		helpers.assert_eq({ job.step() }, { true, request })
	end)

	helpers.it("raises on an unparsed block or a time that is no whole number of seconds", function()
		local auth = parsed({ secret = "{key}" })
		for _, bad in ipairs({ "auth", 5, false }) do
			assert_contract_error(function() local _ = Exchange.begin(bad, "k", 1); return _ end,
				"api_token_exchange.begin requires a parsed auth block", tostring(bad))
		end
		for _, now in ipairs({ -1, 0.5, "1", false }) do
			assert_contract_error(function() local _ = Exchange.begin(auth, "k", now); return _ end,
				"api_token_exchange.begin requires the wall-clock time in whole seconds", tostring(now))
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ The signed assertion =========
-- =========================================
-- =========================================

helpers.describe("Token exchange request: the signed assertion", function()
	helpers.it("signs the escaped header and claims, addressed to the token address", function()
		local request = assert(Exchange.request(signing_auth(), signing_key({ private_key_id = 'k"1\\' }), 0))
		local input = HEADER_WITH_KEY_ID .. "." .. CLAIMS_AT_ZERO
		local head = "assertion=" .. input .. "."
		local tail = "&grant_type=a%20b"
		helpers.assert_eq(request.body:sub(1, #head), head)
		helpers.assert_eq(request.body:sub(-#tail), tail)
		helpers.assert_eq(request.url, TOKEN_URL)
		helpers.assert_eq(request.headers["Content-Type"], "application/x-www-form-urlencoded")
		helpers.assert_eq(request.headers.Accept, "application/json")
		local signature = request.body:sub(#head + 1, -#tail - 1)
		-- 256 bytes in unpadded base64url
		helpers.assert_eq(#signature, 342)
		helpers.assert_nil(signature:find("[^%w_-]"), signature)
		local raw = Base64.decode(signature:gsub("-", "+"):gsub("_", "/") .. "==")
		helpers.assert_true(raw == Rsa.sign_sha256(assert(Rsa.read_private_key(test_pem())), input), "the real signature of the input")
	end)

	helpers.it("every byte of a signature is written in unpadded base64url", function()
		with_signer(function() return "\251\255\191\254" end, function()
			local request = assert(Exchange.request(signing_auth(), signing_key(), 0))
			-- Standard Base64 would write +/+//g==
			helpers.assert_eq(request.body, "assertion=" .. HEADER .. "." .. CLAIMS_AT_ZERO .. ".-_-__g&grant_type=a%20b")
		end)
	end)

	helpers.it("a key id that is empty or no string is left out of the header", function()
		with_signer(function() return "s" end, function()
			for _, key_id in ipairs({ "", 7, false }) do
				local request = assert(Exchange.request(signing_auth(), signing_key({ private_key_id = key_id }), 0))
				helpers.assert_eq(request.body:match("^assertion=([^.]+)"), HEADER, tostring(key_id))
			end
			local auth = signing_auth()
			auth.assertion.key_id_field = nil
			local request = assert(Exchange.request(auth, signing_key({ private_key_id = "kid" }), 0))
			helpers.assert_eq(request.body:match("^assertion=([^.]+)"), HEADER, "a block that names no key id")
		end)
	end)

	helpers.it("a key of another type fills the plain body, unsigned", function()
		local auth = signing_auth()
		with_signer(function() error("this key takes no signature") end, function()
			helpers.assert_eq(body_of(auth, '{"type":"authorized_user","client_id":"cid"}'), "id=cid")
			helpers.assert_eq(body_of(auth, '{"client_id":"untyped"}'), "id=untyped")
			local request, reason = Exchange.request(auth, "plain", 1)
			helpers.assert_nil(request)
			helpers.assert_eq(reason, "the key holds no client_id field")
		end)
	end)

	helpers.it("a job keeps its refusal once it has settled", function()
		for reason, set in pairs({
			["the key holds no private_key field"] = { private_key = "" },
			["the key holds no client_email field"] = { client_email = "" },
			["the private key is no PEM block"] = { private_key = "MIIE" },
		}) do
			local job = Exchange.begin(signing_auth(), signing_key(set), 0)
			helpers.assert_eq({ job.step() }, { true, nil, reason })
			helpers.assert_eq({ job.step() }, { true, nil, reason }, "asked again: " .. reason)
		end
	end)

	helpers.it("the signer's own refusal is the reason", function()
		with_signer(function() return nil, "the values disagree" end, function()
			helpers.assert_eq({ Exchange.request(signing_auth(), signing_key(), 0) }, { nil, "the values disagree" })
		end)
	end)
end)

helpers.describe("Token exchange request: signer pauses and faults", function()
	helpers.it("each pause of the signer ends one step", function()
		local paused = 0
		with_signer(function(_, _, pause)
			for _ = 1, 2 do paused = paused + 1; pause() end
			return "s"
		end, function()
			local job = Exchange.begin(signing_auth(), signing_key(), 0)
			helpers.assert_eq(paused, 0, "begin() signs nothing")
			helpers.assert_eq({ job.step() }, { false })
			helpers.assert_eq(paused, 1)
			helpers.assert_eq({ job.step() }, { false })
			helpers.assert_eq(paused, 2)
			local settled, request, reason = job.step()
			helpers.assert_eq(settled, true)
			helpers.assert_nil(reason)
			helpers.assert_contains(request.body, ".cw&grant_type")
			helpers.assert_true(select(2, job.step()) == request, "the same request again")
		end)
	end)

	helpers.it("a fault inside the signer is raised with its cause, never returned as a refusal", function()
		with_signer(function() error("limb overflow", 0) end, function()
			local job = Exchange.begin(signing_auth(), signing_key(), 0)
			helpers.assert_eq(helpers.assert_throws(job.step), "api_token_exchange signer failed: limb overflow")
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ The driven job ===============
-- =========================================
-- =========================================

--- A job that settles on its nth step.
--- @param count integer
--- @param request any
--- @param reason any
--- @return table job { step, steps }
local function counted_job(count, request, reason)
	local job = { steps = 0 }
	function job.step()
		job.steps = job.steps + 1
		if job.steps < count then return false end
		return true, request, reason
	end
	return job
end

helpers.describe("Token exchange drive: one step per tick", function()
	helpers.it("runs the first step at once and one more per tick, then answers once", function()
		local job, ticks, outcomes = counted_job(3, "request", "reason"), {}, {}
		Exchange.drive(job, function(fn) ticks[#ticks + 1] = fn; return true end,
			function(...) outcomes[#outcomes + 1] = { ... } end)
		helpers.assert_eq({ job.steps, #ticks, #outcomes }, { 1, 1, 0 })
		ticks[1]()
		helpers.assert_eq({ job.steps, #ticks, #outcomes }, { 2, 2, 0 })
		ticks[2]()
		helpers.assert_eq({ job.steps, #ticks }, { 3, 2 })
		helpers.assert_eq(outcomes, { { "request", "reason" } })
		ticks[2]()
		helpers.assert_eq({ job.steps, #ticks, #outcomes }, { 3, 2, 1 }, "a tick fired twice does nothing more")
	end)

	helpers.it("a job settled at once never reaches the scheduler", function()
		local scheduled, outcomes = 0, {}
		Exchange.drive(counted_job(1, nil, "refused"), function() scheduled = scheduled + 1; return true end,
			function(...) outcomes[#outcomes + 1] = { n = select("#", ...), ... } end)
		helpers.assert_eq(scheduled, 0)
		helpers.assert_eq(outcomes, { { n = 2, nil, "refused" } })
	end)

	helpers.it("only true arms a tick: any other answer or a throw refuses the exchange for good", function()
		for _, answer in ipairs({ false, 1, "armed", "throw", "nothing" }) do
			local job, retained, outcomes = counted_job(2, "request"), nil, {}
			Exchange.drive(job, function(fn)
				retained = fn
				if answer == "throw" then error("no timer") end
				if answer == "nothing" then return end
				return answer
			end, function(...) outcomes[#outcomes + 1] = { ... } end)
			local expected = { { nil, "the assertion signature could not be resumed" } }
			helpers.assert_eq(outcomes, expected, tostring(answer))
			retained()
			helpers.assert_eq(outcomes, expected, "late tick after " .. tostring(answer))
			helpers.assert_eq(job.steps, 1, "late tick after " .. tostring(answer))
		end
	end)

	helpers.it("a step that throws settles the exchange with its cause", function()
		local outcomes = {}
		Exchange.drive({ step = function() error("limb overflow", 0) end }, function() return true end,
			function(...) outcomes[#outcomes + 1] = { ... } end)
		helpers.assert_eq(outcomes, { { nil, "the assertion signer failed: limb overflow" } })
	end)

	helpers.it("a scheduler that runs the tick then refuses cannot answer twice", function()
		local outcomes = {}
		Exchange.drive(counted_job(2, "request"), function(fn) fn(); return false end,
			function(...) outcomes[#outcomes + 1] = { ... } end)
		helpers.assert_eq(outcomes, { { "request" } })
	end)

	helpers.it("raises on a missing job, scheduler or callback before any step", function()
		local job = counted_job(1)
		local function noop() return true end
		for label, args in pairs({
			job = { "job", noop, noop }, step = { { step = 5 }, noop, noop },
			scheduler = { job, "schedule", noop }, callback = { job, noop, "callback" },
		}) do
			assert_contract_error(function() Exchange.drive(args[1], args[2], args[3]) end,
				"api_token_exchange.drive requires a job, a scheduler and a callback", label)
		end
		helpers.assert_eq(job.steps, 0)
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ The answer ===================
-- =========================================
-- =========================================

helpers.describe("Token exchange read: the answer", function()
	local auth = parsed({ secret = "{key}" })

	--- The reason of a refused answer.
	local function refusal(status, decoded)
		local token, reason = Exchange.read(auth, status, decoded, 1000)
		helpers.assert_nil(token)
		return reason
	end

	helpers.it("raises without a parsed block and the time", function()
		local message = "api_token_exchange.read requires a parsed auth block and the time"
		assert_contract_error(function() local _ = Exchange.read("auth", 200, {}, 1); return _ end, message, "block")
		assert_contract_error(function() local _ = Exchange.read(auth, 200, {}, "1"); return _ end, message, "time")
	end)

	helpers.it("only the number 200 is a success", function()
		local good = { access_token = "t", expires_in = 60 }
		for _, status in ipairs({ 199, 201, 204, 0, "200" }) do
			helpers.assert_eq(refusal(status, good), "the token exchange answered HTTP " .. status)
		end
		helpers.assert_eq(refusal(nil, good), "the token exchange answered HTTP nil")
		helpers.assert_eq(Exchange.read(auth, 200, good, 1000), { token = "t", expires_at = 1060 })
	end)

	helpers.it("takes the first usable message, the most precise field first", function()
		local answer = { error_description = "described", errorMessage = "iam", error = { message = "nested" }, message = "plain" }
		local prefix = "the token exchange answered HTTP 400: "
		helpers.assert_eq(refusal(400, answer), prefix .. "described")
		answer.error_description = nil
		helpers.assert_eq(refusal(400, answer), prefix .. "iam")
		answer.errorMessage = { "no string" }
		helpers.assert_eq(refusal(400, answer), prefix .. "nested")
		answer.error = "code"
		helpers.assert_eq(refusal(400, answer), prefix .. "plain")
		answer.message = " \n\t"
		helpers.assert_eq(refusal(400, answer), prefix .. "code", "a blank message is none")
		answer.error = 7
		helpers.assert_eq(refusal(400, answer), "the token exchange answered HTTP 400")
		for _, decoded in ipairs({ "a page", 5, true }) do
			helpers.assert_eq(refusal(400, decoded), "the token exchange answered HTTP 400", "no object: " .. tostring(decoded))
		end
		helpers.assert_eq(refusal(400, nil), "the token exchange answered HTTP 400")
	end)

	helpers.it("flattens a message to one trimmed line of at most 200 bytes", function()
		local prefix = "the token exchange answered HTTP 500: "
		helpers.assert_eq(refusal(500, { message = "\r\n one\0two \t  three\127 " }), prefix .. "one two three")
		helpers.assert_eq(refusal(500, { message = ("a"):rep(200) }), prefix .. ("a"):rep(200))
		helpers.assert_eq(refusal(500, { message = ("a"):rep(201) }), prefix .. ("a"):rep(200))
	end)

	helpers.it("a success must hold an object with a clean token in the block's field", function()
		for _, decoded in ipairs({ "text", 5, true }) do
			helpers.assert_eq(refusal(200, decoded), "the token exchange answered no JSON object")
		end
		helpers.assert_eq(refusal(200, nil), "the token exchange answered no JSON object")
		for _, token in ipairs({ "", 5, true, "a b", "a\n", "\0a", "a\127" }) do
			helpers.assert_eq(refusal(200, { access_token = token }), "the token exchange answered no access_token", tostring(token))
		end
		local other = parsed({ secret = "{key}" })
		other.token_field, other.expires_field = "jwt", "ttl"
		helpers.assert_eq({ Exchange.read(other, 200, { access_token = "t" }, 1) }, { nil, "the token exchange answered no jwt" })
		helpers.assert_eq(Exchange.read(other, 200, { access_token = "t", expires_in = 70, jwt = "j", ttl = 90 }, 1),
			{ token = "j", expires_at = 91 })
	end)

	helpers.it("brings a lifetime inside its bounds, or takes the block's default", function()
		for _, case in ipairs({
			{ 59, 60 }, { 60, 60 }, { 61, 61 }, { 0, 60 }, { -5, 60 }, { 86399, 86399 }, { 86400, 86400 }, { 86401, 86400 },
			{ 90.5, 1800 }, { "90", 1800 }, { true, 1800 }, { 0 / 0, 1800 },
		}) do
			local token, reason = Exchange.read(auth, 200, { access_token = "t", expires_in = case[1] }, 1000.25)
			helpers.assert_nil(reason)
			helpers.assert_eq(token, { token = "t", expires_at = 1000.25 + case[2] }, tostring(case[1]))
		end
		helpers.assert_eq(Exchange.read(auth, 200, { access_token = "t" }, 0).expires_at, 1800)
	end)
end)

helpers.describe("Token exchange state: the refresh decision", function()
	helpers.it("a token is usable until its end and refreshed from its margin on", function()
		local auth = parsed({ secret = "{key}" })
		for _, case in ipairs({
			{ 699, true, false }, { 700, true, true }, { 701, true, true },
			{ 999, true, true }, { 1000, false, true }, { 1001, false, true },
		}) do
			helpers.assert_eq({ Exchange.state(auth, { expires_at = 1000 }, case[1]) }, { case[2], case[3] }, tostring(case[1]))
		end
	end)

	helpers.it("no readable token means unusable and due", function()
		local auth = parsed({ secret = "{key}" })
		helpers.assert_eq({ Exchange.state(auth, nil, 0) }, { false, true })
		for _, cached in ipairs({ "token", {}, { expires_at = "9999" }, { token = "t" } }) do
			helpers.assert_eq({ Exchange.state(auth, cached, 0) }, { false, true }, type(cached))
		end
	end)
end)
