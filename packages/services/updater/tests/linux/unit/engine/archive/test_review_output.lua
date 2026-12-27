--- tests/unit/updater/engine/archive/test_review_output.lua

--- ==============================================================================
--- MODULE: Archive Output Probe Tests
--- DESCRIPTION:
--- What a lease asks of its ports once it was retired or has failed: no probe,
--- timer signal or admission runs for an owner that can no longer use it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.output_world")

--- A reserved lease holding three written bytes.
local function written(input)
	local world = World.new()
	world:begin(input)
	assert(world:write("abc"))
	world:ack(1, nil, 3)
	return world
end

--- Continues a completed attempt with a new bound producer.
local function resume(world)
	local previous, producer = world.ticket, world.producer
	world.ticket = assert(world.lease:begin_continuation(previous, producer, "resume", function() return true end))
	world.producer = World.producer()
end

--- Seals and reports whether the refusal signaled the deadline timer again.
local function timer_signals(world)
	local before = world.timer_cancels
	helpers.assert_nil(world:seal())
	return world.timer_cancels - before
end

helpers.describe("Archive output admission after the owner canceled", function()
	helpers.it("probes no reader for a lease its own owner probe retired", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		world.on_current = function(w) w.lease:cancel() end
		helpers.assert_eq(world.lease:resume_admit(world.ticket), false)
		helpers.assert_eq(input.probes, 1)
	end)

	helpers.it("leaves the descriptor alone while a seal is probing", function()
		local world = written()
		world:finish_stream()
		local producer, probes = world.producer, 0
		producer.probe = function()
			probes = probes + 1
			if probes == 1 then world.lease:cancel() end
		end
		helpers.assert_nil(world:seal())
		helpers.assert_eq(probes, 2)
	end)
end)

helpers.describe("Archive output seal of a failed attempt", function()
	helpers.it("refuses a failed write before touching the retired owner", function()
		local world = written()
		assert(world:write("d"))
		world:ack(2, { errno = "EIO" })
		world:finish_stream()
		helpers.assert_eq(timer_signals(world), 0)
	end)

	helpers.it("refuses a resumed attempt whose producer subscription failed", function()
		local world = written()
		world:finish_stream()
		resume(world)
		world.producer.subscribe = function() return false end
		helpers.assert_eq(world.lease:bind(world.ticket, world.producer), false)
		assert(world.lease:eof(world.ticket))
		world.producer:ack()
		helpers.assert_eq(timer_signals(world), 0)
	end)

	helpers.it("refuses a resumed attempt whose reader subscription failed", function()
		local world = written()
		world:finish_stream()
		resume(world)
		local input = World.input()
		input.subscribe = function() return false end
		helpers.assert_eq(world.lease:bind_input(world.ticket, world.producer, input), false)
		assert(world.lease:eof(world.ticket))
		world.producer:ack()
		helpers.assert_eq(timer_signals(world), 0)
	end)
end)

helpers.describe("Archive output continuation refused at its final admission", function()
	--- The predecessor of a refused continuation is no longer held as beginning:
	--- its seal is refused by the retirement itself, which signals the timer.
	local function refused(admit)
		local world = written()
		world:finish_stream()
		helpers.assert_nil(world.lease:begin_continuation(world.ticket, world.producer, "resume",
			function() return admit(world) end))
		helpers.assert_eq(timer_signals(world), 1)
	end

	helpers.it("releases the reservation when the native owner refuses", function()
		refused(function() return false end)
	end)

	helpers.it("releases the reservation when the admission canceled the lease", function()
		refused(function(world)
			world.lease:cancel()
			return true
		end)
	end)
end)

helpers.describe("Archive output write acknowledgment", function()
	helpers.it("asks the owner twice before granting a written chunk", function()
		local world = World.new()
		world:begin()
		assert(world:write("abc"))
		local before = world.current_calls
		world:ack(1, nil, 3)
		helpers.assert_eq(world.current_calls - before, 2)
		helpers.assert_eq(world.results[1].ok, true)
	end)
end)
