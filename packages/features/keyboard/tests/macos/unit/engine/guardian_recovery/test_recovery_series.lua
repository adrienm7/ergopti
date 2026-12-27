--- tests/unit/keyboard/engine/guardian_recovery/test_recovery_series.lua

--- ==============================================================================
--- MODULE: Recovery Series Ownership
--- DESCRIPTION:
--- One series at most repairs a lost lease. It starts from a named loss, follows
--- the phases its lease goes through, ends when someone else takes over, and
--- never loses a timer it armed: one that will not stop is tried again.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local LeaseProbe = require("tests.support.keyboard.lease_inputs_probe")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

--- Runs a body over a live engine whose recovery attempts the test holds.
local function with_engine(options, body)
	fixture.with_remap(options, function(remap, calls)
		local probe = RecoveryProbe.attach()
		body(calls, probe, probe.hold_attempts(remap), remap)
	end)
end

--- The same, once its lease was lost and the first attempt is waiting.
local function with_lost_lease(body)
	with_engine({}, function(calls, probe, attempts, remap)
		calls.publish_failed(TOKENS[1])
		probe.expect("arm:1.0")
		body(calls, probe, attempts, remap)
	end)
end





-- =======================================
-- =======================================
-- ======= 1/ What Starts a Series =======
-- =======================================
-- =======================================

helpers.describe("a lease loss", function()
	for _, token in ipairs({ "", 7, false }) do
		helpers.it("without a lease to name starts nothing (" .. tostring(token) .. ")", function()
			with_engine({}, function(calls, probe)
				calls.publish_phase("failed", token or nil)
				probe.expect()
				-- Nothing was kept either: the next settled phase has nothing to resume.
				calls.publish_phase("idle", nil)
				probe.expect()
			end)
		end)
	end

	helpers.it("starts nothing under a pause", function()
		with_engine({ paused = true }, function(calls, probe)
			calls.publish_failed(TOKENS[1])
			calls.publish_phase("idle", nil)
			probe.expect()
			helpers.assert_eq(count_logs(calls, "warn", "fresh-generation recovery"), 0)
		end)
	end)

	helpers.it("ends the series already waiting when the script is paused by then", function()
		with_lost_lease(function(calls, probe)
			calls.script_paused = true
			calls.publish_failed(TOKENS[2])
			probe.expect("cancel:1.0")
			helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (script-paused)"), 1)
		end)
	end)

	helpers.it("ends the series already waiting when the switch is off by then", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local inputs = LeaseProbe.attach(calls)
			inputs.go_live(remap)
			local probe = RecoveryProbe.attach()
			calls.publish_failed(TOKENS[2])
			inputs.state.enabled = false
			calls.publish_failed(TOKENS[2])
			probe.expect("arm:1.0", "cancel:1.0")
			helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (integration-disabled)"), 1)
		end)
	end)

	for _, case in ipairs({ { 0, "unexpected-worker-loss" }, { 1, "pause-state-unavailable" } }) do
		helpers.it("says why it is repaired (" .. case[2] .. ")", function()
			with_engine({}, function(calls, probe)
				calls.pause_query_failures_remaining = case[1]
				calls.publish_failed(TOKENS[1])
				probe.expect("arm:1.0")
				helpers.assert_eq(count_logs(calls, "warn", "attempt 1/3 in 1.0 s (" .. case[2] .. ")"), 1)
				helpers.assert_eq(count_logs(calls, "error", "lease failure pause-state query failed"), case[1])
			end)
		end)
	end

	helpers.it("seen twice is repaired once", function()
		with_lost_lease(function(calls, probe, attempts)
			calls.publish_failed(TOKENS[1])
			probe.expect()
			probe.fire()
			calls.publish_failed(TOKENS[2])
			probe.expect("attempt")
			helpers.assert_eq(attempts[1].arguments[2].failed_token, TOKENS[2])
		end)
	end)

	helpers.it("announced before its fence waits for it", function()
		with_engine({}, function(calls, probe)
			calls.ke_variables_recovery_observer(TOKENS[1], "writer-timeout")
			probe.expect()
			calls.publish_phase("idle", nil)
			probe.expect("arm:1.0")
			helpers.assert_eq(count_logs(calls, "warn", "(recovery-fence-pending)"), 1)
		end)
	end)
end)

helpers.describe("a lease loss", function()
	helpers.it("announced before its fence is repaired by the failure too", function()
		with_engine({}, function(calls, probe)
			calls.ke_variables_recovery_observer(TOKENS[1], "writer-timeout")
			calls.publish_failed(TOKENS[1])
			probe.expect("arm:1.0")
		end)
	end)
end)





