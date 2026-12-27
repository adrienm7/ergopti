--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_late_attempts.lua

--- ==============================================================================
--- MODULE: Karabiner Writer Attempts That Are No Longer Current
--- DESCRIPTION:
--- A retry writes the same values again with a new child and a new watchdog. What
--- the first child or its watchdog still says concerns the first attempt only: it
--- neither ends the lease nor answers for the child that runs now. Nor is a state
--- retried once the callback it settled has written or dropped it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

--- Fails the first child of « write » and lets its retry start child 2 under timer 3.
local function with_second_attempt(scenario)
	Fixture.with_bridge(function(bridge, world)
		bridge.set("capsword", 1, world.settles("write"))
		world.finish(1, 9)
		world.deliver(2)
		world.forget()
		scenario(bridge, world)
	end)
end





-- ================================
-- ================================
-- ======= 1/ First Attempt =======
-- ================================
-- ================================

helpers.describe("karabiner variables: a signal of the first attempt during the second", function()
	helpers.it("ignores its late watchdog and keeps the lease", function()
		with_second_attempt(function(_, world)
			world.deliver(1)
			helpers.assert_eq(world.take("effects"), {})
			world.finish(2, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 3", "settled write true written r2" })
		end)
	end)

	helpers.it("ignores a second completion of its child, whatever it reports", function()
		for _, exit_code in ipairs({ 0, 9 }) do
			with_second_attempt(function(_, world)
				world.finish(1, exit_code)
				helpers.assert_eq(world.take("effects"), {})
				helpers.assert_eq(world.take("lines"),
					{ "debug: Ignoring detached Karabiner variable-writer completion." })
				world.finish(2, 0)
				helpers.assert_eq(world.take("effects"), { "cancel 3", "settled write true written r2" })
			end)
		end
	end)

	helpers.it("still ends the lease when the second attempt itself hangs", function()
		with_second_attempt(function(_, world)
			world.deliver(3)
			helpers.assert_eq(world.take("effects"), { "cancel 3", "terminate 2", "recover A writer-timeout",
				"stop variable-writer-poison:writer-timeout", "settled write false writer-fenced r2" })
		end)
	end)

	helpers.it("keeps a second child started before the first start answered", function()
		for _, answer in ipairs({ true, false }) do
			Fixture.with_bridge(function(bridge, world)
				world.start_plan[1] = function()
					world.finish(1, 9)
					world.deliver(2)
					return answer
				end
				helpers.assert_eq(bridge.set("capsword", 1, world.settles("write")), true)
				world.forget()
				world.finish(2, 0)
				helpers.assert_eq(world.take("effects"), { "cancel 3", "settled write true written r2" })
			end)
		end
	end)

	helpers.it("ends the lease once when its child ends while its watchdog is refused", function()
		Fixture.with_bridge(function(bridge, world)
			world.timer_plan[1] = function(timer)
				world.finish(1, 9, "killed")
				return timer, false
			end
			helpers.assert_eq(bridge.set("capsword", 1, world.settles("write")), false)
			helpers.assert_eq(world.take("lines"), {
				"debug: Queued exact-generation Karabiner runtime variable capsword=1.",
				"debug: Starting serialized Karabiner variable write (1 value(s), attempt 1/3).",
				"error: Serialized Karabiner variable write failed (exit 9): killed",
				"warn: Retrying serialized Karabiner variable write in 0.25 s after nonzero-exit-9.",
				"error: Could not arm Karabiner variable-writer watchdog: timer unavailable",
				"error: Karabiner variable writer poisoned exact lease A: watchdog-unavailable",
			})
			local effects = world.take("effects")
			helpers.assert_eq(effects[#effects], "settled write false writer-fenced r2")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Nothing To Retry =======
-- ===================================
-- ===================================

--- Refuses the launch of « waiting » behind a newer value, whose arrival settles it.
--- @param on_superseded function fn(bridge, world), run by that settlement.
--- @param scenario function fn(bridge, world) once the refused launch returned.
local function with_refused_launch(on_superseded, scenario)
	Fixture.with_bridge(function(bridge, world)
		bridge.set("layer_active", 1)
		bridge.set("capsword", 1, world.settles("waiting", function() on_superseded(bridge, world) end))
		world.encode_plan[2] = function()
			bridge.set("capsword", 2)
			bridge.set("capsword", 3, world.settles("newest"))
			world.forget()
			return "waiting"
		end
		world.spawn_plan[3] = "throw"
		world.finish(1, 0)
		scenario(bridge, world)
	end)
end

helpers.describe("karabiner variables: a refused launch whose callback leaves nothing to retry", function()
	helpers.it("arms no retry once the lease was replaced", function()
		with_refused_launch(function(bridge, world)
			world.token = Fixture.TOKEN_B
			bridge.capsword_revision()
		end, function(bridge, world)
			helpers.assert_eq(world.take("effects"), {
				"spawn 3 /test/karabiner_cli --set-variables waiting", "settled waiting false superseded r2",
				"cancel 2", "terminate 2", "settled newest false generation-retired r4" })
			helpers.assert_eq(bridge.set("layer_active", 1), true)
			helpers.assert_eq(world.take("effects")[1],
				"spawn 4 /test/karabiner_cli --set-variables ergopti_layer_active_B=1")
		end)
	end)

	helpers.it("arms no retry once the newest value is being written", function()
		with_refused_launch(function(_, world) world.finish(2, 0) end, function(_, world)
			helpers.assert_eq(world.take("effects"), {
				"spawn 3 /test/karabiner_cli --set-variables waiting", "settled waiting false superseded r2", "cancel 2",
				"spawn 4 /test/karabiner_cli --set-variables ergopti_capsword_A=3", "arm 3 for 5.00 s", "start 4" })
			world.finish(4, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 3", "settled newest true written r4" })
		end)
	end)

	helpers.it("still retries a state that nothing replaced", function()
		with_refused_launch(function() end, function(_, world)
			local effects = world.take("effects")
			helpers.assert_eq(effects[#effects], "arm 3 for 0.25 s")
		end)
	end)
end)
