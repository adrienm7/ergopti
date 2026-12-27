--- tests/unit/updater/engine/archive/test_output_attempts.lua

--- ==============================================================================
--- MODULE: Archive Output Attempt Tests
--- DESCRIPTION:
--- A successor attempt replaces the retained file only after the exact previous
--- producer physically retired and the disposition allows its bytes. A refused
--- or failed truncation never leaves a lease that could write again.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.output_world")

local function truncated_lengths(world)
	local lengths = {}
	for index, call in ipairs(world.truncated) do lengths[index] = call.length end
	return lengths
end

--- A lease whose first attempt ended with `chunk` written (none when nil).
local function ended(chunk, configure)
	local world = World.new(configure, true)
	if chunk then world:fill(chunk) else
		world:begin()
		world:finish_stream()
	end
	return world
end

local function continue(world, disposition, admit, previous, producer)
	return world.lease:begin_continuation(previous or world.ticket, producer or world.producer,
		disposition, admit or function() return true end)
end

local function assert_live(world)
	helpers.assert_eq(world.closes, 0)
	helpers.assert_eq(world.timer_cancels, 0)
end

local function assert_retired(world, closes)
	helpers.assert_eq(world.closes, closes or 1)
	helpers.assert_true(world.timer_cancels > 0)
	helpers.assert_nil(world.lease:begin(world.ticket))
end