-- ====================================================
-- ====================================================
-- ======= 2/ The Phases a Waiting Series Meets =======
-- ====================================================
-- ====================================================

helpers.describe("a series waiting for its next attempt", function()
	for _, phase in ipairs({ "active", "prepared", "starting", "paused" }) do
		helpers.it("ends when another lease is " .. phase, function()
			with_lost_lease(function(calls, probe)
				calls.publish_phase(phase, TOKENS[3])
				probe.expect("cancel:1.0")
				local reason = phase == "active" and "lease-settled-active" or "lease-superseded-in-phase-" .. phase
				helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (" .. reason .. ")"), 1)
				calls.publish_failed(TOKENS[3])
				probe.expect("arm:1.0")
			end)
		end)
	end

	for _, phase in ipairs({ "idle", "recovering", "fencing", "stopping", "pausing", "resuming" }) do
		helpers.it("keeps its timer when the lease is " .. phase, function()
			with_lost_lease(function(calls, probe)
				calls.publish_phase(phase, nil)
				probe.expect()
				probe.fire()
				helpers.assert_eq(probe.take()[1], phase == "idle" and "attempt" or nil)
			end)
		end)
	end

	for _, phase in ipairs({ "prepared", "starting", "paused" }) do
		helpers.it("goes on when its own lease is " .. phase, function()
			with_lost_lease(function(calls, probe, attempts)
				probe.fire()
				attempts[1].arguments[2].owned_token = TOKENS[2]
				attempts[1].answer(false, "synthetic-loss")
				probe.expect("attempt", "arm:10.0")
				calls.current_token = TOKENS[2]
				calls.publish_phase(phase, TOKENS[2])
				probe.expect()

				-- The attempt fell in a phase it could not use: the settled phase arms it again.
				calls.phase = "stopping"
				probe.fire()
				calls.publish_phase(phase, TOKENS[2])
				probe.expect("arm:10.0")
				helpers.assert_eq(count_logs(calls, "warn", "attempt 2/3 in 10.0 s (lease-transition-in-progress)"), 1)
			end)
		end)

		helpers.it("lets a running attempt cross " .. phase, function()
			with_lost_lease(function(calls, probe, attempts)
				probe.fire()
				calls.publish_phase(phase, TOKENS[2])
				attempts[1].answer(false, "synthetic-loss")
				probe.expect("attempt", "arm:10.0")
			end)
		end)

		helpers.it("stays given up when its own lease is " .. phase, function()
			with_lost_lease(function(calls, probe, attempts)
				for index = 1, 3 do
					probe.fire()
					attempts[index].arguments[2].owned_token = TOKENS[2]
					attempts[index].answer(false, "synthetic-loss")
				end
				probe.take()
				calls.publish_phase(phase, TOKENS[2])
				probe.expect()
				helpers.assert_eq(count_logs(calls, "error", "exhausted"), 1)
			end)
		end)
	end
end)

