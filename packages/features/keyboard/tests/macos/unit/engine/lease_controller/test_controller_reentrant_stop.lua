--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_stop.lua

--- ==============================================================================
--- MODULE: Lease Controller Answer Inside A Stop
--- DESCRIPTION:
--- The worker may answer an older request while the listener still hears that the
--- lease stops. The accepted stop outranks that answer, as it does a moment later:
--- it is neither a failure of the worker nor the end of a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller answer read while a stop is announced", function()
	helpers.it("lets the stop outrank it (lease-reentrant-stop)", function()
		for _, case in ipairs({
			{ "refresh_liveness", "PONG 1" }, { "refresh_liveness", "PING_FAILED 1" },
			{ "pause", "PAUSED", "lease.command -> asked false lease-stopping" },
		}) do
			Rig.run(function(rig, controller)
				controller.init(rig:client("phase", function(phase)
					if phase == "stopping" then rig.tasks[1].out(case[2] .. "\n") end
				end))
				rig:ready()
				controller[case[1]](rig:client("asked"))
				rig:forget()
				rig:call("stop", "disabled", rig:client("stopped"))
				local expected = {
					"cancel 5s", "lease.phase -> phase stopping A", "info | A | disabled", "cancel 4.5s",
					"write 1 STOP\\n", "after 7s", "stop = true",
				}
				if case[3] then table.insert(expected, 5, case[3]) end
				rig:expect("the stop goes on over " .. case[2], expected)
				rig.tasks[1].out("STOPPED\n")
				rig:expect("and completes over " .. case[2], {
					"cancel 7s", "close 1", "lease.phase -> phase idle nil", "lease.stop -> stopped true stopped",
				})
			end)
		end
	end)
end)





helpers.describe("lease controller start made while a stop is announced", function()
	helpers.it("ends idle although the lease started meanwhile failed", function()
		Rig.run(function(rig, controller)
			local started = false
			controller.init(rig:client("phase", function(phase)
				if phase ~= "stopping" or started then return end
				started = true
				rig.start_answers = { "raise" }
				controller.start()
			end))
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig.tasks[1].out("STOPPED\n")
			rig:forget()
			rig.tasks[3].exit(0, "", "")
			rig:status()
			rig:expect("the stop covers every lease it waited for", {
				"info | B", "lease.phase -> phase idle nil", "lease.stop -> stopped true fallback-revoked",
				"status idle phase=idle",
			})
		end)
	end)
end)
