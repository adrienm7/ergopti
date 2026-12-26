--- tests/unit/keyboard/engine/lease_controller/test_controller_stop.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop
--- DESCRIPTION:
--- A stop is answered only when every generation that could still write a managed
--- variable is fenced, and says how that was proven.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")
local A, B, C = Rig.TOKENS.A, Rig.TOKENS.B, Rig.TOKENS.C





helpers.describe("lease controller stop of one generation", function()
	helpers.it("asks the worker and settles on its STOPPED", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:status()
			rig:expect("the stop is accepted", {
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | disabled",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
				"status stopping mode=ergopti_mode_A phase=stopping revoked=ergopti_revoked_A token=A",
			})
			rig.tasks[1].out("STOPPED\n")
			rig:status()
			rig:expect("STOPPED ends the generation", {
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
				"status idle phase=idle",
			})
			rig.tasks[1].exit(0, "", "")
			rig:expect("the worker's exit needs no revoker", {
				"info | A | exit 0 | STOPPED acknowledged",
			})
		end)
	end)

	helpers.it("accepts a callback alone and a stop without a reason", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig:call("stop", rig:client("stopped"))
			rig.tasks[1].out("STOPPED\n")
			rig:expect("the callback is not taken for a reason", {
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | unspecified",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
			})
			rig:call("stop", rig:client("again"))
			rig:call("stop", "disabled", "not a function")
			rig:call("stop")
			rig:expect("nothing is left to stop", {
				"lease.stop -> again true already-stopped",
				"stop = true",
				"stop = true",
				"stop = true",
			})
		end)
	end)
end)





helpers.describe("lease controller stop of a start", function()
	helpers.it("settles the start it interrupts", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:forget()
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:expect("the caller of start hears the stop", {
				"lease.phase -> phase stopping A",
				"info | A | disabled",
				"cancel 11.5s",
				"lease.start -> started false stopped-before-ready",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
			})
			rig.tasks[1].out("READY\n")
			rig.tasks[1].out("READY\nSTOPPED\n")
			rig:expect("the late READY is no violation", {
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
			})
		end)
	end)
end)





helpers.describe("lease controller stop without a worker answer to wait for", function()
	helpers.it("forgets a generation that never had a worker", function()
		Rig.run_ready(function(rig, controller)
			controller.token()
			rig:forget()
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:expect("stopped at once", {
				"lease.phase -> phase stopping A",
				"info | A | disabled",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
				"stop = true",
			})
		end)
	end)

	helpers.it("clears a failed phase without a generation", function()
		Rig.run_ready(function(rig, controller)
			rig.start_answers = { false }
			controller.start()
			rig:forget()
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:status()
			rig:expect("the failure is acknowledged", {
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true already-stopped",
				"stop = true",
				"status idle phase=idle",
			})
		end)
	end)

	helpers.it("reports a worker input that does not close without undoing STOPPED", function()
		for _, refusal in ipairs({ false, "raise", "nothing" }) do
			Rig.run_ready(function(rig, controller)
				rig:ready()
				controller.stop("disabled", rig:client("stopped"))
				rig:forget()
				rig.close_answers = { refusal }
				rig.tasks[1].out("STOPPED\n")
				rig:expect("STOPPED stays the answer", {
					"cancel 7s", "close 1", "warn | A | close", "lease.phase -> phase idle nil",
					"lease.stop -> stopped true stopped",
				})
			end)
		end
	end)
end)





