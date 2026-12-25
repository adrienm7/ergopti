--- tests/unit/ai/adapters/test_native_python_probe_retirement_answers.lua

--- ==============================================================================
--- MODULE: Retained Python Header Probe Retirement Answers And Admission Edges
--- DESCRIPTION:
--- Pins what the probe answers while its task or timer is not yet retired, and
--- the exact limits of its admission.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.support.ai.native_probe_fixture")
local NAMESPACE = Probe.NAMESPACE
local CANDIDATE = Probe.CANDIDATE
local ARM_HEADER = Probe.ARM_HEADER
local with_probe = Probe.with_hooked_probe

local function get(probe, remaining, deadline)
	return probe.get(CANDIDATE, NAMESPACE, "arm64", remaining, deadline)
end

local function finish(world, index)
	local handle = world.spawns[index or #world.spawns]
	handle.settled = true
	handle.done(0, ARM_HEADER, "")
end

helpers.describe("native header probe retirement answers", function()
	helpers.it("answers unretired while the start is still dispatching", function()
		with_probe(function(probe, world)
			local answer
			world.start_hook = function() answer = probe.cancel() end
			get(probe)
			helpers.assert_eq(answer, false)
		end)
	end)

	helpers.it("answers unretired while the timer refuses to cancel", function()
		with_probe(function(probe, world)
			get(probe)
			world.cancel_refused = true
			world.spawns[1].settled = true
			helpers.assert_eq(probe.cancel(), false)
			world.cancel_refused = false
			helpers.assert_eq(probe.cancel(), true)
		end)
	end)

	helpers.it("releases a settled task when only the deadline timer reports", function()
		with_probe(function(probe, world)
			get(probe)
			world.spawns[1].settled = true
			world.timers[1].fn()
			helpers.assert_nil(next(probe._active_tasks))
		end)
	end)

	helpers.it("does not keep a non table answer as its timer", function()
		with_probe(function(probe, world)
			world.after_result = 5
			get(probe)
			world.spawns[1].settled = true
			helpers.assert_eq(probe.cancel(), true)
		end)
	end)

	helpers.it("refuses a non function observer while pending", function()
		with_probe(function(probe, world)
			get(probe)
			helpers.assert_eq(probe.onSettled("x"), false)
			finish(world)
			helpers.assert_eq(world.errors, 0)
		end)
	end)

	helpers.it("logs nothing for an observer that succeeds", function()
		with_probe(function(probe, world)
			get(probe)
			probe.onSettled(function() end)
			finish(world)
			helpers.assert_eq(world.errors, 0)
		end)
	end)
end)

helpers.describe("native header probe admission edges", function()
	helpers.it("admits a sub second remainder", function()
		with_probe(function(probe, world)
			get(probe, 0.5)
			helpers.assert_eq(world.timers[1].delay, 0.5)
		end)
	end)

	helpers.it("admits nothing when the entry clock is infinite", function()
		with_probe(function(probe, world)
			world.first_reading = math.huge
			helpers.assert_nil(get(probe))
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	helpers.it("does not read the file once the deadline is reached", function()
		for _, deadline in ipairs({ 100, 99 }) do
			with_probe(function(probe, world)
				helpers.assert_nil(get(probe, nil, deadline))
				helpers.assert_eq(world.resolutions, 0, tostring(deadline))
			end)
		end
	end)

	helpers.it("accepts odd inode and size numbers and a zero inode", function()
		for _, case in ipairs({ { 3, 101 }, { 0, 100 } }) do
			with_probe(function(probe, world)
				world.ino, world.size = case[1], case[2]
				get(probe)
				helpers.assert_eq(#world.spawns, 1, "inode " .. case[1])
			end)
		end
	end)

	helpers.it("drops the previous proof when it starts probing a changed file", function()
		with_probe(function(probe, world)
			get(probe)
			finish(world)
			world.size = 200
			helpers.assert_eq(select(2, get(probe)), "pending")
			world.timers[2].fn()
			finish(world)
			world.size = 100
			helpers.assert_eq(select(2, get(probe)), "pending", "the first proof must not come back")
			helpers.assert_eq(#world.spawns, 3)
		end)
	end)
end)

return true
