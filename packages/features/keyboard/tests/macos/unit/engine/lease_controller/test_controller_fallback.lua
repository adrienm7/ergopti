--- tests/unit/keyboard/engine/lease_controller/test_controller_fallback.lua

--- ==============================================================================
--- MODULE: Lease Controller Fallback Revocation
--- DESCRIPTION:
--- A generation that failed is revoked by a detached helper, three attempts at
--- most. Its callers hear the outcome, and an unproven fence keeps the lease shut.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

local REVOKER = "/helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A"

--- Fails a live generation whose stop and pause are still awaited.
--- @param rig table
--- @param controller table
local function fail_with_callers(rig, controller)
	rig:ready()
	controller.pause(rig:client("paused"))
	rig.tasks[1].out("HELLO\n")
	controller.stop("disabled", rig:client("stopped"))
end





helpers.describe("lease controller fallback attempts", function()
	helpers.it("retries a helper that cannot revoke, then keeps the fence shut", function()
		for _, case in ipairs({
			{ "exits", function(rig, task) task.exit(9, "", "cli missing") end, "exit 9 | cli missing", nil },
			{ "is refused", nil, "inode changed", function(rig) rig.helper_error = "inode changed" end },
			{ "is not constructed", nil, "task construction failed",
				function(rig) rig.spawn_answers = { false } end, true },
			{ "does not start", nil, "retrying", function(rig) rig.start_answers = { false } end, true },
			{ "raises at its start", nil, "retrying", function(rig) rig.start_answers = { "raise" } end, true },
			{ "answers nothing at its start", nil, "retrying", function(rig) rig.start_answers = { "nothing" } end, true },
		}) do
			Rig.run_ready(function(rig, controller)
				local prepare = case[4] or function() end
				rig:ready()
				prepare(rig)
				rig.tasks[1].out("HELLO\n")
				for attempt = 1, 3 do
					if case[2] then
						rig:forget()
						case[2](rig, rig.tasks[attempt + 1])
					end
					local kept = {}
					for _, event in ipairs(rig.trace) do
						if event.log == "error" or (event.text or ""):find("^after 1s") then kept[#kept + 1] = event end
					end
					rig.trace = kept
					local expected = { "error | A | " .. case[3] }
					if attempt == 1 and not case[2] then table.insert(expected, 1, "error | A | HELLO") end
					expected[#expected + 1] = attempt < 3 and "after 1s"
						or "error | A | 3 attempt(s) | fallback-retry-exhausted"
					rig:expect("attempt " .. attempt .. " of a helper that " .. case[1], expected)
					if attempt < 3 then
						prepare(rig)
						if case[2] then rig:forget() end
						rig:fire(1)
					end
				end
				local phase, snapshot = controller.status()
				helpers.assert_eq(phase, "fencing")
				helpers.assert_eq(snapshot.fallback_attempts, 3)
				helpers.assert_eq(snapshot.fallback_exhausted, true)
				helpers.assert_eq(snapshot.fallback_exhausted_reason, "fallback-retry-exhausted")
			end)
		end
	end)
end)





helpers.describe("lease controller fallback outcome", function()
	helpers.it("spawns the same exact revoker again and stops at its success", function()
		Rig.run_ready(function(rig, controller)
			fail_with_callers(rig, controller)
			rig:forget()
			rig.tasks[2].exit(1, "", "busy")
			rig:expect("the first attempt", {
				"error | A | exit 1 | busy",
				"after 1s",
			})
			rig:fire(1)
			rig:expect("the second attempt names the same variables", {
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 3 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
			})
			rig.tasks[3].exit(0, "", "")
			rig:expect("its success settles every caller", {
				"info | A",
				"lease.phase -> phase idle nil",
				"lease.command -> paused false unknown watchdog protocol line: HELLO",
				"lease.stop -> stopped true fallback-revoked",
			})
			rig.tasks[3].exit(1, "", "again")
			rig:expect("a second exit is ignored", {})
			helpers.assert_eq(controller.token(), Rig.TOKENS.B, "a proven fence allows a new lease")
		end)
	end)

	helpers.it("answers every caller when the attempts are exhausted", function()
		Rig.run_ready(function(rig, controller)
			fail_with_callers(rig, controller)
			for attempt = 2, 3 do
				rig.tasks[attempt].exit(1, "", "busy")
				rig:fire(1)
			end
			rig:forget()
			rig.tasks[4].exit(1, "", "busy")
			rig:expect("the callers do not wait for a tool that is gone", {
				"error | A | exit 1 | busy",
				"error | A | 3 attempt(s) | fallback-retry-exhausted",
				"lease.command -> paused false unknown watchdog protocol line: HELLO",
				"lease.stop -> stopped false fallback-retry-exhausted",
			})
			rig.tasks[4].exit(0, "", "")
			rig:expect("a success after the verdict is not believed", {})
			rig:call("stop", "disabled", rig:client("late"))
			rig:expect("a later stop hears the same reason", {
				"lease.stop -> late false fallback-retry-exhausted",
				"stop = true",
			})
			rig:call("token")
			rig:status()
			rig:expect("no lease over unproven variables", {
				"error | Cannot allocate a replacement lease while failed",
				"token = nil",
				"status fencing activation_blocked=true fallback_attempts=3 fallback_exhausted=true fallback_exhausted_reason=fallback-retry-exhausted mode=ergopti_mode_A phase=fencing revoked=ergopti_revoked_A token=A",
			})
			rig.tasks[1].exit(0, "", "")
			rig:expect("the worker's exit starts no fourth attempt", {
				"info | A | exit 0 | awaiting final STOPPED chunk",
			})
		end)
	end)
end)





helpers.describe("lease controller fallback retry refused", function()
	helpers.it("ends the series when a retry cannot be armed", function()
		for _, case in ipairs({
			{ "uncommitted", "invalid handle", true }, { "spent", "invalid handle", true },
			{ "early", "invalid handle", true }, { "text", "invalid handle", false },
			{ "raise", "timer port raised", false },
		}) do
			Rig.run_ready(function(rig, controller)
				fail_with_callers(rig, controller)
				rig:forget()
				rig.timer_faults["after 1s"] = case[1]
				rig.tasks[2].exit(1, "", "busy")
				local expected = { "error | A | exit 1 | busy", "after 1s" }
				if case[3] then expected[#expected + 1] = "cancel 1s" end
				for _, line in ipairs({
					"error | A | " .. case[2], "error | A | 1 attempt(s) | fallback-retry-unavailable",
					"lease.command -> paused false unknown watchdog protocol line: HELLO",
					"lease.stop -> stopped false fallback-retry-unavailable",
				}) do expected[#expected + 1] = line end
				rig:expect("a retry timer that is " .. case[1], expected)
				rig:call("stop", rig:client("late"))
				rig:expect("the reason is kept", {
					"lease.stop -> late false fallback-retry-unavailable", "stop = true",
				})
			end)
		end
	end)
end)





helpers.describe("lease controller fallback and stops", function()
	helpers.it("cancels the pending retry when STOPPED arrives after all", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig.tasks[1].exit(0, "", "")
			rig.tasks[2].exit(1, "", "busy")
			rig:forget()
			rig.tasks[1].out("STOPPED\n")
			rig:expect("the worker had fenced itself", {
				"cancel 7s",
				"cancel 1s",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
			})
			rig:timer(1, true).fire()
			rig:expect("no revoker follows", {})
		end)
	end)

	helpers.it("starts one retry for an exit that arrives during the wait", function()
		Rig.run_ready(function(rig, controller)
			fail_with_callers(rig, controller)
			rig.tasks[2].exit(1, "", "busy")
			rig:forget()
			rig.tasks[1].exit(0, "", "")
			rig:expect("the attempt in progress stands", {
				"info | A | exit 0 | awaiting final STOPPED chunk",
			})
			rig:fire(1)
			rig:expect("the retry", { "warn | A", "spawn 3 " .. REVOKER })
		end)
	end)
end)





helpers.describe("lease controller fallback beside other failures", function()
	helpers.it("fails a stop over one unproven and one stopped generation", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("first", rig:client("first"))
			rig:ready()
			controller.stop("second", rig:client("both"))
			rig.tasks[1].exit(0, "", "")
			rig.timer_faults["after 1s"] = "uncommitted"
			rig:forget()
			rig.tasks[3].exit(1, "", "busy")
			rig:expect("the first stop fails, the second still waits", {
				"error | A | exit 1 | busy",
				"after 1s",
				"cancel 1s",
				"error | A | invalid handle",
				"error | A | 1 attempt(s) | fallback-retry-unavailable",
				"lease.stop -> first false fallback-retry-unavailable",
			})
			rig:call("stop", "third", rig:client("third"))
			rig.tasks[2].out("STOPPED\n")
			rig:expect("neither stop may claim a complete fence", {
				"stop = true",
				"cancel 7s",
				"close 2",
				"lease.phase -> phase stopping B",
				"lease.stop -> third false fallback-retry-unavailable",
				"lease.stop -> both false fallback-retry-unavailable",
			})
			rig:status()
			rig:expect("the unproven generation is still named", {
				"status stopping fallback_attempts=1 fallback_exhausted=true fallback_exhausted_reason=fallback-retry-unavailable mode=ergopti_mode_A phase=stopping revoked=ergopti_revoked_A token=A",
			})
		end)
	end)

	helpers.it("reports what else failed around a fence", function()
		for _, refusal in ipairs({ false, "raise", "nothing" }) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:forget()
				rig.close_answers = { refusal }
				rig.memory_answers = { "raise" }
				rig.tasks[1].out("HELLO\n")
				rig:expect("the fence itself goes on", {
					"cancel 5s", "lease.phase -> phase fencing A", "error | A | HELLO",
					"exposure a Karabiner lease fence that switched Ergopti's rules off",
					"counted unknown watchdog protocol line: HELLO",
					"memory of it", "warn | free memory | port raised",
					"warn | A | HELLO", "spawn 2 " .. REVOKER, "close 1",
					"error | A | close | " .. (refusal == "raise" and "port raised" or refusal == false and "false" or "nil"),
				})
			end)
		end
	end)

	helpers.it("notes no exposure for a lease that never switched a rule on", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig:forget()
			rig.tasks[1].out("HELLO\n")
			rig:expect("no key could be lost", {
				"cancel 11.5s",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)