helpers.describe("Archive output successor attempts", function()
	helpers.it("refuses a predecessor ticket before any attempt exists", function()
		local world = World.new()
		helpers.assert_nil(world.lease:begin({}))
		helpers.assert_eq(#world.truncated, 0)
		helpers.assert_not_nil(world.lease:begin())
	end)

	helpers.it("waits for the previous producer and accepts it once retired", function()
		local world = World.new()
		world:begin()
		assert(world.lease:eof(world.ticket))
		helpers.assert_nil(world.lease:begin(world.ticket))
		world.producer.settled = true
		helpers.assert_not_nil(world.lease:begin(world.ticket))
		helpers.assert_eq(truncated_lengths(world), { 0, 0 })
	end)

	helpers.it("keeps written bytes only for a resume, and truncates a plain successor to zero", function()
		local world = ended("abc")
		local resumed = continue(world, "resume")
		helpers.assert_not_nil(resumed)
		helpers.assert_eq(world.lease:base(resumed), 3)
		helpers.assert_eq(world.lease:bytes(resumed), 3)
		local producer = World.producer()
		assert(world.lease:bind(resumed, producer))
		world.ticket, world.producer = resumed, producer
		world:finish_stream()
		local plain = world.lease:begin(resumed)
		helpers.assert_not_nil(plain)
		helpers.assert_eq(world.lease:base(plain), 0)
		helpers.assert_eq(truncated_lengths(world), { 0, 3, 0 })
	end)

	helpers.it("truncates to zero for each discarding disposition", function()
		for _, disposition in ipairs({ "redirect", "rewind", "restart" }) do
			local world = ended("abc")
			local ticket = continue(world, disposition)
			helpers.assert_not_nil(ticket, disposition)
			helpers.assert_eq(truncated_lengths(world), { 0, 0 }, disposition)
			helpers.assert_eq(world.lease:bytes(ticket), 0)
		end
	end)

end)

helpers.describe("Archive output continuation bases", function()
	helpers.it("rewinds a failed transition to the base its attempt started from", function()
		for disposition, expected in pairs({ redirect = 3, rewind = 3, restart = 0 }) do
			local world = ended("abc")
			local resumed = continue(world, "resume")
			world.ticket, world.producer = resumed, World.producer()
			assert(world.lease:bind(resumed, world.producer))
			assert(world:write("de"))
			world:ack(2, nil, 2)
			world:finish_stream()
			local ticket = continue(world, disposition)
			helpers.assert_eq(world.lease:base(ticket), expected, disposition)
			helpers.assert_eq(world.lease:bytes(ticket), expected, disposition)
		end
		local relayed = ended(nil)
		helpers.assert_not_nil(continue(relayed, "relay"))
		helpers.assert_eq(truncated_lengths(relayed), { 0, 0 })
	end)

	helpers.it("refuses a relay or a plain successor once body bytes were written", function()
		local world = ended("abc")
		helpers.assert_nil(continue(world, "relay"))
		helpers.assert_nil(world.lease:begin(world.ticket))
		assert_live(world)
		helpers.assert_eq(truncated_lengths(world), { 0 })
		helpers.assert_not_nil(continue(world, "resume"))
	end)

	helpers.it("refuses an invalid continuation without retiring the lease", function()
		local world = ended(nil)
		helpers.assert_nil(continue(world, "bogus"))
		helpers.assert_nil(continue(world, 1))
		helpers.assert_nil(continue(world, "relay", nil, nil, World.producer()))
		helpers.assert_nil(world.lease:begin_continuation(world.ticket, world.producer, "relay", true))
		helpers.assert_nil(world.lease:begin_continuation(world.ticket, world.producer, "relay", nil))
		assert_live(world)
		helpers.assert_eq(#world.truncated, 1)
		local fresh = World.new()
		helpers.assert_nil(fresh.lease:begin_continuation(nil, nil, "resume", function() return true end))
		helpers.assert_eq(#fresh.truncated, 0)
		helpers.assert_eq(fresh.closes, 0)
	end)
end)

helpers.describe("Archive output final continuation admission", function()
	local function refused(admit, clock)
		local world = ended(nil)
		local asked = false
		if clock then
			world.on_clock = function(w)
				if asked then return clock() end
				return w.now
			end
		end
		helpers.assert_nil(continue(world, "relay", function()
			asked = true
			return admit()
		end))
		helpers.assert_eq(#world.truncated, 1)
		assert_retired(world)
	end

	helpers.it("retires the lease unless the guard answers true inside the deadline", function()
		refused(function() error("policy gone") end)
		refused(function() return "true" end)
		refused(function() return false end)
		refused(function() return true end, function() error("no clock") end)
		refused(function() return true end, function() return 0 / 0 end)
		refused(function() return true end, function() return "1" end)
		refused(function() return true end, function() return 100 end)
	end)

	helpers.it("refuses a successor begun from inside the guard", function()
		local world = ended(nil)
		local nested = "not asked"
		local ticket = continue(world, "relay", function()
			nested = world.lease:begin(world.ticket)
			return true
		end)
		helpers.assert_nil(nested)
		helpers.assert_not_nil(ticket)
		helpers.assert_eq(#world.truncated, 2)
	end)

	helpers.it("never truncates after the guard cancels, even while the file is still held", function()
		local world = ended(nil)
		helpers.assert_nil(continue(world, "relay", function()
			world.producer.settled = false
			world.lease:cancel()
			return true
		end))
		helpers.assert_eq(world.closes, 0)
		helpers.assert_eq(#world.truncated, 1)
	end)

	helpers.it("asks neither the owner nor the guard once the file is sealed", function()
		local world = ended("abc")
		assert(world:seal())
		local calls, guarded = world.current_calls, false
		helpers.assert_nil(continue(world, "resume", function() guarded = true; return true end))
		helpers.assert_nil(world.lease:begin(world.ticket))
		helpers.assert_eq(guarded, false)
		helpers.assert_eq(world.current_calls, calls)
		helpers.assert_eq(#world.truncated, 1)
	end)
end)

helpers.describe("Archive output truncation", function()
	local function failing(truncate)
		local world = World.new(function(w) w.truncate = truncate end, true)
		helpers.assert_nil(world.lease:begin())
		helpers.assert_eq(world.closes, 1)
		world.timer:ack()
		helpers.assert_eq(world.lease:is_settled(), true)
	end

	helpers.it("retires and settles the lease when truncation is not acknowledged", function()
		failing(function() return false, { errno = "ENOSPC" } end)
		failing(function() return "true" end)
		failing(function() error("truncate threw") end)
	end)

	helpers.it("keeps the file open until the truncation has returned", function()
		local inside
		local world = World.new(function(w)
			w.truncate = function()
				w.lease = w.observed
				w.observed:cancel()
				inside = w.closes
				return true
			end
		end, true)
		helpers.assert_nil(world.lease:begin())
		helpers.assert_eq(inside, 0)
		helpers.assert_eq(world.closes, 1)
		world.timer:ack()
		helpers.assert_eq(world.observed:is_settled(), true)
	end)

	helpers.it("returns no ticket when the owner retired during the truncation", function()
		local world = World.new(function(w)
			w.truncate = function() w.current = false; return true end
		end)
		helpers.assert_nil(world.lease:begin())
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("asks the owner nothing once it is canceled", function()
		local world = World.new()
		world:begin()
		assert(world:write("abc"))
		world.lease:cancel()
		local calls, clock = world.current_calls, world.clock_calls
		helpers.assert_eq(world.closes, 0)
		helpers.assert_nil(world.lease:begin(world.ticket))
		helpers.assert_eq(world.current_calls, calls)
		helpers.assert_eq(world.clock_calls, clock)
	end)
end)
