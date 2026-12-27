--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_heartbeat.lua

--- ==============================================================================
--- MODULE: Lease Controller Failure Inside A Recovery
--- DESCRIPTION:
--- A listener may ping the worker when it hears that a heartbeat failed. When that
--- ping fails at once the lease is over: no retry may be armed for it, and what
--- waited hears of the failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller second failure while a recovery is announced", function()
	helpers.it("arms no retry for the failed lease (lease-reentrant-heartbeat)", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase ~= "recovering" then return end
				rig.input_answers = { function() rig.tasks[1].out("PING_FAILED 2\n"); return true end }
				controller.refresh_liveness()
			end))
			rig:ready()
			controller.refresh_liveness()
			controller.pause(rig:client("paused"))
			rig:forget()
			rig.tasks[1].out("PING_FAILED 1\n")
			for _, event in ipairs(rig.trace) do
				helpers.assert_true(event.text ~= "after 1s", "a dead lease is not pinged again")
			end
			rig:forget()
			rig.tasks[2].exit(0, "", "")
			rig:expect("the waiting pause hears why", {
				"info | A", "lease.phase -> phase failed A",
				"lease.command -> paused false repeated heartbeat transport failure",
			})
		end)
	end)
end)
