--- tests/unit/keyboard/engine/lease_controller/test_controller_start.lua

--- ==============================================================================
--- MODULE: Lease Controller Start
--- DESCRIPTION:
--- How one generation is launched, joined, refused and acknowledged, and what
--- its callers hear in each case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller start", function()
	helpers.it("launches one worker and reports its READY as active", function()
		Rig.run_ready(function(rig)
			rig.environment = { identity = "inode 12" }
			rig:call("start", rig:client("started"))
			rig:status()
			rig:expect("the launch is announced before its answer", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5 env=inode 12",
				"after 11.5s",
				"success | A | awaiting READY",
				"start = true",
				"status starting mode=ergopti_mode_A phase=starting revoked=ergopti_revoked_A token=A",
			})
			rig.clock = rig.clock + 0.99
			helpers.assert_eq(rig.tasks[1].out("READY\n", ""), true, "the stream stays open")
			rig:status()
			rig:expect("READY activates the generation", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> started true ready",
				"status active mode=ergopti_mode_A phase=active revoked=ergopti_revoked_A token=A",
			})
		end)
	end)

	helpers.it("launches a paused worker and reports its READY as paused", function()
		Rig.run_ready(function(rig)
			rig:call("start_paused", rig:client("started"))
			rig.tasks[1].out("READY\n")
			rig:status()
			rig:expect("a paused start never publishes active", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 2 5",
				"after 11.5s",
				"success | A",
				"start_paused = true",
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase paused A",
				"info | A | paused",
				"lease.start -> started true ready-paused",
				"status paused mode=ergopti_mode_A phase=paused revoked=ergopti_revoked_A token=A",
			})
		end)
	end)

	helpers.it("reports how long a slow READY took", function()
		for _, case in ipairs({ { 1, "1.00" }, { 6.25, "6.25" } }) do
			Rig.run_ready(function(rig, controller)
				controller.start()
				rig:forget()
				rig.clock = rig.clock + case[1]
				rig.tasks[1].out("READY\n")
				rig:expect("READY after " .. case[1] .. " s", {
					"cancel 11.5s", "every 5s", "lease.phase -> phase active A", "info | A | active",
					"info | A | " .. case[2] .. " s after launch | deadline 11.5 s",
				})
			end)
		end
	end)
end)





helpers.describe("lease controller start joined or repeated", function()
	helpers.it("joins a start in progress and refuses one that wants the other mode", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("first"))
			rig:forget()
			rig:call("start", rig:client("second"))
			rig:call("start", "not a function")
			rig:call("start_paused", rig:client("other mode"))
			rig:expect("only the same mode joins", {
				"start = true",
				"start = true",
				"error | A",
				"lease.start -> other mode false initial-state-mismatch",
				"start_paused = false",
			})
			rig.tasks[1].out("READY\n")
			rig:expect("every joined caller hears READY once, in order", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> first true ready",
				"lease.start -> second true ready",
			})
		end)
	end)

	helpers.it("answers a start of a live generation from its phase", function()
		for _, case in ipairs({
			{ false, "start", "true already-active" }, { false, "start_paused", "false initial-state-mismatch" },
			{ true, "start_paused", "true already-paused" }, { true, "start", "false initial-state-mismatch" },
		}) do
			Rig.run_ready(function(rig)
				rig:ready(case[1])
				rig:forget()
				rig:call(case[2], rig:client("again"))
				rig:expect(case[2] .. " of a generation started paused=" .. tostring(case[1]), {
					"lease.start -> again " .. case[3], case[2] .. " = " .. case[3]:match("^%a+"),
				})
			end)
		end
	end)

	helpers.it("refuses a start in the middle of a transition", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause()
			rig:forget()
			rig:call("start", rig:client("started"))
			rig:expect("pausing is no phase to start from", {
				"error | A | pausing",
				"lease.start -> started false invalid-phase",
				"start = false",
			})
			rig.tasks[1].out("PAUSED\n")
			controller.resume()
			rig:forget()
			rig:call("start_paused", rig:client("started"))
			rig:expect("resuming neither", {
				"error | A | resuming",
				"lease.start -> started false invalid-phase",
				"start_paused = false",
			})
		end)
	end)
end)





helpers.describe("lease controller start answered inside the launch", function()
	helpers.it("accepts a READY delivered inside the launch itself", function()
		Rig.run_ready(function(rig)
			rig.start_answers = { function() rig.tasks[1].out("READY\n"); return true end }
			rig:call("start", rig:client("started"))
			rig:expect("no deadline is armed for an answer already read", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> started true ready",
				"success | A | acknowledged READY",
				"start = true",
			})
		end)
	end)
