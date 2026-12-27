--- tests/unit/gestures/engine/actions/aux_owner/test_single_result.lua

--- ==============================================================================
--- MODULE: One Result for One Process
--- DESCRIPTION:
--- An action hears one result of its process, whatever repeats or races it: a
--- second result while the process still lives, a result that comes while the
--- action hears of the deadline, or one that comes before the start answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

helpers.describe("an action hears one result of its process", function()
	it("the first one while the process still lives", function(world)
		local results = {}
		world.owner.open("/tmp", "repeats", function(value) results[#results + 1] = value end)
		world.processes[1].terminal("first")
		world.processes[1].terminal("second")
		helpers.assert_eq(results, { "first" })
	end)

	it("the first one when both come before the start answered", function(world)
		local results = {}
		world.queue_process({ during = function(process)
			process.terminal("first")
			process.terminal("second")
		end })
		world.owner.open("/tmp", "repeats early", function(value) results[#results + 1] = value end)
		helpers.assert_eq(results, { "first" })
	end)

	it("the deadline alone when the result races it", function(world)
		local results = {}
		world.owner.open("/tmp", "races", function(value)
			results[#results + 1] = value
			if #results == 1 then world.processes[1].finish("late") end
		end)
		world.fire(world.timers[1])
		helpers.assert_eq(results, { false })
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("nothing before the start is over", function(world)
		local results, seen = {}, nil
		world.queue_timer({ during = function()
			world.processes[1].terminal("quick")
			seen = #results
		end })
		helpers.assert_eq(world.owner.open("/tmp", "quick", function(value) results[#results + 1] = value end), true)
		helpers.assert_eq(seen, 0)
		helpers.assert_eq(results, { "quick" })
	end)
end)
