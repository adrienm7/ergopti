--- tests/unit/keyboard/engine/guardian_recovery/test_layout_change_during_guardian_poll.lua

--- ==============================================================================
--- MODULE: Layout Change While The Guardian Is Awaited
--- DESCRIPTION:
--- After a lost lease the remap comes back by itself once the user approves the
--- background guardian, asked again every few seconds. Changing the keyboard
--- layout, or waking the Mac, while it is awaited must not end those questions:
--- the remapped keys would stay off until the user restarts them by hand.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local TOKENS = fixture.TOKENS

local POLL_SECONDS = 3.0

--- Loses the lease while the guardian awaits its approval.
--- @param body function Receives the fixture's calls, the poll already armed.
local function while_guardian_awaited(body)
	fixture.with_remap({ guardian_status = "ready", guardian_probe_deferred = true }, function(_, calls)
		calls.publish_failed(TOKENS[1])
		calls.deliver_guardian_probe("requires_approval")
		fixture.assert_delays(calls, { POLL_SECONDS })
		body(calls)
	end)
end

--- Changes the layout and lets it settle.
local function change_layout(calls, name)
	calls.input_source_callback(name)
	helpers.assert_true(calls.latest_layout_timer():fire())
end

helpers.describe("a layout change while the remap guardian is awaited", function()
	helpers.it("asks the guardian again once the layout settled", function()
		while_guardian_awaited(function(calls)
			change_layout(calls, "layout-b")
			helpers.assert_eq(calls.guardian_probe_count, 2)
			calls.deliver_guardian_probe("requires_approval")
			fixture.assert_delays(calls, { POLL_SECONDS, POLL_SECONDS })
		end)
	end)

	helpers.it("brings the remap back after the approval", function()
		while_guardian_awaited(function(calls)
			change_layout(calls, "layout-b")
			change_layout(calls, "layout-c")
			calls.deliver_guardian_probe("ready")
			local retry = calls.recovery_timers[#calls.recovery_timers]
			helpers.assert_eq(retry.delay, 1.0)
			retry:fire()
			calls.deliver_guardian_probe("ready")
			helpers.assert_eq(calls.deploys, 1)
		end)
	end)

	helpers.it("keeps the count of the attempts already refused", function()
		while_guardian_awaited(function(calls)
			calls.recovery_timers[1]:fire()
			calls.deliver_guardian_probe("ready")
			calls.recovery_timers[2]:fire()
			calls.deliver_guardian_probe("ready")
			calls.fail_start("synthetic-loss")
			calls.recovery_timers[3]:fire()
			calls.deliver_guardian_probe("requires_approval")
			change_layout(calls, "layout-b")
			calls.deliver_guardian_probe("ready")
			fixture.assert_delays(calls, { POLL_SECONDS, 1.0, 10.0, POLL_SECONDS, 10.0 })
		end)
	end)
end)
