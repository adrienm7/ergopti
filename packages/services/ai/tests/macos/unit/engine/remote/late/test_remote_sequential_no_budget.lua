--- tests/unit/ai/engine/remote/late/test_remote_sequential_no_budget.lua

--- ==============================================================================
--- MODULE: Remote Sequential Strategy Without A Token Budget
--- DESCRIPTION:
--- A sequence asked for without a token budget retries a failed variant and
--- still answers its caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

helpers.describe("remote sequential strategy without a budget", function()
	helpers.it("retries the failed variant and then reports the failure once", function()
		local w = Fixture.with_engine()
		local failures, on_fail = Fixture.recorder()
		w.api.fetch_sequential("Hello", "Hello", "asked", 0.5, nil, 1, Fixture.SINGLE_PROFILE, function() end, on_fail,
			nil, nil, nil, function() return 0 end)
		w.sent[1].answer({ ok = false, status = 500 })
		helpers.assert_eq(#w.sent, 2, "the quick retry is sent")
		w.sent[2].answer({ ok = false, status = 500 })
		helpers.assert_eq(#failures, 1)
	end)
end)

return true
