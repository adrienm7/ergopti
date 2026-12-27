--- tests/unit/keyboard/engine/lease_controller/test_controller_late_reports.lua

--- ==============================================================================
--- MODULE: Lease Controller Late Reports
--- DESCRIPTION:
--- A process may report at an unexpected moment: while its deadline is being
--- judged, after its launch was refused, or twice. The answer that came first
--- stands, and a newer request keeps its own process.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller report at an unexpected moment", function()
	helpers.it("believes a READY read while its deadline is being judged", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig.turn_answers = { function() rig.tasks[1].out("READY\n"); return true end }
			rig:fire(11.5)
			rig:forget()
			rig.turn(true)
			rig:status()
			rig:expect("the probe that asked no longer judges the worker", {
				"status active mode=ergopti_mode_A phase=active revoked=ergopti_revoked_A token=A",
			})
		end)
	end)

	helpers.it("hears nothing from a guardian probe whose construction was refused", function()
		Rig.run_ready(function(rig)
			local port = package.loaded["core.process.adapters.shell_runner"]
			local report
			port.spawn = function(_, _, on_done) report = on_done; return nil end
			rig:call("probe_guardian_status", rig:client("refused"))
			report(0, "ready\n", "")
			rig:status()
			rig:expect("the refusal was the answer", {
				"probe_guardian_status = nil helper-unavailable", "status idle phase=idle",
			})
		end)
	end)

	helpers.it("answers a guardian probe whose end cannot be observed", function()
		Rig.run_ready(function(rig)
			rig.shape_handle = function(handle)
				handle.onSettled = function() error("no observer here", 0) end
			end
			rig:call("probe_guardian_status", rig:client("observed"))
			rig.tasks[1].exit(0, "ready\n", "")
			rig:expect("only a registration needs to know that its process is gone", {
				"spawn 1 /helper --remap-guardian-status", "probe_guardian_status = handle nil",
				"guardian status probe -> observed ready nil",
			})
		end)
	end)

	helpers.it("keeps the newer settings request when the older process reports again", function()
		Rig.run_ready(function(rig, controller)
			controller.probe_guardian_status(function() end)
			rig.tasks[1].exit(0, "requires_approval\n", "")
			controller.open_guardian_settings(rig:client("older"))
			rig.tasks[2].exit(0, "opened\n", "")
			controller.open_guardian_settings(rig:client("newer"))
			rig:forget()
			rig.tasks[2].exit(0, "opened\n", "")
			rig:call("open_guardian_settings", rig:client("joined"))
			rig.tasks[3].exit(0, "opened\n", "")
			rig:expect("a third click joins the newer process", {
				"open_guardian_settings = true", "lease.open_guardian_settings -> newer true opened",
				"lease.open_guardian_settings -> joined true opened",
			})
		end)
	end)
end)
