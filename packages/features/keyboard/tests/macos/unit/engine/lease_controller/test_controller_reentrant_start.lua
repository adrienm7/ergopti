--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_start.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside A Start
--- DESCRIPTION:
--- A listener may stop the lease while its start is announced. The stop answers that
--- nothing is left, so no worker may be launched after it: its rules would run with
--- nobody owning them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while a start is announced", function()
	helpers.it("launches no worker after the stop was answered (lease-reentrant-start)", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "starting" then rig:call("stop", "disabled", rig:client("stopped")) end
			end))
			controller.token()
			rig:forget()
			rig:call("start", rig:client("started"))
			rig:status()
			rig:expect("the stop is the last word", {
				"start | A", "lease.phase -> phase starting A", "lease.phase -> phase stopping A", "info | A | disabled",
				"lease.start -> started false stopped-before-ready", "lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped", "stop = true", "info | A | not launched", "start = false",
				"status idle phase=idle",
			})
			helpers.assert_eq(#rig.tasks, 0)
		end)
	end)

	helpers.it("keeps the generation the listener started instead", function()
		Rig.run(function(rig, controller)
			local replaced = false
			controller.init(rig:client("phase", function(phase)
				if phase ~= "starting" or replaced then return end
				replaced = true
				controller.stop("replaced")
				controller.start_paused(rig:client("replacement"))
			end))
			rig:call("start", rig:client("started"))
			rig:forget()
			helpers.assert_eq(#rig.tasks, 1, "only the replacement has a worker")
			rig.tasks[1].out("READY\n")
			rig:status()
			rig:expect("the replacement is ready", {
				"cancel 11.5s", "every 5s", "lease.phase -> phase paused B", "info | B | paused",
				"lease.start -> replacement true ready-paused",
				"status paused mode=ergopti_mode_B phase=paused revoked=ergopti_revoked_B token=B",
			})
		end)
	end)
end)
