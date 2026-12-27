--- tests/unit/keyboard/engine/guardian_recovery/test_guardian_wait_reentry.lua

--- ==============================================================================
--- MODULE: Guardian Wait Reentry
--- DESCRIPTION:
--- A rebuild that waits for the guardian meets another request, a new layout or
--- its own cancellation. What the engine answers, takes up and leaves alone must
--- not depend on which of them it was still handling.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

--- Runs a body over an engine whose guardian answers when the test says so.
local function with_guardian(phase, body)
	fixture.with_remap({
		initial_phase = phase, guardian_status = "ready", guardian_probe_deferred = true,
	}, function(remap, calls)
		body(remap, calls, RecoveryProbe.attach())
	end)
end

--- Returns a callback and the list of the reasons it was given.
local function recorder()
	local reasons = {}
	return function(ok, reason) reasons[#reasons + 1] = tostring(ok) .. ":" .. tostring(reason) end, reasons
end





-- ========================================
-- ========================================
-- ======= 1/ A Rebuild Turned Down =======
-- ========================================
-- ========================================

helpers.describe("a rebuild that can neither ask the guardian nor wait", function()
	for _, case in ipairs({
		{ "refused", { "refused" }, {} }, { "raising", { "raise" }, {} }, { "unbounded", {}, { "raise" } },
	}) do
		helpers.it("is not accepted (" .. case[1] .. " question)", function()
			with_guardian("idle", function(remap, _, probe)
				local on_done, reasons = recorder()
				probe.ask_faults, probe.arm_faults = case[2], case[3]
				for _ = 1, 3 do probe.arm_faults[#probe.arm_faults + 1] = "raise" end
				helpers.assert_eq(remap.regenerate(on_done), false)
				helpers.assert_eq(table.concat(reasons, " "), "false:guardian-status-timer-unavailable")
			end)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ A Layout Meanwhile =======
-- =====================================
-- =====================================

helpers.describe("a layout change while a rebuild waits for the approval", function()
	helpers.it("reaches the shortcuts although a second rebuild joined the first", function()
		with_guardian("idle", function(remap, calls)
			local on_first, first = recorder()
			local on_second, second = recorder()
			remap.regenerate(on_first)
			calls.deliver_guardian_probe("requires_approval")
			calls.input_source_callback("layout-b")
			helpers.assert_eq(remap.regenerate(on_second), true)
			helpers.assert_true(calls.latest_layout_timer():fire())
			helpers.assert_eq(count_logs(calls, "info", "joined the one waiting for its guardian proof"), 1)

			helpers.assert_eq(calls.rebinds, 0)
			helpers.assert_true(calls.latest_layout_timer():fire(), "the layout still has a turn to come")
			helpers.assert_eq(calls.rebinds, 1, "the shortcuts follow the layout without the approval")
			helpers.assert_eq(#first + #second, 0, "both rebuilds still wait")
		end)
	end)

	helpers.it("does not restart a recovery that gave up waiting", function()
		with_guardian("active", function(_, calls, probe)
			calls.publish_failed(TOKENS[1])
			probe.arm_faults = { "raise", "raise", "raise" }
			calls.deliver_guardian_probe("unavailable")
			helpers.assert_eq(count_logs(calls, "error", "could not arm guardian-status polling"), 1)
			probe.take()
			calls.input_source_callback("layout-b")
			helpers.assert_true(calls.latest_layout_timer():fire())
			probe.expect()
		end)
	end)
end)

helpers.describe("a layout change that fences a lease already announced lost", function()
	helpers.it("starts no recovery before that layout settled", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = RecoveryProbe.attach()
			remap.regenerate()
			calls.deliver_ready()
			calls.ke_variables_recovery_observer(calls.current_token, "writer-timeout")
			probe.take()
			-- The fence settles inside the layout event itself.
			calls.input_source_callback("layout-b")
			helpers.assert_eq(calls.phase, "idle")
			probe.expect()
			helpers.assert_eq(count_logs(calls, "warn", "fresh-generation recovery"), 0)
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 3/ A Rebuild From an Answer =======
-- ===========================================
-- ===========================================

helpers.describe("a rebuild asked from the answer of a canceled one", function()
	helpers.it("waits on its own, and the others hear why theirs ended", function()
		with_guardian("idle", function(remap, calls, probe)
			local on_first, first = recorder()
			local on_again, again = recorder()
			remap.regenerate(on_first)
			local edits = 0
			helpers.assert_eq(remap.reset_to_defaults(function(ok)
				helpers.assert_eq(ok, true)
				edits = edits + 1
				helpers.assert_eq(remap.regenerate(on_again), true)
			end), true)
			probe.expect("ask:probe", "arm:2.0")
			remap.pause()
			helpers.assert_eq(edits, 1)
			helpers.assert_eq(table.concat(first, " "), "false:script-pause-requested")
			helpers.assert_eq(#again, 0)
			probe.expect("cancel:2.0", "give-up", "ask:probe", "arm:2.0")
			calls.deliver_guardian_probe("ready")
			helpers.assert_eq(calls.builds, 1)
		end)
	end)
end)
