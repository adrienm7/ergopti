--- tests/unit/gestures/engine/actions/aux_owner/test_reentrant_stops.lua

--- ==============================================================================
--- MODULE: Stops That Cross Each Other
--- DESCRIPTION:
--- Stopping one thing can stop another, or be asked from inside an action. No
--- process is asked again once it was given up, none is stopped under its own
--- action, and an answer of true always follows a complete look.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

helpers.describe("stops that cross each other", function()
	it("ask nothing more of a process given up meanwhile", function(world)
		for index = 1, 2 do world.owner.open("/tmp", "process " .. index) end
		for _ = 1, 4 do world.queue_timer({ committed = false }) end
		local first, second = nil, nil
		local function crossing(this, other)
			this.on_terminate = function()
				this.on_terminate, other.on_terminate = nil, nil
				first, second = this, other
				world.owner.pause()
			end
		end
		crossing(world.processes[1], world.processes[2])
		crossing(world.processes[2], world.processes[1])
		world.owner.pause()
		helpers.assert_eq({ first.terminations, second.terminations }, { 2, 1 })
		helpers.assert_eq(world.owner.pause(), true)
	end)

	it("answer false for a timer that only ended while the rest was stopped", function(world)
		world.owner.after(1, "stuck", function() end)
		world.timers[1].cancel_mode = false
		world.owner.open("/tmp", "ends the timer")
		world.processes[1].on_terminate = function() world.stop(world.timers[1]) end
		world.processes[1].settles_on = 1
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(world.owner.pause(), true)
	end)

	it("leave a process alone under its own early result", function(world)
		local inside
		world.queue_process({ during = function(process) process.terminal("early") end })
		world.owner.open("/tmp", "pauses itself", function()
			world.owner.pause()
			inside = world.processes[1].terminations
		end)
		helpers.assert_eq(inside, 0)
	end)

	it("answer false for a program each time its own report asks", function(world)
		local answers, asked, process = {}, 0, nil
		world.owner.run_program("/bin/ls", {}, function()
			if process and process.settled then asked = asked + 1 end
			if asked == 2 then answers = { world.owner.stop_programs(), world.owner.stop_programs() } end
			return true
		end)
		process = world.processes[1]
		process.finish(false, 5)
		helpers.assert_eq(answers, { false, false })
		helpers.assert_eq(world.owner.stop_programs(), true)
	end)

	it("say nothing of a deadline that comes after its process", function(world)
		world.owner.open("/tmp", "finished")
		world.processes[1].finish(true)
		world.timers[1].observe_mode = false
		world.timers[1].callback()
		helpers.assert_eq(world.errors, {})
	end)
end)
