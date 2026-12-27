--- tests/unit/keyboard/engine/lease_controller/test_controller_start_commands.lua

--- ==============================================================================
--- MODULE: Lease Controller Commands Before READY
--- DESCRIPTION:
--- A pause or resume asked while the worker starts is kept until READY, then sent,
--- settled at once or superseded by a newer one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller commands accepted before READY", function()
	helpers.it("applies the last intent once the worker is ready", function()
		for _, case in ipairs({
			{ "start", "pause", "write 1 PAUSE\\n" }, { "start_paused", "resume", "write 1 RESUME\\n" },
		}) do
			Rig.run_ready(function(rig, controller)
				controller[case[1]]()
				controller[case[2]](rig:client("changed"))
				rig:forget()
				rig.tasks[1].out("READY\n")
				local written = {}
				for _, event in ipairs(rig.trace) do written[#written + 1] = event.text end
				helpers.assert_true(helpers.deep_equal({ written[#written - 1], written[#written] },
					{ case[3], "after 4.5s" }), "the opposite intent is sent after READY")
			end)
		end
	end)

	helpers.it("blocks no activation for a resume that waits", function()
		Rig.run_ready(function(rig, controller)
			local seen = {}
			local function blocked()
				local _, snapshot = controller.status()
				seen[#seen + 1] = snapshot.activation_blocked
			end
			controller.start(blocked)
			controller.resume()
			blocked()
			rig.tasks[1].out("READY\n")
			helpers.assert_true(helpers.deep_equal(seen, { false, false }),
				"neither the queued resume nor the one held during READY blocks")
		end)
	end)

	helpers.it("settles an intent the initial state already satisfies", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:call("resume", rig:client("resumed"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:expect("active already", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> started true ready",
				"lease.command -> resumed true already-active",
			})
		end)
		Rig.run_ready(function(rig, controller)
			controller.start_paused(rig:client("started"))
			rig:call("pause", rig:client("paused"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:expect("paused already", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase paused A",
				"info | A | paused",
				"lease.start -> started true ready-paused",
				"lease.command -> paused true already-paused",
			})
		end)
	end)
end)





helpers.describe("lease controller commands published at READY", function()
	helpers.it("lets an intent published by the start callback win over the queued one", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started", function() rig:call("pause", rig:client("newer pause")) end))
			controller.resume(rig:client("older resume"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:expect("the older resume is superseded", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> started true ready",
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"after 4.5s",
				"pause = true",
				"lease.command -> older resume false superseded-by-pause",
			})
		end)
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started", function()
				rig:status()
				rig:call("pause", rig:client("newer pause"))
			end))
			controller.pause(rig:client("older pause"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:expect("the same intent joins the live command", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> started true ready",
				"status active activation_blocked=true mode=ergopti_mode_A phase=active revoked=ergopti_revoked_A token=A",
				"lease.phase -> phase pausing A",
				"write 1 PAUSE\\n",
				"after 4.5s",
				"pause = true",
			})
			rig.tasks[1].out("PAUSED\n")
			rig:expect("both pauses settle, the older first", {
				"cancel 4.5s",
				"lease.phase -> phase paused A",
				"lease.pause -> older pause true paused",
				"lease.pause -> newer pause true paused",
			})
		end)
	end)

	helpers.it("settles the queued intent when a start callback stops the generation", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started", function() rig:call("stop", "quit") end))
			controller.pause(rig:client("paused"))
			rig:forget()
			rig.tasks[1].out("READY\n")
			rig:expect("a stopping generation takes no command", {
				"cancel 11.5s",
				"every 5s",
				"lease.phase -> phase active A",
				"info | A | active",
				"lease.start -> started true ready",
				"cancel 5s",
				"lease.phase -> phase stopping A",
				"info | A | quit",
				"write 1 STOP\\n",
				"after 7s",
				"stop = true",
				"lease.command -> paused false generation-stopping",
			})
		end)
	end)
end)





helpers.describe("lease controller READY without a heartbeat", function()
	helpers.it("publishes nothing when the heartbeat cannot be armed", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:forget()
			rig.timer_faults["every 5s"] = "uncommitted"
			rig.tasks[1].out("READY\n")
			rig:expect("READY without a heartbeat is a failure", {
				"cancel 11.5s",
				"every 5s",
				"cancel 5s",
				"lease.phase -> phase fencing A",
				"error | A | could not arm sequenced heartbeat timer: invalid handle",
				"exposure a Karabiner lease fence that switched Ergopti's rules off",
				"counted could not arm sequenced heartbeat timer: invalid handle",
				"memory of it",
				"warn | A | could not arm sequenced heartbeat timer: invalid handle",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
		end)
	end)
end)
