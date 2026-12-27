--- tests/unit/keyboard/engine/lease_controller/test_controller_heartbeat.lua

--- ==============================================================================
--- MODULE: Lease Controller Heartbeat
--- DESCRIPTION:
--- One numbered ping at a time keeps the worker alive. A transport failure is
--- retried once, a second one in a row ends the generation, and a pause or resume
--- never overlaps a ping.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller heartbeat", function()
	helpers.it("sends one numbered ping per interval and waits for its answer", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig:fire(5)
			rig:expect("the first tick", {
				"write 1 PING 1\\n",
				"after 4.5s",
			})
			rig:call("refresh_liveness")
			rig:fire(5)
			rig:expect("an unanswered ping already renews the lease", {
				"refresh_liveness = true",
			})
			rig.tasks[1].out("PONG 1\n")
			rig:fire(5)
			rig.tasks[1].out("PONG 2\n")
			rig:expect("the second tick", {
				"cancel 4.5s",
				"write 1 PING 2\\n",
				"after 4.5s",
				"cancel 4.5s",
			})
		end)
	end)

	helpers.it("renews a live lease at once after a wake", function()
		Rig.run_ready(function(rig, controller)
			rig:call("refresh_liveness")
			rig:expect("nothing to renew", {
				"info | No live Karabiner lease generation to renew",
				"refresh_liveness = false no-live-generation",
			})
			controller.token()
			rig:forget()
			rig:call("refresh_liveness")
			rig:expect("a prepared generation has no worker", {
				"refresh_liveness = false",
			})
			controller.start_paused()
			rig:forget()
			rig:call("refresh_liveness")
			rig:expect("a starting one is not live yet", {
				"refresh_liveness = false",
			})
			rig.tasks[1].out("READY\n")
			rig:forget()
			rig:call("refresh_liveness")
			rig.tasks[1].out("PONG 1\n")
			rig:expect("a paused lease is renewed too", {
				"write 1 PING 1\\n",
				"after 4.5s",
				"refresh_liveness = true",
				"cancel 4.5s",
			})
			controller.pause()
			controller.resume()
			rig:forget()
			rig:call("refresh_liveness")
			rig:fire(5)
			rig:expect("a command in flight renews the lease", {
				"refresh_liveness = true",
			})
			controller.stop()
			rig:forget()
			rig:call("refresh_liveness")
			rig:expect("a stopped lease is acquired again, not renewed", {
				"info | No live Karabiner lease generation to renew",
				"refresh_liveness = false no-live-generation",
			})
		end)
	end)
end)





helpers.describe("lease controller ping writes", function()
	helpers.it("arms no deadline for a ping answered inside its write", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("PONG 1\n"); return true end }
			rig:call("refresh_liveness")
			rig:expect("answered at once", {
				"write 1 PING 1\\n",
				"refresh_liveness = true",
			})
			rig.input_answers = { function() rig.tasks[1].out("HELLO\n"); return true end }
			rig:call("refresh_liveness")
			rig:expect("failed inside the write", {
				"write 1 PING 2\\n",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"refresh_liveness = false",
			})
		end)
	end)

	helpers.it("ends the generation when a ping cannot be written, naming its origin", function()
		for _, case in ipairs({
			{ "wake", false }, { "wake", "raise" }, { "wake", "nothing" }, { "timer", false },
		}) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:forget()
				rig.input_answers = { case[2] }
				if case[1] == "wake" then rig:call("refresh_liveness") else rig:fire(5) end
				local reason = "could not send PING 1 (origin: " .. case[1] .. ")"
				rig:expect("a ping refused from " .. case[1], {
					"write 1 PING 1\\n", "cancel 5s", "lease.phase -> phase fencing A", "error | A | " .. reason,
					"exposure a Karabiner lease fence that switched Ergopti's rules off", "counted " .. reason,
					"memory of it", "warn | A | " .. reason,
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
					case[1] == "wake" and "refresh_liveness = false" or nil,
				})
			end)
		end
	end)
end)





