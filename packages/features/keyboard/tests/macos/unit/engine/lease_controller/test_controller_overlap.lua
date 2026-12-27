--- tests/unit/keyboard/engine/lease_controller/test_controller_overlap.lua

--- ==============================================================================
--- MODULE: Lease Controller Overlapping Events
--- DESCRIPTION:
--- Two failures at once count as one, an old generation's failure never touches
--- the live one, and a signal of a finished wait never judges the next one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller overlapping failures", function()
	helpers.it("fails once when a write is refused after the worker broke the protocol", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("HELLO\n"); return false end }
			rig:call("pause", rig:client("paused"))
			rig:expect("the first reason is the reason", {
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"pause = true",
			})
		end)
	end)

	helpers.it("fails once when a launch is refused after the worker broke the protocol", function()
		Rig.run_ready(function(rig, controller)
			controller.token()
			rig:forget()
			rig.start_answers = { function() rig.tasks[1].out("HELLO\n"); return false end }
			rig:call("start", rig:client("started"))
			rig:expect("the worker that spoke is fenced", {
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"start = false",
			})
		end)
	end)

	helpers.it("revokes nothing for the exit of a worker whose launch was refused", function()
		Rig.run_ready(function(rig, controller)
			rig.start_answers = { false }
			controller.start()
			rig:forget()
			rig.tasks[1].exit(1, "", "")
			rig:expect("one line about an exit nobody waits for", {
				"info | A | (exit 1) after",
			})
		end)
	end)
end)





helpers.describe("lease controller failure of a generation others rely on", function()
	helpers.it("tells a queued caller the failure that ended the lease", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.refresh_liveness()
			controller.pause(rig:client("paused"))
			rig.timer_faults["after 1s"] = "text"
			rig:forget()
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:forget()
			rig.tasks[2].exit(0, "", "")
			rig:expect("not a stop nobody asked for", {
				"info | A", "lease.phase -> phase failed A",
				"lease.command -> paused false could not arm bounded heartbeat retry: invalid handle",
			})
		end)
	end)

	helpers.it("refuses commands from the listener that hears of the fence", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase ~= "fencing" then return end
				rig:call("pause", rig:client("paused"))
				rig:call("refresh_liveness")
				rig:call("start", rig:client("started"))
			end))
			rig:ready()
			rig:forget()
			rig.tasks[1].out("HELLO\n")
			rig:expect("the failed generation accepts nothing more", {
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | Cannot change pause state — no live",
				"lease.command -> paused false no-live-lease",
				"pause = false",
				"info | No live Karabiner lease generation to renew",
				"refresh_liveness = false no-live-generation",
				"error | A | fencing",
				"lease.start -> started false invalid-phase",
				"start = false",
				"error | A | unknown watchdog protocol line: HELLO",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)





helpers.describe("lease controller failure beside another generation", function()
	helpers.it("notes the exposure of rules a late READY had switched on", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			controller.stop("disabled")
			rig.tasks[1].out("READY\n")
			rig:forget()
			rig:fire(7)
			helpers.assert_eq(rig.trace[3].text,
				"exposure a Karabiner lease fence that switched Ergopti's rules off")
		end)
	end)

	helpers.it("keeps the live generation when an older one fails", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:call("stop", "replaced")
			rig:ready()
			rig:forget()
			rig:fire(7)
			rig:status()
			rig:expect("only the older one is fenced", {
				"warn | A | 7.00 s | STOPPED | 0.00 s late",
				"error | A | timeout waiting for STOPPED",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted timeout waiting for STOPPED",
				"memory of it",
				"warn | A | timeout waiting for STOPPED",
				"spawn 3 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"status active mode=ergopti_mode_B phase=active revoked=ergopti_revoked_B token=B",
			})
			rig:call("refresh_liveness")
			rig:expect("the live one goes on", {
				"write 2 PING 1\\n",
				"after 4.5s",
				"refresh_liveness = true",
			})
		end)
	end)
end)





helpers.describe("lease controller overlapping waits", function()
	helpers.it("ignores the output turn of an earlier wait for the same answer", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause()
			rig:fire(4.5)
			local stale = rig.turn
			rig.tasks[1].out("PAUSED\n")
			controller.resume()
			rig.tasks[1].out("RESUMED\n")
			controller.pause()
			rig:forget()
			stale(true)
			rig:expect("the second pause is not judged by it", {})
			rig.tasks[1].out("PAUSED\n")
			rig:expect("and is acknowledged", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
			})
		end)
	end)

	helpers.it("retires the keepalive of a wait whose ceiling was refused", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig.timer_faults["after 120s"] = "text"
			rig.cancel_answers = { false }
			rig:forget()
			rig:fire(11.5)
			rig:expect("the keepalive is named when it cannot be canceled", {
				"write 1 PING 1\\n",
				"info | A | PING 1",
				"every 5s",
				"after 120s",
				"cancel 5s",
				"error | Lease keepalive timer | false",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | could not arm timeout for READY: invalid handle",
				"counted could not arm timeout for READY: invalid handle",
				"memory of it",
				"warn | A | could not arm timeout for READY: invalid handle",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)

	helpers.it("tells a detached resume nothing it cannot know behind a ping", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause", function()
				rig:call("refresh_liveness")
				rig:call("resume", rig:client("newer resume"))
			end))
			controller.resume(rig:client("older resume"))
			rig:forget()
			rig.tasks[1].out("PAUSED\n")
			rig:expect("the older resume is not reported as done", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause true paused",
				"write 1 PING 1\\n",
				"after 4.5s",
				"refresh_liveness = true",
				"resume = true",
				"lease.command -> older resume false superseded-by-resume",
			})
			rig.tasks[1].out("PONG 1\n")
			rig:expect("the newer one is sent after the ping", {
				"cancel 4.5s",
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"after 4.5s",
			})
		end)
	end)
end)