helpers.describe("a series waiting for its next attempt", function()
	helpers.it("lets a running attempt cross idle", function()
		with_lost_lease(function(calls, probe, attempts)
			probe.fire()
			calls.publish_phase("idle", nil)
			probe.expect("attempt")
			attempts[1].answer(false, "synthetic-loss")
			probe.expect("arm:10.0")
		end)
	end)

	helpers.it("goes on while its own lease becomes active", function()
		with_lost_lease(function(calls, probe, attempts)
			probe.fire()
			attempts[1].arguments[2].owned_token = TOKENS[2]
			calls.publish_phase("active", TOKENS[2])
			attempts[1].answer(false, "synthetic-loss")
			probe.expect("attempt", "arm:10.0")
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 3/ A Timer That Cannot Be Armed =======
-- ===============================================
-- ===============================================

helpers.describe("a recovery timer the scheduler does not commit", function()
	for _, fault in ipairs(RecoveryProbe.ARM_FAULTS) do
		local held = RecoveryProbe.ARM_FAULTS_WITH_TIMER[fault]
		local cause = fault == "raise" and "synthetic-arm-failure" or "invalid timer handle"

		helpers.it("is armed again at the same delay (" .. fault .. ")", function()
			with_engine({}, function(calls, probe)
				probe.arm_faults = { fault, fault }
				calls.publish_failed(TOKENS[1])
				if held then
					probe.expect("arm:1.0", "cancel:1.0", "arm:1.0", "cancel:1.0", "arm:1.0")
				else
					probe.expect("arm:1.0", "arm:1.0", "arm:1.0")
				end
				helpers.assert_eq(count_logs(calls, "warn", "timer arm 1/3 failed"), 1)
				helpers.assert_eq(count_logs(calls, "warn", "timer arm 2/3 failed"), 1)
				helpers.assert_eq(count_logs(calls, "warn", cause), 2)
				probe.fire()
				probe.expect("attempt")
			end)
		end)

		helpers.it("ends the series after three tries (" .. fault .. ")", function()
			with_engine({}, function(calls, probe)
				probe.arm_faults = { fault, fault, fault }
				calls.publish_failed(TOKENS[1])
				helpers.assert_eq(#probe.take(), held and 6 or 3)
				helpers.assert_eq(count_logs(calls, "error", "attempt 1 after 3 scheduler attempt(s)"), 1)
				helpers.assert_eq(count_logs(calls, "error", cause), 1)
				calls.publish_failed(TOKENS[1])
				calls.publish_phase("idle", nil)
				probe.expect()
			end)
		end)
	end

	helpers.it("gets three tries for each delay", function()
		with_engine({}, function(calls, probe, attempts)
			probe.arm_faults = { "raise", "raise" }
			calls.publish_failed(TOKENS[1])
			probe.fire()
			probe.take()
			probe.arm_faults = { "raise", "raise" }
			attempts[1].answer(false, "synthetic-loss")
			probe.expect("arm:10.0", "arm:10.0", "arm:10.0")
			helpers.assert_eq(count_logs(calls, "error", ""), 0)
		end)
	end)
end)





-- =============================================
-- =============================================
-- ======= 4/ A Timer That Will Not Stop =======
-- =============================================
-- =============================================

helpers.describe("a recovery timer that will not stop", function()
	for _, fault in ipairs({ "false", "raise" }) do
		local cause = fault == "raise" and "synthetic-cancel-failure" or ": false"

		helpers.it("is harmless, reported, and stopped by the next series (" .. fault .. ")", function()
			with_lost_lease(function(calls, probe, attempts, remap)
				probe.cancel_faults["1.0"] = fault
				remap.pause()
				probe.expect("cancel:1.0")
				helpers.assert_eq(count_logs(calls, "error", "timer cancellation failed; callback fenced"), 1)
				helpers.assert_eq(count_logs(calls, "error", cause), 1)
				probe.fire(1.0, true)
				helpers.assert_eq(#attempts, 0, "its callback belongs to no series")
			end)
		end)

		helpers.it("keeps a teardown from claiming success (" .. fault .. ")", function()
			with_lost_lease(function(calls, probe, _, remap)
				calls.publish_phase("idle", nil)
				probe.cancel_faults["1.0"] = fault
				helpers.assert_eq(remap.teardown_local(), false)
				helpers.assert_eq(remap.teardown_local(), false)
				probe.expect("cancel:1.0", "cancel:1.0")
				helpers.assert_eq(count_logs(calls, "error", "timer cancellation retry failed"), 1)
				helpers.assert_eq(count_logs(calls, "error", "timer cancellation retry failed" .. (fault == "false" and cause or "")), 1)

				probe.cancel_faults = {}
				helpers.assert_eq(remap.teardown_local(), true)
				probe.expect("cancel:1.0")
				helpers.assert_eq(remap.teardown_local(), true)
				probe.expect()
			end)
		end)

		helpers.it("is kept when its arming was already refused (" .. fault .. ")", function()
			with_engine({}, function(calls, probe, _, remap)
				probe.cancel_faults["1.0"] = fault
				probe.arm_faults = { "uncommitted" }
				calls.publish_failed(TOKENS[1])
				-- The refused timer, then its retry before the next one is armed.
				probe.expect("arm:1.0", "cancel:1.0", "cancel:1.0", "arm:1.0")
				helpers.assert_eq(count_logs(calls, "error", "lease recovery timer rollback failed"), 1)
				helpers.assert_eq(count_logs(calls, "error", cause), 2)
				probe.cancel_faults = {}
				calls.publish_phase("idle", nil)
				helpers.assert_eq(remap.teardown_local(), true)
				probe.expect("cancel:1.0", "cancel:1.0")
			end)
		end)
	end

	helpers.it("does not hide the others: each one is retried", function()
		with_engine({}, function(calls, probe, _, remap)
			probe.cancel_faults["1.0"] = "false"
			probe.arm_faults = { "uncommitted", "uncommitted" }
			calls.publish_failed(TOKENS[1])
			probe.take()
			calls.publish_phase("idle", nil)
			probe.cancel_faults = {}
			helpers.assert_eq(remap.teardown_local(), true)
			probe.expect("cancel:1.0", "cancel:1.0", "cancel:1.0")
			helpers.assert_eq(remap.teardown_local(), true)
			probe.expect()
		end)
	end)
end)
