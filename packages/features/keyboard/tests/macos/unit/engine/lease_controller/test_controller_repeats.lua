--- tests/unit/keyboard/engine/lease_controller/test_controller_repeats.lua

--- ==============================================================================
--- MODULE: Lease Controller Repeated Signals
--- DESCRIPTION:
--- A signal that comes twice, or a list of callers that was already answered, is
--- never answered again, and what a generation leaves behind says nothing false.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")
local A, B = Rig.TOKENS.A, Rig.TOKENS.B





helpers.describe("lease controller callers", function()
	helpers.it("answers each caller of a start once, even when the lease fails later", function()
		Rig.run_ready(function(rig, controller)
			for _, name in ipairs({ "first", "second", "third", "fourth" }) do controller.start(rig:client(name)) end
			rig:forget()
			rig.tasks[1].out("READY\nHELLO\n")
			rig:forget()
			rig.tasks[2].exit(0, "", "")
			rig:expect("the failure has nobody left to tell", { "info | A", "lease.phase -> phase failed A" })
		end)
	end)

	helpers.it("logs nothing about a caller that behaves", function()
		Rig.run_ready(function(rig, controller)
			local heard = {}
			controller.start(function(...) heard = table.pack(...) end)
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:expect("no error for a callback that returns", {
				"cancel 11.5s", "every 5s", "lease.phase -> phase active A", "info | A | active",
			})
			helpers.assert_true(helpers.deep_equal(heard, { n = 2, true, "ready" }))
		end)
	end)

	helpers.it("ignores a second STOPPED", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig.tasks[1].out("STOPPED\n")
			rig:forget()
			rig.tasks[1].out("STOPPED\n")
			rig:expect("the stop was already answered", { "close 1" })
		end)
	end)
end)





helpers.describe("lease controller tokens and observations", function()
	helpers.it("never gives the token of an earlier generation again", function()
		Rig.run_ready(function(rig, controller)
			rig.uuids = { A, A, B }
			controller.token()
			controller.stop()
			helpers.assert_eq(controller.token(), B, "the host repeated the first identifier")
		end)
	end)

	helpers.it("prepares a new generation for a listener that reacts to a refused launch", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase == "failed" then rig:call("token") end
			end))
			rig.start_answers = { false }
			controller.start()
			rig:forget()
			rig:call("token")
			rig:status()
			rig:expect("the new generation outlives the refused one", {
				"token = B", "status prepared mode=ergopti_mode_B phase=prepared revoked=ergopti_revoked_B token=B",
			})
		end)
	end)

	helpers.it("names no generation for a listener that cannot get a new one", function()
		Rig.run(function(rig, controller)
			controller.init(rig:client("phase", function(phase)
				if phase ~= "failed" then return end
				rig.write_answers = { false }
				rig:call("token")
				rig:status()
			end))
			rig.start_answers = { false }
			rig:call("token")
			rig:forget()
			controller.start()
			local seen = {}
			for _, event in ipairs(rig.trace) do seen[event.text or event.log] = true end
			helpers.assert_true(seen["token = nil"], "the settings refused the new token")
			helpers.assert_true(seen["status failed phase=failed"], "the refused generation is not named any more")
		end)
	end)

	helpers.it("refuses a token whose record is absent after its write", function()
		Rig.run_ready(function(rig, controller)
			package.loaded["core.fs.adapters.storage"].read_exact = function() return true, nil end
			rig:call("token")
			rig:expect("nothing was stored", { "error | A", "token = nil" })
			helpers.assert_eq(controller.status(), "failed")
		end)
	end)

	helpers.it("spares the newest probe when a much older one is canceled", function()
		Rig.run_ready(function(rig, controller)
			local oldest = controller.probe_guardian_status(rig:client("oldest"))
			controller.probe_guardian_status(rig:client("middle"))
			controller.probe_guardian_status(rig:client("newest"))
			oldest.terminate()
			rig:forget()
			rig.tasks[3].exit(0, "ready\n", "")
			rig:expect("the newest answers", { "guardian status probe -> newest ready nil" })
		end)
	end)
end)





helpers.describe("lease controller status after an end", function()
	helpers.it("blocks no activation for a command the end settled", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause()
			controller.resume()
			controller.stop()
			rig:forget()
			rig:status()
			rig:expect("the pause was superseded, then stopped", {
				"status stopping mode=ergopti_mode_A phase=stopping revoked=ergopti_revoked_A token=A",
			})
		end)
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause()
			controller.resume()
			rig.tasks[1].out("HELLO\n")
			rig.timer_faults["after 1s"] = "uncommitted"
			rig.tasks[2].exit(1, "", "busy")
			local _, snapshot = controller.status()
			helpers.assert_eq(snapshot.phase, "fencing")
			helpers.assert_eq(snapshot.activation_blocked, false)
		end)
	end)

	helpers.it("retries a refused cancellation when the fence completes", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig.cancel_answers = { false, false, false }
			controller.stop()
			rig.tasks[1].exit(0, "", "")
			rig:forget()
			rig.cancel_answers = {}
			rig.tasks[2].exit(0, "", "")
			rig:expect("the heartbeat timer is cancelable again", {
				"info | A", "cancel 5s", "lease.phase -> phase idle nil",
			})
		end)
	end)
end)





helpers.describe("lease controller fence of another generation", function()
	helpers.it("settles no stop that did not cover the unproven generation", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("first", rig:client("first"))
			rig:ready()
			rig.tasks[2].out("HELLO\n")
			rig.timer_faults["after 1s"] = "uncommitted"
			rig:forget()
			rig.tasks[3].exit(1, "", "busy")
			rig:expect("the first stop still waits for its own worker", {
				"error | B | exit 1 | busy", "after 1s", "cancel 1s", "error | B | invalid handle",
				"error | B | 1 attempt(s) | fallback-retry-unavailable",
			})
			rig.tasks[1].out("STOPPED\n")
			rig:expect("and hears its own proof", {
				"cancel 7s", "close 1", "lease.phase -> phase fencing A", "lease.stop -> first true stopped",
			})
		end)
	end)

	helpers.it("believes a last revoker that succeeded inside a start reported as refused", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig.tasks[1].out("HELLO\n")
			rig.tasks[2].exit(1, "", "busy")
			rig:fire(1)
			rig.tasks[3].exit(1, "", "busy")
			rig:forget()
			rig.start_answers = { function() rig.tasks[4].exit(0, "", ""); return false end }
			rig:fire(1)
			rig:expect("the proven fence is not reported as exhausted", {
				"warn | A | HELLO", "spawn 4 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"info | A", "lease.phase -> phase failed A", "error | A | retrying",
			})
			helpers.assert_eq(controller.token(), B, "a new lease is allowed")
		end)
	end)
end)
