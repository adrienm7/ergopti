--- tests/unit/gestures/engine/actions/aux_owner/test_process_timers.lua

--- ==============================================================================
--- MODULE: Timers of an Owned Process
--- DESCRIPTION:
--- A process has a deadline, then a timer between two attempts to stop it. A
--- process without a deadline is refused; a timer that will not start, stop or
--- be observed is reported by its name, and the process stays pending until
--- both it and its timers are gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- Opens one process that records its results.
--- @param world table
--- @param label string
--- @return table process
--- @return table results
--- @return table deadline Its deadline timer.
local function opened(world, label)
	local results = {}
	helpers.assert_eq(world.owner.open("/tmp", label, function(...) results[#results + 1] = table.pack(...) end), true)
	return world.processes[#world.processes], results, world.timers[#world.timers]
end

local REFUSED_STARTS = {
	{ name = "raises", options = { raise = true }, detail = "nil" },
	{ name = "answers a number", options = { answer = 7 }, detail = "true" },
	{ name = "answers no handle", options = { answer = false }, detail = "true" },
	{ name = "refuses a live timer", options = { committed = false }, detail = "false", stopped = true },
}

helpers.describe("a process without a deadline is refused", function()
	for _, case in ipairs(REFUSED_STARTS) do
		it("the scheduler " .. case.name, function(world)
			local results = {}
			world.queue_timer(case.options)
			helpers.assert_eq(world.owner.open("/tmp", "no deadline", function(...)
				results[#results + 1] = table.pack(...)
			end), false)
			helpers.assert_true(world.reported(Fixture.LOG_TAG, "no deadline", "deadline_handle",
				"timer acquisition failed: " .. case.detail .. "."))
			local process = world.processes[1]
			helpers.assert_eq(process.terminations, 1)
			if case.stopped then
				helpers.assert_eq(world.timers[1].timer, nil, "the refused timer must be stopped")
				world.timers[1].callback()
			end
			helpers.assert_eq(world.timers[#world.timers].delay, Fixture.RETRY_SEC)
			process.finish(true)
			helpers.assert_eq(#results, 0)
			helpers.assert_eq(world.owner.has_pending(), false)
		end)
	end

	-- Regression: the end of such a process was never observed. A private program
	-- outliving its three attempts then blocked every action until a pause.
	it("a private program that outlives its attempts frees the parent when it ends", function(world)
		local function admitted() return true end
		world.queue_timer({ committed = false })
		helpers.assert_eq(world.owner.run_program("/bin/sleep", { "9" }, admitted), false)
		world.fire(world.timers[2])
		world.fire(world.timers[3])
		helpers.assert_eq(world.processes[1].terminations, 3)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, admitted), false)
		world.processes[1].finish(false, 15)
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, admitted), true)
	end)

	it("waits for a refused deadline that will not stop", function(world)
		world.queue_timer({ committed = false, cancel_mode = false })
		helpers.assert_eq(world.owner.open("/tmp", "stuck deadline"), false)
		local deadline = world.timers[1]
		world.processes[1].vanish()
		helpers.assert_eq(world.owner.has_pending(), true)
		world.stop(deadline)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("a process nobody can retry to stop is given up at once", function()
	for _, case in ipairs(REFUSED_STARTS) do
		it("the scheduler " .. case.name, function(world)
			local process = opened(world, "no retry")
			world.queue_timer(case.options)
			helpers.assert_eq(world.owner.pause(), true, "a process given up no longer holds the pause")
			helpers.assert_eq(process.terminations, 1)
			helpers.assert_true(world.reported("no retry", "retry_handle",
				"timer acquisition failed: " .. case.detail .. "."))
			helpers.assert_true(world.reported("no retry", "degraded mode", "cleanup retry timer refused"))
			helpers.assert_eq(world.reported("remains pending"), false)
			helpers.assert_eq(world.owner.has_pending(), false)
			helpers.assert_eq(world.owner.resume(), true)
		end)
	end
end)

helpers.describe("a process timer that will not stop is reported and waited for", function()
	for _, case in ipairs({ { mode = false, detail = "false" }, { mode = "raise", detail = "the double raised" } }) do
		it("the deadline of a finished process, answering " .. tostring(case.mode), function(world)
			local process, results, deadline = opened(world, "finished")
			deadline.cancel_mode = case.mode
			process.finish("done")
			helpers.assert_eq(#results, 1)
			helpers.assert_true(world.reported(Fixture.LOG_TAG, "finished",
				"deadline_handle timer cleanup remains pending", case.detail))
			helpers.assert_eq(world.owner.has_pending(), true)
			world.stop(deadline)
			helpers.assert_eq(world.owner.has_pending(), false)
			helpers.assert_eq(#results, 1)
		end)

		it("the retry of a process gone meanwhile, answering " .. tostring(case.mode), function(world)
			local process = opened(world, "stopped")
			world.queue_timer({ cancel_mode = case.mode })
			helpers.assert_eq(world.owner.pause(), false)
			process.vanish()
			helpers.assert_true(world.reported("stopped", "retry_handle timer cleanup remains pending", case.detail))
			helpers.assert_eq(world.owner.has_pending(), true)
			world.stop(world.timers[2])
			helpers.assert_eq(world.owner.has_pending(), false)
			helpers.assert_eq(process.terminations, 1)
		end)
	end

	it("a stopped timer is not reported", function(world)
		local process = opened(world, "clean")
		process.finish("done")
		helpers.assert_eq(world.errors, {})
		helpers.assert_eq(world.timers[1].cancels, 1)
	end)

	it("is observed once however often it is asked to stop", function(world)
		local process, _, deadline = opened(world, "asked again")
		deadline.cancel_mode = false
		process.finish("done")
		world.owner.pause()
		world.owner.pause()
		helpers.assert_eq(#deadline.observers, 1)
		helpers.assert_true(deadline.cancels >= 3)
		world.stop(deadline)
		helpers.assert_eq(world.owner.pause(), true)
	end)

	it("a due deadline that will not stop is published once it is gone", function(world)
		local process, results, deadline = opened(world, "due and stuck")
		deadline.cancel_mode = false
		world.fire(deadline)
		helpers.assert_eq(#results, 0)
		helpers.assert_eq(process.terminations, 0)
		world.stop(deadline)
		helpers.assert_eq(results, { table.pack(false, nil) })
		helpers.assert_eq(process.terminations, 1)
	end)
end)

helpers.describe("a result that comes while a due deadline will not stop", function()
	it("is the only thing the action hears", function(world)
		local process, results, deadline = opened(world, "just in time")
		deadline.cancel_mode = false
		world.fire(deadline)
		process.terminal("done")
		world.stop(deadline)
		helpers.assert_eq(results, { table.pack("done") })
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.reported("exceeded its"), false)
		process.vanish()
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	-- Regression: the late end of the deadline released nothing, so the finished
	-- process stayed pending until the next pause.
	it("leaves nothing pending once the timer is gone too", function(world)
		local process, _, deadline = opened(world, "gone first")
		deadline.cancel_mode = false
		world.fire(deadline)
		process.finish("done")
		helpers.assert_eq(world.owner.has_pending(), true)
		world.stop(deadline)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("a process timer that cannot be observed is reported", function()
	for _, case in ipairs({ { mode = false, detail = "false" }, { mode = "raise", detail = "the double raised" } }) do
		it("and observed again at the next stop, after " .. tostring(case.mode), function(world)
			local process, results, deadline = opened(world, "blind deadline")
			deadline.observe_mode = case.mode
			world.fire(deadline)
			helpers.assert_true(world.reported(Fixture.LOG_TAG, "blind deadline",
				"deadline_handle timer observer refused", case.detail))
			helpers.assert_eq(#results, 0, "an unproven stop publishes nothing")
			deadline.observe_mode = nil
			process.finish("done")
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(world.owner.has_pending(), false)
		end)
	end

	it("the deadline callback of a finished process does nothing", function(world)
		local process, results, deadline = opened(world, "late deadline")
		process.finish("done")
		deadline.callback()
		helpers.assert_eq(#results, 1)
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.errors, {})
	end)
end)
