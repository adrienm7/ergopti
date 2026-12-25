--- tests/unit/ai/engine/remote/test_access_tokens_owner_mutation.lua

--- ==============================================================================
--- MODULE: Access Token Owner, Slot by Slot (Linux)
--- DESCRIPTION:
--- Pins _shared/ai/engine/api/access_tokens.lua through its own ports: what a
--- slot holds after each outcome, which waiters are told what, the exact log
--- records, the staged answer of a client that answers while it is called, and
--- the retry pause to the second.
---
--- FEATURES & RATIONALE:
--- 1. The owner runs with scripted ports rather than behind api_remote, which
---    hides the slot, the notify port and the arguments of each log record.
--- 2. The token exchange itself is the real module.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Exchange = require("ai.engine.api.token_exchange")
local AccessTokens = require("ai.engine.api.access_tokens")

local AUTH = assert(Exchange.parse({
	kind = "token_exchange", token_url = "https://token.example/v1", body = { secret = "{key}" },
	token_field = "access_token", expires_field = "expires_in",
	default_expires_seconds = 3600, refresh_margin_seconds = 300,
}))
local FETCHING = "the access token is being fetched: try again in a moment"
local UNSENT = "the token exchange could not be sent"
local UNKNOWN = "the token exchange transport state is unknown"

