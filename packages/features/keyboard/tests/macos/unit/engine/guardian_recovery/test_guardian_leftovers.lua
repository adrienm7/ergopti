--- tests/unit/keyboard/engine/guardian_recovery/test_guardian_leftovers.lua

--- ==============================================================================
--- MODULE: Guardian Leftovers
--- DESCRIPTION:
--- Two failures in a row while the guardian is asked: a helper or a timer that
--- also refuses to stop is named, kept and tried again before the next one, and
--- no teardown succeeds over it. Nothing recovers during a shutdown, and an
--- attempt the guardian refused is given back once, whichever attempt it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local LeaseProbe = require("tests.support.keyboard.lease_inputs_probe")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local LEASE = "keyboard.adapters.karabiner.lease_controller"
local PACING = "keyboard.adapters.runtime.deploy_pacing"

-- Who asks, and how the log names their question, its deadline and its wait.
local ASKERS = {
	{
		name = "a recovery", proceeds = "arm:1.0",
		ask = function(_, calls) calls.publish_failed(TOKENS[1]) end,
		timed_out = "guardian-status probe timed out", unbounded = "guardian-status timeout could not arm",
		deadline = "guardian status probe timeout timer rollback", wait = "guardian status poll timer rollback",
	},
	{
		name = "a rebuild", proceeds = "attempt",
		ask = function(remap) return remap.regenerate() end,
		timed_out = "regeneration guardian probe timed out", unbounded = "regeneration guardian timeout could not arm",
		deadline = "regeneration guardian probe timeout timer rollback", wait = "guardian readiness poll timer rollback",
	},
}

--- Runs a body over an asked guardian; the attempts are held.
local function with_question(asker, arrange, body)
	fixture.with_remap({ guardian_status = "ready", guardian_probe_deferred = true }, function(remap, calls)
		local probe = RecoveryProbe.attach()
		arrange(probe)
		local regenerate = remap.regenerate
		local attempts = probe.hold_attempts(remap)
		local accepted = asker.ask({ regenerate = regenerate }, calls)
		body(calls, probe, remap, attempts, accepted)
	end)
end

--- Leaves the doubles as they are.
local function nothing() end





-- ========================================
-- ========================================
-- ======= 1/ Two Failures in a Row =======
-- ========================================
-- ========================================

--- Cases of a helper that will not stop.
local function describe_helpers(asker)
	helpers.describe("a guardian helper of " .. asker.name .. " that will not stop", function()
		helpers.it("is what the next wait is for", function()
			with_question(asker, function(probe) probe.give_up_fault = "false" end, function(calls, probe)
				probe.fire()
				probe.fire(3.0)
				helpers.assert_eq(count_logs(calls, "debug", "previous-probe-termination-pending"), 1)
			end)
		end)

		helpers.it("is named when its time was up", function()
			with_question(asker, function(probe) probe.give_up_fault = "false" end, function(calls, probe)
				probe.fire()
				helpers.assert_eq(count_logs(calls, "error", asker.timed_out), 1)
			end)
		end)

		helpers.it("is named when its time could not be bounded", function()
			with_question(asker, function(probe)
				probe.give_up_fault, probe.arm_faults = "false", { "raise" }
			end, function(calls)
				helpers.assert_eq(count_logs(calls, "error", asker.unbounded), 1)
			end)
		end)

		helpers.it("is not taken for stopped when it has no way to stop", function()
			with_question(asker, function(probe) probe.ask_faults = { "endless" } end, function(calls, probe, remap)
				probe.take()
				calls.publish_phase("idle", nil)
				remap.pause()
				helpers.assert_true(count_logs(calls, "error", ": false.") >= 1)
				helpers.assert_eq(count_logs(calls, "error", "guardian"), count_logs(calls, "error", ": false."),
					"every report says the helper did not stop, none that the attempt broke")
				helpers.assert_eq(remap.teardown_local(), false)
			end)
		end)

		helpers.it("is not taken for stopped at its deadline either", function()
			with_question(asker, function(probe) probe.ask_faults = { "endless" } end, function(calls, probe)
				probe.fire()
				helpers.assert_eq(count_logs(calls, "error", "retained for termination retry: false."), 1)
			end)
		end)
	end)
end

