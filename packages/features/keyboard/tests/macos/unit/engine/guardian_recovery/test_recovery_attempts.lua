--- tests/unit/keyboard/engine/guardian_recovery/test_recovery_attempts.lua

--- ==============================================================================
--- MODULE: Recovery Attempts
--- DESCRIPTION:
--- After a lost lease the engine rebuilds three times at most, after 1, 10 and
--- 30 seconds. Each attempt looks again at the switch, the pause and the lease,
--- waits for a typing pause, and spends its number only when it really ran.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local LeaseProbe = require("tests.support.keyboard.lease_inputs_probe")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

--- Runs a body over a lease that was just lost, its attempts held by the test.
--- @param options table|nil Fixture options.
--- @param body function Called with (calls, probe, attempts, remap).
local function with_lost_lease(options, body)
	fixture.with_remap(options, function(remap, calls)
		local probe = RecoveryProbe.attach()
		local attempts = probe.hold_attempts(remap)
		calls.publish_failed(TOKENS[1])
		probe.expect("arm:1.0")
		body(calls, probe, attempts, remap)
	end)
end

--- Checks that the series is over: a settled phase restarts nothing, a new loss
--- starts at the first delay.
local function assert_series_over(calls, probe, reason)
	helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (" .. reason .. ")"), 1,
		"the end of the series must name " .. reason)
	calls.publish_phase("idle", nil)
	probe.expect()
	calls.script_paused = false
	calls.publish_failed(TOKENS[4])
	probe.expect("arm:1.0")
end





-- =====================================
-- =====================================
-- ======= 1/ The Bounded Series =======
-- =====================================
-- =====================================

helpers.describe("the recovery series of a lost lease", function()
	helpers.it("tries after 1, 10 and 30 seconds, then gives up and says so", function()
		with_lost_lease({}, function(calls, probe, attempts)
			for index, delay in ipairs({ "arm:10.0", "arm:30.0" }) do
				probe.fire()
				probe.expect("attempt")
				attempts[index].answer(false, "synthetic-loss-" .. index)
				probe.expect(delay)
				helpers.assert_eq(count_logs(calls, "warn",
					"attempt " .. index .. " failed: synthetic-loss-" .. index), 1)
			end
			probe.fire()
			helpers.assert_eq(count_logs(calls, "error", ""), 0)
			attempts[3].answer(false, "synthetic-loss-3")
			probe.expect("attempt")
			helpers.assert_eq(count_logs(calls, "error", "exhausted after 3 attempt(s)"), 1)
			helpers.assert_eq(count_logs(calls, "error", "synthetic-loss-3"), 1)

			calls.publish_failed(TOKENS[2])
			calls.publish_phase("idle", nil)
			probe.expect()
		end)
	end)

	helpers.it("hands each attempt its series and a fresh guardian proof", function()
		with_lost_lease({}, function(_, probe, attempts)
			probe.fire()
			local arguments = attempts[1].arguments
			helpers.assert_eq(attempts[1].count, 4)
			helpers.assert_eq(arguments[2].failed_token, TOKENS[1])
			helpers.assert_eq(arguments[2].in_flight, true)
			helpers.assert_nil(arguments[3])
			helpers.assert_eq(type(arguments[4]), "table")
		end)
	end)

	helpers.it("ends with the first attempt that succeeds", function()
		with_lost_lease({}, function(calls, probe, attempts)
			probe.fire()
			attempts[1].answer(true, "resumed")
			probe.expect("attempt")
			assert_series_over(calls, probe, "recovered")
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed"), 0)
		end)
	end)

	helpers.it("ends without an error when the app's own Karabiner is not admitted", function()
		with_lost_lease({}, function(calls, probe, attempts)
			probe.fire()
			attempts[1].answer(false, "owned-runtime-not-admitted")
			probe.expect("attempt")
			helpers.assert_eq(count_logs(calls, "info", "runtime is not admitted yet"), 1)
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed"), 0)
			assert_series_over(calls, probe, "owned-runtime-not-admitted")
		end)
	end)

	helpers.it("takes only the first answer of an attempt", function()
		with_lost_lease({}, function(calls, probe, attempts)
			probe.fire()
			attempts[1].answer(false, "synthetic-loss")
			attempts[1].answer(true, "resumed")
			attempts[1].answer(false, "synthetic-loss")
			probe.expect("attempt", "arm:10.0")
			probe.fire()
			probe.expect("attempt")
			helpers.assert_eq(count_logs(calls, "warn", "failed: synthetic-loss"), 1)
		end)
	end)
end)

