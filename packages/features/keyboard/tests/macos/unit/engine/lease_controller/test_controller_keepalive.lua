--- tests/unit/keyboard/engine/lease_controller/test_controller_keepalive.lua

--- ==============================================================================
--- MODULE: Lease Controller Keepalive
--- DESCRIPTION:
--- While the worker's answers sit unread, one ping per interval keeps it from
--- fencing itself. Those pings never overlap another command and their answers
--- are read later without a verdict.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

--- Brings a live generation to an unread ping whose deadline has passed.
--- @param rig table
local function unread_ping(rig)
	rig:ready()
	rig:fire(5)
	rig:fire(4.5)
	rig:forget()
end





helpers.describe("lease controller keepalive of a live lease", function()
	helpers.it("sends one keepalive per heartbeat, at least 2.5 s apart", function()
		Rig.run_ready(function(rig)
			unread_ping(rig)
			rig:call("refresh_liveness")
			rig.clock = rig.clock + 2.49
			rig:call("refresh_liveness")
			rig:expect("too close to the last one", {
				"refresh_liveness = true",
				"refresh_liveness = true",
			})
			rig.clock = rig.clock + 0.01
			rig:call("refresh_liveness")
			rig:expect("the worker is idle again", {
				"write 1 PING 3\\n",
				"refresh_liveness = true",
			})
			rig:fire(5)
			rig:expect("the heartbeat timer feeds the worker meanwhile", {
				"write 1 PING 4\\n",
			})
			rig.tasks[1].out("PONG 1\n")
			rig:forget()
			rig:call("refresh_liveness")
			rig.clock = rig.clock + 2.49
			rig:call("refresh_liveness")
			rig:expect("a keepalive just sent renews the lease", {
				"refresh_liveness = true",
				"refresh_liveness = true",
			})
			rig.clock = rig.clock + 0.01
			rig:call("refresh_liveness")
			rig:expect("the regular ping takes over", {
				"write 1 PING 5\\n",
				"after 4.5s",
				"refresh_liveness = true",
			})
			rig.tasks[1].out("PONG 2\nPONG 3\nPONG 4\nPONG 5\n")
			rig:expect("every number is answered once", {
				"cancel 4.5s",
			})
		end)
	end)
end)





helpers.describe("lease controller keepalive failures", function()
	helpers.it("reports a keepalive the worker could not deliver without ending the lease", function()
		Rig.run_ready(function(rig)
			unread_ping(rig)
			rig.tasks[1].out("PONG 1\nPING_FAILED 2\n")
			rig:expect("one warning", {
				"cancel 120s",
				"turn canceled",
				"info | A | PONG 1 | 0.0",
				"warn | A | 2",
			})
			rig.clock = rig.clock + 5
			rig:call("refresh_liveness")
			rig.tasks[1].out("PONG 3\n")
			rig:expect("no recovery is due", {
				"write 1 PING 3\\n",
				"after 4.5s",
				"refresh_liveness = true",
				"cancel 4.5s",
			})
		end)
	end)

	helpers.it("warns when a keepalive cannot be written and tries again", function()
		for _, refusal in ipairs({ false, "raise", "nothing" }) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:fire(5)
				rig:forget()
				rig.input_answers = { refusal }
				rig:fire(4.5)
				rig:expect("the wait goes on", {
					"write 1 PING 2\\n", "warn | A | PING 2", "after 120s", "turn Karabiner lease A", "debug | A | PONG 1",
				})
				rig:call("refresh_liveness")
				rig:expect("the next one is sent at once", {
					"write 1 PING 3\\n", "info | A | PING 3", "refresh_liveness = true",
				})
				rig.tasks[1].out("PONG 1\n")
				rig:forget()
				rig.tasks[1].out("PONG 2\n")
				helpers.assert_eq(rig.trace[2].text, "lease.phase -> phase fencing A",
					"an answer to a ping that never left is a protocol violation")
			end)
		end
	end)

	helpers.it("survives a worker that fails inside the keepalive's write", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("HELLO\n"); return true end }
			rig:fire(4.5)
			rig:expect("the failure is the verdict: no probe follows", {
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
				"info | A | PING 2",
			})
		end)
	end)