end)





helpers.describe("lease controller start failures", function()
	helpers.it("releases every caller when no worker process ever existed", function()
		for _, case in ipairs({
			{ "the helper is refused", function(rig) rig.helper_error = "inode changed" end,
				"native helper identity unavailable: inode changed" },
			{ "the task is not constructed", function(rig) rig.spawn_answers = { false } end,
				"native helper identity unavailable: task construction failed" },
			{ "the launch is refused", function(rig) rig.start_answers = { false } end, "watchdog launch refused" },
			{ "the launch answers nothing", function(rig) rig.start_answers = { "nothing" } end, "watchdog launch refused" },
		}) do
			Rig.run_ready(function(rig, controller)
				case[2](rig)
				rig:call("start", rig:client("started"))
				local kept = {}
				for _, event in ipairs(rig.trace) do
					if not (event.text or ""):find("^spawn") then kept[#kept + 1] = event end
				end
				rig.trace = kept
				rig:expect(case[1], {
					"evidence | fresh", "lease.phase -> phase prepared A", "debug | A", "start | A",
					"lease.phase -> phase starting A", "lease.phase -> phase failed A",
					"lease.start -> started false " .. case[3], "error | A | " .. case[3], "start = false",
				})
				rig:status()
				rig:expect("nothing is left to fence", { "status failed phase=failed" })
				helpers.assert_eq(controller.token(), Rig.TOKENS.B, "a new start gets a new token")
			end)
		end
	end)

	helpers.it("settles commands accepted during a refused launch", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase ~= "starting" then return end
				rig:call("pause", rig:client("paused"))
			end))
			rig:forget()
			rig.start_answers = { false }
			rig:call("start", rig:client("started"))
			rig:expect("the queued pause is refused with the launch", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"pause = true",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"lease.phase -> phase failed A",
				"lease.start -> started false watchdog launch refused",
				"lease.command -> paused false watchdog launch refused",
				"error | A | watchdog launch refused",
				"start = false",
			})
		end)
	end)
end)





helpers.describe("lease controller launch of uncertain outcome", function()
	helpers.it("fences a launch that raised, because a worker may exist", function()
		Rig.run_ready(function(rig)
			rig.start_answers = { "raise" }
			rig:call("start", rig:client("started"))
			rig:status()
			rig:expect("the exact variables are revoked", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"lease.phase -> phase fencing A",
				"error | A | watchdog start raised",
				"counted watchdog start raised",
				"memory of it",
				"warn | A | watchdog start raised",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"start = false",
				"status fencing fallback_attempts=1 mode=ergopti_mode_A phase=fencing revoked=ergopti_revoked_A token=A",
			})
		end)
	end)

	helpers.it("rejects a handle that cannot be started", function()
		Rig.run_ready(function(rig)
			rig.shape_handle = function(handle, task) if task.id == 1 then handle.start = "start" end end
			rig:call("start", rig:client("started"))
			rig:expect("nothing was launched", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"lease.phase -> phase fencing A",
				"error | A | watchdog start raised",
				"counted watchdog start raised",
				"memory of it",
				"warn | A | watchdog start raised",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"start = false",
			})
		end)
	end)
end)





helpers.describe("lease controller launch that fails at once", function()
	helpers.it("answers false when the worker broke the protocol inside the launch", function()
		Rig.run_ready(function(rig)
			rig.start_answers = { function() rig.tasks[1].out("HELLO\n"); return true end }
			rig:call("start", rig:client("started"))
			rig:expect("a failed generation is not a started one", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"lease.phase -> phase fencing A",
				"error | A | unknown watchdog protocol line: HELLO",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"after 11.5s",
				"start = false",
			})
		end)
	end)

	helpers.it("answers false when the READY deadline cannot be armed", function()
		Rig.run_ready(function(rig)
			rig.timer_faults["after 11.5s"] = "uncommitted"
			rig:call("start", rig:client("started"))
			rig:expect("a worker nobody watches is fenced", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"after 11.5s",
				"cancel 11.5s",
				"lease.phase -> phase fencing A",
				"error | A | could not arm timeout for READY: invalid handle",
				"counted could not arm timeout for READY: invalid handle",
				"memory of it",
				"warn | A | could not arm timeout for READY: invalid handle",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"start = false",
			})
		end)
	end)
end)
