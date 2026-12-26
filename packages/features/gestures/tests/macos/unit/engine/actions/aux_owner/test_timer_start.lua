--- tests/unit/gestures/engine/actions/aux_owner/test_timer_start.lua

--- ==============================================================================
--- MODULE: Starting an Owned Timer
--- DESCRIPTION:
--- A delayed gesture action runs once, when its delay is over and its caller
--- confirmed it. A timer that could not start answers false, leaves nothing
--- behind and never runs the action, whichever way the scheduler refused it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

local function nothing() end

--- @param world table
--- @return function callback, table runs
local function counted()
	local runs = {}
	return function(...) runs[#runs + 1] = { n = select("#", ...), ... } end, runs
end

helpers.describe("an owned timer runs its action once", function()
	it("runs it when the delay is over, then holds nothing", function(world)
		local callback, runs = counted()
		local started, token = world.owner.after(0.25, "line down", callback)
		helpers.assert_eq(started, true)
		helpers.assert_type(token, "table")
		helpers.assert_eq(world.timers[1].delay, 0.25)
		helpers.assert_eq(#runs, 0, "nothing runs before the delay")
		helpers.assert_eq(world.owner.has_pending(), true)
		world.fire(world.timers[1])
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(runs[1].n, 0, "a timer hands its action no argument")
		helpers.assert_eq(world.owner.has_pending(), false)
		world.timers[1].callback()
		helpers.assert_eq(#runs, 1, "a late delivery runs nothing")
		helpers.assert_eq(world.errors, {})
	end)

	it("keeps two timers of one parent apart", function(world)
		local first, first_runs = counted()
		local second, second_runs = counted()
		world.owner.after(1, "first", first)
		world.owner.after(2, "second", second)
		world.fire(world.timers[1])
		helpers.assert_eq({ #first_runs, #second_runs }, { 1, 0 })
		helpers.assert_eq(world.owner.has_pending(), true)
		world.fire(world.timers[2])
		helpers.assert_eq({ #first_runs, #second_runs }, { 1, 1 })
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("waits for a timer that refuses to stop, then runs once", function(world)
		local callback, runs = counted()
		world.owner.after(1, "slow stop", callback)
		local timer = world.timers[1]
		timer.cancel_mode = false
		world.fire(timer)
		helpers.assert_eq(#runs, 0, "a timer still alive could deliver twice")
		helpers.assert_eq(world.owner.has_pending(), true)
		timer.cancel_mode = nil
		world.fire(timer)
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("keeps the token of a timer stopped by someone else", function(world)
		local callback, runs = counted()
		local _, token = world.owner.after(1, "stopped elsewhere", callback)
		world.stop(world.timers[1])
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.has_pending(), true, "its owner has not settled it yet")
		helpers.assert_eq(world.owner.rollback_after(token), true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("reports an action that raises and goes on", function(world)
		world.owner.after(1, "broken line", function() error("no window left") end)
		world.fire(world.timers[1])
		helpers.assert_true(world.reported(Fixture.LOG_TAG, "broken line", "no window left"))
		helpers.assert_eq(world.owner.has_pending(), false)
		local callback, runs = counted()
		helpers.assert_eq(world.owner.after(1, "next line", callback), true)
		world.fire(world.timers[2])
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(world.owner.pause(), true)
	end)
end)

helpers.describe("a timer that cannot start leaves nothing behind", function()
	local cases = {
		{ name = "the scheduler raises", options = { raise = true } },
		{ name = "the scheduler answers no handle", options = { answer = false } },
		{ name = "the scheduler answers a number", options = { answer = 7 } },
		{ name = "the start is refused, the timer still alive", options = { committed = false }, stopped = true },
		{ name = "the handle holds no native timer", options = { no_native = true } },
		{ name = "the start is refused without a native timer", options = { no_native = true, committed = false } },
	}
	for _, case in ipairs(cases) do
		for _, method in ipairs({ "after", "prepare_after" }) do
			it(method .. ": " .. case.name, function(world)
				local callback, runs = counted()
				world.queue_timer(case.options)
				local answer = table.pack(world.owner[method](1, "refused", callback))
				helpers.assert_eq(answer[1], false)
				helpers.assert_eq(answer[2], nil)
				helpers.assert_eq(world.owner.has_pending(), false)
				local timer = world.timers[1]
				if timer then
					helpers.assert_eq(timer.timer, nil, "the native timer must be stopped")
					helpers.assert_eq(timer.cancels, case.stopped and 1 or 0)
					timer.callback()
				end
				helpers.assert_eq(#runs, 0, "a refused timer never runs its action")
				helpers.assert_eq(world.owner.after(1, "next", callback), true, "the parent stays usable")
				helpers.assert_eq(world.errors, {})
			end)
		end
	end

	it("asks for a function before any timer is made", function(world)
		for _, callback in ipairs({ false, "action", {} }) do
			local answer = table.pack(world.owner.prepare_after(1, "no action", callback))
			helpers.assert_eq(answer[1], false)
			helpers.assert_eq(answer[2], nil)
		end
		helpers.assert_eq(world.owner.after(1, "no action", nil), false)
		helpers.assert_eq(#world.timers, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("stops a timer whose parent paused while it was starting", function(world)
		local callback, runs = counted()
		local paused
		world.queue_timer({ during = function() paused = world.owner.pause() end })
		helpers.assert_eq(world.owner.after(1, "interrupted", callback), false)
		helpers.assert_eq(paused, false, "a timer being made is not settled yet")
		helpers.assert_eq(world.timers[1].timer, nil)
		helpers.assert_eq(world.owner.has_pending(), false)
		world.timers[1].callback()
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.resume(), true)
	end)

	it("starts nothing for the same parent while a timer is being made", function(world)
		local answers = {}
		world.queue_timer({ during = function()
			answers.same = world.owner.after(1, "same parent", nothing)
			answers.pending = world.owner.has_pending()
			answers.other = world.owner.after(1, "other parent", nothing, "shortcut_bindings")
		end })
		helpers.assert_eq(world.owner.after(1, "outer", nothing), true)
		helpers.assert_eq(answers, { same = false, pending = true, other = true })
		helpers.assert_eq(#world.timers, 2)
	end)

	it("keeps a refused timer that will not stop, and starts nothing until it is gone", function(world)
		world.queue_timer({ committed = false, cancel_mode = false })
		helpers.assert_eq(world.owner.after(1, "stuck start", nothing), false)
		helpers.assert_eq(world.owner.has_pending(), true)
		helpers.assert_true(world.reported("stuck start", "cleanup remains pending", ": false."))
		helpers.assert_eq(world.owner.after(1, "next", nothing), false)
		helpers.assert_eq(#world.timers, 1)
		world.stop(world.timers[1])
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.after(1, "next", nothing), true)
	end)
end)

helpers.describe("a prepared timer waits for its caller", function()
	it("runs a due action only when it is confirmed", function(world)
		local callback, runs = counted()
		local prepared, token = world.owner.prepare_after(1, "staged", callback)
		helpers.assert_eq(prepared, true)
		world.fire(world.timers[1])
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.has_pending(), true)
		helpers.assert_eq(world.owner.commit_after(token), true)
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.commit_after(token), false, "a delivered action is not confirmed twice")
		helpers.assert_eq(#runs, 1)
	end)

	it("runs an action confirmed before its delay when the delay is over", function(world)
		local callback, runs = counted()
		local _, token = world.owner.prepare_after(1, "staged", callback)
		helpers.assert_eq(world.owner.commit_after(token), true)
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.has_pending(), true)
		world.fire(world.timers[1])
		helpers.assert_eq(#runs, 1)
	end)

	it("keeps a timer due while it was being made", function(world)
		local callback, runs = counted()
		world.queue_timer({ during = function(timer) timer.callback() end })
		local prepared, token = world.owner.prepare_after(1, "early", callback)
		helpers.assert_eq(prepared, true)
		helpers.assert_eq(world.owner.commit_after(token), false, "its native timer is still alive")
		helpers.assert_eq(#runs, 0)
		world.stop(world.timers[1])
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("answers false and stops everything when the due timer is still alive", function(world)
		local callback, runs = counted()
		world.queue_timer({ during = function(timer) timer.callback() end })
		local answer = table.pack(world.owner.after(1, "early", callback))
		helpers.assert_eq(answer[1], false)
		helpers.assert_eq(answer[2], nil)
		helpers.assert_eq(world.timers[1].timer, nil)
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("refuses to confirm what it does not hold", function(world)
		for _, token in ipairs({ false, "token", {}, { kind = "timer", id = 1 }, { kind = "shell", id = 1 } }) do
			helpers.assert_eq(world.owner.commit_after(token), false)
		end
		helpers.assert_eq(world.owner.commit_after(nil), false)
	end)
end)