--- Cases of a timer that will not stop.
local function describe_timers(asker)
	helpers.describe("a guardian timer of " .. asker.name .. " that will not stop", function()
		helpers.it("is named when it was the deadline", function()
			with_question(asker, function(probe)
				probe.arm_faults, probe.cancel_faults["2.0"] = { "uncommitted" }, "false"
			end, function(calls, probe)
				-- Its retry comes before the next timer.
				probe.expect("ask:probe", "arm:2.0", "cancel:2.0", "give-up", "cancel:2.0", "arm:3.0")
				helpers.assert_eq(count_logs(calls, "error", asker.deadline), 1)
			end)
		end)

		helpers.it("is named when it was the wait", function()
			with_question(asker, nothing, function(calls, probe)
				probe.take()
				probe.arm_faults, probe.cancel_faults["3.0"] = { "uncommitted" }, "false"
				calls.deliver_guardian_probe("unavailable")
				probe.expect("cancel:2.0", "arm:3.0", "cancel:3.0", "cancel:3.0", "arm:3.0")
				helpers.assert_eq(count_logs(calls, "error", asker.wait), 1)
			end)
		end)

		helpers.it("is stopped again before the next wait", function()
			with_question(asker, nothing, function(calls, probe)
				probe.take()
				probe.cancel_faults["2.0"] = "false"
				calls.deliver_guardian_probe("unavailable")
				probe.expect("cancel:2.0", "cancel:2.0", "arm:3.0")
			end)
		end)

		helpers.it("is not stopped twice once it ran", function()
			with_question(asker, nothing, function(_, probe)
				probe.take()
				probe.fire()
				probe.expect("give-up", "arm:3.0")
				probe.fire()
				probe.expect("ask:probe", "arm:2.0")
			end)
		end)
	end)
end

for _, asker in ipairs(ASKERS) do
	describe_helpers(asker)
	describe_timers(asker)
end

helpers.describe("a teardown while a recovery asks", function()
	-- A resource that refuses once, then stops: the first teardown must still say no.
	for _, case in ipairs({
		{ "helper", function(probe) probe.give_up_fault = "false" end },
		{ "deadline", function(probe) probe.cancel_faults["2.0"] = "false" end },
	}) do
		helpers.it("fails on the first refusal of its " .. case[1], function()
			with_question(ASKERS[1], nothing, function(calls, probe, remap)
				calls.phase = "idle"
				case[2](probe)
				helpers.assert_eq(remap.teardown_local(), false)
				probe.give_up_fault, probe.cancel_faults = nil, {}
				helpers.assert_eq(remap.teardown_local(), true)
			end)
		end)
	end
end)

