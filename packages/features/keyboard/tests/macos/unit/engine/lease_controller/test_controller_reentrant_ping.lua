--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_ping.lua

--- ==============================================================================
--- MODULE: Lease Controller Command Behind A Nested Ping
--- DESCRIPTION:
--- A caller answered by the controller may ping the worker at once. The command that
--- waited behind that caller must wait for the ping too: the worker serves one
--- private command at a time, and its answer to the ping ended a healthy lease.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller command behind a ping made by a caller", function()
	helpers.it("sends the queued resume only after the ping is answered (lease-reentrant-ping)", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("paused", function() rig:call("refresh_liveness") end))
			controller.resume(rig:client("resumed"))
			rig:forget()
			rig.tasks[1].out("PAUSED\n")
			rig:expect("the ping is the only write", {
				"cancel 4.5s", "lease.phase -> phase paused A", "lease.pause -> paused true paused",
				"write 1 PING 1\\n", "after 4.5s", "refresh_liveness = true",
			})
			rig.tasks[1].out("PONG 1\n")
			rig:expect("its answer lets the resume go", {
				"cancel 4.5s", "lease.phase -> phase resuming A", "write 1 RESUME\\n", "after 4.5s",
			})
			rig.tasks[1].out("RESUMED\n")
			rig:expect("the lease is healthy and every caller answered", {
				"cancel 4.5s", "lease.phase -> phase active A", "lease.resume -> resumed true resumed",
			})
		end)
	end)

	helpers.it("sends the pause queued during a start only after the ping is answered", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started", function() rig:call("refresh_liveness") end))
			controller.pause(rig:client("paused"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:status()
			rig:expect("the pause waits and still blocks the activation", {
				"cancel 11.5s", "every 5s", "lease.phase -> phase active A", "info | A | active",
				"lease.start -> started true ready", "write 1 PING 1\\n", "after 4.5s", "refresh_liveness = true",
				"status active activation_blocked=true mode=ergopti_mode_A phase=active revoked=ergopti_revoked_A token=A",
			})
			rig.tasks[1].out("PONG 1\nPAUSED\n")
			rig:expect("then it is sent and acknowledged", {
				"cancel 4.5s", "lease.phase -> phase pausing A", "write 1 PAUSE\\n", "after 4.5s", "cancel 4.5s",
				"lease.phase -> phase paused A", "lease.pause -> paused true paused",
			})
		end)
	end)

	helpers.it("answers the waiting caller when the lease is stopped before the answer", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("paused", function() rig:call("refresh_liveness") end))
			controller.resume(rig:client("resumed"))
			rig.tasks[1].out("PAUSED\n")
			rig:forget()
			rig:call("stop", "disabled")
			rig:expect("the stop supersedes the resume that waits", {
				"cancel 5s", "lease.phase -> phase stopping A", "info | A | disabled", "cancel 4.5s",
				"lease.command -> resumed false lease-stopping", "write 1 STOP\\n", "after 7s", "stop = true",
			})
		end)
	end)
end)
