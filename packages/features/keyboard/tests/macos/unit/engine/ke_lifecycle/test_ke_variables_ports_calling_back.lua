--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_ports_calling_back.lua

--- ==============================================================================
--- MODULE: Karabiner Writer Under Ports That Call Back
--- DESCRIPTION:
--- A timer that is canceled, a child that is stopped and a callback that is settled
--- can each call the writer again before they return. Nothing is then stopped,
--- retried or answered twice, and a lease that ended meanwhile gets no new timer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local with_bridge = Fixture.with_bridge
local TOKEN_A, TOKEN_B = Fixture.TOKEN_A, Fixture.TOKEN_B
local SPAWN = " /test/karabiner_cli --set-variables "
local STOP = "stop variable-writer-poison:writer-timeout"





-- ===============================
-- ===============================
-- ======= 1/ Kept Handles =======
-- ===============================
-- ===============================

helpers.describe("karabiner variables: a handle that two owners fail to stop", function()
	helpers.it("retries the timer once when its cancellation completed the fence again", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.deliver(1)
			world.stops[1](false, "worker silent")
			world.cancel_plan[2] = function()
				world.stops[1](true, "stopped")
				return false
			end
			world.cancel_plan[3] = false
			world.stops[1](true, "stopped")
			world.token = TOKEN_B
			world.forget()
			bridge.set("capsword", 1)
			helpers.assert_eq(world.take("effects"), { "cancel 2",
				"spawn 2" .. SPAWN .. "ergopti_capsword_B=1", "arm 3 for 5.00 s", "start 2" })
		end)
	end)

	helpers.it("retries the child once when the runner gave the same handle twice", function()
		with_bridge(function(bridge, world)
			local stopped, asked = false, 0
			local shared = {
				start = function() return true end,
				terminate = function() asked = asked + 1 return stopped end,
			}
			for index = 1, 2 do world.spawn_plan[index] = function() return shared end end
			for _, token in ipairs({ TOKEN_A, TOKEN_B, TOKEN_A }) do
				world.token = token
				bridge.set("capsword", 1)
			end
			world.finish(3, 0)
			stopped, asked = true, 0
			bridge.set("capsword", 0)
			helpers.assert_eq(asked, 1)
			world.finish(4, 0)
			bridge.set("capsword", 1)
			helpers.assert_eq(asked, 1, "a stopped child is forgotten")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Fence Outcomes =======
-- =================================
-- =================================

helpers.describe("karabiner variables: a fence answered by a settled callback", function()
	helpers.it("gives every callback of one decision the same reason", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("running", function() world.stops[1](true, "stopped") end))
			bridge.set("layer_active", 1, world.settles("waiting"))
			world.stop_plan[1] = false
			world.timer_plan[2] = "throw"
			world.forget()
			world.deliver(1)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "terminate 1", "recover A writer-timeout", STOP,
				"arm 2 for 0.25 s", "settled running false writer-fence-failed r2",
				"settled waiting false writer-fence-failed r1" })
		end)
	end)

	helpers.it("holds the running write that a superseded callback timed out until its fence", function()
		with_bridge(function(bridge, world)
			world.encode_plan[1] = function()
				bridge.set("capsword", 2)
				bridge.set("capsword", 3, world.settles("waiting", function() world.deliver(2) end))
				return "outer"
			end
			bridge.set("capsword", 1, world.settles("outer"))
			world.stop_plan[1] = false
			world.forget()
			bridge.set("capsword", 4, world.settles("newest"))
			helpers.assert_eq(world.take("effects"), { "settled waiting false superseded r4", "cancel 2",
				"terminate 2", "recover A writer-timeout", STOP, "arm 3 for 0.25 s" })
			world.deliver(3)
			helpers.assert_eq(world.take("effects"),
				{ STOP, "settled outer false writer-fenced r2", "settled newest false writer-fenced r5" })
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Retry Ownership =======
-- ==================================
-- ==================================

helpers.describe("karabiner variables: a failed write whose lease changed under it", function()
	helpers.it("arms no retry for a lease that ended while an old timer was canceled", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("failed"))
			world.cancel_plan[1] = false
			world.cancel_plan[2] = function()
				bridge.set("layer_active", 1)
				world.deliver(2)
				world.forget()
				return true
			end
			world.finish(1, 9)
			helpers.assert_eq(world.take("effects"), {})
			helpers.assert_eq(world.take("lines"), {})
			helpers.assert_eq({ #world.timers, #world.stops }, { 2, 1 })
		end)
	end)

	helpers.it("replaces the retry of the former lease by its own", function()
		with_bridge(function(bridge, world)
			world.token = TOKEN_B
			world.encode_plan[1] = function()
				world.token = TOKEN_A
				bridge.set("layer_active", 1, world.settles("former", function() world.finish(2, 9) end))
				world.finish(1, 9)
				world.token = TOKEN_B
				return "outer"
			end
			bridge.set("capsword", 1)
			world.forget()
			bridge.capsword_revision()
			helpers.assert_eq(world.take("effects"),
				{ "settled former false generation-retired r1", "cancel 3", "cancel 2", "arm 4 for 0.25 s" })
			world.deliver(4)
			helpers.assert_eq(world.take("effects")[1], "spawn 3" .. SPAWN .. "ergopti_capsword_B=1")
		end)
	end)

	helpers.it("leaves the waiting write of its lease alone while a newer lease writes", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("failed"))
			world.encode_plan[2] = function()
				world.token = TOKEN_A
				bridge.set("layer_active", 2)
				bridge.set("layer_active", 3)
				world.token = TOKEN_B
				return "newer"
			end
			world.cancel_plan[1] = function()
				world.token = TOKEN_B
				bridge.set("layer_active", 1)
				world.forget()
				return true
			end
			world.finish(1, 9)
			helpers.assert_eq(world.take("effects"), { "settled failed false generation-retired r2" })
		end)
	end)
end)
