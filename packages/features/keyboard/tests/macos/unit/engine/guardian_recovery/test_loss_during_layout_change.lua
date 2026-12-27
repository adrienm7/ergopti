--- tests/unit/keyboard/engine/guardian_recovery/test_loss_during_layout_change.lua

--- ==============================================================================
--- MODULE: Lease Loss During a Layout Change
--- DESCRIPTION:
--- A lease can be lost while a new layout settles and no recovery exists yet.
--- The recovery that starts then waits for the layout, whichever of the fence and
--- the layout settles first, and always starts once both are over.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

-- With and without a guardian to ask: the options, and the first thing a series does.
local MODES = {
	{ "without a guardian", {}, { "arm:1.0" } },
	{ "with a guardian", { guardian_status = "ready", guardian_probe_deferred = true }, { "ask:probe", "arm:2.0" } },
}

--- Loses the lease of an engine whose layout is changing, its fence still pending.
--- @param options table Fixture options.
--- @param body function Called with (calls, probe, attempts, remap).
local function with_loss_during_layout(options, body)
	fixture.with_remap(options, function(remap, calls)
		local probe = RecoveryProbe.attach()
		local attempts = probe.hold_attempts(remap)
		calls.input_source_callback("layout-b")
		calls.ke_variables_recovery_observer(TOKENS[1], "writer-timeout")
		probe.expect()
		body(calls, probe, attempts, remap)
	end)
end

--- Lets the newest layout settle.
local function settle_layout(calls) helpers.assert_true(calls.latest_layout_timer():fire()) end





-- ==============================
-- ==============================
-- ======= 1/ Both Orders =======
-- ==============================
-- ==============================

helpers.describe("a lease lost while a layout settles", function()
	for _, mode in ipairs(MODES) do
		local label, options, first = table.unpack(mode)

		helpers.it("is recovered when its fence settles first (" .. label .. ")", function()
			with_loss_during_layout(options, function(calls, probe)
				calls.publish_phase("idle", nil)
				probe.expect()
				settle_layout(calls)
				probe.expect(table.unpack(first))
			end)
		end)

		helpers.it("is recovered when the layout settles during the fence (" .. label .. ")", function()
			with_loss_during_layout(options, function(calls, probe)
				calls.publish_phase("stopping", TOKENS[1])
				settle_layout(calls)
				calls.publish_phase("idle", nil)
				probe.expect()
				settle_layout(calls)
				probe.expect(table.unpack(first))
			end)
		end)

		helpers.it("is recovered when the layout settles before the fence starts (" .. label .. ")", function()
			with_loss_during_layout(options, function(calls, probe, attempts)
				settle_layout(calls)
				attempts[1].answer(true, "already-active")
				probe.expect("attempt")
				calls.publish_phase("idle", nil)
				probe.expect(table.unpack(first))
			end)
		end)

		helpers.it("is recovered when it fails instead of stopping (" .. label .. ")", function()
			with_loss_during_layout(options, function(calls, probe)
				calls.publish_failed(TOKENS[1])
				probe.expect()
				settle_layout(calls)
				probe.expect(table.unpack(first))
			end)
		end)
	end

	helpers.it("waits for the newest layout, then tries for real", function()
		with_loss_during_layout({}, function(calls, probe, attempts)
			calls.publish_phase("idle", nil)
			calls.input_source_callback("layout-c")
			settle_layout(calls)
			probe.expect("arm:1.0")
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1/3 in 1.0 s (layout-settled)"), 1)
			probe.fire()
			helpers.assert_eq(#attempts, 1)
		end)
	end)
end)
