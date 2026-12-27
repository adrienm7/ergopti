--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_launch.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside A Launch
--- DESCRIPTION:
--- A stop may be asked while the worker's process is being launched. Whatever the
--- launch then answers, that stop keeps its own deadline, its caller is answered,
--- and the generation allocated meanwhile stays.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while its worker launches", function()
	helpers.it("keeps the stop's own deadline after an accepted launch", function()
		Rig.run_ready(function(rig, controller)
			rig.start_answers = { function() controller.stop("disabled", rig:client("stopped")); return true end }
			controller.start()
			rig:forget()
			rig:fire(7)
			rig:expect("a worker silent for the stop's 7 s is fenced", {
				"warn | A | 7.00 | STOPPED",
				"error | A | timeout waiting for STOPPED",
				"counted timeout waiting for STOPPED",
				"memory of it",
				"warn | A | timeout waiting for STOPPED",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
			rig.tasks[2].exit(0, "", "")
			rig:expect("and the stop is answered", {
				"info | A", "lease.phase -> phase idle nil", "lease.stop -> stopped true fallback-revoked",
			})
		end)
	end)

	helpers.it("answers the stop and keeps the replacement after a refused launch", function()
		Rig.run_ready(function(rig, controller)
			rig.start_answers = { function()
				controller.stop("replaced", rig:client("stopped"))
				controller.token()
				return false
			end }
			controller.start()
			local _, snapshot = controller.status()
			helpers.assert_eq(snapshot.token, Rig.TOKENS.B, "the replacement is still the current generation")
			rig:forget()
			rig.tasks[2].exit(0, "", "")
			rig:expect("the refused worker's names are fenced and the stop is answered", {
				"info | A", "lease.stop -> stopped true fallback-revoked",
			})
			rig.clock = rig.clock + 7
			for _, timer in ipairs(rig.timers) do
				if not timer.canceled then timer.fire() end
			end
			rig:expect("nothing is left to judge", {})
			controller.stop()
			helpers.assert_eq(controller.status(), "idle")
		end)
	end)
end)





helpers.describe("lease controller stop proven by the revoker", function()
	helpers.it("counts no failure once the exited worker's names are fenced", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig.tasks[1].exit(0, "", "")
			rig:forget()
			rig.tasks[2].exit(0, "", "")
			rig:expect("the stop is answered", {
				"info | A", "lease.phase -> phase idle nil", "lease.stop -> stopped true fallback-revoked",
			})
			rig:fire(7)
			rig:expect("and the STOPPED it still waited for is no lease failure", {})
		end)
	end)
end)
