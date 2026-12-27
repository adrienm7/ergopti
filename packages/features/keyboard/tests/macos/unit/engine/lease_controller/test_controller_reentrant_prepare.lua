--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_prepare.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside A Preparation
--- DESCRIPTION:
--- A listener may stop the lease while its new generation is announced. Rules written
--- for that generation could never be switched on, so its token goes to nobody.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while a generation is announced", function()
	helpers.it("gives no token of a stopped generation (lease-reentrant-prepare)", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "prepared" then controller.stop("disabled") end
			end))
			for _, case in ipairs({
				{ "token", "token = nil" }, { "variables", "variables = nil" }, { "start", "start = false" },
			}) do
				rig:forget()
				rig:call(case[1], case[1] == "start" and rig:client("started") or nil)
				local answers, reasons = {}, 0
				for _, event in ipairs(rig.trace) do
					if event.log == "info" and event.message:find("stopped while", 1, true) then reasons = reasons + 1 end
					helpers.assert_true(event.log ~= "error", tostring(event.message))
					if not event.log and not event.text:find("^lease.phase") then answers[#answers + 1] = event.text end
				end
				helpers.assert_eq(reasons, 1, case[1] .. " logs why it answers nothing")
				helpers.assert_eq(answers[#answers], case[2])
				helpers.assert_eq(controller.status(), "idle")
			end
			helpers.assert_eq(#rig.tasks, 0)
		end)
	end)

	helpers.it("tells the caller of start that nothing was started", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "prepared" then rig:call("stop", "disabled", rig:client("stopped")) end
			end))
			rig:forget()
			rig:call("start", rig:client("started"))
			rig:expect("the stop is the last word", {
				"evidence | fresh | first-generation | 0 | 1", "lease.phase -> phase prepared A",
				"lease.phase -> phase stopping A", "info | A | disabled", "lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped", "stop = true", "info | A | not used",
				"lease.start -> started false token-allocation-failed", "start = false",
			})
		end)
	end)
end)
