--- tests/unit/keyboard/engine/guardian_recovery/test_recovery_crossed_events.lua

--- ==============================================================================
--- MODULE: Recovery Crossed Events
--- DESCRIPTION:
--- Events that arrive while another one is still being handled: a late answer
--- after a pause, a second loss before the first timer ran, a caller that asks
--- again from inside its own answer. None may lose an attempt, end a wait someone
--- still needs, or speak to the user about something already over.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local LeaseProbe = require("tests.support.keyboard.lease_inputs_probe")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local CONFIG = "keyboard.engine.runtime.config"

--- Runs a body over an engine whose rebuilds the test answers.
--- @param options table Fixture options.
--- @param body function Called with (calls, probe, attempts, remap).
local function with_engine(options, body)
	fixture.with_remap(options, function(remap, calls)
		local probe = RecoveryProbe.attach()
		body(calls, probe, probe.hold_attempts(remap), remap)
	end)
end

--- The same, a lost lease waiting for its guardian's first answer.
local function with_asked_recovery(body)
	with_engine({ guardian_status = "ready", guardian_probe_deferred = true }, function(calls, probe, attempts, remap)
		calls.publish_failed(TOKENS[1])
		probe.take()
		body(calls, probe, attempts, remap)
	end)
end





-- ===================================
-- ===================================
-- ======= 1/ Guardian Answers =======
-- ===================================
-- ===================================

