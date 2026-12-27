--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_recovery.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside A Recovery
--- DESCRIPTION:
--- A listener may stop the lease when it hears that a heartbeat failed. An accepted
--- stop then owns the generation: no retry is armed for it, and a timer the system
--- refuses cannot turn that stop into a failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while a recovery is announced", function()
	helpers.it("arms no retry for the stopped generation (lease-reentrant-recovery)", function()
		for _, fault in ipairs({ "none", "uncommitted", "raise" }) do
			Rig.run(function(rig, controller)
				controller.init(rig:client("phase", function(phase)
					if phase == "recovering" then rig:call("stop", "disabled", rig:client("stopped")) end
				end))
				rig:ready()
				controller.refresh_liveness()
				controller.pause(rig:client("paused"))
				rig.timer_faults["after 1s"] = fault
				rig:forget()
				rig.tasks[1].out("PING_FAILED 1\n")
				rig:expect("the stop owns the generation, retry timer " .. fault, {
					"cancel 4.5s", "warn | A | heartbeat 1", "lease.phase -> phase recovering A", "cancel 5s",
					"lease.phase -> phase stopping A", "info | A | disabled",
					"lease.command -> paused false lease-stopping", "write 1 STOP\\n", "after 7s", "stop = true",
				})
				rig.tasks[1].out("STOPPED\n")
				rig:expect("and ends as a stop, retry timer " .. fault, {
					"cancel 7s", "close 1", "lease.phase -> phase idle nil", "lease.stop -> stopped true stopped",
				})
				helpers.assert_eq(controller.status(), "idle")
			end)
		end
	end)
end)
