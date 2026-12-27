--- tests/unit/keyboard/engine/guardian_recovery/test_recovery_layout_barrier.lua

--- ==============================================================================
--- MODULE: Recovery Layout Barrier
--- DESCRIPTION:
--- A recovery that meets a layout change waits until the new layout settled, so
--- its rules never name the old one's keys. The wait costs no attempt, and a
--- replacement already going live on the old layout is fenced.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local LeaseProbe = require("tests.support.keyboard.lease_inputs_probe")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local LEASE = "keyboard.adapters.karabiner.lease_controller"

--- Runs a body over a lost lease; the attempts and the guardian answer for the test.
local function with_lost_lease(guardian, body)
	local options = { guardian_status = guardian and "ready" or nil, guardian_probe_deferred = guardian }
	fixture.with_remap(options, function(remap, calls)
		local probe = RecoveryProbe.attach()
		local attempts = probe.hold_attempts(remap)
		calls.publish_failed(TOKENS[1])
		probe.take()
		body(calls, probe, attempts, remap)
	end)
end

--- Lets the newest layout settle.
local function settle_layout(calls) helpers.assert_true(calls.latest_layout_timer():fire()) end





-- ============================================
-- ============================================
-- ======= 1/ A Layout Change Meanwhile =======
-- ============================================
-- ============================================

