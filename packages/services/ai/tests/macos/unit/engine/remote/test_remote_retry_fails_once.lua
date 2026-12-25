--- tests/unit/ai/engine/remote/test_bug_remote_late_double_failure.lua

--- ==============================================================================
--- MODULE: a revoked retry fails its caller twice
--- DESCRIPTION:
--- A provider that refuses a thinking field gets the request once more without
--- it. When the caller's authority was revoked before that second request, the
--- caller must hear one failure. The refused resend reports "cancelled" and
--- answers false, then the first response's HTTP failure is reported too.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local REFUSED = { ok = false, status = 400, body = '{"error":{"message":"Unknown parameter: reasoning_effort"}}' }

--- Runs one request whose authority ends before the retry.
--- @param send function Receives (api, on_fail, current).
--- @return table failures Recorded failure calls.
local function run(send)
	local w = Fixture.new()
	w.use(Fixture.entry({ model = "gpt-6" }))
	local allowed = true
	local failures, on_fail = Fixture.recorder()
	send(w.api, on_fail, function() return allowed end)
	allowed = false
	w.sent[1].answer(REFUSED)
	helpers.assert_eq(#w.sent, 1)
	return failures
end

helpers.describe("a retry whose caller lost its authority", function()

	helpers.it("fails an agent request once", function()
		local failures = run(function(api, on_fail, current)
			api.request_chat("openai", "gpt-6", { model = "gpt-6" }, function() end, on_fail, nil, current)
		end)
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(failures[1][1], "cancelled")
	end)

	helpers.it("fails a raw text request once", function()
		local failures = run(function(api, on_fail, current)
			api.request_raw(nil, "Be brief.", "Hello", "", 0, 10, function() end, on_fail, { current = current })
		end)
		helpers.assert_eq(#failures, 1)
		helpers.assert_eq(failures[1][1], "cancelled")
	end)
end)