helpers.describe("lease controller stop that the worker does not acknowledge", function()
	helpers.it("revokes the exact variables when the stop cannot be written", function()
		for _, refusal in ipairs({ false, "raise", "nothing" }) do
			Rig.run_ready(function(rig, controller)
				rig:ready()
				rig:forget()
				rig.input_answers = { refusal }
				rig:call("stop", "disabled", rig:client("stopped"))
				rig:expect("the fence replaces the acknowledgment", {
					"cancel 5s", "lease.phase -> phase stopping A", "info | A | disabled", "write 1 STOP\\n",
					"error | A | stop channel failure",
					"exposure a Karabiner lease fence that switched Ergopti's rules off",
					"counted stop channel failure", "memory of it",
					"warn | A | stop channel failure",
					"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
					"stop = true",
				})
				helpers.assert_eq(controller.status(), "fencing")
				rig.tasks[2].exit(0)
				rig:expect("the caller hears a stop, not a failure", {
					"info | A", "lease.phase -> phase idle nil", "lease.stop -> stopped true fallback-revoked",
				})
			end)
		end
	end)

	helpers.it("arms no deadline for a STOPPED delivered by the write", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("STOPPED\n"); return true end }
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:expect("stopped inside the write", {
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | disabled",
				"write 1 STOP\\n",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
				"stop = true",
			})
		end)
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.input_answers = { function() rig.tasks[1].out("HELLO\n"); return true end }
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:expect("failed inside the write", {
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | disabled",
				"write 1 STOP\\n",
				"error | A | unknown watchdog protocol line: HELLO",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted unknown watchdog protocol line: HELLO",
				"memory of it",
				"warn | A | unknown watchdog protocol line: HELLO",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
				"stop = true",
			})
		end)
	end)
end)





helpers.describe("lease controller stop and the worker's exit", function()
	helpers.it("revokes redundantly when the worker exits before its STOPPED is read", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig:forget()
			rig.tasks[1].exit(0, "", "")
			rig:expect("the exit alone proves nothing", {
				"warn | A | watchdog completion",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"info | A | exit 0 | awaiting final STOPPED chunk",
			})
			rig.tasks[1].out("STOPPED\n")
			rig:expect("the last chunk may still complete the protocol", {
				"cancel 7s",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
			})
			rig.tasks[2].exit(1, "", "too late")
			rig.tasks[2].exit(0, "", "")
			rig:expect("the revoker has nothing left to say", {})
		end)
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig:forget()
			rig.tasks[1].exit(73, "STOPPED\n", "")
			rig:expect("a STOPPED delivered with the exit is enough", {
				"cancel 7s",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
				"info | A | exit 73 | STOPPED acknowledged",
			})
		end)
	end)

	helpers.it("starts one revoker for an exit that follows a failed stop", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig:fire(7)
			rig:forget()
			rig.tasks[1].exit(0, "", "")
			rig:expect("the first revoker is still running", {
				"info | A | exit 0 | awaiting final STOPPED chunk",
			})
			rig.tasks[2].exit(0, "", "")
			rig:expect("and settles the stop", {
				"info | A",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true fallback-revoked",
			})
			rig.tasks[1].exit(0, "", "")
			rig:expect("a fenced generation is not revoked again", {
				"info | A | exit 0 | awaiting final STOPPED chunk",
			})
		end)
	end)
end)





helpers.describe("lease controller stop of several generations", function()
	helpers.it("waits for every older generation", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("first", rig:client("first"))
			rig:ready()
			controller.stop("second", rig:client("second"))
			rig:call("stop", "third", rig:client("third"))
			rig:forget()
			rig.tasks[2].out("STOPPED\n")
			rig:status()
			rig:expect("the newer one alone settles nothing", {
				"cancel 7s",
				"close 2",
				"lease.phase -> phase stopping B",
				"status stopping mode=ergopti_mode_A phase=stopping revoked=ergopti_revoked_A token=A",
			})
			rig.tasks[1].out("STOPPED\n")
			rig:status()
			rig:expect("the older one settles every stop", {
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> third true stopped",
				"lease.stop -> second true stopped",
				"lease.stop -> first true stopped",
				"status idle phase=idle",
			})
		end)
	end)

	helpers.it("answers how the last fence was proven", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("first")
			rig:ready()
			controller.stop("second", rig:client("both"))
			rig.tasks[1].exit(0, "", "")
			rig:forget()
			rig.tasks[3].exit(0, "", "")
			rig:expect("one generation revoked", {
				"info | A",
				"lease.phase -> phase stopping A",
			})
			rig.tasks[2].out("STOPPED\n")
			rig:expect("the revoked one stays in the reason", {
				"cancel 7s",
				"close 2",
				"lease.phase -> phase idle nil",
				"lease.stop -> both true fallback-revoked",
			})
		end)
	end)
