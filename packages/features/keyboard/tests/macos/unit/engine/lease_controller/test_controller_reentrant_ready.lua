--- tests/unit/keyboard/engine/lease_controller/test_controller_reentrant_ready.lua

--- ==============================================================================
--- MODULE: Lease Controller Stop Inside READY
--- DESCRIPTION:
--- A listener or a caller may stop the lease while READY is announced. A resume that
--- waited for READY must then hear of the stop, not that the rules are active.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller stop made while READY is announced", function()
	helpers.it("tells no waiting caller that its state is reached (lease-reentrant-ready)", function()
		for _, case in ipairs({
			{ "start", "active", "resume", "listener" }, { "start_paused", "paused", "pause", "listener" },
			{ "start", "active", "resume", "caller" }, { "start_paused", "paused", "pause", "caller" },
		}) do
			Rig.run(function(rig, controller)
				controller.init(rig:client("phase", function(phase)
					if case[4] == "listener" and phase == case[2] then controller.stop("disabled") end
				end))
				controller[case[1]](function() if case[4] == "caller" then controller.stop("disabled") end end)
				local heard = {}
				controller[case[3]](function(ok, reason) heard[#heard + 1] = tostring(ok) .. " " .. reason end)
				rig.tasks[1].out("READY\n")
				helpers.assert_true(helpers.deep_equal(heard, { "false generation-stopping" }),
					case[3] .. " behind a stop by the " .. case[4] .. ": " .. tostring(heard[1]))
				helpers.assert_eq(controller.status(), "stopping")
			end)
		end
	end)
end)
