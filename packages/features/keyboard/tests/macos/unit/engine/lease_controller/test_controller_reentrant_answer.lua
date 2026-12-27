--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_answer.lua

--- ==============================================================================
--- MODULE: Lease Controller Answers Read Early
--- DESCRIPTION:
--- The worker's answer may be read while the controller is still inside the call
--- that asks for it. An answer read that early settles its wait like any other: no
--- deadline, probe or timer stays behind to judge a healthy lease.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

--- Counts the live timers of one delay.
--- @param rig table
--- @param delay number
--- @return integer count
local function live(rig, delay)
	local count = 0
	for _, timer in ipairs(rig.timers) do
		if timer.delay == delay and not timer.canceled and not timer.fired then count = count + 1 end
	end
	return count
end





helpers.describe("lease controller answer read while its deadline is judged", function()
	helpers.it("keeps a lease whose READY is read by the keepalive write", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("READY\n"); return true end }
			rig:fire(11.5)
			rig:expect("the lease is active and nothing judges it any more", {
				"write 1 PING 1\\n",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"info | A | 11.50 | 11.5",
				"lease.start -> started true ready",
				"info | A | PING 1",
			})
			helpers.assert_eq(controller.status(), "active")
			helpers.assert_eq(live(rig, 5), 1, "only the heartbeat repeats")
		end)
	end)

	helpers.it("keeps no keepalive for a READY read while the probe starts", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig.turn_answers = { function() rig.tasks[1].out("READY\n"); return true end }
			rig:fire(11.5)
			helpers.assert_eq(controller.status(), "active")
			helpers.assert_eq(live(rig, 5), 1, "only the heartbeat repeats")
			controller.stop()
			helpers.assert_eq(live(rig, 5), 0, "a stopped lease leaves no repeating timer")
		end)
	end)

	helpers.it("names that keepalive when the system refuses to cancel it", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig.turn_answers = { function() rig.tasks[1].out("READY\n"); return true end }
			rig.cancel_answers = { true, false }
			rig:fire(11.5)
			local reports = {}
			for _, event in ipairs(rig.trace) do
				if event.log == "error" then reports[#reports + 1] = event.message end
			end
			helpers.assert_eq(#reports, 1)
			helpers.assert_true(reports[1]:find("^Lease keepalive timer cancellation failed") ~= nil, reports[1])
			rig:forget()
			controller.status()
			rig:expect("it is canceled at the next occasion", { "cancel 5s" })
		end)
	end)
end)





helpers.describe("lease controller heartbeat answered while a stop is announced", function()
	helpers.it("does not fail the lease the user stops", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "stopping" then rig.tasks[1].out("PONG 1\n") end
			end))
			rig:ready()
			controller.refresh_liveness()
			rig:forget()
			controller.stop("disabled", rig:client("stopped"))
			rig.tasks[1].out("STOPPED\n")
			local heard = {}
			for _, event in ipairs(rig.trace) do
				helpers.assert_true(event.log ~= "error", "no failure is reported: " .. tostring(event.message))
				if event.text and event.text:find(" -> ", 1, true) then heard[#heard + 1] = event.text end
			end
			helpers.assert_eq(table.concat(heard, "; "), "lease.phase -> phase stopping A; "
				.. "lease.phase -> phase idle nil; lease.stop -> stopped true stopped")
		end)
	end)
end)
