--- tests/unit/keyboard/engine/lease_controller/test_controller_commands.lua

--- ==============================================================================
--- MODULE: Lease Controller Pause And Resume
--- DESCRIPTION:
--- One pause or resume is on the wire at a time. Later intents join it, replace
--- the queued one or are settled at once, and every caller hears exactly once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller pause and resume", function()
	helpers.it("sends each transition and settles it on its own acknowledgment", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig:call("pause", rig:client("paused"))
			rig:status()
			rig.tasks[1].out("PAUSED\n")
			rig:status()
			rig:expect("a pause blocks activation until a resume", {
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"after 4.5s",
				"pause = true",
				"status pausing activation_blocked=true mode=ergopti_mode_A phase=pausing revoked=ergopti_revoked_A token=A",
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> paused true paused",
				"status paused activation_blocked=true mode=ergopti_mode_A phase=paused revoked=ergopti_revoked_A token=A",
			})
			rig:call("resume", rig:client("resumed"))
			rig:status()
			rig.tasks[1].out("RESUMED\n")
			rig:expect("a resume makes the rules active again", {
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"after 4.5s",
				"resume = true",
				"status resuming mode=ergopti_mode_A phase=resuming revoked=ergopti_revoked_A token=A",
				"cancel 4.5s",
				"lease.phase -> phase active A",
				"lease.resume -> resumed true resumed",
			})
			rig:call("resume", rig:client("again"))
			rig:call("resume")
			rig:expect("nothing is sent for the current state", {
				"lease.resume -> again true already-active",
				"resume = true",
				"resume = true",
			})
		end)
	end)

	helpers.it("answers a paused generation's pause at once", function()
		Rig.run_ready(function(rig)
			rig:ready(true)
			rig:forget()
			rig:call("pause", rig:client("paused"))
			rig:status()
			rig:expect("paused already, and now by the user's intent", {
				"lease.pause -> paused true already-paused",
				"pause = true",
				"status paused activation_blocked=true mode=ergopti_mode_A phase=paused revoked=ergopti_revoked_A token=A",
			})
		end)
	end)
end)





helpers.describe("lease controller pause and resume refused", function()
	helpers.it("refuses a command nobody can execute", function()
		Rig.run_ready(function(rig, controller)
			rig:call("pause", rig:client("paused"))
			rig:expect("no generation", {
				"error | Cannot change pause state — no live",
				"lease.command -> paused false no-live-lease",
				"pause = false",
			})
			controller.token()
			rig:forget()
			rig:call("resume", rig:client("resumed"))
			rig:call("pause", rig:client("paused"))
			rig:expect("no worker yet", {
				"error | resume | A",
				"lease.resume -> resumed false watchdog-not-started",
				"resume = false",
				"error | pause | A",
				"lease.pause -> paused false watchdog-not-started",
				"pause = false",
			})
			controller.stop()
			rig:forget()
			rig:call("resume", rig:client("resumed"))
			rig:expect("stopped", {
				"error | Cannot change pause state — no live",
				"lease.command -> resumed false no-live-lease",
				"resume = false",
			})
		end)
	end)

	helpers.it("refuses an acknowledgment of the other transition", function()
		for _, case in ipairs({ { false, "pause", "RESUMED" }, { true, "resume", "PAUSED" } }) do
			Rig.run_ready(function(rig, controller)
				rig:ready(case[1])
				controller[case[2]](rig:client("changed"))
				rig:forget()
				rig.tasks[1].out(case[3] .. "\n")
				local reason = "unexpected " .. case[3] .. " acknowledgement"
				rig:expect(case[3] .. " does not answer " .. case[2], {
					"cancel 4.5s", "cancel 5s", "lease.phase -> phase fencing A", "error | A | " .. reason,
					"exposure a Karabiner lease fence that switched Ergopti's rules off", "counted " .. reason,
					"memory of it", "warn | A | " .. reason,
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
				})
				rig.tasks[2].exit(0)
				rig:expect("the caller hears the failure after the fence", {
					"info | A", "lease.phase -> phase failed A", "lease.command -> changed false " .. reason,
				})
			end)
		end
	end)
end)





