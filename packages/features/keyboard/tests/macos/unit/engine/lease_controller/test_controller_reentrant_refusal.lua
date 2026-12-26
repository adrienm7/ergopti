--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_refusal.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside A Refused Launch
--- DESCRIPTION:
--- A listener may stop the lease when it hears that no worker could be launched.
--- Nothing is left to fence then, so the lease must not stay in its fencing phase.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while a refused launch is announced", function()
	helpers.it("leaves nothing to fence (lease-reentrant-refusal)", function()
		for _, refusal in ipairs({ "launch", "helper" }) do
			Rig.run(function(rig, controller)
				controller.init(rig:client("phase", function(phase)
					if phase == "failed" then rig:call("stop", "disabled", rig:client("stopped")) end
				end))
				if refusal == "launch" then rig.start_answers = { false } else rig.helper_error = "inode changed" end
				local reason = refusal == "launch" and "watchdog launch refused"
					or "native helper identity unavailable: inode changed"
				controller.token()
				rig:forget()
				controller.start(rig:client("started"))
				local seen = {}
				for _, event in ipairs(rig.trace) do
					if event.text and not event.text:find("^spawn") then seen[#seen + 1] = event.text end
				end
				helpers.assert_eq(table.concat(seen, "; "), table.concat({
					"lease.phase -> phase starting A", "lease.phase -> phase failed A", "lease.phase -> phase idle nil",
					"lease.stop -> stopped true already-stopped", "stop = true", "lease.start -> started false " .. reason,
				}, "; "), refusal)
				rig.helper_error = nil
				rig:forget()
				rig:status()
				rig:call("unregister_guardian", rig:client("removed"))
				rig:expect("idle, and the guardian can be removed: " .. refusal, {
					"status idle phase=idle", "spawn " .. #rig.tasks .. " /helper --unregister-remap-guardian",
					"unregister_guardian = true",
				})
			end)
		end
	end)
end)
