--- tests/unit/keyboard/engine/guardian_recovery/test_recovery_exhausted_series.lua

--- ==============================================================================
--- MODULE: Exhausted Recovery Series
--- DESCRIPTION:
--- Once its three attempts are spent, a recovery series stays over: a later
--- loss of the same lease arms nothing and says nothing more, until a settled
--- phase ends the series.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs





-- =================================
-- =================================
-- ======= 1/ A Spent Series =======
-- =================================
-- =================================

helpers.describe("an exhausted recovery series", function()
	helpers.it("reports its end once when the lease is lost again", function()
		fixture.with_remap({}, function(remap, calls)
			local probe = RecoveryProbe.attach()
			local attempts = probe.hold_attempts(remap)
			calls.publish_failed(TOKENS[1])
			probe.expect("arm:1.0")
			for index, delay in ipairs({ "arm:10.0", "arm:30.0" }) do
				probe.fire()
				probe.expect("attempt")
				attempts[index].answer(false, "synthetic-loss-" .. index)
				probe.expect(delay)
			end
			probe.fire()
			attempts[3].answer(false, "synthetic-loss-3")
			probe.expect("attempt")
			helpers.assert_eq(count_logs(calls, "error", "exhausted after 3 attempt(s)"), 1)

			calls.publish_failed(TOKENS[2])
			calls.publish_failed(TOKENS[3])
			probe.expect()
			helpers.assert_eq(count_logs(calls, "error", "exhausted after"), 1,
				"a spent series must not be scheduled again by a later loss")
		end)
	end)
end)