end)





helpers.describe("lease controller stop beside a live generation", function()
	helpers.it("keeps a live generation's phase while an older one is fenced", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("replaced")
			rig:ready()
			rig:forget()
			rig.tasks[1].out("STOPPED\n")
			rig:status()
			rig:expect("no phase is published over the live one", {
				"cancel 7s",
				"close 1",
				"status active mode=ergopti_mode_B phase=active revoked=ergopti_revoked_B token=B",
			})
		end)
	end)

	helpers.it("settles a failure as stopped once a stop covers it", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig.tasks[1].out("HELLO\n")
			rig:forget()
			rig:call("stop", "disabled", rig:client("stopped"))
			rig:status()
			rig:expect("the fence is still running", {
				"stop = true",
				"status fencing fallback_attempts=1 mode=ergopti_mode_A phase=fencing revoked=ergopti_revoked_A token=A",
			})
			rig.tasks[2].exit(0)
			rig:expect("idle, not failed", {
				"info | A",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true fallback-revoked",
			})
		end)
	end)
end)





helpers.describe("lease controller exact stop", function()
	helpers.it("stops only the exact generation it is given", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("replaced")
			rig:ready()
			rig:forget()
			for _, invalid in ipairs({ "token", 12, A:upper() }) do
				rig:call("stop_exact", invalid, "mount failed", rig:client("invalid"))
				rig:expect("no token: " .. tostring(invalid), {
					"lease.stop_exact -> invalid false invalid-token", "stop_exact = false",
				})
			end
			rig:call("stop_exact", C, "mount failed", rig:client("gone"))
			rig:expect("a generation nobody knows is gone", {
				"lease.stop_exact -> gone true generation-gone",
				"stop_exact = true",
			})
			rig:call("stop_exact", A, "mount failed", rig:client("retiring"))
			rig:expect("a retiring one is joined", {
				"stop_exact = true",
			})
			rig.tasks[1].out("STOPPED\n")
			rig:expect("and settles its own stop only", {
				"cancel 7s",
				"close 1",
				"lease.stop -> retiring true stopped",
			})
			rig:call("stop_exact", B, "mount failed", rig:client("current"))
			rig:expect("the live one is stopped", {
				"cancel 5s",
				"lease.phase -> phase stopping B",
				"info | B | mount failed",
				"write 2 STOP\\n",
				"after 7s",
				"stop_exact = true",
			})
		end)
		Rig.run_ready(function(rig)
			rig:call("stop_exact", A, "mount failed", rig:client("idle"))
			rig:expect("nothing ran yet", {
				"lease.stop_exact -> idle true generation-gone",
				"stop_exact = true",
			})
		end)
	end)

	helpers.it("lets a stop callback acquire a new lease", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("restart", rig:client("stopped", function()
				rig:status()
				rig:call("start", rig:client("started"))
			end))
			rig:forget()
			rig.tasks[1].out("STOPPED\n")
			rig:expect("the callback sees the settled phase", {
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"lease.stop -> stopped true stopped",
				"status idle phase=idle",
				"evidence | fresh | tombstone-monotone | 0 | 2",
				"lease.phase -> phase prepared B",
				"debug | B",
				"start | B",
				"lease.phase -> phase starting B",
				"spawn 2 /helper --karabiner-lease-worker /cli ergopti_mode_B ergopti_revoked_B 1 5",
				"after 11.5s",
				"success | B",
				"start = true",
			})
		end)
	end)
end)
