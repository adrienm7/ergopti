--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_cleanup.lua

--- ==============================================================================
--- MODULE: Timers And Children That Refuse To Stop
--- DESCRIPTION:
--- A timer or a child the system refuses to stop is kept by its exact handle and
--- stopped before the next write. A timer that still refuses blocks the writer,
--- without losing a state it accepted; a child that refuses does not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local TOKEN_B = Fixture.TOKEN_B
local with_bridge = Fixture.with_bridge
local SPAWN = " /test/karabiner_cli --set-variables "

local function uncancelled(role, detail)
	return "error: Could not cancel Karabiner variable " .. role
		.. " timer; retaining the exact handle for retry: " .. detail
end

local function unterminated(detail)
	return "error: Could not terminate Karabiner variable writer child; " .. detail
end

--- Tells whether a journal holds one exact entry.
local function holds(journal, entry)
	for _, candidate in ipairs(journal) do
		if candidate == entry then return true end
	end
	return false
end





-- =================================
-- =================================
-- ======= 1/ Refused Timers =======
-- =================================
-- =================================

helpers.describe("karabiner variables: a timer that refuses to stop", function()
	helpers.it("names the role of each timer it keeps", function()
		for _, refusal in ipairs({ { "throw", "cancel broke" }, { false, "false" }, { function() return nil end, "nil" } }) do
			with_bridge(function(bridge, world)
				world.cancel_plan[1] = refusal[1]
				bridge.set("capsword", 1)
				world.finish(1, 0)
				helpers.assert_eq(holds(world.take("lines"), uncancelled("watchdog", refusal[2])), true)
			end)
			with_bridge(function(bridge, world)
				world.cancel_plan[2] = refusal[1]
				bridge.set("capsword", 1)
				world.finish(1, 9)
				world.token = TOKEN_B
				bridge.capsword_revision()
				helpers.assert_eq(holds(world.take("lines"), uncancelled("retry", refusal[2])), true)
			end)
			with_bridge(function(bridge, world)
				world.cancel_plan[2] = refusal[1]
				bridge.set("capsword", 1)
				world.deliver(1)
				world.stops[1](false, "silent")
				world.stops[1](true, "stopped")
				helpers.assert_eq(holds(world.take("lines"), uncancelled("fence retry", refusal[2])), true)
			end)
		end
	end)

	helpers.it("names the timer that was never owned", function()
		for index, role in ipairs({ "watchdog", "retry" }) do
			with_bridge(function(bridge, world)
				world.timer_plan[index] = function(timer) return timer, false end
				world.cancel_plan[index] = false
				bridge.set("capsword", 1)
				if index == 2 then world.finish(1, 9) end
				helpers.assert_eq(holds(world.take("lines"), uncancelled(role, "false")), true)
			end)
		end
		with_bridge(function(bridge, world)
			world.stop_plan[1] = false
			world.timer_plan[2] = function(timer) return timer, false end
			world.cancel_plan[2] = false
			bridge.set("capsword", 1)
			world.deliver(1)
			helpers.assert_eq(holds(world.take("lines"), uncancelled("fence retry", "false")), true)
		end)
	end)
end)