helpers.describe("the recovery series of a lost lease", function()
	for _, outcome in ipairs({ { true, "resumed" }, { false, "synthetic-loss" } }) do
		helpers.it("ignores an answer that comes after the user paused (" .. outcome[2] .. ")", function()
			with_lost_lease({}, function(calls, probe, attempts, remap)
				probe.fire()
				remap.pause()
				probe.take()
				attempts[1].answer(outcome[1], outcome[2])
				probe.expect()
				helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed"), 0)
				helpers.assert_eq(count_logs(calls, "info", "auto-recovery completed"), 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ "raises", function(attempts) attempts.raises = true end, "regeneration-raised: ", "synthetic-regeneration-failure" },
		{ "is refused", function(attempts) attempts.returns = false end, "regeneration-request-rejected",
			"regeneration-request-rejected" },
		{ "answers nothing", function(attempts) attempts.returns = nil end, "regeneration-request-rejected",
			"regeneration-request-rejected" },
	}) do
		helpers.it("counts an attempt that " .. case[1], function()
			with_lost_lease({}, function(calls, probe, attempts)
				case[2](attempts)
				probe.fire()
				probe.expect("attempt", "arm:10.0")
				helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed: " .. case[3]), 1)
				helpers.assert_true(count_logs(calls, "warn", case[4]) >= 1)
			end)
		end)
	end

	helpers.it("counts a refusal once when it also answered", function()
		with_lost_lease({}, function(calls, probe, _, remap)
			remap.regenerate = function(on_done) on_done(false, "synthetic-loss") return false end
			probe.fire()
			probe.expect("arm:10.0")
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed"), 1)
		end)
	end)

	helpers.it("names a failure that came without a reason", function()
		with_lost_lease({}, function(calls, probe, attempts)
			probe.fire()
			attempts[1].answer(false)
			probe.expect("attempt", "arm:10.0")
			helpers.assert_eq(count_logs(calls, "warn", "attempt 2/3 in 10.0 s (regeneration-failed)"), 1)
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 2/ What an Attempt Looks At =======
-- ===========================================
-- ===========================================

helpers.describe("a recovery attempt that is due", function()
	for _, phase in ipairs({ "recovering", "fencing", "pausing", "resuming", "stopping" }) do
		helpers.it("waits, unspent, for a lease that is " .. phase, function()
			with_lost_lease({}, function(calls, probe)
				calls.phase = phase
				probe.fire()
				probe.expect()
				calls.publish_phase("idle", nil)
				probe.expect("arm:1.0")
				helpers.assert_eq(count_logs(calls, "warn", "attempt 1/3 in 1.0 s (lease-transition-in-progress)"), 1)
				probe.fire()
				probe.expect("attempt")
			end)
		end)
	end

	for _, phase in ipairs({ "active", "starting", "prepared", "paused", "unknown" }) do
		helpers.it("gives way to a lease someone else brought to " .. phase, function()
			for _, token in ipairs({ TOKENS[3], false }) do
				with_lost_lease({}, function(calls, probe)
					calls.phase, calls.current_token = phase, token or nil
					probe.fire()
					probe.expect()
					assert_series_over(calls, probe, "lease-superseded-in-phase-" .. phase)
				end)
			end
		end)
	end

	for _, case in ipairs({
		{ "prepared", true }, { "paused", true }, { "starting", false }, { "active", false },
	}) do
		local phase, continues = case[1], case[2]
		helpers.it((continues and "goes on with" or "gives way to") .. " its own lease " .. phase, function()
			with_lost_lease({}, function(calls, probe, attempts)
				probe.fire()
				-- What a real rebuild records once it holds a fresh lease.
				attempts[1].arguments[2].owned_token = TOKENS[2]
				attempts[1].answer(false, "synthetic-loss")
				probe.expect("attempt", "arm:10.0")
				calls.phase, calls.current_token = phase, TOKENS[2]
				probe.fire()
				if continues then
					probe.expect("attempt")
				else
					probe.expect()
					assert_series_over(calls, probe, "lease-superseded-in-phase-" .. phase)
				end
			end)
		end)
	end

	helpers.it("gives way to a paused lease that names no owner", function()
		with_lost_lease({}, function(calls, probe, attempts)
			probe.fire()
			attempts[1].arguments[2].owned_token = TOKENS[2]
			attempts[1].answer(false, "synthetic-loss")
			package.loaded["keyboard.adapters.karabiner.lease_controller"].status = function() return "paused", nil end
			probe.take()
			probe.fire()
			probe.expect()
			helpers.assert_eq(count_logs(calls, "debug", "lease-superseded-in-phase-paused"), 1)
		end)
	end)

	helpers.it("ends the series when the script is paused", function()
		with_lost_lease({}, function(calls, probe)
			calls.script_paused = true
			probe.fire()
			probe.expect()
			assert_series_over(calls, probe, "script-paused")
		end)
	end)
end)

helpers.describe("a recovery attempt that is due", function()
	for _, case in ipairs({
		{ "pause state", "pause_query_failures_remaining", "warn", "pause state is unavailable", "pause-state-unavailable" },
		{ "lease status", "status_failures_remaining", "error", "synthetic-lease-status-failure",
			"lease-status-unavailable" },
	}) do
		helpers.it("is tried again later when the " .. case[1] .. " cannot be read", function()
			with_lost_lease({}, function(calls, probe)
				calls[case[2]] = 1
				probe.fire()
				probe.expect("arm:10.0")
				helpers.assert_eq(count_logs(calls, case[3], case[4]), 1)
				if case[1] == "pause state" then
					helpers.assert_eq(count_logs(calls, "error", "auto-recovery pause-state query failed"), 1)
				end
				helpers.assert_eq(count_logs(calls, "warn", "attempt 2/3 in 10.0 s (" .. case[5] .. ")"), 1)
			end)
		end)
	end

	helpers.it("ends the series once the switch is off", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local inputs = LeaseProbe.attach(calls)
			inputs.go_live(remap)
			local probe = RecoveryProbe.attach()
			probe.hold_attempts(remap)
			calls.publish_failed(TOKENS[2])
			inputs.state.enabled = false
			probe.fire()
			probe.expect("arm:1.0")
			inputs.state.enabled = true
			assert_series_over(calls, probe, "integration-disabled")
		end)
	end)

	helpers.it("does nothing when its timer was canceled but still runs", function()
		with_lost_lease({}, function(_, probe, attempts, remap)
			remap.pause()
			probe.expect("cancel:1.0")
			probe.fire(1.0, true)
			probe.expect()
			helpers.assert_eq(#attempts, 0)
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ Waiting for the Typist =======
-- =========================================
-- =========================================

helpers.describe("a recovery attempt while someone types", function()
	--- Fires every recheck until the attempt runs; returns how many it took.
	local function type_on(probe, attempts, wanted)
		local rechecks = 0
		while #attempts < wanted and rechecks < 40 do
			rechecks = rechecks + 1
			probe.fire(0.25)
		end
		return rechecks
	end

	helpers.it("waits five seconds at most, each attempt anew", function()
		with_lost_lease({ input_idle_seconds = 0.1 }, function(_, probe, attempts)
			probe.fire()
			helpers.assert_eq(type_on(probe, attempts, 1), 20)
			attempts[1].answer(false, "synthetic-loss")
			probe.fire(10.0)
			helpers.assert_eq(type_on(probe, attempts, 2), 20)
		end)
	end)

	helpers.it("is dropped with its series", function()
		with_lost_lease({ input_idle_seconds = 0.1 }, function(_, probe, attempts, remap)
			probe.fire()
			probe.expect("arm:0.25")
			remap.pause()
			probe.expect("cancel:0.25")
			probe.fire(0.25, true)
			probe.expect()
			helpers.assert_eq(#attempts, 0)
		end)
	end)

	for _, fault in ipairs(RecoveryProbe.ARM_FAULTS) do
		helpers.it("runs at once when its wait cannot be armed (" .. fault .. ")", function()
			with_lost_lease({ input_idle_seconds = 0.1 }, function(calls, probe)
				probe.arm_faults = { fault }
				probe.fire()
				if RecoveryProbe.ARM_FAULTS_WITH_TIMER[fault] then
					probe.expect("arm:0.25", "cancel:0.25", "attempt")
				else
					probe.expect("arm:0.25", "attempt")
				end
				helpers.assert_eq(count_logs(calls, "warn", "typing deferral could not arm"), 1)
				helpers.assert_eq(count_logs(calls, "warn",
					fault == "raise" and "synthetic-arm-failure" or "invalid timer handle"), 1)
			end)
		end)
	end
end)
