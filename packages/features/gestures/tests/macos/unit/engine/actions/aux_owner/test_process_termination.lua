--- tests/unit/gestures/engine/actions/aux_owner/test_process_termination.lua

--- ==============================================================================
--- MODULE: Stopping an Owned Process
--- DESCRIPTION:
--- A process past its deadline tells its action so, then is stopped: three
--- attempts, half a second apart. One that survives them is given up loudly, so
--- that it cannot block the gestures for ever. Every refusal of a timer or of
--- the process on the way is reported by name.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- Opens one process that records its results.
--- @param world table
--- @param label string
--- @param options table|nil Options of its process.
--- @return table process
--- @return table results
--- @return table deadline Its deadline timer.
local function opened(world, label, options)
	local results = {}
	if options then world.queue_process(options) end
	helpers.assert_eq(world.owner.open("/tmp", label, function(...) results[#results + 1] = table.pack(...) end), true)
	return world.processes[#world.processes], results, world.timers[#world.timers]
end

helpers.describe("a process past its deadline", function()
	it("tells its action false once, then is stopped", function(world)
		local process, results, deadline = opened(world, "slow open")
		helpers.assert_eq(deadline.delay, Fixture.DEADLINE_SEC)
		world.fire(deadline)
		helpers.assert_eq(results, { table.pack(false, nil) })
		helpers.assert_true(world.reported(Fixture.LOG_TAG, "slow open", "exceeded its 10.0-second"))
		helpers.assert_true(world.reported("slow open", "process cleanup remains pending", "true (pending)"))
		helpers.assert_eq(process.terminations, 1)
		helpers.assert_eq(world.owner.has_pending(), true)
		process.finish(true)
		helpers.assert_eq(#results, 1, "the late result is stale")
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.timers[2].timer, nil, "no attempt is left to make")
	end)

	it("is given up after three attempts, and says why", function(world)
		local process, results, deadline = opened(world, "immortal")
		world.fire(deadline)
		helpers.assert_eq(world.timers[2].delay, Fixture.RETRY_SEC)
		world.fire(world.timers[2])
		helpers.assert_eq(process.terminations, 2)
		helpers.assert_eq(world.owner.has_pending(), true)
		helpers.assert_eq(world.reported("degraded mode"), false)
		world.fire(world.timers[3])
		helpers.assert_eq(process.terminations, 3)
		helpers.assert_eq(#world.timers, 3)
		helpers.assert_true(world.reported("immortal", "degraded mode", "cleanup retry exhausted"))
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.open("/tmp", "next"), true)
		process.finish(true)
		helpers.assert_eq(#results, 1)
	end)

	it("is over when an attempt ends it at once", function(world)
		local process, _, deadline = opened(world, "obedient", { settles_on = 1 })
		world.fire(deadline)
		helpers.assert_eq(process.terminations, 1)
		helpers.assert_eq(#world.timers, 1, "nothing to retry")
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.reported("remains pending"), false)
	end)

	it("is over when its own action ends it", function(world)
		local process
		world.owner.open("/tmp", "ended by its action", function() process.vanish() end)
		process = world.processes[1]
		world.fire(world.timers[1])
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("does not settle while its action hears of the deadline", function(world)
		local inside = {}
		world.owner.open("/tmp", "pausing action", function()
			inside.paused = world.owner.pause()
			inside.terminations = world.processes[1].terminations
		end)
		world.fire(world.timers[1])
		helpers.assert_eq(inside, { paused = false, terminations = 0 })
		helpers.assert_eq(world.processes[1].terminations, 1)
		world.processes[1].vanish()
		helpers.assert_eq(world.owner.pause(), true)
	end)

	it("ignores a deadline once the result was delivered", function(world)
		local process, results, deadline = opened(world, "delivered")
		deadline.cancel_mode = false
		process.terminal("done")
		world.stop(deadline)
		deadline.callback()
		helpers.assert_eq(results, { table.pack("done") })
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.reported("exceeded its"), false)
	end)
end)

helpers.describe("what a process answers when it is stopped is reported", function()
	local cases = {
		{ mode = false, text = "false (refused)" },
		{ mode = 0, text = "0 (refused)" },
		{ mode = "raise", text = "the double raised" },
	}
	for _, case in ipairs(cases) do
		it("a stop answering " .. tostring(case.mode), function(world)
			local process = opened(world, "stubborn", { terminate_mode = case.mode })
			helpers.assert_eq(world.owner.pause(), false)
			helpers.assert_eq(process.terminations, 1)
			helpers.assert_true(world.reported("stubborn", "process cleanup remains pending", case.text))
			helpers.assert_eq(world.timers[1].timer, nil, "a process being stopped has no deadline left")
			world.fire(world.timers[2])
			helpers.assert_eq(process.terminations, 2)
		end)
	end

	it("one attempt waits for its delay however often the parent pauses", function(world)
		local process = opened(world, "asked twice")
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(process.terminations, 1)
		helpers.assert_eq(#world.timers, 2)
	end)

	it("a process already gone is not asked", function(world)
		local process = opened(world, "gone quietly")
		process.settled = true
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("a process whose state cannot be read counts as alive", function(world)
		local process = opened(world, "unreadable")
		process.probe_mode = "raise"
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(process.terminations, 1)
		helpers.assert_eq(world.owner.has_pending(), true)
	end)

	it("only a state of true counts as gone", function(world)
		local process = opened(world, "vague")
		process.settled = "yes"
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(process.terminations, 1)
	end)

	it("the reason names what used the last attempt", function(world)
		local process, _, deadline = opened(world, "last attempt")
		deadline.cancel_mode = false
		world.owner.pause()
		process.on_terminate = function()
			process.on_terminate = nil
			world.owner.pause()
		end
		world.fire(world.timers[2])
		helpers.assert_true(world.reported("last attempt", "degraded mode", "process cleanup deadline exhausted"))

		local second, _, second_deadline = nil, nil, nil
		world.stop(deadline)
		helpers.assert_eq(world.owner.resume(), true)
		second, _, second_deadline = opened(world, "expired meanwhile")
		second_deadline.cancel_mode = false
		world.fire(second_deadline)
		world.owner.pause()
		local retry = world.timers[#world.timers]
		second.on_terminate = function()
			second.on_terminate = nil
			world.stop(second_deadline)
		end
		world.fire(retry)
		helpers.assert_true(world.reported("expired meanwhile", "degraded mode", "settlement deadline exhausted"))
	end)
end)

helpers.describe("a process that cannot be observed is reported and still followed", function()
	for _, case in ipairs({ { mode = false, detail = "false" }, { mode = "raise", detail = "the double raised" } }) do
		it("observer answering " .. tostring(case.mode), function(world)
			local options = { observe_mode = case.mode }
			local process, results = opened(world, "unseen process", options)
			helpers.assert_true(world.reported(Fixture.LOG_TAG, "unseen process", "process observer refused", case.detail))
			process.finish("result")
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(world.owner.has_pending(), false)
		end)
	end
end)