helpers.describe("lease controller commands sharing the wire", function()
	helpers.it("joins the same intent and replaces the opposite one in the queue", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause 1"))
			rig:forget()
			rig:call("pause", rig:client("pause 2"))
			rig:call("pause")
			rig:call("resume", rig:client("resume 1"))
			rig:status()
			rig:call("resume", rig:client("resume 2"))
			rig:call("resume")
			rig:expect("one queued resume holds both callers", {
				"pause = true",
				"pause = true",
				"resume = true",
				"status pausing activation_blocked=true mode=ergopti_mode_A phase=pausing revoked=ergopti_revoked_A token=A",
				"resume = true",
				"resume = true",
			})
			rig.tasks[1].out("PAUSED\n")
			rig:expect("the pause settles, then the queued resume is sent", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause 1 true paused",
				"lease.pause -> pause 2 true paused",
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"after 4.5s",
			})
			rig.tasks[1].out("RESUMED\n")
			rig:expect("both resumes settle", {
				"cancel 4.5s",
				"lease.phase -> phase active A",
				"lease.resume -> resume 1 true resumed",
				"lease.resume -> resume 2 true resumed",
			})
		end)
	end)

	helpers.it("drops a queued opposite intent when the live one is asked again", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause 1"))
			controller.resume(rig:client("resume"))
			rig:forget()
			rig:call("pause", rig:client("pause 2"))
			rig:expect("the last intent is the one on the wire", {
				"lease.command -> resume false superseded-by-pause",
				"pause = true",
			})
			rig.tasks[1].out("PAUSED\n")
			rig:expect("no resume follows", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause 1 true paused",
				"lease.pause -> pause 2 true paused",
			})
		end)
	end)
end)





helpers.describe("lease controller superseded commands", function()
	helpers.it("supersedes a queued intent in both directions behind a heartbeat", function()
		for _, case in ipairs({ { false, "pause", "resume" }, { true, "resume", "pause" } }) do
			Rig.run_ready(function(rig, controller)
				rig:ready(case[1])
				controller.refresh_liveness()
				controller[case[2]](rig:client("change"))
				rig:forget()
				rig:call(case[3], rig:client("back"))
				rig:expect("back to the settled phase before anything was sent", {
					"lease.command -> change false superseded-by-" .. case[3],
					"lease." .. case[3] .. " -> back true already-" .. (case[1] and "paused" or "active"),
					case[3] .. " = true",
				})
				rig.tasks[1].out("PONG 1\n")
				rig:expect("the heartbeat dispatches nothing", { "cancel 4.5s" })
			end)
		end
	end)

	helpers.it("replaces a queued resume by a pause during a start, then the reverse", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			controller.resume(rig:client("resume 1"))
			rig:forget()
			rig:call("pause", rig:client("pause"))
			rig:call("resume", rig:client("resume 2"))
			rig:expect("each queued intent hears what replaced it", {
				"lease.command -> resume 1 false superseded-by-pause",
				"pause = true",
				"lease.command -> pause false superseded-by-resume",
				"resume = true",
			})
		end)
	end)

	helpers.it("lets a rejected caller publish a newer intent", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			controller.resume(rig:client("resume 1", function() rig:call("resume", rig:client("resume 2")) end))
			rig:forget()
			rig:call("pause", rig:client("pause"))
			rig:expect("the newer resume supersedes the pause that rejected it", {
				"lease.command -> resume 1 false superseded-by-pause",
				"lease.command -> pause false superseded-by-resume",
				"resume = true",
				"pause = true",
			})
			rig.tasks[1].out("READY\n")
			rig:expect("and is satisfied by the start", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.command -> resume 2 true already-active",
			})
		end)
	end)
