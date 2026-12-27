--- tests/unit/gestures/engine/actions/aux_owner/test_released_memory.lua

--- ==============================================================================
--- MODULE: Nothing Kept of a Finished Action
--- DESCRIPTION:
--- The driver runs for weeks: an action that is over must leave neither its
--- callback nor what the callback holds in memory, however it ended. Each case
--- ends one action, drops every reference of the test, and lets Lua collect.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- @param world table
--- @param run function fn(callback) starts one action and ends it.
--- @return boolean Whether the callback was collected.
local function collected(world, run)
	local held = setmetatable({}, { __mode = "v" })
	do
		local payload = {}
		held.callback = function() return payload end
	end
	run(held.callback)
	world.timers, world.processes, world.calls = {}, {}, {}
	collectgarbage()
	collectgarbage()
	return held.callback == nil
end

helpers.describe("a finished action is forgotten", function()
	it("a timer that ran", function(world)
		helpers.assert_true(collected(world, function(callback)
			world.owner.after(1, "ran", callback)
			world.fire(world.timers[1])
		end))
	end)

	it("a timer rolled back", function(world)
		helpers.assert_true(collected(world, function(callback)
			local _, token = world.owner.after(1, "rolled back", callback)
			world.owner.rollback_after(token)
		end))
	end)

	it("a process that ended", function(world)
		helpers.assert_true(collected(world, function(callback)
			world.owner.open("/tmp", "ended", callback)
			world.processes[1].finish(true)
		end))
	end)

	it("a process given up, once it ends at last", function(world)
		helpers.assert_true(collected(world, function(callback)
			world.owner.open("/tmp", "given up", callback)
			for index = 1, 3 do world.fire(world.timers[index]) end
			helpers.assert_eq(world.owner.has_pending(), false)
			world.processes[1].vanish()
		end))
	end)

	it("but one still pending is held", function(world)
		helpers.assert_eq(collected(world, function(callback)
			world.owner.after(1, "pending", callback)
		end), false)
	end)

	it("and a live process given up is held until it ends", function(world)
		helpers.assert_eq(collected(world, function(callback)
			world.owner.open("/tmp", "still alive", callback)
			for index = 1, 3 do world.fire(world.timers[index]) end
		end), false)
	end)
end)
