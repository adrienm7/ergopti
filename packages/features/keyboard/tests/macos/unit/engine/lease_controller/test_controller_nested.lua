--- tests/unit/keyboard/engine/lease_controller/test_controller_nested.lua

--- ==============================================================================
--- MODULE: Lease Controller Nested Requests
--- DESCRIPTION:
--- Requests made from inside another one's callback, listener or port call: the
--- user's pause and stop keep their effect however deep they are made.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller pause held during READY", function()
	helpers.it("refuses a local mount's resume while an older pause is being settled", function()
		Rig.run_ready(function(rig, controller)
			controller.start_paused(rig:client("started", function()
				rig:call("refresh_liveness")
				rig:call("resume", rig:client("user resume"))
				rig:call("resume_prepared", Rig.TOKENS.A, rig:client("mount resume"))
				rig:status()
			end))
			controller.pause(rig:client("user pause"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:status()
			rig:expect("the pause held during READY blocks, then blocks no more", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase paused A",
				"info | A | paused",
				"lease.start -> started true ready-paused",
				"write 1 PING 1\\n",
				"after 4.5s",
				"refresh_liveness = true",
				"resume = true",
				"lease.resume_prepared -> mount resume false pause-intent-pending",
				"resume_prepared = false",
				"status paused activation_blocked=true mode=ergopti_mode_A phase=paused revoked=ergopti_revoked_A token=A",
				"lease.command -> user pause false superseded-by-resume",
				"status paused mode=ergopti_mode_A phase=paused revoked=ergopti_revoked_A token=A",
			})
		end)
	end)
end)





helpers.describe("lease controller stop from inside another step", function()
	helpers.it("arms no heartbeat for a stop made while READY retires its wait", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig:fire(11.5)
			rig:forget()
			rig.turn_cancel_answers = { function() rig:call("stop", "disabled", rig:client("stopped")) end }
			rig.tasks[1].out("READY\n")
			rig:expect("READY activates nothing over the stop", {
				"cancel 120s",
				"cancel 5s",
				"turn canceled",
				"lease.phase -> phase stopping A",
				"info | A | disabled",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
			})
		end)
	end)

	helpers.it("lets no retry ping a generation its listener stopped", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "recovering" then controller.stop("disabled") end
			end))
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			rig:forget()
			rig:fire(1)
			rig:expect("the retry finds a stopped generation", {})
			helpers.assert_eq(controller.status(), "stopping")
		end)
	end)
end)





helpers.describe("lease controller nested stop and revocation", function()
	helpers.it("pings no worker after a stop made while the start was announced", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "starting" then controller.stop("disabled") end
			end))
			controller.start()
			rig:forget()
			local passes = 0
			repeat
				passes = passes + 1
				rig.clock = rig.clock + 11.5
				for index = 1, #rig.timers do
					local timer = rig.timers[index]
					if not timer.canceled and not timer.fired then timer.fire() end
				end
			until passes == 3
			for _, event in ipairs(rig.trace) do
				helpers.assert_true((event.text or ""):find("PING", 1, true) == nil,
					"a stopped generation is never kept alive: " .. tostring(event.text))
			end
			helpers.assert_eq(controller.status(), "idle")
		end)
	end)

	helpers.it("arms one retry for a revoker that exits inside a start reported as refused", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig.start_answers = { function() rig.tasks[2].exit(1, "", "busy"); return false end }
			rig:forget()
			rig.tasks[1].out("HELLO\n")
			rig:expect("two signals of one attempt", {
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"error | A | 1 | busy",
				"after 1s",
				"error | A",
				"close 1",
			})
			rig:fire(1)
			rig:expect("one second attempt", {
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 3 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
			})
		end)
	end)
end)
