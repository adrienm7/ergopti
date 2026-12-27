--- tests/unit/gestures/engine/actions/aux_owner/test_late_observers.lua

--- ==============================================================================
--- MODULE: Timers That Speak Late, Twice Or Again
--- DESCRIPTION:
--- The timers that follow a process can tell their end twice, refuse an observer
--- they already called, or be recycled. The process is still asked to stop the
--- right number of times, each timer is observed once, and a start that was
--- refused delivers nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- Starts a process that ignores its stop, and pauses it.
--- @param world table
--- @return table process
--- @return table retry The timer that will ask it again.
local function stubborn(world)
	world.owner.open("/tmp", "stubborn")
	helpers.assert_eq(world.owner.pause(), false)
	helpers.assert_eq(world.processes[1].terminations, 1)
	return world.processes[1], world.timers[2]
end

--- Keeps the observer a timer is given, on its way to the scheduler.
--- @param world table
--- @param timer table
--- @return function repeat_end Tells the end of that timer once more.
local function eavesdrop(world, timer)
	local observe, heard = world.scheduler.onSettled, nil
	world.scheduler.onSettled = function(handle, observer)
		if handle == timer then heard = observer end
		return observe(handle, observer)
	end
	return function() heard() end
end

helpers.describe("a retry timer", function()
	it("that tells its end twice asks the process once", function(world)
		local process, retry = stubborn(world)
		local repeat_end = eavesdrop(world, retry)
		world.fire(retry)
		helpers.assert_eq(process.terminations, 2)
		repeat_end()
		helpers.assert_eq(process.terminations, 2)
		world.fire(world.timers[3])
		helpers.assert_eq(process.terminations, 3)
	end)

	it("that tells its end twice leaves the next one observed once", function(world)
		local process, retry = stubborn(world)
		local repeat_end = eavesdrop(world, retry)
		world.fire(retry)
		local following = world.timers[3]
		following.cancel_mode = false
		world.fire(following)
		helpers.assert_eq(#following.observers, 1)
		repeat_end()
		process.vanish()
		helpers.assert_eq(#following.observers, 1)
	end)

	it("that refuses an observer it called leaves the next one observed once", function(world)
		local process, retry = stubborn(world)
		local observe = world.scheduler.onSettled
		world.scheduler.onSettled = function(handle, observer)
			if handle ~= retry then return observe(handle, observer) end
			observer()
			return false
		end
		world.queue_timer({ committed = false, cancel_mode = false })
		world.fire(retry)
		local following = world.timers[3]
		helpers.assert_eq(#following.observers, 1)
		process.vanish()
		helpers.assert_eq(#following.observers, 1)
	end)

	it("that is recycled asks the process again", function(world)
		local process, retry = stubborn(world)
		world.scheduler.after = function(_, callback)
			retry.callback, retry.timer, retry.fired = callback, {}, nil
			return retry, true
		end
		world.fire(retry)
		helpers.assert_eq(process.terminations, 2)
		world.fire(retry)
		helpers.assert_eq(process.terminations, 3)
	end)

	it("that was refused does not keep a program from being asked again", function(world)
		world.owner.run_program("/bin/ls", {}, function() return true end)
		world.queue_timer({ committed = false })
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(world.processes[1].terminations, 1)
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(world.processes[1].terminations, 2)
	end)
end)

helpers.describe("an action under way", function()
	it("delivers nothing when the start was refused", function(world)
		local delivered = 0
		world.queue_timer({ committed = false, observe_mode = false, cancel_mode = false })
		world.queue_process({ during = function(process)
			local observe = process.onSettled
			process.onSettled = function(observer)
				local deadline = world.timers[1]
				deadline.observe_mode, deadline.cancel_mode = nil, nil
				world.fire(deadline)
				return observe(observer)
			end
		end })
		helpers.assert_eq(world.owner.open("/tmp", "refused", function() delivered = delivered + 1 end), false)
		helpers.assert_true(world.reported("settlement deadline"), "the deadline did run")
		helpers.assert_eq(delivered, 0)
	end)

	it("is pending until it returns, even once its timer is released", function(world)
		local token, inside, runs = nil, nil, 0
		local _, accepted = world.owner.after(1, "commits itself", function()
			runs = runs + 1
			if runs > 1 then return end
			world.owner.commit_after(token)
			inside = world.owner.has_pending()
		end)
		token = accepted
		world.fire(world.timers[1])
		helpers.assert_eq(inside, true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)