end)





helpers.describe("lease controller commands and stops", function()
	helpers.it("answers a pause whose rejected caller stopped the generation", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause 1"))
			controller.resume(rig:client("resume", function() rig:call("stop", "quit") end))
			rig:forget()
			rig:call("pause", rig:client("pause 2"))
			rig:expect("the generation is stopping", {
				"lease.command -> resume false superseded-by-pause",
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | quit",
				"cancel 4.5s",
				"lease.command -> pause 1 false lease-stopping",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
				"lease.pause -> pause 2 false generation-stopping",
				"pause = true",
			})
		end)
	end)

	helpers.it("answers a pause whose rejected caller saw the live one complete", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause 1"))
			controller.resume(rig:client("resume", function() rig.tasks[1].out("PAUSED\n") end))
			rig:forget()
			rig:call("pause", rig:client("pause 2"))
			rig:expect("the command it wanted to join is gone", {
				"lease.command -> resume false superseded-by-pause",
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause 1 true paused",
				"lease.pause -> pause 2 false generation-stopping",
				"pause = true",
			})
		end)
	end)
end)





helpers.describe("lease controller commands of a generation that ends", function()
	helpers.it("settles live and queued commands when the generation is stopped", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("paused"))
			controller.resume(rig:client("resumed"))
			rig:forget()
			rig:call("stop", "quit", rig:client("stopped"))
			rig:expect("each caller hears that the stop superseded it", {
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | quit",
				"cancel 4.5s",
				"lease.command -> paused false lease-stopping",
				"lease.command -> resumed false lease-stopping",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
			})
			rig.tasks[1].out("PAUSED\nRESUMED\nPONG 9\n")
			rig:expect("answers to superseded commands are ignored", {})
			rig.tasks[1].out("STOPPED\n")
			rig:expect("STOPPED settles the stop", {
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
			})
		end)
	end)

	helpers.it("settles live and queued commands when the generation fails", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("paused"))
			controller.resume(rig:client("resumed"))
			rig.tasks[1].out("HELLO\n")
			rig:forget()
			rig.tasks[2].exit(0)
			rig:expect("both hear the failure after the fence", {
				"info | A",
				"lease.phase -> phase failed A",
				"lease.command -> paused false unknown watchdog protocol line: HELLO",
				"lease.command -> resumed false unknown watchdog protocol line: HELLO",
			})
			rig:call("pause", rig:client("late"))
			rig:expect("a failed generation takes no command", {
				"error | Cannot change pause state — no live",
				"lease.command -> late false no-live-lease",
				"pause = false",
			})
		end)
	end)
end)





helpers.describe("lease controller command writes", function()
	helpers.it("fails the generation when a command cannot be written", function()
		for _, refusal in ipairs({ false, "raise", "nothing" }) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:forget()
				rig.input_answers = { refusal }
				rig:call("pause", rig:client("paused"))
				rig:expect("a pause that never left", {
					"lease.phase -> phase pausing A", "write 1 PAUSE\\n", "cancel 5s",
					"lease.phase -> phase fencing A", "error | A | could not send PAUSE",
					"exposure a Karabiner lease fence that switched Ergopti's rules off",
					"counted could not send PAUSE", "memory of it",
					"warn | A | could not send PAUSE",
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
					"close 1", "pause = true",
				})
			end)
		end
	end)

	helpers.it("arms no deadline for an acknowledgment delivered by the write", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("PAUSED\n"); return true end }
			rig:call("pause", rig:client("paused"))
			rig:expect("the answer came first", {
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"lease.phase -> phase paused A",
				"lease.pause -> paused true paused",
				"pause = true",
			})
			rig.input_answers = { function() rig.tasks[1].out("HELLO\n"); return true end }
			rig:call("resume", rig:client("resumed"))
			rig:expect("a failure inside the write arms nothing either", {
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"resume = true",
			})
		end)
	end)
end)