helpers.describe("a guardian answer that crosses something else", function()
	helpers.it("says nothing to the user once the recovery is over", function()
		with_asked_recovery(function(calls, _, _, remap)
			remap.pause()
			calls.deliver_guardian_probe("requires_approval")
			helpers.assert_eq(#calls.notices, 0)
			helpers.assert_eq(count_logs(calls, "warn", "recovery remains fail-closed"), 0)
		end)
	end)

	for _, case in ipairs({ "pause_query_failures_remaining", "status_failures_remaining" }) do
		helpers.it("is not asked for again when the attempt meets " .. case, function()
			with_asked_recovery(function(calls, probe)
				calls.deliver_guardian_probe("ready")
				probe.fire(1.0)
				probe.take()
				calls[case] = 1
				calls.deliver_guardian_probe("ready")
				probe.expect("cancel:2.0", "arm:10.0")
			end)
		end)
	end

	helpers.it("is not asked for again when the retry timer fails to arm", function()
		with_asked_recovery(function(calls, probe)
			probe.arm_faults = { "raise" }
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", "arm:1.0", "arm:1.0")
		end)
	end)

	helpers.it("leaves three tries for the next wait", function()
		with_asked_recovery(function(calls, probe)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			probe.take()
			probe.arm_faults = { "raise", "raise" }
			calls.deliver_guardian_probe("unavailable")
			probe.expect("cancel:2.0", "arm:3.0", "arm:3.0", "arm:3.0")
			helpers.assert_eq(count_logs(calls, "error", "could not arm"), 0)
		end)
	end)

	helpers.it("gives an attempt back once, however often it is repeated", function()
		with_asked_recovery(function(calls, probe, attempts)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			calls.deliver_guardian_probe("ready")
			attempts[1].answer(false, "synthetic-loss")
			probe.fire(10.0)
			for _ = 1, 3 do
				calls.deliver_guardian_probe("unavailable")
				probe.fire(3.0)
			end
			probe.take()
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", "arm:10.0")
		end)
	end)

	helpers.it("arms no wait while the lost lease is still being fenced", function()
		with_asked_recovery(function(calls, probe)
			calls.current_token = TOKENS[2]
			calls.ke_variables_recovery_observer(TOKENS[2], "writer-timeout")
			calls.deliver_guardian_probe("unavailable")
			probe.expect("cancel:2.0")
			calls.publish_phase("idle", nil)
			probe.expect("ask:probe", "arm:2.0")
		end)
	end)
end)

helpers.describe("a guardian answer that crosses something else", function()
	helpers.it("is not even asked for once the switch is off", function()
		local options = { initial_phase = "idle", guardian_status = "ready" }
		fixture.with_remap(options, function(remap, calls)
			local inputs = LeaseProbe.attach(calls)
			inputs.go_live(remap)
			local probe = RecoveryProbe.attach()
			calls.ke_variables_recovery_observer(TOKENS[2], "writer-timeout")
			inputs.state.enabled = false
			calls.publish_phase("idle", nil)
			probe.expect()
			helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (integration-disabled)"), 1)
		end)
	end)
end)

helpers.describe("two guardian helpers that will not stop", function()
	helpers.it("are both tried again", function()
		fixture.with_remap({ guardian_status = "ready", guardian_probe_deferred = true }, function(remap, calls)
			local probe = RecoveryProbe.attach()
			probe.give_up_fault = "false"
			calls.publish_failed(TOKENS[1])
			remap.regenerate()
			probe.expect("ask:probe", "arm:2.0", "ask:probe", "arm:2.0")
			remap.pause()
			probe.take()
			calls.phase = "idle"
			probe.give_up_fault = nil
			helpers.assert_eq(remap.teardown_local(), true)
			probe.expect("give-up", "give-up")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Timers and Phases =======
-- ====================================
-- ====================================

helpers.describe("a recovery timer that crosses something else", function()
	helpers.it("still counts after a second loss was announced", function()
		with_engine({}, function(calls, probe, attempts)
			calls.publish_failed(TOKENS[1])
			calls.current_token = TOKENS[1]
			calls.ke_variables_recovery_observer(TOKENS[1], "writer-timeout")
			probe.fire()
			attempts[1].answer(false, "synthetic-loss")
			probe.expect("arm:1.0", "attempt", "arm:10.0")
		end)
	end)

	helpers.it("does nothing for the attempt that replaced it", function()
		with_engine({}, function(calls, probe, attempts)
			calls.publish_failed(TOKENS[1])
			calls.input_source_callback("layout-b")
			calls.latest_layout_timer():fire()
			probe.expect("arm:1.0", "cancel:1.0", "arm:1.0")
			probe.timers[1]:fire(true)
			helpers.assert_eq(#attempts, 0)
			probe.timers[2]:fire()
			helpers.assert_eq(#attempts, 1)
		end)
	end)

	helpers.it("does not end a typing wait early", function()
		with_engine({ input_idle_seconds = 0.1 }, function(calls, probe, attempts)
			calls.publish_failed(TOKENS[1])
			probe.fire()
			calls.input_source_callback("layout-b")
			calls.latest_layout_timer():fire()
			probe.expect("arm:1.0", "arm:0.25", "cancel:0.25", "arm:1.0")
			calls.input_idle_seconds = 2.0
			probe.fire(0.25, true)
			helpers.assert_eq(#attempts, 0)
		end)
	end)

	helpers.it("that would not stop is stopped before a typing wait", function()
		with_engine({ input_idle_seconds = 0.1 }, function(calls, probe)
			probe.arm_faults, probe.cancel_faults["1.0"] = { "uncommitted" }, "false"
			calls.publish_failed(TOKENS[1])
			probe.cancel_faults = {}
			probe.take()
			probe.fire()
			probe.expect("cancel:1.0", "arm:0.25")
		end)
	end)

	helpers.it("is not armed by a settled layout before the fence", function()
		with_engine({}, function(calls, probe, attempts)
			calls.ke_variables_recovery_observer(TOKENS[1], "writer-timeout")
			calls.input_source_callback("layout-b")
			calls.latest_layout_timer():fire()
			attempts[1].answer(true, "already-active")
			probe.expect("attempt")
			calls.publish_phase("idle", nil)
			probe.expect("arm:1.0")
		end)
	end)
end)

helpers.describe("a settled layout whose rebuild cannot run yet", function()
	for _, reason in ipairs({
		"disable-in-progress", "enabled-transition-in-progress", "lease-transition-in-progress", "pause-intent-pending",
	}) do
		helpers.it("waits for the lease, without a failure, on " .. reason, function()
			with_engine({}, function(calls, probe, attempts, remap)
				local inputs = LeaseProbe.attach(calls)
				remap.regenerate = function(on_done) on_done(false, reason) return false end
				calls.input_source_callback("layout-b")
				local armed = #calls.hs_timers
				calls.latest_layout_timer():fire()
				helpers.assert_eq(#calls.hs_timers, armed)
				helpers.assert_eq(#inputs.fences, 0)
				helpers.assert_eq(count_logs(calls, "error", ""), 0)
				helpers.assert_eq(#attempts, 0)
				probe.expect()
			end)
		end)
	end

	helpers.it("fences the old layout's rules on any other refusal", function()
		with_engine({}, function(calls, _, _, remap)
			local inputs = LeaseProbe.attach(calls)
			remap.regenerate = function(on_done) on_done(false, "synthetic-refusal") return false end
			calls.input_source_callback("layout-b")
			calls.latest_layout_timer():fire()
			helpers.assert_eq(inputs.fences[1].reason, "layout_refresh_failed")
		end)
	end)

	helpers.it("needs no recovery to be taken up", function()
		with_engine({}, function(calls, probe, attempts)
			calls.input_source_callback("layout-b")
			calls.latest_layout_timer():fire()
			attempts[1].answer(true, "already-active")
			probe.expect("attempt")
			helpers.assert_eq(count_logs(calls, "error", ""), 0)
		end)
	end)
end)





-- =============================================
-- =============================================
-- ======= 3/ A Real Attempt Interrupted =======
-- =============================================
-- =============================================

helpers.describe("a recovery attempt interrupted by a layout change", function()
	helpers.it("is not a success because the script is paused", function()
		fixture.with_remap({}, function(_, calls)
			calls.publish_failed(TOKENS[1])
			calls.recovery_timers[1]:fire()
			calls.input_source_callback("layout-b")
			calls.script_paused = true
			calls.deliver_ready()
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed"), 1)
			helpers.assert_eq(count_logs(calls, "info", "auto-recovery completed"), 0)
		end)
	end)

	helpers.it("waits for the newest layout after an earlier one was given up", function()
		fixture.with_remap({}, function(_, calls)
			calls.publish_failed(TOKENS[1])
			calls.recovery_timers[1]:fire()
			calls.input_source_callback("layout-b")
			calls.pause_query_failures_remaining = 4
			for _ = 1, 4 do helpers.assert_true(calls.latest_layout_timer():fire()) end
			helpers.assert_eq(count_logs(calls, "error", "layout refresh exhausted"), 1)
			calls.input_source_callback("layout-c")
			calls.deliver_ready()
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1 failed: layout-refresh-pending"), 1)
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 4/ Asking Again From the Answer =======
-- ===============================================
-- ===============================================

helpers.describe("a switch that could not be saved, turned on again from its answer", function()
	for _, case in ipairs({
		{ "at once", function() end },
		{ "after a stop", function(remap) remap.stop_lease() end },
	}) do
		helpers.it("keeps its new wait (" .. case[1] .. ")", function()
			fixture.with_remap({
				initial_phase = "idle", enabled = false, guardian_status = "ready", guardian_probe_deferred = true,
			}, function(remap, calls)
				local probe = RecoveryProbe.attach()
				local config, answers = package.loaded[CONFIG], {}
				local save = config.save_user_config
				config.save_user_config = function() return false end
				remap.set_enabled(true, function(ok)
					answers[#answers + 1] = "first:" .. tostring(ok)
					config.save_user_config = save
					case[2](remap)
					remap.set_enabled(true, function(again) answers[#answers + 1] = "again:" .. tostring(again) end)
				end)
				calls.deliver_guardian_probe("unavailable")
				helpers.assert_eq(answers[1], "first:false")
				helpers.assert_eq(#answers, 1, "the new request waits for the next answer")
				if case[1] == "at once" then probe.fire(3.0) end
				calls.deliver_guardian_probe("unavailable")
				helpers.assert_eq(answers[2], "again:true")
				helpers.assert_eq(remap.get_enabled(), true)
				probe.fire(3.0)
				calls.deliver_guardian_probe("ready")
				helpers.assert_eq(calls.builds, 1, "its rules deploy once the guardian is ready")
			end)
		end)
	end
end)

helpers.describe("a switch-off that failed after a lost lease", function()
	--- Fails to turn the switch off, then fails to get a lease for the way back.
	local function fail_switch_off(remap, calls)
		local answers = {}
		calls.disable_persist_failures_remaining = 1
		calls.token_failures_remaining = 1
		remap.set_enabled(false, function(ok) answers[#answers + 1] = ok end)
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1], false)
		helpers.assert_eq(remap.get_enabled(), true)
	end

	for _, unnamed in ipairs({ "none", "", 7, false }) do
		helpers.it("still gets the remap back (then an unnamed loss: " .. tostring(unnamed) .. ")", function()
			fixture.with_remap({}, function(remap, calls)
				local probe = RecoveryProbe.attach()
				calls.publish_failed(TOKENS[1])
				if unnamed ~= "none" then calls.publish_phase("failed", unnamed or nil) end
				probe.take()
				fail_switch_off(remap, calls)
				probe.expect("cancel:1.0", "arm:1.0")
			end)
		end)
	end

	helpers.it("does not bring back a lease the user stopped since", function()
		fixture.with_remap({}, function(remap, calls)
			local probe = RecoveryProbe.attach()
			calls.publish_failed(TOKENS[1])
			calls.recovery_timers[1]:fire()
			calls.deliver_ready()
			calls.deliver_resumed()
			remap.stop_lease()
			probe.take()
			fail_switch_off(remap, calls)
			probe.expect()
		end)
	end)
end)
