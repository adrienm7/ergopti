--- tests/unit/keyboard/engine/guardian_recovery/test_guardian_poll_attempt.lua

--- ==============================================================================
--- MODULE: Guardian Poll Attempt
--- DESCRIPTION:
--- Waiting for the guardian reserves no recovery attempt, so a layout change
--- during that wait gives none back: the second attempt stays the second.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS = fixture.TOKENS

helpers.describe("a layout change while a recovery waits for the guardian", function()
	helpers.it("keeps the second attempt the second", function()
		fixture.with_remap({ guardian_status = "ready", guardian_probe_deferred = true }, function(remap, calls)
			local probe = RecoveryProbe.attach()
			local attempts = probe.hold_attempts(remap)
			calls.publish_failed(TOKENS[1])
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			calls.deliver_guardian_probe("ready")
			attempts[1].answer(false, "synthetic-loss")
			probe.fire(10.0)
			calls.deliver_guardian_probe("unavailable")
			calls.input_source_callback("layout-b")
			helpers.assert_true(calls.latest_layout_timer():fire())
			probe.take()
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", "arm:10.0")
		end)
	end)
end)
