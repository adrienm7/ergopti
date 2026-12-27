--- tests/unit/gestures/engine/actions/aux_owner/test_lost_authority.lua

--- ==============================================================================
--- MODULE: Actions Interrupted Between Two Steps
--- DESCRIPTION:
--- A pause, a stop or another action can arrive in the middle of a start, of a
--- confirmation or of a delivery, through any callback of the timers and the
--- processes. The interrupted action then never runs, and nothing new starts
--- beside one whose start is not over.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

local function always() return true end
local function nothing() end

helpers.describe("a pause between two steps of a timer", function()
	it("stops a due timer before it can deliver", function(world)
		local runs = 0
		world.owner.after(1, "due and stuck", function() runs = runs + 1 end)
		local timer = world.timers[1]
		timer.cancel_mode = false
		world.fire(timer)
		world.owner.register_pause_listener("stops it", function() world.stop(timer) end)
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(runs, 0)
	end)

	it("refuses a confirmation that comes with it", function(world)
		local runs, answer = 0, nil
		local _, token = world.owner.prepare_after(1, "confirmed too late", function() runs = runs + 1 end)
		world.owner.register_pause_listener("confirms", function() answer = world.owner.commit_after(token) end)
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(world.timers[1].timer, nil)
		world.timers[1].callback()
		helpers.assert_eq(runs, 0)
	end)
end)

helpers.describe("a token the owner never gave", function()
	it("touches no timer of anybody", function(world)
		local foreign = world.scheduler.after(1, nothing)
		helpers.assert_eq(world.owner.rollback_after({ kind = "timer", id = 1, handle = foreign }), true)
		helpers.assert_eq(world.owner.commit_after({ kind = "timer", id = 1, handle = foreign, committed = true }), false)
		helpers.assert_eq(foreign.cancels, 0)
	end)
end)

helpers.describe("nothing starts beside a start that is not over", function()
	it("while a timer is being observed", function(world)
		local observe, nested = world.scheduler.onSettled, nil
		world.scheduler.onSettled = function(...)
			world.scheduler.onSettled = observe
			nested = world.owner.after(1, "nested", nothing)
			return observe(...)
		end
		helpers.assert_eq(world.owner.after(1, "outer", nothing), true)
		helpers.assert_eq(nested, false)
		helpers.assert_eq(#world.timers, 1)
	end)

	it("while a process gets its deadline", function(world)
		local nested
		world.queue_timer({ during = function() nested = world.owner.after(1, "nested", nothing) end })
		helpers.assert_eq(world.owner.open("/tmp", "outer"), true)
		helpers.assert_eq(nested, false)
		helpers.assert_eq(#world.timers, 1)
	end)
end)

helpers.describe("a program stopped while it starts", function()
	it("is refused, without a pause of its parent", function(world)
		local stopped
		world.queue_process({ during = function() stopped = world.owner.stop_programs() end })
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, always), false)
		helpers.assert_eq(stopped, false)
		helpers.assert_eq(world.processes[1].terminations, 1)
		world.processes[1].finish(false, 5)
		helpers.assert_eq(world.reported("native status"), false)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("delivers nothing when it is stopped while it gets its deadline", function(world)
		world.queue_process({ during = function(process) process.terminal(false, 5) end })
		world.queue_timer({ during = function() world.owner.stop_programs() end })
		world.owner.run_program("/bin/ls", {}, always)
		helpers.assert_eq(world.reported("native status"), false)
		helpers.assert_eq(world.owner.has_pending(), true)
		world.processes[1].vanish()
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)
