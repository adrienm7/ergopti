--- tests/unit/keyboard/engine/lease_controller/test_controller_deadline.lua

--- ==============================================================================
--- MODULE: Lease Controller Deadlines
--- DESCRIPTION:
--- A deadline that passes proves nothing until the worker's output is known to be
--- read: an open menu holds the answers back. Meanwhile keepalives hold off the
--- worker's own silence budget.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller deadline on time", function()
	helpers.it("asks for an output turn before it judges a silent worker", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig:fire(4.5)
			rig:expect("the verdict waits for unread output", {
				"write 1 PING 2\\n",
				"info | A | PING 2",
				"after 120s",
				"turn Karabiner lease A",
				"debug | A | PONG 1",
			})
			rig.turn(true)
			rig:expect("the output was read and held no answer", {
				"warn | A | 4.50 s | PONG 1 | 0.00 s late",
				"cancel 120s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | timeout waiting for PONG 1",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for PONG 1",
				"memory of it",
				"warn | A | timeout waiting for PONG 1",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
			rig.turn(true)
			rig:expect("one verdict only", {})
		end)
	end)
end)





helpers.describe("lease controller output turn refused", function()
	helpers.it("judges the worker when no output turn can be proven", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:fire(4.5)
			rig:forget()
			rig.turn(false, "the probe exited")
			rig:expect("the probe's reason is reported first", {
				"warn | A | the probe exited",
				"warn | A | 4.50 s | PONG 1 | 0.00 s late",
				"cancel 120s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | timeout waiting for PONG 1",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for PONG 1",
				"memory of it",
				"warn | A | timeout waiting for PONG 1",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig.turn_answers = { "the probe could not start" }
			rig:fire(4.5)
			rig:expect("a refused probe is a verdict at once", {
				"write 1 PING 2\\n",
				"info | A | PING 2",
				"after 120s",
				"turn Karabiner lease A",
				"warn | A | the probe could not start",
				"warn | A | 4.50 s | PONG 1 | 0.00 s late",
				"cancel 120s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | timeout waiting for PONG 1",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for PONG 1",
				"memory of it",
				"warn | A | timeout waiting for PONG 1",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller output turn delivered at once", function()
	helpers.it("judges the worker on a turn delivered by the request itself", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig.turn_answers = { function() rig.turn(false, "it exited early"); return true end }
			rig:fire(4.5)
			rig:expect("an early turn is not lost", {
				"write 1 PING 2\\n",
				"info | A | PING 2",
				"after 120s",
				"turn Karabiner lease A",
				"warn | A | it exited early",
				"warn | A | 4.50 s | PONG 1 | 0.00 s late",
				"cancel 120s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | timeout waiting for PONG 1",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for PONG 1",
				"memory of it",
				"warn | A | timeout waiting for PONG 1",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)

	helpers.it("keeps the lease when the answer was only unread", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:fire(4.5)
			rig:forget()
			rig.clock = rig.clock + 12.25
			rig.tasks[1].out("PONG 1\n")
			rig:expect("the wait is reported with its duration", {
				"cancel 120s",
				"turn canceled",
				"info | A | PONG 1 | 12.25",
			})
			rig.turn(true)
			rig:timer(120, true).fire()
			rig:expect("the turn and the ceiling come too late to judge", {})
			rig.tasks[1].out("PONG 2\n")
			rig:expect("the keepalive's answer is expected", {})
			rig.tasks[1].out("PONG 2\n")
			rig:expect("once", {
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | unexpected or stale PONG 2",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unexpected or stale PONG 2",
				"memory of it",
				"warn | A | unexpected or stale PONG 2",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller answers around the output turn", function()
	helpers.it("keeps the lease when the answer arrives during the request", function()
		for _, refusal in ipairs({ true, "raise", "refused" }) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:fire(5)
				rig:forget()
				rig.turn_answers = { function()
					rig.tasks[1].out("PONG 1\n")
					return refusal == "refused" and refusal or true
				end }
				if refusal == "raise" then rig.turn_cancel_answers = { "raise" } end
				rig:fire(4.5)
				local expected = {
					"write 1 PING 2\\n", "info | A | PING 2", "after 120s", "turn Karabiner lease A", "cancel 120s",
				}
				if refusal ~= "refused" then expected[#expected + 1] = "turn canceled" end
				rig:expect("no verdict, no probe left: " .. tostring(refusal), expected)
				rig:fire(5)
				rig:expect("the heartbeat goes on", { "write 1 PING 3\\n", "after 4.5s" })
			end)
		end
	end)

	helpers.it("reports a turn that arrives after a stop as nothing", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:fire(5)
			rig:fire(4.5)
			rig:forget()
			rig:call("stop", "quit")
			rig:expect("the stop abandons the probe without a word on the answer", {
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | quit",
				"cancel 120s",
				"turn canceled",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
			})
			rig.turn(true)
			rig:expect("its turn judges nothing", {})
			helpers.assert_eq(controller.status(), "stopping")
		end)
	end)
end)





helpers.describe("lease controller deadline of a held run loop", function()
	helpers.it("extends a deadline once when it fires more than half a second late", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig:fire(4.5, 0.5)
			rig:expect("half a second late is on time", {
				"write 1 PING 2\\n",
				"info | A | PING 2",
				"after 120s",
				"turn Karabiner lease A",
				"debug | A | PONG 1",
			})
			rig.tasks[1].out("PONG 1\n")
			rig.clock = rig.clock + 5
			rig:forget()
			rig:fire(5)
			rig:fire(4.5, 0.75)
			rig:expect("later is a held run loop: the pipe is read first", {
				"write 1 PING 3\\n",
				"after 4.5s",
				"debug | A | PONG 3",
				"after 1s",
			})
			rig:fire(1, 3)
			rig:expect("the extension is not extended again", {
				"write 1 PING 4\\n",
				"after 120s",
				"turn Karabiner lease A",
				"debug | A | PONG 3",
			})
			rig:fire(120, 2)
			rig:expect("the ceiling ends the wait, counted from the first deadline", {
				"warn | A | unread for 120.0 s | PONG 3",
				"warn | A | 131.25 s | PONG 3 | 2.00 s late",
				"turn canceled",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | timeout waiting for PONG 3",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for PONG 3",
				"memory of it",
				"warn | A | timeout waiting for PONG 3",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller deadline of a stop", function()
	helpers.it("ends a silent stop without waiting for output", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("quit", rig:client("stopped"))
			rig:forget()
			rig:fire(7)
			rig:expect("on time", {
				"warn | A | 7.00 s | STOPPED | 0.00 s late",
				"error | A | timeout waiting for STOPPED",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for STOPPED",
				"memory of it",
				"warn | A | timeout waiting for STOPPED",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
			rig.tasks[2].exit(0)
			rig:expect("the revoker reaches the stopped state", {
				"info | A",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true fallback-revoked",
			})
		end)
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("quit")
			rig:forget()
			rig:fire(7, 1)
			rig:expect("late", {
				"debug | A | STOPPED",
				"after 1s",
			})
			rig:fire(1)
			rig:expect("after the extension", {
				"warn | A | 9.00 s | STOPPED | 0.00 s late",
				"error | A | timeout waiting for STOPPED",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for STOPPED",
				"memory of it",
				"warn | A | timeout waiting for STOPPED",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)

	helpers.it("never reports a deadline as negative lateness", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("quit")
			rig:forget()
			rig:fire(7, -0.25)
			helpers.assert_true(rig.trace[1].message:find("waited 6.75 s", 1, true) ~= nil, rig.trace[1].message)
			helpers.assert_true(rig.trace[1].message:find(" 0.00 s late", 1, true) ~= nil, rig.trace[1].message)
		end)
	end)
end)





helpers.describe("lease controller deadline timers refused", function()
	helpers.it("ends the generation when the ceiling cannot be armed", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:fire(5)
			rig:forget()
			rig.timer_faults["after 120s"] = "uncommitted"
			rig:fire(4.5)
			rig:expect("an unbounded wait is refused", {
				"write 1 PING 2\\n",
				"info | A | PING 2",
				"after 120s",
				"cancel 120s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | could not arm timeout for PONG 1: invalid handle",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted could not arm timeout for PONG 1: invalid handle",
				"memory of it",
				"warn | A | could not arm timeout for PONG 1: invalid handle",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)

	helpers.it("ends the generation when a deadline cannot be armed, naming why", function()
		for _, case in ipairs({
			{ "spent", "invalid handle", true }, { "early", "invalid handle", true },
			{ "text", "invalid handle", false }, { "raise", "timer port raised", false },
		}) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:forget()
				rig.timer_faults["after 4.5s"] = case[1]
				rig:fire(5)
				local reason = "could not arm timeout for PONG 1: " .. case[2]
				local expected = { "write 1 PING 1\\n", "after 4.5s" }
				if case[3] then expected[#expected + 1] = "cancel 4.5s" end
				for _, line in ipairs({
					"cancel 5s", "lease.phase -> phase fencing A", "error | A | " .. reason,
					"exposure a Karabiner lease fence that switched Ergopti's rules off", "counted " .. reason,
					"memory of it", "warn | A | " .. reason,
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
				}) do expected[#expected + 1] = line end
				rig:expect("a deadline that is " .. case[1], expected)
			end)
		end
	end)

	helpers.it("ignores a canceled deadline whose callback was already queued", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause()
			rig.tasks[1].out("PAUSED\n")
			controller.resume()
			rig.tasks[1].out("RESUMED\n")
			controller.pause()
			rig:forget()
			for _, timer in ipairs(rig.timers) do
				if timer.canceled then timer.fire() end
			end
			rig:expect("only the live deadline may judge the second pause", {})
			rig:fire(4.5)
			rig:expect("and it does", {
				"write 1 PING 1\\n",
				"info | A | PING 1",
				"after 120s",
				"turn Karabiner lease A",
				"debug | A | PAUSED",
			})
		end)
	end)
end)
