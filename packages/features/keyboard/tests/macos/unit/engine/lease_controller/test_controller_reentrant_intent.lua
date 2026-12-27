--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_intent.lua

--- ==============================================================================
--- MODULE: Lease Controller Intent Inside A Recovery
--- DESCRIPTION:
--- A listener may pause or resume when it hears that a heartbeat failed, while an
--- older request still waits for that heartbeat. Its own request is the latest one:
--- the older one must not be sent after it, even to a worker that answers at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

--- Runs one request made while the recovery of a paused or active lease is
--- announced, with an older pause waiting, over a worker that answers at once.
--- @param request string Public function the listener calls.
--- @param check function fn(rig, controller, writes) run after the recovery.
local function request_inside_recovery(request, check)
	Rig.run(function(rig, controller)
		local asked = false
		controller.init(rig:client("phase", function(phase)
			if phase ~= "recovering" or asked then return end
			asked = true
			rig.input_answers = { function()
				rig.tasks[1].out(request == "pause" and "PAUSED\n" or "RESUMED\n")
				return true
			end }
			controller[request](rig:client("latest"))
			rig:status()
		end))
		rig:ready()
		controller.refresh_liveness()
		controller.pause(rig:client("older"))
		rig:forget()
		rig.tasks[1].out("PING_FAILED 1\n")
		local writes, answers = {}, {}
		for _, event in ipairs(rig.trace) do
			writes[#writes + 1] = event.text and event.text:match("^write 1 (.*)$")
			answers[#answers + 1] = event.text and (event.text:match("%-> (older .*)$") or event.text:match("%-> (latest .*)$"))
		end
		check(rig, controller, table.concat(writes, " "), table.concat(answers, "; "))
	end)
end





helpers.describe("lease controller request made while a recovery is announced", function()
	helpers.it("lets no older pause overtake the listener's resume (lease-reentrant-intent)", function()
		request_inside_recovery("resume", function(rig, controller, writes, answers)
			helpers.assert_eq(writes, "RESUME\\n")
			helpers.assert_eq(answers, "older false superseded-by-resume; latest true resumed")
			helpers.assert_eq(controller.status(), "active")
			local blocked
			for _, event in ipairs(rig.trace) do
				if event.text and event.text:find("^status recovering") then
					blocked = event.text:find("activation_blocked", 1, true) ~= nil
				end
			end
			helpers.assert_eq(blocked, false, "the superseded pause blocks no activation")
		end)
	end)

	helpers.it("sends one pause for the older and the listener's", function()
		request_inside_recovery("pause", function(_, controller, writes, answers)
			helpers.assert_eq(writes, "PAUSE\\n")
			helpers.assert_eq(answers, "older true paused; latest true paused")
			helpers.assert_eq(controller.status(), "paused")
		end)
	end)
end)