helpers.describe("karabiner variables: a write behind a timer that refuses to stop", function()
	helpers.it("refuses a write while the timer lives, without ending the lease", function()
		with_bridge(function(bridge, world)
			world.cancel_plan = { false, false }
			bridge.set("capsword", 1)
			world.finish(1, 0)
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0, world.settles("second")) }, { false, 3 })
			helpers.assert_eq(world.take("effects"), { "cancel 1", "settled second false timer-cleanup-pending r3" })
			local lines = world.take("lines")
			helpers.assert_eq({ lines[#lines - 1], lines[#lines] }, {
				uncancelled("watchdog", "false"), "error: Karabiner variable writer blocked by timer cleanup debt.",
			})
			helpers.assert_eq({ bridge.set("capsword", 0) }, { true, 4 })
			helpers.assert_eq(world.take("effects"),
				{ "cancel 1", "spawn 2" .. SPAWN .. "ergopti_capsword_A=0", "arm 2 for 5.00 s", "start 2" })
		end)
	end)

	helpers.it("keeps the state that waited and writes it with the next one", function()
		with_bridge(function(bridge, world)
			world.cancel_plan = { false, false, false }
			bridge.set("capsword", 1)
			bridge.set("layer_active", 1)
			world.forget()
			world.finish(1, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "cancel 1", "cancel 1" })
			local lines = world.take("lines")
			helpers.assert_eq({ lines[#lines - 2], lines[#lines] }, {
				"error: Pending Karabiner variable state could not launch: timer-cleanup-pending.",
				"error: Karabiner variable writer retry blocked by timer cleanup debt.",
			})
			helpers.assert_eq({ bridge.set("nav_repeat_count", 4) }, { true, 1 })
			helpers.assert_eq(world.take("effects"), { "cancel 1",
				"spawn 2" .. SPAWN .. "ergopti_layer_active_A=1,ergopti_nav_repeat_count_A=4", "arm 2 for 5.00 s", "start 2" })
		end)
	end)

	helpers.it("ends the lease when a state tried three times was kept by a timer", function()
		with_bridge(function(bridge, world)
			-- The third watchdog refuses to stop, so the third failure cannot decide.
			world.cancel_plan = { [3] = false, [4] = false }
			bridge.set("capsword", 1, world.settles("first"))
			world.finish(1, 9)
			world.deliver(2)
			world.finish(2, 9)
			world.deliver(4)
			world.finish(3, 9)
			helpers.assert_eq(#world.stops, 0)
			world.forget()
			helpers.assert_eq({ bridge.set("layer_active", 1) }, { true, 1 })
			helpers.assert_eq(world.take("effects"), { "cancel 5", "recover A retry-exhausted",
				"stop variable-writer-poison:retry-exhausted", "settled first false writer-fenced r2" })
			helpers.assert_eq(holds(world.take("lines"),
				"error: Pending Karabiner variable state could not launch: retry-exhausted."), true)
			helpers.assert_eq(#world.children, 3)
		end)
	end)
end)

helpers.describe("karabiner variables: the timers kept for a later stop", function()
	helpers.it("keeps two timers and stops both before the next write", function()
		with_bridge(function(bridge, world)
			-- A's fence retry and B's watchdog refuse to stop at the same moment.
			bridge.set("capsword", 1)
			world.deliver(1)
			world.stops[1](false, "silent")
			world.token = TOKEN_B
			bridge.set("capsword", 1)
			world.cancel_plan = { [2] = false, [3] = false, [4] = false }
			world.finish(2, 0)
			world.forget()
			world.stops[1](true, "stopped")
			helpers.assert_eq(world.take("effects"), { "cancel 3", "cancel 2" })
			bridge.set("capsword", 0)
			local effects = world.take("effects")
			helpers.assert_eq({ effects[1], effects[2] }, { "cancel 2", "cancel 3" })
			helpers.assert_eq(effects[#effects], "start 3")
			world.finish(3, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 4" })
		end)
	end)

	helpers.it("does not touch the watchdog of a finished write again", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.finish(1, 0)
			world.timer_plan[2] = "throw"
			world.forget()
			bridge.set("capsword", 0)
			helpers.assert_eq(holds(world.take("effects"), "cancel 1"), false)
		end)
	end)

	helpers.it("tries a refused timer once for each write, whatever retry came before", function()
		-- The retry that ran, then the retry that a new lease canceled.
		with_bridge(function(bridge, world)
			world.cancel_plan = { [2] = false, [3] = false }
			bridge.set("capsword", 1)
			world.finish(1, 9)
			world.deliver(2)
			world.finish(2, 0)
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 1) }, { false, 4 })
			helpers.assert_eq(world.take("effects"), { "cancel 3" })
		end)
		with_bridge(function(bridge, world)
			world.cancel_plan = { [2] = false, [3] = false, [4] = false }
			bridge.set("capsword", 1)
			world.finish(1, 9)
			world.token = TOKEN_B
			bridge.set("capsword", 1)
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 1) }, { false, 5 })
			helpers.assert_eq(world.take("effects"), { "cancel 2" })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Refused Children =======
-- ===================================
-- ===================================

helpers.describe("karabiner variables: a child that refuses to stop", function()
	helpers.it("keeps the child, logs the refusal and still writes for the new lease", function()
		for _, refusal in ipairs({ { "throw", "terminate broke" }, { false, "false" } }) do
			with_bridge(function(bridge, world)
				world.terminate_plan = { refusal[1], refusal[1] }
				bridge.set("capsword", 1)
				world.token = TOKEN_B
				world.forget()
				helpers.assert_eq({ bridge.set("capsword", 1) }, { true, 4 })
				helpers.assert_eq(world.take("effects"), { "cancel 1", "terminate 1", "terminate 1",
					"spawn 2" .. SPAWN .. "ergopti_capsword_B=1", "arm 2 for 5.00 s", "start 2" })
				local refused = unterminated("retaining the exact handle for retry: " .. refusal[2])
				local lines = world.take("lines")
				helpers.assert_eq({ lines[1], lines[3] }, { refused, refused })
				world.finish(2, 0)
				bridge.set("capsword", 0)
				bridge.set("layer_active", 0)
				world.finish(3, 0)
				-- Stopped once by the next write, the child is forgotten.
				helpers.assert_eq(world.terminations, 3)
			end)
		end
	end)

	helpers.it("keeps two children and stops the older one first", function()
		with_bridge(function(bridge, world)
			world.terminate_plan = { false, false, false, false }
			bridge.set("capsword", 1)
			world.token = TOKEN_B
			bridge.set("capsword", 1)
			world.token = Fixture.TOKEN_A
			world.forget()
			bridge.set("capsword", 1)
			local effects = world.take("effects")
			helpers.assert_eq(table.move(effects, 1, 5, 1, {}),
				{ "cancel 2", "terminate 1", "terminate 2", "terminate 2", "terminate 1" })
			world.finish(3, 0)
			world.forget()
			bridge.set("capsword", 0)
			helpers.assert_eq(world.take("effects")[1], "spawn 4" .. SPAWN .. "ergopti_capsword_A=0")
		end)
	end)

	helpers.it("ends the lease although the handle of the child can no longer stop it", function()
		with_bridge(function(bridge, world)
			local handle = { terminate = function() return true end }
			handle.start = function() handle.terminate = nil return true end
			world.spawn_plan[1] = function() return handle end
			bridge.set("capsword", 1)
			world.forget()
			world.deliver(1)
			local invalid = unterminated("invalid exact handle.")
			helpers.assert_eq(world.take("lines")[1], invalid)
			helpers.assert_eq(#world.stops, 1)
			world.token = TOKEN_B
			bridge.set("capsword", 1)
			helpers.assert_eq(world.take("lines")[2], invalid)
		end)
	end)
end)
