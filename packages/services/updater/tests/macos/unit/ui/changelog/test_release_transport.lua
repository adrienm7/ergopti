--- tests/unit/updater/ui/changelog/test_release_transport.lua

--- ==============================================================================
--- MODULE: Versions Window Release Transport
--- DESCRIPTION:
--- One bounded request through the launcher's worker: every way it can end gives
--- the caller exactly one answer that names the cause.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_probe = require("tests.support.changelog_probe").with_probe

--- Sends one request and records every answer it gets.
local function request(env, budget_ms)
	local answers = {}
	env.changelog._http_get("https://example.invalid/list", { A = "b" }, budget_ms, function(...)
		answers[#answers + 1] = { ... }
	end)
	return answers
end

--- Asserts the single failed answer and its cause.
local function assert_failed(answers, err)
	helpers.assert_eq(#answers, 1, "one terminal answer")
	helpers.assert_eq(answers[1][1], 0)
	helpers.assert_eq(answers[1][2], "")
	helpers.assert_eq(answers[1][3], err)
end

--- Replaces the worker's get with one behaving as `get` does.
local function worker(env, get)
	package.loaded["core.network.adapters.managed_http_worker"].new = function(options)
		env.state.worker_options[#env.state.worker_options + 1] = options
		return { get = get }
	end
end

helpers.describe("changelog release transport budgets", function()
	for _, budget in ipairs({ 1500, 0, -1000 }) do
		helpers.it("refuses a budget of " .. budget .. " ms without a request", function()
			with_probe(function(env)
				assert_failed(request(env, budget), "invalid request budget")
				helpers.assert_eq(#env.state.urls_requested, 0)
				env.expect("error", "The release request budget " .. budget .. " is not a whole number of seconds.")
			end)
		end)
	end

	helpers.it("accepts a one-second budget and arms a one-second deadline", function()
		with_probe(function(env)
			local answers = request(env, 1000)
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(env.state.worker_options[1].timeout_sec, 1)
			helpers.assert_eq(env.state.deadlines[1].seconds, 1)
			env.state.deadlines[1].callback()
			assert_failed(answers, "timeout")
			env.answer(200, "late")
			helpers.assert_eq(#answers, 1, "an answer after the deadline is dropped")
		end)
	end)

	helpers.it("answers once when the deadline cannot be armed", function()
		with_probe(function(env)
			package.loaded["core.timing.engine.deferred_work"].after = function() return false end
			assert_failed(request(env, 1000), "deadline unavailable")
			helpers.assert_eq(#env.state.urls_requested, 0)
		end)
	end)
end)

helpers.describe("changelog release transport answers", function()
	helpers.it("passes an HTTP answer through once, deadline included", function()
		with_probe(function(env)
			local answers = request(env, 2000)
			env.answer(404, "missing")
			env.state.deadlines[1].callback()
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], 404)
			helpers.assert_eq(answers[1][2], "missing")
			helpers.assert_eq(answers[1][3], nil)
		end)
	end)

	helpers.it("names a failed transfer and keeps only a table receipt", function()
		with_probe(function(env)
			local answers = request(env, 1000)
			local receipt = { reason = "offline" }
			env.state.callbacks[1](0, "exit 74", {}, receipt)
			assert_failed(answers, "network error: exit 74")
			helpers.assert_true(answers[1][4] == receipt)
			local plain = request(env, 1000)
			env.state.callbacks[2](0, "exit 74", {}, "not a receipt")
			helpers.assert_eq(plain[1][4], nil)
		end)
	end)

	helpers.it("classifies a worker receipt with the managed-network contract", function()
		with_probe(function(env)
			request(env, 1000)
			local receipt = require("core.network.engine.managed_http_protocol").failure_receipt("offline")
			local classified = env.state.worker_options[1].classify(receipt)
			helpers.assert_type(classified, "table")
			helpers.assert_type(classified.cause, "string")
		end)
	end)

	helpers.it("reports a transport that cannot be built", function()
		with_probe(function(env)
			package.loaded["core.network.adapters.managed_http_worker"].new = function() error("no launcher") end
			assert_failed(request(env, 1000), "transport unavailable")
			helpers.assert_eq(env.count("error", "The release transport could not be built: "), 1)
			helpers.assert_eq(env.count("error", "no launcher"), 1)
		end)
	end)

	for _, mode in ipairs({ "refused", "raised" }) do
		helpers.it("reports a request the worker " .. mode, function()
			with_probe(function(env)
				worker(env, function()
					if mode == "raised" then error("worker broke") end
					return false
				end)
				assert_failed(request(env, 1000), "request refused")
			end)
		end)
	end
end)