helpers.describe("lease controller heartbeat recovery", function()
	helpers.it("retries a failed transport once and returns to the settled phase", function()
		for _, phase in ipairs({ "active", "paused" }) do
			Rig.run_ready(function(rig)
				rig:ready(phase == "paused")
				rig:fire(5)
				rig:forget()
				rig.tasks[1].out("PING_FAILED 1\n")
				rig:expect("the first failure is recovered from " .. phase, {
					"cancel 4.5s", "warn | A | 1", "lease.phase -> phase recovering A", "after 1s",
				})
				rig:call("refresh_liveness")
				rig:fire(5)
				rig:expect("the retry owns the next ping", { "refresh_liveness = true" })
				rig:fire(1)
				rig:expect("the retry", { "write 1 PING 2\\n", "after 4.5s" })
				rig.tasks[1].out("PONG 2\n")
				rig:expect("a clean answer is reported once", {
					"cancel 4.5s", "info | A | clean heartbeat | 1 failed | heartbeat 1",
					"lease.phase -> phase " .. phase .. " A",
				})
				rig:fire(5)
				rig.tasks[1].out("PONG 3\n")
				rig:expect("then silence", { "write 1 PING 3\\n", "after 4.5s", "cancel 4.5s" })
			end)
		end
	end)

	helpers.it("ends the generation at the second failure in a row", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:fire(1)
			rig:forget()
			rig.tasks[1].out("PING_FAILED 2\n")
			rig:expect("two in a row", {
				"cancel 4.5s",
				"warn | A | 2",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | repeated heartbeat transport failure",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted repeated heartbeat transport failure",
				"memory of it",
				"warn | A | repeated heartbeat transport failure",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller heartbeat failures in a row", function()
	helpers.it("counts only failures in a row", function()
		Rig.run_ready(function(rig)
			rig:ready()
			for round = 0, 2 do
				rig:fire(5)
				rig.tasks[1].out("PING_FAILED " .. round * 2 + 1 .. "\n")
				rig:fire(1)
				rig:forget()
				rig.tasks[1].out("PONG " .. round * 2 + 2 .. "\n")
				rig:expect("recovery " .. round, {
					"cancel 4.5s", "info | A | 1 failed | heartbeat " .. round * 2 + 1, "lease.phase -> phase active A",
				})
			end
		end)
	end)

	helpers.it("ends the generation when the retry cannot be written", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:forget()
			rig.input_answers = { false }
			rig:fire(1)
			rig:expect("one failure, from the retry", {
				"write 1 PING 2\\n",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | could not send PING 2 (origin: retry)",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted could not send PING 2 (origin: retry)",
				"memory of it",
				"warn | A | could not send PING 2 (origin: retry)",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller heartbeat timers refused", function()
	helpers.it("ends the generation when no retry can be armed", function()
		for _, case in ipairs({
			{ "uncommitted", "invalid handle", true }, { "spent", "invalid handle", true },
			{ "early", "invalid handle", true }, { "text", "invalid handle", false },
			{ "raise", "timer port raised", false },
		}) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:fire(5)
				rig:forget()
				rig.timer_faults["after 1s"] = case[1]
				rig.tasks[1].out("PING_FAILED 1\n")
				local reason = "could not arm bounded heartbeat retry: " .. case[2]
				local expected = {
					"cancel 4.5s", "warn | A | 1", "lease.phase -> phase recovering A", "after 1s",
				}
				if case[3] then expected[#expected + 1] = "cancel 1s" end
				for _, line in ipairs({
					"cancel 5s", "lease.phase -> phase fencing A", "error | A | " .. reason,
					"exposure a Karabiner lease fence that switched Ergopti's rules off", "counted " .. reason,
					"memory of it", "warn | A | " .. reason,
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
				}) do expected[#expected + 1] = line end
				rig:expect("a retry timer that is " .. case[1], expected)
			end)
		end
	end)

	helpers.it("ends the generation when its recurring timer cannot be armed", function()
		for _, case in ipairs({
			{ "spent", "invalid handle", true }, { "text", "invalid handle", false },
			{ "raise", "timer port raised", false },
		}) do
			Rig.run_ready(function(rig, controller)
				controller.start()
				rig:forget()
				rig.timer_faults["every 5s"] = case[1]
				rig.tasks[1].out("READY\n")
				local reason = "could not arm sequenced heartbeat timer: " .. case[2]
				local expected = { "cancel 11.5s", "every 5s" }
				if case[3] then expected[#expected + 1] = "cancel 5s" end
				for _, line in ipairs({
					"lease.phase -> phase fencing A", "error | A | " .. reason,
					"exposure a Karabiner lease fence that switched Ergopti's rules off", "counted " .. reason,
					"memory of it", "warn | A | " .. reason,
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
				}) do expected[#expected + 1] = line end
				rig:expect("a heartbeat timer that is " .. case[1], expected)
			end)
		end
	end)
end)





helpers.describe("lease controller heartbeat and commands", function()
	helpers.it("sends a command queued behind a ping after its answer", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig:call("pause", rig:client("pause"))
			rig:status()
			rig:expect("queued behind the ping", {
				"pause = true",
				"status active activation_blocked=true mode=ergopti_mode_A phase=active revoked=ergopti_revoked_A token=A",
			})
			rig.tasks[1].out("PONG 1\n")
			rig:expect("sent after it", {
				"cancel 4.5s",
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"after 4.5s",
			})
			rig.tasks[1].out("PAUSED\n")
			controller.refresh_liveness()
			rig:expect("the ping numbers go on", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause true paused",
				"write 1 PING 2\\n",
				"after 4.5s",
			})
		end)
	end)

	helpers.it("lets a queued command replace the retry of a failed ping", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:fire(5)
			controller.pause(rig:client("pause"))
			rig:forget()
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:expect("the pause is sent in place of the retry", {
				"cancel 4.5s",
				"warn | A | 1",
				"lease.phase -> phase recovering A",
				"after 1s",
				"cancel 1s",
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"after 4.5s",
			})
			rig:timer(1, true).fire()
			rig:expect("a retry already queued by the run loop does nothing", {})
			rig.tasks[1].out("PAUSED\n")
			rig:expect("the command proved the transport clean", {
				"cancel 4.5s",
				"info | A | clean mode command after 1 failed | heartbeat 1",
				"lease.phase -> phase paused A",
				"lease.pause -> pause true paused",
			})
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 2\n")
			rig:expect("the next failure is a first one", {
				"write 1 PING 2\\n",
				"after 4.5s",
				"cancel 4.5s",
				"warn | A | 2",
				"lease.phase -> phase recovering A",
				"after 1s",
			})
		end)
	end)
end)





helpers.describe("lease controller recovery and commands", function()
	helpers.it("sends a queued command after a recovered ping, not the old phase", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:fire(1)
			controller.pause(rig:client("pause"))
			rig:forget()
			rig.tasks[1].out("PONG 2\n")
			rig:expect("recovered straight into the pause", {
				"cancel 4.5s",
				"info | A | clean heartbeat after 1 failed | heartbeat 1",
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"after 4.5s",
			})
			rig.tasks[1].out("PAUSED\n")
			rig:expect("paused, with nothing left to recover", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause true paused",
			})
		end)
	end)

	helpers.it("accepts a command while recovering", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:forget()
			rig:call("resume", rig:client("resume"))
			rig:expect("recovering is no settled phase: the resume is sent", {
				"cancel 1s",
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"after 4.5s",
				"resume = true",
			})
			rig.tasks[1].out("RESUMED\n")
			rig:expect("and settles it", {
				"cancel 4.5s",
				"info | A | clean mode command after 1 failed | heartbeat 1",
				"lease.phase -> phase active A",
				"lease.resume -> resume true resumed",
			})
		end)
	end)

	helpers.it("ignores heartbeat timers of a generation that ended", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			controller.stop()
			controller.start()
			rig.tasks[2].out("READY\n")
			rig:forget()
			local stale = 0
			for _, timer in ipairs(rig.timers) do
				if timer.canceled then
					stale = stale + 1
					timer.fire()
				end
			end
			rig:expect("no stale timer reaches either generation", {})
			helpers.assert_eq(stale, 5)
		end)
	end)
end)
