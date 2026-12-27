--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrance.lua

--- ==============================================================================
--- MODULE: Lease Controller Re-entrant Intents
--- DESCRIPTION:
--- A phase listener or a settled caller may publish a newer pause or resume at
--- once, and a prepared generation is resumed only while no pause is wanted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller phase listener re-entrance", function()
	helpers.it("keeps the newer intent published while a transition is announced", function()
		Rig.run(function(rig, controller)
			local asked = false
			controller.init(rig:client("phase", function(phase)
				if phase ~= "paused" or asked then return end
				asked = true
				rig:call("resume", rig:client("resume by listener"))
			end))
			rig:ready()
			controller.pause(rig:client("pause"))
			controller.resume(rig:client("resume queued"))
			rig:forget()
			rig.tasks[1].out("PAUSED\n")
			rig:expect("the listener's resume and the queued one are the same command", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"after 4.5s",
				"resume = true",
				"lease.pause -> pause true paused",
			})
			rig.tasks[1].out("RESUMED\n")
			rig:expect("both resumes settle, the queued one first", {
				"cancel 4.5s",
				"lease.phase -> phase active A",
				"lease.resume -> resume queued true resumed",
				"lease.resume -> resume by listener true resumed",
			})
		end)
	end)
end)





helpers.describe("lease controller caller re-entrance", function()
	helpers.it("settles a detached intent the re-entrant callback already satisfied", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause", function() rig:call("pause", rig:client("pause again")) end))
			controller.resume(rig:client("resume queued"))
			rig:forget()
			rig.tasks[1].out("PAUSED\n")
			rig:expect("a newer pause of a paused lease supersedes the queued resume", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause true paused",
				"lease.pause -> pause again true already-paused",
				"pause = true",
				"lease.command -> resume queued false superseded-by-pause",
			})
		end)
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("pause", function()
				rig.input_answers = { function() rig.tasks[1].out("RESUMED\n"); return true end }
				rig:call("resume", rig:client("resume again"))
			end))
			controller.resume(rig:client("resume queued"))
			rig:forget()
			rig.tasks[1].out("PAUSED\n")
			rig:expect("the queued resume finds the lease active already", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> pause true paused",
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"lease.phase -> phase active A",
				"lease.resume -> resume again true resumed",
				"resume = true",
				"lease.command -> resume queued true already-active",
			})
		end)
		Rig.run_ready(function(rig, controller)
			rig:ready(true)
			controller.resume(rig:client("resume", function()
				rig.input_answers = { function() rig.tasks[1].out("PAUSED\n"); return true end }
				rig:call("pause", rig:client("pause again"))
			end))
			controller.pause(rig:client("pause queued"))
			rig:forget()
			rig.tasks[1].out("RESUMED\n")
			rig:expect("the queued pause finds the lease paused already", {
				"cancel 4.5s",
				"lease.phase -> phase active A",
				"lease.resume -> resume true resumed",
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"lease.phase -> phase paused A",
				"lease.pause -> pause again true paused",
				"pause = true",
				"lease.command -> pause queued true already-paused",
			})
		end)
	end)
end)





helpers.describe("lease controller resume of a prepared generation", function()
	helpers.it("resumes the exact paused generation", function()
		Rig.run_ready(function(rig, controller)
			rig:ready(true)
			rig:forget()
			rig:call("resume_prepared", controller.token(), rig:client("resumed"))
			rig:expect("the mount is complete", {
				"lease.phase -> phase resuming A",
				"write 1 RESUME\\n",
				"after 4.5s",
				"resume_prepared = true",
			})
		end)
	end)

	helpers.it("refuses another generation or phase", function()
		Rig.run_ready(function(rig, controller)
			rig:call("resume_prepared", Rig.TOKENS.A, rig:client("resumed"))
			rig:expect("nothing was ever started", {
				"lease.resume_prepared -> resumed false prepared-generation-changed",
				"resume_prepared = false",
			})
			rig:ready()
			rig:forget()
			rig:call("resume_prepared", Rig.TOKENS.A, rig:client("resumed"))
			rig:expect("active already", {
				"lease.resume_prepared -> resumed false prepared-generation-changed",
				"resume_prepared = false",
			})
			controller.stop()
			rig:ready(true)
			rig:forget()
			rig:call("resume_prepared", Rig.TOKENS.A, rig:client("resumed"))
			rig:expect("the token of the generation it replaced", {
				"lease.resume_prepared -> resumed false prepared-generation-changed",
				"resume_prepared = false",
			})
		end)
	end)

	helpers.it("never overtakes the user's pause", function()
		Rig.run_ready(function(rig, controller)
			rig:ready(true)
			controller.pause()
			rig:forget()
			rig:call("resume_prepared", Rig.TOKENS.A, rig:client("resumed"))
			rig:expect("the user paused after READY", {
				"lease.resume_prepared -> resumed false pause-intent-pending",
				"resume_prepared = false",
			})
			controller.resume()
			rig.tasks[1].out("RESUMED\n")
			controller.pause()
			rig.tasks[1].out("PAUSED\n")
			controller.refresh_liveness()
			controller.resume()
			rig:forget()
			rig:call("resume_prepared", Rig.TOKENS.A, rig:client("resumed"))
			rig:expect("a queued resume is no pause: both are sent together", {
				"resume_prepared = true",
			})
		end)
	end)
end)