--- An owner over scripted ports, and everything those ports were given.
--- @param set table|nil Ports to replace.
--- @return table owner, table seen { now, posts, logs, notified, decoded, ticks }
local function scripted(set)
	local seen = { now = 1000, posts = {}, logs = {}, notified = {}, decoded = {}, ticks = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "error" }) do
		logger[level] = function(...) seen.logs[#seen.logs + 1] = { level, ... } end
	end
	local ports = {
		now = function() return seen.now end,
		decode = function(text)
			seen.decoded[#seen.decoded + 1] = text
			return Json.decode(text)
		end,
		post = function(url, headers, body, answer)
			seen.posts[#seen.posts + 1] = { url = url, headers = headers, body = body, answer = answer }
			return true
		end,
		schedule = function(fn) seen.ticks[#seen.ticks + 1] = fn; return true end,
		logger = logger, tag = "fixture.tag",
		notify = function(waiter, ok, reason)
			seen.notified[#seen.notified + 1] = { waiter = waiter, ok = ok, reason = reason }
			waiter(ok, reason)
		end,
	}
	for name, value in pairs(set or {}) do ports[name] = value end
	return AccessTokens.new(ports), seen
end

--- A successful HTTP result.
--- @param token string
--- @param lifetime integer|nil
--- @return table
local function success(token, lifetime)
	return { status = 200, body = Json.encode({ access_token = token, expires_in = lifetime or 3600 }) }
end

--- A waiter that records each outcome it is told.
--- @return function waiter, table outcomes
local function recorder()
	local outcomes = {}
	return function(ok, reason) outcomes[#outcomes + 1] = { ok, reason } end, outcomes
end




-- =========================================
-- =========================================
-- ======= 1/ Ports and slots ==============
-- =========================================
-- =========================================

helpers.describe("Access token owner: ports and slots", function()
	helpers.it("names the port it lacks", function()
		local function noop() end
		local function ports(set)
			local all = { now = noop, decode = noop, post = noop, schedule = noop, notify = noop, logger = {}, tag = "t" }
			for name, value in pairs(set) do all[name] = value end
			return all
		end
		--- What an owner built from these ports raises, without its source position.
		local function refusal(given)
			return helpers.assert_throws(function() AccessTokens.new(given) end):match("[^:]*$"):match("^ ?(.*)$")
		end
		helpers.assert_eq(refusal("ports"), "access tokens need their ports")
		for _, name in ipairs({ "now", "decode", "post", "schedule", "notify" }) do
			helpers.assert_eq(refusal(ports({ [name] = "no function" })), "access tokens need the port " .. name)
		end
		for _, set in ipairs({ { logger = false }, { tag = false } }) do
			helpers.assert_eq(refusal(ports(set)), "access tokens need their logger")
		end
		helpers.assert_type(AccessTokens.new(ports({})).slot, "function")
	end)

	helpers.it("keeps one slot per provider and key until the reset", function()
		local owner = scripted()
		local slot = owner.slot("p", "k")
		helpers.assert_eq(slot, { waiters = {} })
		helpers.assert_true(owner.slot("p", "k") == slot, "the same slot again")
		helpers.assert_true(owner.slot("p", "other") ~= slot, "another key")
		helpers.assert_true(owner.slot("other", "k") ~= slot, "another provider")
		helpers.assert_true(owner.slot("ab", "c") ~= owner.slot("a", "bc"), "the pair is not run together")
		for _, text in ipairs({ "|", "/", ":", " ", "XX" }) do
			helpers.assert_true(owner.slot("a" .. text, "b") ~= owner.slot("a", text .. "b"), "no printable text imitates the bound: " .. text)
		end
		helpers.assert_true(owner.slot(nil, nil) == owner.slot(nil, nil), "an absent pair still names a slot")
		helpers.assert_true(scripted().slot("p", "k") ~= slot, "another owner")
		slot.token = "kept"
		owner.reset()
		helpers.assert_eq(owner.slot("p", "k"), { waiters = {} }, "forgotten")
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ The settled exchange =========
-- =========================================
-- =========================================

helpers.describe("Access token owner: an exchange that settles", function()
	helpers.it("posts the form once and tells every waiter the token arrived, in order", function()
		local owner, seen = scripted()
		local order = {}
		local function first() order[#order + 1] = "first" end
		local function second() order[#order + 1] = "second" end
		owner.refresh("p", AUTH, "k&", first)
		owner.refresh("p", AUTH, "k&", second)
		owner.refresh("p", AUTH, "k&", "no function")
		helpers.assert_eq(#seen.posts, 1, "one exchange at a time")
		helpers.assert_eq(seen.posts[1].url, "https://token.example/v1")
		helpers.assert_eq(seen.posts[1].headers,
			{ ["Content-Type"] = "application/x-www-form-urlencoded", Accept = "application/json" })
		helpers.assert_eq(seen.posts[1].body, "secret=k%26")
		local slot = owner.slot("p", "k&")
		helpers.assert_eq(slot.pending, true)
		helpers.assert_eq(#slot.waiters, 2)
		helpers.assert_eq(#seen.notified, 0)

		seen.posts[1].answer(success("tok", 3600))
		helpers.assert_eq(order, { "first", "second" })
		helpers.assert_eq(#seen.notified, 2)
		helpers.assert_true(seen.notified[1].waiter == first and seen.notified[2].waiter == second, "through the notify port")
		for _, told in ipairs(seen.notified) do helpers.assert_eq({ told.ok, told.reason }, { true }) end
		helpers.assert_eq(slot, { waiters = {}, pending = false, token = "tok", expires_at = 4600 })
		helpers.assert_eq(seen.logs, {
			{ "start", "fixture.tag", "Exchanging the key of provider '%s' for an access token…", "p" },
			{ "success", "fixture.tag", "Access token of provider '%s' received (valid %d s).", "p", 3600 },
		})
	end)

	helpers.it("a second answer to the same exchange changes nothing", function()
		local owner, seen = scripted()
		local waiter, outcomes = recorder()
		owner.refresh("p", AUTH, "k", waiter)
		seen.posts[1].answer(success("tok"))
		seen.posts[1].answer(success("late"))
		seen.posts[1].answer({ status = 500 })
		helpers.assert_eq(outcomes, { { true } })
		helpers.assert_eq(owner.slot("p", "k").token, "tok")
		helpers.assert_eq(#seen.logs, 2)
	end)

	helpers.it("a waiter may start the next exchange from its callback", function()
		local owner, seen = scripted()
		local waiter, outcomes = recorder()
		owner.refresh("p", AUTH, "k", function() owner.refresh("p", AUTH, "k", waiter) end)
		seen.posts[1].answer(success("one"))
		helpers.assert_eq(#seen.posts, 2, "the slot was free before its waiters ran")
		helpers.assert_eq(outcomes, {}, "the new waiter waits for the new exchange")
		seen.posts[2].answer(success("two"))
		helpers.assert_eq(outcomes, { { true } })
	end)

	helpers.it("logs the remaining lifetime as whole seconds, read when it is logged", function()
		local reads = 0
		local owner, seen = scripted({ now = function() reads = reads + 1; return reads == 1 and 1000 or 1000.5 end })
		owner.refresh("p", AUTH, "k")
		seen.posts[1].answer(success("tok", 100))
		helpers.assert_eq(seen.logs[2][5], 99)
	end)

	helpers.it("a refusal keeps its status and reason and starts the pause", function()
		for _, status in ipairs({ 400, "403" }) do
			local owner, seen = scripted()
			local waiter, outcomes = recorder()
			owner.refresh("p", AUTH, "k", waiter)
			seen.now = 1005
			seen.posts[1].answer({ status = status, body = "", error_body = '{"errorMessage":"unknown key"}' })
			local reason = "the token exchange answered HTTP " .. status .. ": unknown key"
			helpers.assert_eq(outcomes, { { false, reason } })
			helpers.assert_eq(owner.slot("p", "k"), {
				waiters = {}, pending = false, failure = reason, retry_at = 1065,
				failure_status = { status = tonumber(status), reason = reason },
			})
			helpers.assert_eq(seen.logs[2], { "error", "fixture.tag", "Access token of provider '%s' refused: %s.", "p", reason })
			helpers.assert_eq(#seen.logs, 2)
		end
	end)
end)

helpers.describe("Access token owner: a settled failure or recovery", function()
	helpers.it("a 200 without a token, or no status at all, is a failure without an HTTP status", function()
		for _, case in ipairs({
			{ { status = 200, body = "{}" }, "the token exchange answered no access_token" },
			{ { body = "{}" }, "the token exchange answered HTTP nil" },
			{ "no result", "the token exchange answered HTTP nil" },
		}) do
			local owner, seen = scripted()
			owner.refresh("p", AUTH, "k")
			-- A status left by an earlier refusal must not survive this one
			owner.slot("p", "k").failure_status = { status = 401, reason = "earlier" }
			seen.posts[1].answer(case[1])
			helpers.assert_eq(owner.slot("p", "k"), { waiters = {}, pending = false, failure = case[2], retry_at = 1060 })
		end
	end)

	helpers.it("a received token clears the previous failure whole", function()
		local owner, seen = scripted()
		owner.refresh("p", AUTH, "k")
		seen.posts[1].answer({ status = 401 })
		helpers.assert_eq(owner.slot("p", "k").failure_status.status, 401)
		owner.refresh("p", AUTH, "k")
		seen.posts[2].answer(success("tok", 60))
		helpers.assert_eq(owner.slot("p", "k"), { waiters = {}, pending = false, token = "tok", expires_at = 1060 })
	end)

	helpers.it("decodes the body, else the error body, else nothing", function()
		for _, case in ipairs({
			{ { status = 400, body = "{}", error_body = "[]" }, "{}" },
			{ { status = 400, body = "", error_body = "[]" }, "[]" },
			{ { status = 400, body = 5, error_body = "[]" }, "[]" },
			{ { status = 400, error_body = 5 }, "" },
			{ { status = 400 }, "" },
		}) do
			local owner, seen = scripted()
			owner.refresh("p", AUTH, "k")
			seen.posts[1].answer(case[1])
			helpers.assert_eq(seen.decoded, { case[2] })
		end
	end)

	helpers.it("what a failing decoder raises is never read as an answer", function()
		local owner, seen = scripted({ decode = function() error({ access_token = "raised" }) end })
		owner.refresh("p", AUTH, "k")
		seen.posts[1].answer(success("tok"))
		helpers.assert_nil(owner.slot("p", "k").token)
		helpers.assert_eq(owner.slot("p", "k").failure, "the token exchange answered no JSON object")
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ The request not sent =========
-- =========================================
-- =========================================

helpers.describe("Access token owner: an exchange that is not sent", function()
	helpers.it("a key that cannot fill the form posts nothing and pauses", function()
		local owner, seen = scripted()
		local waiter, outcomes = recorder()
		owner.refresh("p", AUTH, "", waiter)
		helpers.assert_eq(#seen.posts, 0)
		helpers.assert_eq(outcomes, { { false, "the key is empty" } })
		helpers.assert_eq(owner.slot("p", ""), { waiters = {}, pending = false, failure = "the key is empty", retry_at = 1060 })
		helpers.assert_eq(seen.logs,
			{ { "error", "fixture.tag", "Access token of provider '%s' cannot be asked: %s.", "p", "the key is empty" } })
	end)

	helpers.it("a refused dispatch settles at once and ignores a late answer", function()
		for _, refused in ipairs({ "false", "nil" }) do
			local answer
			local owner, seen = scripted({ post = function(_, _, _, fn)
				answer = fn
				if refused == "false" then return false end
				return nil
			end })
			local waiter, outcomes = recorder()
			owner.refresh("p", AUTH, "k", waiter)
			answer(success("late"))
			helpers.assert_eq(outcomes, { { false, UNSENT } }, refused)
			helpers.assert_eq(owner.slot("p", "k"), { waiters = {}, pending = false, failure = UNSENT, retry_at = 1060 })
			helpers.assert_eq(seen.logs[2],
				{ "error", "fixture.tag", "Access token of provider '%s' cannot be asked: the request was not sent.", "p" })
			helpers.assert_eq(#seen.logs, 2)
		end
	end)

	helpers.it("an answer given while the client is called waits for its verdict", function()
		local http = "the token exchange answered HTTP "
		for _, case in ipairs({
			{ staged = success("early"), sent = true, told = { true }, token = "early" },
			{ staged = success("early"), sent = false, told = { false, UNSENT } },
			{ staged = { status = 401 }, sent = true, told = { false, http .. "401" } },
			{ staged = { status = 401 }, sent = false, told = { false, http .. "401" } },
			{ staged = "no result", sent = false, told = { false, http .. "nil" } },
			{ staged = nil, sent = true, told = { false, http .. "nil" } },
		}) do
			local during
			local waiter, outcomes = recorder()
			local owner = scripted({ post = function(_, _, _, answer)
				answer(case.staged)
				answer(success("second"))
				during = #outcomes
				return case.sent
			end })
			owner.refresh("p", AUTH, "k", waiter)
			local label = Json.encode({ case.told[1], tostring(case.told[2]), case.sent })
			helpers.assert_eq(during, 0, label)
			helpers.assert_eq(outcomes, { case.told }, label)
			helpers.assert_eq(owner.slot("p", "k").token, case.token, label)
		end
	end)
end)

helpers.describe("Access token owner: a client that throws", function()
	helpers.it("a client that throws leaves the slot uncertain for good", function()
		for _, early in ipairs({ false, true }) do
			local answer
			local calls = 0
			local owner, seen = scripted({ post = function(_, _, _, fn)
				calls = calls + 1
				answer = fn
				if early then fn(success("early")) end
				error("unknown native state")
			end })
			local waiter, outcomes = recorder()
			-- The client is called at once, so a waiter ahead of the caller's is
			-- placed in the slot itself
			owner.slot("p", "k").waiters[1] = function() error("private payload") end
			owner.slot("p", "k").waiters[2] = waiter
			owner.refresh("p", AUTH, "k", waiter)
			helpers.assert_eq(outcomes, { { false, UNKNOWN }, { false, UNKNOWN } }, "told after a waiter that failed")
			helpers.assert_eq(seen.notified, {}, "never through the notify port")
			helpers.assert_eq(seen.logs, {
				{ "start", "fixture.tag", "Exchanging the key of provider '%s' for an access token…", "p" },
				{ "error", "fixture.tag", "Access token of provider '%s' cannot be asked: transport state is unknown.", "p" },
				{ "error", "fixture.tag", "Access token waiter failed." },
			})
			answer(success("late"))
			helpers.assert_eq(owner.slot("p", "k"), { waiters = {}, pending = true, uncertain = true, failure = UNKNOWN })
			seen.now = 100000
			helpers.assert_eq({ owner.token("p", AUTH, "k") }, { nil, UNKNOWN })
			owner.refresh("p", AUTH, "k")
			helpers.assert_eq(calls, 1, "never retried")
		end
	end)

	helpers.it("a client that throws without a cause is uncertain too, not unsent", function()
		local owner, seen = scripted({ post = function() error() end })
		local waiter, outcomes = recorder()
		owner.refresh("p", AUTH, "k", waiter)
		helpers.assert_eq(outcomes, { { false, UNKNOWN } })
		helpers.assert_eq(owner.slot("p", "k"), { waiters = {}, pending = true, uncertain = true, failure = UNKNOWN })
		helpers.assert_eq(#seen.logs, 2)
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ The token asked for ==========
-- =========================================
-- =========================================

helpers.describe("Access token owner: the token of a request", function()
	helpers.it("the first request starts the exchange and says it is running", function()
		local owner, seen = scripted()
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { nil, FETCHING })
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { nil, FETCHING })
		helpers.assert_eq(#seen.posts, 1)
		helpers.assert_eq(seen.posts[1].body, "secret=k")
		seen.posts[1].answer(success("tok"))
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { "tok" })
		helpers.assert_eq(#seen.posts, 1)
	end)

	helpers.it("a refusal pauses the next exchange for exactly a minute", function()
		helpers.assert_eq(AccessTokens.RETRY_SECONDS, 60)
		local owner, seen = scripted()
		owner.token("p", AUTH, "k")
		seen.posts[1].answer({ status = 503 })
		local refused = { nil, "the token exchange answered HTTP 503" }
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, refused)
		seen.now = 1059
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, refused)
		helpers.assert_eq(#seen.posts, 1, "still paused")
		seen.now = 1060
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, refused, "the last reason stands while it is asked again")
		helpers.assert_eq(#seen.posts, 2, "asked again on the minute")
	end)

	helpers.it("a token inside its margin is sent while the next one is fetched, even after a refusal", function()
		local owner, seen = scripted()
		owner.token("p", AUTH, "k")
		seen.posts[1].answer(success("tok", 3600))
		seen.now = 4299
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { "tok" })
		helpers.assert_eq(#seen.posts, 1, "one second before the margin")
		seen.now = 4300
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { "tok" })
		helpers.assert_eq(#seen.posts, 2, "from the margin on")
		seen.posts[2].answer({ status = 500 })
		seen.now = 4599
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { "tok" }, "the refusal does not revoke it")
		seen.now = 4600
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { nil, "the token exchange answered HTTP 500" })
	end)

	helpers.it("an expiry without a token is not a token", function()
		local owner, seen = scripted()
		owner.slot("p", "k").expires_at = 9999
		helpers.assert_eq({ owner.token("p", AUTH, "k") }, { nil, FETCHING })
		helpers.assert_eq(#seen.posts, 1)
	end)
end)

helpers.describe("Access token owner: the signature schedule", function()
	helpers.it("a signature is spread over the schedule port and dated by the wall clock", function()
		local auth = assert(Exchange.parse({
			kind = "token_exchange", token_url = "https://token.example/v1", body = { id = "{key.client_id}" },
			token_field = "access_token", expires_field = "expires_in",
			default_expires_seconds = 3600, refresh_margin_seconds = 300,
			assertion = { key_type = "service_account", body = { assertion = "{assertion}" }, issuer_field = "client_email",
				private_key_field = "private_key", scope = "https://scope.example/all", lifetime_seconds = 600 },
		}))
		local fh = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/crypto/rs256_vectors.json", "r"))
		local pem_body = Json.decode(fh:read("*a")).keys.rsa2048_pkcs8.body
		fh:close()
		local key = Json.encode({ type = "service_account", client_email = "sa@p1.example",
			private_key = "-----BEGIN PRIVATE KEY-----\n" .. pem_body .. "\n-----END PRIVATE KEY-----\n" })
		local owner, seen = scripted()
		local real_time = os.time
		os.time = function() return 1700000001 end
		local ok, err = pcall(owner.refresh, "p", auth, key)
		os.time = real_time
		if not ok then error(err, 0) end
		helpers.assert_eq(#seen.ticks, 1, "one slice, then the event loop")
		helpers.assert_eq(#seen.posts, 0)
		local ran = 0
		while seen.ticks[ran + 1] do
			ran = ran + 1
			seen.ticks[ran]()
		end
		helpers.assert_eq(#seen.posts, 1, "sent once signed, after " .. ran .. " tick(s)")
		-- {"iss":"sa@p1.example",…,"iat":1700000001,"exp":1700000601}, made by Python
		helpers.assert_eq(seen.posts[1].body:match("^assertion=[^.]+%.([^.]+)%."),
			"eyJpc3MiOiJzYUBwMS5leGFtcGxlIiwic2NvcGUiOiJodHRwczovL3Njb3BlLmV4YW1wbGUvYWxsIiwiYXVkIjoiaHR0cHM6"
			.. "Ly90b2tlbi5leGFtcGxlL3YxIiwiaWF0IjoxNzAwMDAwMDAxLCJleHAiOjE3MDAwMDA2MDF9")
	end)
end)