helpers.describe("a layout change while a recovery waits", function()
	helpers.it("puts the same attempt off until the layout settled", function()
		with_lost_lease(false, function(calls, probe, attempts)
			calls.input_source_callback("layout-b")
			probe.expect("cancel:1.0")
			probe.fire(1.0, true)
			helpers.assert_eq(#attempts, 0)
			settle_layout(calls)
			probe.expect("arm:1.0")
			helpers.assert_eq(count_logs(calls, "warn", "attempt 1/3 in 1.0 s (layout-settled)"), 1)
			probe.fire()
			attempts[1].answer(false, "synthetic-loss")
			probe.expect("attempt", "arm:10.0")
			calls.input_source_callback("layout-c")
			settle_layout(calls)
			probe.expect("cancel:10.0", "arm:10.0")
		end)
	end)

	helpers.it("restarts nothing for a settled phase before the layout settled", function()
		with_lost_lease(false, function(calls, probe)
			calls.input_source_callback("layout-b")
			probe.take()
			calls.publish_phase("idle", nil)
			calls.publish_failed(TOKENS[1])
			probe.expect()
		end)
	end)

	helpers.it("holds back the recovery of a lease lost after it", function()
		fixture.with_remap({}, function(remap, calls)
			local probe = RecoveryProbe.attach()
			probe.hold_attempts(remap)
			calls.input_source_callback("layout-b")
			calls.publish_failed(TOKENS[1])
			probe.expect()
			settle_layout(calls)
			probe.expect("arm:1.0")
		end)
	end)

	for _, fault in ipairs({ "false", "raise" }) do
		helpers.it("stops again a timer that did not stop for it (" .. fault .. ")", function()
			with_lost_lease(false, function(calls, probe, attempts)
				probe.cancel_faults["1.0"] = fault
				calls.input_source_callback("layout-b")
				helpers.assert_eq(count_logs(calls, "error", "could not stop for layout settle"), 1)
				probe.fire(1.0, true)
				helpers.assert_eq(#attempts, 0)
				probe.cancel_faults = {}
				settle_layout(calls)
				probe.expect("cancel:1.0", "cancel:1.0", "arm:1.0")
			end)
		end)
	end

	helpers.it("ends the series when the switch went off before it settled", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local inputs = LeaseProbe.attach(calls)
			inputs.go_live(remap)
			local probe = RecoveryProbe.attach()
			calls.publish_failed(TOKENS[2])
			calls.input_source_callback("layout-b")
			probe.take()
			inputs.state.enabled = false
			settle_layout(calls)
			probe.expect()
			helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (integration-disabled)"), 1)
			inputs.state.enabled = true
			calls.publish_phase("idle", nil)
			probe.expect()
		end)
	end)
end)





-- ================================================
-- ================================================
-- ======= 2/ A Layout Change in an Attempt =======
-- ================================================
-- ================================================

--- Runs an attempt whose own lease is going live, then changes the layout.
local function change_while_resuming(arrange, check)
	with_lost_lease(false, function(calls, probe, attempts)
		local fences = {}
		package.loaded[LEASE].stop_exact = function(token, reason)
			fences[#fences + 1] = token .. ":" .. reason
			return true
		end
		probe.fire()
		attempts[1].arguments[2].owned_token = TOKENS[2]
		calls.phase, calls.current_token = "resuming", TOKENS[2]
		if arrange then arrange(calls, attempts[1].arguments[2], fences) end
		calls.input_source_callback("layout-b")
		check(calls, fences)
	end)
end

local FENCE = TOKENS[2] .. ":layout_changed_during_recovery_resume"

helpers.describe("a layout change during a recovery attempt", function()
	helpers.it("gives the attempt back when it settles after the answer", function()
		with_lost_lease(false, function(calls, probe, attempts)
			probe.fire()
			calls.input_source_callback("layout-b")
			attempts[1].answer(false, "layout-refresh-pending")
			probe.expect("attempt")
			settle_layout(calls)
			probe.expect("arm:1.0")
		end)
	end)

	helpers.it("gives the attempt back when it settles before the answer", function()
		with_lost_lease(false, function(calls, probe, attempts)
			probe.fire()
			calls.input_source_callback("layout-b")
			settle_layout(calls)
			probe.expect("attempt")
			attempts[1].answer(false, "layout-refresh-pending")
			probe.expect("arm:1.0")
			-- Only that attempt was given back.
			probe.fire()
			attempts[2].answer(false, "synthetic-loss")
			probe.expect("attempt", "arm:10.0")
		end)
	end)

	helpers.it("fences the replacement that is going live", function()
		change_while_resuming(nil, function(calls, fences)
			helpers.assert_eq(table.concat(fences, " "), FENCE)
			helpers.assert_eq(count_logs(calls, "warn", "fencing recovery generation " .. TOKENS[2]), 1)
			helpers.assert_eq(count_logs(calls, "error", ""), 0)
		end)
	end)

	helpers.it("fences it too when nobody can say whether it is", function()
		change_while_resuming(function(calls) calls.status_failures_remaining = 1 end, function(_, fences)
			helpers.assert_eq(table.concat(fences, " "), FENCE)
		end)
	end)

	for _, case in ipairs({
		{ "is not going live", function(calls) calls.phase = "starting" end },
		{ "is another one", function(calls) calls.current_token = TOKENS[3] end },
		{ "cannot be named", function() package.loaded[LEASE].status = function() return "resuming", nil end end },
		{ "does not exist yet", function(calls, recovery)
			recovery.owned_token, calls.current_token = nil, nil
		end },
	}) do
		helpers.it("fences nothing when the replacement " .. case[1], function()
			change_while_resuming(case[2], function(_, fences) helpers.assert_eq(#fences, 0) end)
		end)
	end

	for _, fault in ipairs({ "raise", "false" }) do
		helpers.it("reports a replacement that cannot be fenced (" .. fault .. ")", function()
			change_while_resuming(function()
				package.loaded[LEASE].stop_exact = function()
					if fault == "raise" then error("synthetic-fence-failure") end
					return false
				end
			end, function(calls)
				helpers.assert_eq(count_logs(calls, "error", "could not be fenced after a layout change: "
					.. (fault == "false" and "false" or "")), 1)
				helpers.assert_eq(count_logs(calls, "error", "synthetic-fence-failure"), fault == "raise" and 1 or 0)
				helpers.assert_eq(count_logs(calls, "warn", "fencing recovery generation"), 0)
			end)
		end)
	end
end)

helpers.describe("a layout change during a recovery attempt", function()
	helpers.it("leaves alone the lease of an attempt that already failed", function()
		with_lost_lease(false, function(calls, probe, attempts)
			local fences = 0
			package.loaded[LEASE].stop_exact = function() fences = fences + 1 return true end
			probe.fire()
			attempts[1].arguments[2].owned_token = TOKENS[2]
			attempts[1].answer(false, "synthetic-loss")
			calls.phase, calls.current_token = "resuming", TOKENS[2]
			calls.input_source_callback("layout-b")
			helpers.assert_eq(fences, 0)
			probe.expect("attempt", "arm:10.0", "cancel:10.0")
		end)
	end)
end)





-- ===============================================================
-- ===============================================================
-- ======= 3/ A Layout Change Before the Guardian's Answer =======
-- ===============================================================
-- ===============================================================

helpers.describe("a layout change while the guardian is asked", function()
	for _, status in ipairs({ "ready", "unavailable" }) do
		helpers.it("asks it again once the layout settled (" .. status .. ")", function()
			with_lost_lease(true, function(calls, probe)
				calls.input_source_callback("layout-b")
				calls.deliver_guardian_probe(status)
				probe.expect("cancel:2.0")
				settle_layout(calls)
				probe.expect("ask:probe", "arm:2.0")
				calls.deliver_guardian_probe("ready")
				probe.expect("cancel:2.0", "arm:1.0")
			end)
		end)

		helpers.it("gives back the attempt that asked (" .. status .. ")", function()
			with_lost_lease(true, function(calls, probe, attempts)
				calls.deliver_guardian_probe("ready")
				probe.fire(1.0)
				probe.expect("cancel:2.0", "arm:1.0", "ask:probe", "arm:2.0")
				calls.input_source_callback("layout-b")
				calls.deliver_guardian_probe(status)
				probe.expect("cancel:2.0")
				helpers.assert_eq(#attempts, 0, "the old layout's keys must not be read")
				settle_layout(calls)
				calls.deliver_guardian_probe("ready")
				probe.expect("ask:probe", "arm:2.0", "cancel:2.0", "arm:1.0")
			end)
		end)
	end

	helpers.it("gives back an attempt the guardian refused", function()
		with_lost_lease(true, function(calls, probe, attempts)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			probe.take()
			calls.deliver_guardian_probe("unavailable")
			probe.expect("cancel:2.0", "arm:3.0")
			probe.fire()
			calls.deliver_guardian_probe("ready")
			probe.expect("ask:probe", "arm:2.0", "cancel:2.0", "arm:1.0")
			helpers.assert_eq(count_logs(calls, "warn", "(guardian-ready)"), 1)
			helpers.assert_eq(count_logs(calls, "info", "guardian became ready"), 1)
			probe.fire()
			calls.deliver_guardian_probe("ready")
			probe.expect("ask:probe", "arm:2.0", "cancel:2.0", "attempt")
			helpers.assert_eq(#attempts, 1)
		end)
	end)

	helpers.it("ignores a wait timer the layout already canceled", function()
		with_lost_lease(true, function(calls, probe)
			calls.deliver_guardian_probe("unavailable")
			calls.input_source_callback("layout-b")
			probe.expect("cancel:2.0", "arm:3.0", "cancel:3.0")
			probe.fire(3.0, true)
			probe.expect()
		end)
	end)
end)
