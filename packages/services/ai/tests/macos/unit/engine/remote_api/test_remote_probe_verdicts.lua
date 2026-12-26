--- tests/unit/ai/engine/remote_api/test_remote_probe_verdicts.lua

--- ==============================================================================
--- MODULE: Remote Probe Verdicts And Error Details (macOS)
--- DESCRIPTION:
--- Pins which HTTP answer proves that a provider is there: a models catalogue
--- of the provider's own shape, never a bare HTTP 200, and for Backboard the
--- assistant its key creates. Also pins the provider message and the failure
--- details shown to the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

--- Checks one provider's availability, answers its probe, and returns the verdict.
local function verdict(world, provider, response)
	world.select({ id = "a", provider = provider, token = "k-" .. #world.requests, model = "m" })
	local outcome
	world.remote.check_availability(nil, function() outcome = "available" end,
		function(silent, status) outcome = { silent, status } end)
	world.last().done(response)
	return outcome
end

local function answered(body) return { ok = true, status = 200, body = body } end




-- =========================================
-- =========================================
-- ======= 1/ Models Catalogue =============
-- =========================================
-- =========================================

helpers.describe("remote probe: a models catalogue proves the provider", function()
	helpers.it("accepts the array each format lists its models under, even empty", function()
		World.with(nil, function(world)
			helpers.assert_eq(verdict(world, "openai", answered('{"data":[]}')), "available")
			helpers.assert_eq(verdict(world, "anthropic", answered('{"data":[{"id":"x"}]}')), "available")
			helpers.assert_eq(verdict(world, "gemini", answered('{"models":[]}')), "available")
			helpers.assert_eq(world.logged("warn", ""), 0)
		end)
	end)

	for _, case in ipairs({
		{ "openai", '{"models":[]}', "models catalogue is missing" },
		{ "gemini", '{"data":[]}', "models catalogue is missing" },
		{ "openai", '{"data":{}}', "models catalogue is missing" },
		{ "openai", '{}', "models catalogue is missing" },
		{ "openai", "<html>", "response body is not valid JSON" },
		{ "openai", '"text"', "response body is not valid JSON" },
		{ "openai", "", "response body is empty" },
		{ "openai", 12, "response body is empty" },
	}) do
		helpers.it("refuses an HTTP 200 of " .. case[1] .. " holding " .. tostring(case[2]), function()
			World.with(nil, function(world)
				helpers.assert_eq(verdict(world, case[1], answered(case[2])), { false, 200 })
				helpers.assert_eq(world.logged("warn", "Remote availability check received an invalid models response (provider="
					.. case[1] .. ", status=200, reason=" .. case[3] .. ")"), 1)
			end)
		end)
	end

	helpers.it("a failed listing logs why, without its body", function()
		World.with(nil, function(world)
			world.select({ id = "a", provider = "openai", token = "k", model = "m" })
			world.remote.list_active_models(function() end)
			world.reply(world.last(), 500, '{"secret":1}')
			helpers.assert_eq(world.logged("info", "status=500, reason=HTTP request failed)"), 1)
		end)
	end)

	helpers.it("refuses a failed answer whatever its body", function()
		World.with(nil, function(world)
			helpers.assert_eq(verdict(world, "openai", { ok = false, status = 500, body = '{"data":[]}' }), { false, 500 })
			helpers.assert_eq(verdict(world, "openai", { status = 200, body = '{"data":[]}' }), { false, 200 })
			helpers.assert_eq(world.logged("warn", "invalid models response"), 0, "a failure is not a misshapen answer")
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Backboard Assistant ==========
-- =========================================
-- =========================================

helpers.describe("remote probe: Backboard is there once it created the assistant", function()
	helpers.it("accepts the created assistant, then the one already known", function()
		World.with(nil, function(world)
			world.select({ id = "a", provider = "backboard", token = "bb", model = "openai/m" })
			local available = 0
			local function check() return world.remote.check_availability(nil, function() available = available + 1 end, error) end
			helpers.assert_eq(check(), true)
			helpers.assert_eq(world.last().client, "check")
			helpers.assert_eq(world.last().method, "POST")
			world.reply(world.last(), 200, { assistant_id = "asst" })
			helpers.assert_eq(available, 1)
			helpers.assert_eq(check(), true)
			helpers.assert_eq(available, 2)
			helpers.assert_eq(#world.requests, 1, "a known assistant needs no request")
		end)
	end)

	helpers.it("refuses an answer without assistant, a failure, and silence", function()
		World.with(nil, function(world)
			helpers.assert_eq(verdict(world, "backboard", answered('{"name":"x"}')), { false, 200 })
			helpers.assert_eq(world.logged("warn", "assistant id is missing"), 1)
			helpers.assert_eq(verdict(world, "backboard", { ok = false, status = 403, body = "{}" }), { false, 403 })
			helpers.assert_eq(world.logged("warn", "provider 'backboard' answered HTTP 403"), 1)
			helpers.assert_eq(verdict(world, "backboard", "no table"), { true, 0 })
			helpers.assert_eq(world.logged("warn", "provider 'backboard' answered HTTP 0"), 1)
		end)
	end)

	helpers.it("a models listing of Backboard is refused before any request", function()
		World.with(nil, function(world)
			world.select({ id = "a", provider = "backboard", token = "bb", model = "openai/m" })
			local got
			world.remote.list_active_models(function(ok, reason) got = { ok, reason } end)
			helpers.assert_eq(got, { false, "listing_unsupported" })
			helpers.assert_eq(#world.requests, 0)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Messages And Details =========
-- =========================================
-- =========================================

helpers.describe("remote probe: messages and failure details", function()
	for _, case in ipairs({
		{ "the error message", '{"error":{"message":"bad key"},"message":"other"}', "bad key" },
		{ "the top-level message without an error object", '{"error":"text","message":"quota"}', "quota" },
		{ "the top-level message beside an empty error", '{"error":{"message":""},"message":"quota"}', "quota" },
		{ "the top-level message beside an error of another type", '{"error":{"message":5},"message":"quota"}', "quota" },
		{ "nothing from an empty message", '{"message":""}', nil },
		{ "nothing from a message of another type", '{"message":5}', nil },
		{ "nothing from another shape", '{"content":"hello"}', nil },
		{ "nothing from text", "<html>", nil },
		{ "nothing from a scalar", '"message"', nil },
		{ "nothing from an empty body", "", nil },
		{ "nothing from no body", nil, nil },
	}) do
		helpers.it("reads " .. case[1], function()
			World.with(nil, function(world)
				helpers.assert_eq(world.remote.__extract_server_message_for_test(case[2]), case[3])
			end)
		end)
	end

	helpers.it("cuts a message at 200 bytes, from either place", function()
		World.with(nil, function(world)
			local read = world.remote.__extract_server_message_for_test
			local long = ("x"):rep(201)
			helpers.assert_eq(read('{"error":{"message":"' .. long .. '"}}'), ("x"):rep(200))
			helpers.assert_eq(read('{"message":"' .. long .. '"}'), ("x"):rep(200))
			helpers.assert_eq(read('{"message":"' .. ("x"):rep(200) .. '"}'), ("x"):rep(200))
		end)
	end)

	helpers.it("details a failed Backboard request by status and message", function()
		World.with(nil, function(world)
			local function failed(model, response)
				world.select({ id = "a", provider = "backboard", token = "bb", model = model })
				local got
				world.remote.request_raw(nil, "sys", "text", "", 0, 8, function() got = "ok" end, function(detail) got = detail end)
				if response then world.last().done(response) end
				return got
			end
			helpers.assert_eq(failed("openai/m", { ok = false, status = 401, body = '{"message":"bad key"}' }),
				{ reason = "assistant_http_401", status = 401, message = "bad key" })
			helpers.assert_eq(failed("openai/m", { ok = false, body = 12 }),
				{ reason = "assistant_http_unknown", status = 0, message = "" })
			helpers.assert_eq(failed("openai/m", "no table"),
				{ reason = "assistant_http_unknown", status = 0, message = "" })
			helpers.assert_eq(failed("no-provider"), { reason = "invalid_model", status = 0, message = "" })
		end)
	end)

	helpers.it("names the sorted keys of an unexpected answer, never its values", function()
		World.with(nil, function(world)
			local keys = world.remote.__top_level_keys_for_test
			helpers.assert_eq(keys({ zeta = "secret", alpha = 1, [3] = "x" }), "3, alpha, zeta")
			helpers.assert_eq(keys({}), "")
			helpers.assert_eq(keys(nil), "nil")
			helpers.assert_eq(keys("secret"), "string")
		end)
	end)
end)
