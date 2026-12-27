--- tests/unit/gestures/engine/actions/aux_owner/test_stop_answers.lua

--- ==============================================================================
--- MODULE: What Stopping a Process Answers
--- DESCRIPTION:
--- stop_programs and pause answer true only when the process and its timers are
--- all gone, false in every state in between, also when the stop of one process
--- ends another or asks for a stop itself. One process is never followed by two
--- timers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

local function always() return true end

--- @param world table
--- @param admitted function|nil
--- @return table process
local function program(world, admitted)
	helpers.assert_eq(world.owner.run_program("/bin/sleep", { "9" }, admitted or always), true)
	return world.processes[#world.processes]
end

--- @return integer Errors holding a text.
local function count(world, text)
	local found = 0
	for _, line in ipairs(world.errors) do if line:find(text, 1, true) then found = found + 1 end end
	return found
end

helpers.describe("stopping a private program answers for all it holds", function()
	it("false each time while its next attempt is awaited", function(world)
		local process = program(world)
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(process.terminations, 1)
	end)

	it("false while the timer of a program already gone will not stop", function(world)
		local process = program(world)
		world.timers[1].cancel_mode = false
		process.settled = true
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(process.terminations, 0)
		world.stop(world.timers[1])
		helpers.assert_eq(world.owner.stop_programs(), true)
	end)

	it("false while its own result is being reported", function(world)
		local answer, asked, process = nil, 0, nil
		process = program(world, function()
			if process and process.settled then asked = asked + 1 end
			-- Asked first to hand the result over, then by the report itself.
			if asked == 2 then answer = world.owner.stop_programs() end
			return true
		end)
		process.finish(false, 5)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.owner.stop_programs(), true)
	end)

	it("true once a program that outlived its attempts is gone", function(world)
		local process = program(world)
		for index = 1, 3 do world.fire(world.timers[index]) end
		helpers.assert_eq(world.owner.stop_programs(), false)
		process.settled = true
		helpers.assert_eq(world.owner.stop_programs(), true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("a stop that reaches further than its process", function()
	it("is settled when stopping one process ends them all", function(world)
		for index = 1, 3 do
			world.owner.open("/tmp", "linked")
			world.processes[index].on_terminate = function()
				for _, process in ipairs(world.processes) do process.vanish() end
			end
		end
		helpers.assert_eq(world.owner.pause(), true)
		local attempts = 0
		for _, process in ipairs(world.processes) do attempts = attempts + process.terminations end
		helpers.assert_eq(attempts, 1)
	end)

	it("follows one process with one timer when it asks for a stop itself", function(world)
		world.owner.open("/tmp", "asks again")
		local process, nested = world.processes[1], nil
		process.on_terminate = function()
			process.on_terminate = nil
			nested = world.owner.pause()
		end
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(nested, false)
		helpers.assert_eq(process.terminations, 2)
		helpers.assert_eq(#world.timers, 2, "its deadline and one retry")
		helpers.assert_eq(count(world, "degraded mode"), 1)
	end)

	it("gives a process up once when each attempt asks for the next", function(world)
		world.owner.open("/tmp", "always asks")
		local process = world.processes[1]
		process.on_terminate = function() if process.terminations < 3 then world.owner.pause() end end
		helpers.assert_eq(world.owner.pause(), false, "the interrupted pause proves nothing")
		helpers.assert_eq(process.terminations, 3)
		helpers.assert_eq(count(world, "degraded mode"), 1)
		helpers.assert_eq(world.owner.pause(), true)
	end)

	it("keeps the deadline of a process that ended until its action is over", function(world)
		local alive
		world.owner.open("/tmp", "ending", function()
			world.processes[1].vanish()
			alive = world.timers[1].timer ~= nil
		end)
		world.processes[1].terminal(true)
		helpers.assert_eq(alive, true)
		helpers.assert_eq(world.timers[1].timer, nil)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("a refused retry", function()
	it("leaves no live timer behind the process given up", function(world)
		world.owner.open("/tmp", "no retry")
		world.queue_timer({ committed = false })
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(world.timers[2].timer, nil)
		helpers.assert_eq(world.timers[2].cancels, 1)
	end)
end)