helpers.describe("a rebuild that waits for the guardian", function()
	for _, fault in ipairs({ "raise", "nil", "refused" }) do
		helpers.it("stays accepted when its question breaks (" .. fault .. ")", function()
			with_question(ASKERS[2], function(probe) probe.ask_faults = { fault } end,
				function(_, _, _, _, accepted) helpers.assert_eq(accepted, true) end)
		end)
	end

	helpers.it("stays accepted when its question cannot be bounded or was answered at once", function()
		with_question(ASKERS[2], function(probe) probe.arm_faults = { "raise" } end,
			function(_, _, _, _, accepted) helpers.assert_eq(accepted, true) end)
		fixture.with_remap({ guardian_status = "ready", guardian_probe_default_status = "unavailable" }, function(remap)
			helpers.assert_eq(remap.regenerate(), true)
		end)
	end)

	helpers.it("stays accepted, and waits, behind a helper that will not stop", function()
		fixture.with_remap({ guardian_status = "ready", guardian_probe_deferred = true }, function(remap, calls)
			local probe = RecoveryProbe.attach()
			probe.give_up_fault = "false"
			calls.publish_failed(TOKENS[1])
			remap.pause()
			probe.take()
			helpers.assert_eq(remap.regenerate(), true)
			probe.expect("give-up", "arm:3.0")
			helpers.assert_eq(count_logs(calls, "debug", "previous-probe-termination-pending"), 1)
		end)
	end)

	helpers.it("is refused, with its reason, when nothing can make it wait", function()
		fixture.with_remap({ guardian_status = "ready", guardian_probe_deferred = true }, function(remap, calls)
			local probe, reasons = RecoveryProbe.attach(), {}
			probe.give_up_fault = "false"
			calls.publish_failed(TOKENS[1])
			remap.pause()
			probe.arm_faults = { "raise", "raise", "raise" }
			helpers.assert_eq(remap.regenerate(function(_, reason) reasons[#reasons + 1] = reason end), false)
			helpers.assert_eq(table.concat(reasons, " "), "guardian-status-timer-unavailable")
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 2/ No Recovery Meanwhile =======
-- ========================================
-- ========================================

helpers.describe("a lease lost while Ergopti lets go of it", function()
	--- Loses a lease whose stop is still pending.
	local function lose_during(ask, reason)
		fixture.with_remap({}, function(remap, calls)
			local probe = RecoveryProbe.attach()
			package.loaded[LEASE].stop = function() return true end
			ask(remap)
			probe.take()
			calls.publish_failed(TOKENS[1])
			probe.expect()
			helpers.assert_true(count_logs(calls, "warn", "fresh-generation recovery") == 0, reason)
		end)
	end

	helpers.it("is not recovered during a shutdown", function()
		lose_during(function(remap) remap.revoke("synthetic-reload") end, "shutdown-in-progress")
	end)

	helpers.it("is not recovered while the switch goes off", function()
		lose_during(function(remap) remap.set_enabled(false) end, "enabled-transition-in-progress")
	end)
end)

helpers.describe("a recovery whose switch goes off while the guardian is asked", function()
	--- Loses a live lease, its guardian answering when the test says so.
	local function with_loss(body)
		local options = { initial_phase = "idle", guardian_status = "ready" }
		fixture.with_remap(options, function(remap, calls)
			local inputs = LeaseProbe.attach(calls)
			inputs.go_live(remap)
			options.guardian_probe_deferred = true
			local probe = RecoveryProbe.attach()
			calls.publish_failed(TOKENS[2])
			body(calls, probe, inputs.state)
		end)
	end

	helpers.it("ends with the answer", function()
		for _, status in ipairs({ "ready", "unavailable" }) do
			with_loss(function(calls, probe, state)
				probe.take()
				state.enabled = false
				calls.deliver_guardian_probe(status)
				probe.expect("cancel:2.0")
				helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (integration-disabled)"), 1)
			end)
		end
	end)

	helpers.it("ends with the next question", function()
		with_loss(function(calls, probe, state)
			calls.deliver_guardian_probe("unavailable")
			probe.take()
			state.enabled = false
			probe.fire()
			probe.expect()
			helpers.assert_eq(count_logs(calls, "debug", "auto-recovery (integration-disabled)"), 1)
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 3/ An Attempt Given Back =======
-- ========================================
-- ========================================

helpers.describe("the second attempt of a recovery", function()
	--- Brings a series to its second attempt, which is asking the guardian.
	local function with_second_attempt(body)
		with_question(ASKERS[1], nothing, function(calls, probe, _, attempts)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			calls.deliver_guardian_probe("ready")
			attempts[1].answer(false, "synthetic-loss")
			probe.fire(10.0)
			probe.take()
			body(calls, probe, attempts)
		end)
	end

	helpers.it("stays the second when the guardian refuses it", function()
		with_second_attempt(function(calls, probe)
			calls.deliver_guardian_probe("unavailable")
			probe.fire(3.0)
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", "arm:3.0", "ask:probe", "arm:2.0", "cancel:2.0", "arm:10.0")
		end)
	end)

	helpers.it("stays the second when a layout change comes first", function()
		with_second_attempt(function(calls, probe)
			calls.input_source_callback("layout-b")
			calls.deliver_guardian_probe("ready")
			calls.latest_layout_timer():fire()
			-- This question belongs to no attempt: its refusal gives none back.
			calls.deliver_guardian_probe("unavailable")
			probe.fire(3.0)
			calls.deliver_guardian_probe("ready")
			local seen = probe.take()
			helpers.assert_eq(seen[#seen], "arm:10.0")
		end)
	end)

	helpers.it("stays the second when a layout change interrupts it", function()
		with_second_attempt(function(calls, probe, attempts)
			calls.deliver_guardian_probe("ready")
			calls.input_source_callback("layout-b")
			calls.latest_layout_timer():fire()
			attempts[2].answer(false, "layout-refresh-pending")
			probe.expect("cancel:2.0", "attempt", "arm:10.0")
		end)
	end)

	helpers.it("stays the second when it breaks right after the answer", function()
		with_second_attempt(function(calls, probe)
			local pacing = require(PACING)
			local recheck_after = pacing.recheck_after
			pacing.recheck_after = function() error("synthetic-pacing-failure") end
			calls.deliver_guardian_probe("ready")
			pacing.recheck_after = recheck_after
			probe.expect("cancel:2.0", "arm:3.0")
			helpers.assert_eq(count_logs(calls, "error", "ready continuation failed"), 1)
			helpers.assert_eq(count_logs(calls, "debug", "ready-continuation-failed"), 1)
			probe.fire()
			calls.deliver_guardian_probe("ready")
			probe.expect("ask:probe", "arm:2.0", "cancel:2.0", "arm:10.0")
		end)
	end)

	helpers.it("warns again when the guardian it trusted is gone", function()
		with_question(ASKERS[1], nothing, function(calls, probe)
			calls.deliver_guardian_probe("unavailable")
			probe.fire(3.0)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			calls.deliver_guardian_probe("unavailable")
			helpers.assert_eq(count_logs(calls, "warn", "recovery remains fail-closed"), 2)
		end)
	end)
end)

helpers.describe("a recovery step that breaks in its timer", function()
	--- Breaks the step that decides whether to wait for the typist.
	local function break_pacing(delay, arrange, label)
		fixture.with_remap({ input_idle_seconds = 0.1 }, function(remap, calls)
			local probe = RecoveryProbe.attach()
			probe.hold_attempts(remap)
			calls.publish_failed(TOKENS[1])
			arrange(probe)
			require(PACING).recheck_after = function() error("synthetic-pacing-failure") end
			probe.fire(delay)
			helpers.assert_eq(count_logs(calls, "error", label), 1)
		end)
	end

	helpers.it("is reported by its name", function()
		break_pacing(1.0, nothing, "auto-recovery timer failed")
		break_pacing(0.25, function(probe) probe.fire(1.0) end, "typing deferral failed")
	end)

	helpers.it("names a typing wait that will not stop", function()
		fixture.with_remap({ input_idle_seconds = 0.1 }, function(remap, calls)
			local probe = RecoveryProbe.attach()
			probe.hold_attempts(remap)
			calls.publish_failed(TOKENS[1])
			probe.arm_faults, probe.cancel_faults["0.25"] = { "uncommitted" }, "false"
			probe.fire()
			helpers.assert_eq(count_logs(calls, "error", "deploy typing deferral timer rollback failed"), 1)
		end)
	end)
end)

helpers.describe("the first attempt of a recovery", function()
	helpers.it("stays the first when it breaks right after the answer", function()
		with_question(ASKERS[1], nothing, function(calls, probe)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			local pacing = require(PACING)
			local recheck_after = pacing.recheck_after
			pacing.recheck_after = function() error("synthetic-pacing-failure") end
			calls.deliver_guardian_probe("ready")
			pacing.recheck_after = recheck_after
			probe.fire(3.0)
			probe.take()
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", "arm:1.0")
		end)
	end)
end)

helpers.describe("the warning about a guardian that is not ready", function()
	for asker, first in pairs({ [ASKERS[1]] = "unexpected-worker-loss", [ASKERS[2]] = "regeneration-preflight" }) do
		helpers.it("says why " .. asker.name .. " asked", function()
			with_question(asker, nothing, function(calls, probe)
				calls.deliver_guardian_probe("unavailable")
				helpers.assert_eq(count_logs(calls, "warn", "status 'unavailable' (" .. first .. ")"), 1)
				probe.fire(3.0)
				calls.deliver_guardian_probe("requires_approval")
				helpers.assert_eq(count_logs(calls, "warn", "status 'requires_approval' (guardian-status-poll)"), 1)
			end)
		end)
	end

	helpers.it("says that a recovery attempt asked", function()
		with_question(ASKERS[1], nothing, function(calls, probe)
			calls.deliver_guardian_probe("ready")
			probe.fire(1.0)
			calls.deliver_guardian_probe("unavailable")
			helpers.assert_eq(count_logs(calls, "warn", "status 'unavailable' (recovery-attempt)"), 1)
		end)
	end)
end)

helpers.describe("a settings edit whose build already runs", function()
	helpers.it("refuses a reload instead of being called saved", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local edit, revoked = {}, {}
			helpers.assert_eq(remap.reset_to_defaults(function(ok) edit[#edit + 1] = ok end), true)
			helpers.assert_eq(calls.builds, 1)
			helpers.assert_eq(remap.revoke("synthetic-reload", function(ok, reason)
				revoked[#revoked + 1] = tostring(ok) .. ":" .. tostring(reason)
			end), false)
			helpers.assert_eq(table.concat(revoked, " "), "false:bulk-settings-recovery-pending")
			helpers.assert_eq(#edit, 0)
		end)
	end)
end)