end)





helpers.describe("lease controller keepalive before READY", function()
	helpers.it("feeds a worker whose READY is unread until it is read", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:forget()
			rig:fire(11.5)
			rig:expect("no heartbeat runs yet, so the wait brings its own", {
				"write 1 PING 1\\n",
				"info | A | PING 1",
				"every 5s",
				"after 120s",
				"turn Karabiner lease A",
				"debug | A | READY",
			})
			rig:fire(5)
			rig:expect("the keepalive tick", {
				"write 1 PING 2\\n",
			})
			rig.tasks[1].out("READY\n")
			rig:expect("READY retires the keepalive and starts the heartbeat", {
				"cancel 120s",
				"cancel 5s",
				"turn canceled",
				"info | A | READY | 5.0",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"info | A | 16.5 | 11.5",
				"lease.start -> started true ready",
			})
			rig.tasks[1].out("PONG 1\nPONG 2\n")
			rig.clock = rig.clock + 10
			rig:timer(5, true).fire()
			rig:expect("nothing is left of the wait", {})
		end)
	end)

	helpers.it("keeps one keepalive timer over a grace that ran out", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig:forget()
			rig:fire(11.5, 2)
			rig:expect("a held run loop first", {
				"debug | A | READY",
				"after 1s",
			})
			rig:fire(1)
			rig:expect("then the unread output", {
				"write 1 PING 1\\n",
				"info | A | PING 1",
				"every 5s",
				"after 120s",
				"turn Karabiner lease A",
				"debug | A | READY",
			})
			rig.turn(true)
			rig:expect("the verdict retires the keepalive", {
				"warn | A | 14.5 | READY | 0",
				"cancel 120s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | timeout waiting for READY",
				"counted timeout waiting for READY",
				"memory of it",
				"warn | A | timeout waiting for READY",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller keepalive timer refused or retired", function()
	helpers.it("waits without keepalives when their timer cannot be armed", function()
		for _, case in ipairs({
			{ "uncommitted", "invalid handle", true }, { "spent", "invalid handle", true },
			{ "early", "invalid handle", true }, { "text", "invalid handle", false },
			{ "raise", "timer port raised", false },
		}) do
			Rig.run_ready(function(rig, controller)
				controller.start()
				rig:forget()
				rig.timer_faults["every 5s"] = case[1]
				rig:fire(11.5)
				local expected = { "write 1 PING 1\\n", "info | A | PING 1", "every 5s" }
				if case[3] then expected[#expected + 1] = "cancel 5s" end
				for _, line in ipairs({
					"warn | A | " .. case[2], "after 120s", "turn Karabiner lease A", "debug | A | READY",
				}) do expected[#expected + 1] = line end
				rig:expect("a keepalive timer that is " .. case[1], expected)
				rig.tasks[1].out("READY\n")
				rig:expect("READY is still accepted", {
					"cancel 120s", "turn canceled", "info | A | READY | 0.00 s after", "every 5s",
					"lease.phase -> phase active A", "info | A | active", "info | A | 11.50 s | 11.5 s",
				})
			end)
		end
	end)

	helpers.it("sends no keepalive for a generation being stopped", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:fire(11.5)
			rig:forget()
			rig:call("stop", "quit", rig:client("stopped"))
			rig:expect("the stop retires the keepalive", {
				"lease.phase -> phase stopping A",
				"info | A | quit",
				"cancel 120s",
				"cancel 5s",
				"turn canceled",
				"lease.start -> started false stopped-before-ready",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
			})
			rig:timer(5, true).fire()
			rig:expect("a queued tick writes nothing over STOP", {})
			rig.tasks[1].out("READY\nREADY\nPONG 1\nSTOPPED\n")
			rig:expect("the answers to the abandoned start are ignored", {
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
			})
		end)
	end)
end)
