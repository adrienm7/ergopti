--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_command.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside A Command
--- DESCRIPTION:
--- A listener may stop the lease while a pause or resume is announced. The worker
--- reads one private command at a time, so the command must not be written over the
--- STOP that replaced it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while a command is announced", function()
	helpers.it("writes nothing after STOP (lease-reentrant-command)", function()
		for _, case in ipairs({
			{ false, "pause", "pausing", "PAUSE" }, { true, "resume", "resuming", "RESUME" },
		}) do
			Rig.run(function(rig, controller)
				controller.init(rig:client("phase", function(phase)
					if phase == case[3] then rig:call("stop", "disabled", rig:client("stopped")) end
				end))
				rig:ready(case[1])
				rig:forget()
				rig:call(case[2], rig:client("changed"))
				rig:expect("no " .. case[4] .. " after STOP", {
					"lease.phase -> phase " .. case[3] .. " A", "cancel 5s", "lease.phase -> phase stopping A",
					"info | A | disabled", "lease.command -> changed false lease-stopping", "write 1 STOP\\n",
					"after 7s", "stop = true", case[2] .. " = true",
				})
				rig.tasks[1].out("STOPPED\n")
				rig:expect("the stop completes: " .. case[4], {
					"cancel 7s", "close 1", "lease.phase -> phase idle nil", "lease.stop -> stopped true stopped",
				})
			end)
		end
	end)
end)
