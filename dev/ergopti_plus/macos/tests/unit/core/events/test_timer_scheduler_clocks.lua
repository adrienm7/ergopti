--- tests/unit/core/events/test_timer_scheduler_clocks.lua

--- ==============================================================================
--- MODULE: Timer Scheduler Clocks
--- DESCRIPTION:
--- Pins the values the scheduler's clocks return when their native sources are
--- healthy, missing, unreadable or moving backwards, and the sleep it refuses.
---
--- FEATURES & RATIONALE:
--- 1. Every duration budget of the driver is a difference of these clocks: one
---    source handing over to the other must neither jump nor go back.
--- 2. No wall clock is read: every source is scripted, os.time included.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.events.timer_scheduler"
local LOGGER = "core.logger.engine.logger"
local SECOND_NS = 1e9
local NAN = 0 / 0

--- Runs a case over a fresh scheduler whose native clocks the case scripts.
--- @param callback function Receives (scheduler, clock, log); clock.absolute (ns),
---   clock.wall (s) and clock.system (os.time) are what each source answers.
local function with_clocks(callback)
	helpers.with_stub_scope({ MODULE, LOGGER }, function()
		local clock, log = { system = 1234, slept = {} }, {}
		local logger = helpers.make_logger_stub()
		logger.error = function(module, message, ...)
			log[#log + 1] = module .. ": " .. string.format(message, ...)
		end
		package.loaded[LOGGER] = logger
		_G.hs = { timer = {
			absoluteTime = function()
				if clock.absolute == "raise" then error("no clock") end
				return clock.absolute
			end,
			secondsSinceEpoch = function()
				if clock.wall == "raise" then error("no clock") end
				return clock.wall
			end,
			usleep = function(microseconds) clock.slept[#clock.slept + 1] = microseconds end,
		} }
		local scheduler = require(MODULE)
		local original = os.time
		os.time = function() return clock.system end
		local ok, err = xpcall(callback, debug.traceback, scheduler, clock, log)
		os.time = original
		if not ok then error(err, 0) end
	end)
end

helpers.describe("timer scheduler: wall clock", function()
	helpers.it("returns the native fractional seconds, or whole system seconds without them", function()
		with_clocks(function(scheduler, clock)
			clock.wall = 1716000000.125
			helpers.assert_eq(scheduler.now(), 1716000000.125)
			for _, wall in ipairs({ "raise", "1716000000", NAN, math.huge, -math.huge, {} }) do
				clock.wall = wall
				helpers.assert_eq(scheduler.now(), 1234, tostring(wall))
			end
			clock.wall = nil
			helpers.assert_eq(scheduler.now(), 1234)
		end)
	end)
end)

helpers.describe("timer scheduler: monotonic clock", function()
	helpers.it("returns the native nanoseconds, and seconds for awake time", function()
		with_clocks(function(scheduler, clock)
			clock.absolute = 7500000000
			helpers.assert_eq(scheduler.now_ns(), 7500000000)
			helpers.assert_eq(scheduler.awake_time(), 7.5)
		end)
	end)

	for name, sample in pairs({ missing = "none", raising = "raise", textual = "12", nan = NAN,
		infinite = math.huge, ["negative infinite"] = -math.huge }) do
		helpers.it("uses the wall clock for a " .. name .. " native sample", function()
			with_clocks(function(scheduler, clock)
				if sample ~= "none" then clock.absolute = sample end
				clock.wall = 5
				helpers.assert_eq(scheduler.now_ns(), 5 * SECOND_NS)
			end)
		end)
	end

	helpers.it("continues one timeline as the sources take over from each other", function()
		with_clocks(function(scheduler, clock)
			local function read(absolute, wall)
				clock.absolute, clock.wall = absolute and absolute * SECOND_NS, wall
				return scheduler.now_ns() / SECOND_NS
			end
			helpers.assert_eq(read(100, 7), 100)
			helpers.assert_eq(read(nil, 7), 100, "the wall clock joins at the last value")
			helpers.assert_eq(read(nil, 8), 101)
			helpers.assert_eq(read(nil, 6), 101, "a wall clock moved back holds the time")
			helpers.assert_eq(read(nil, 7), 102, "and advances from there")
			helpers.assert_eq(read(200, 7), 200)
			helpers.assert_eq(read(nil, 8), 200, "a source left behind rejoins at the last value")
			helpers.assert_eq(read(nil, 9), 201)
			helpers.assert_eq(read(150, 9), 201)
			helpers.assert_eq(read(152, 9), 203)
		end)
	end)

	helpers.it("falls back to the system seconds, then to the last value, when no sample maps", function()
		with_clocks(function(scheduler, clock)
			-- Finite in seconds, infinite in nanoseconds: neither source can be mapped.
			clock.wall = 1e300
			helpers.assert_eq(scheduler.now_ns(), 1234 * SECOND_NS)
			clock.absolute = 42
			helpers.assert_eq(scheduler.now_ns(), 42)
			clock.absolute = nil
			helpers.assert_eq(scheduler.now_ns(), 42)
		end)
	end)
end)

helpers.describe("timer scheduler: hotstring clock", function()
	--- Reads the hotstring clock at `awake` and `wall` seconds.
	local function read(scheduler, clock, awake, wall)
		clock.absolute, clock.wall = awake * SECOND_NS, wall
		return scheduler.hotstring_time()
	end

	for _, case in ipairs({
		{ "ignores a gap of exactly the tolerance", 0.1, 0 },
		{ "counts a gap just past it", 0.125, 0.125 },
		{ "counts half a second of sleep", 0.5, 0.5 },
	}) do
		helpers.it(case[1], function()
			with_clocks(function(scheduler, clock)
				helpers.assert_eq(read(scheduler, clock, 0, 0), 0)
				helpers.assert_eq(read(scheduler, clock, 0, case[2]), case[3])
			end)
		end)
	end

	helpers.it("measures no sleep across an unreadable wall sample", function()
		for _, wall in ipairs({ "raise", "text", NAN, math.huge, -math.huge }) do
			with_clocks(function(scheduler, clock)
				read(scheduler, clock, 10, 1000)
				helpers.assert_eq(read(scheduler, clock, 11, wall), 11)
				helpers.assert_eq(read(scheduler, clock, 12, 5000), 12, tostring(wall))
				helpers.assert_eq(read(scheduler, clock, 13, 5003), 15, "the next readable pair measures again")
			end)
		end
	end)
end)

helpers.describe("timer scheduler: blocking sleep", function()
	helpers.it("sleeps whole microseconds, from one on", function()
		with_clocks(function(scheduler, clock, log)
			for _, wait in ipairs({ 1, 1.9, 250, 0.5, 0, -5 }) do scheduler.sleep_us(wait) end
			helpers.assert_eq(clock.slept, { 1, 1, 250, 0 })
			helpers.assert_eq(#log, 0)
		end)
	end)

	helpers.it("refuses and logs a wait that is no finite number", function()
		with_clocks(function(scheduler, clock, log)
			for _, wait in ipairs({ "250", NAN, math.huge }) do scheduler.sleep_us(wait) end
			helpers.assert_eq(clock.slept, {})
			helpers.assert_eq(#log, 3)
			helpers.assert_contains(log[1], MODULE .. ": sleep_us(): 250 us")
		end)
	end)
end)

helpers.describe("timer scheduler: clocks at their limits", function()
	for name, api in pairs({ ["no Hammerspoon"] = false, ["no timer API"] = {}, ["no native clock"] = { timer = {} } }) do
		helpers.it("counts system seconds with " .. name, function()
			helpers.with_stub_scope({ MODULE, LOGGER }, function()
				package.loaded[LOGGER] = helpers.make_logger_stub()
				_G.hs = api or nil
				local scheduler, original = require(MODULE), os.time
				os.time = function() return 1234 end
				local ok, value = pcall(scheduler.now_ns)
				os.time = original
				helpers.assert_eq(ok, true, tostring(value))
				helpers.assert_eq(value, 1234 * SECOND_NS)
			end)
		end)
	end

	helpers.it("keeps the sleep already counted while the wall clock is unreadable", function()
		with_clocks(function(scheduler, clock)
			clock.absolute, clock.wall = 0, 0
			scheduler.hotstring_time()
			clock.wall = 60
			helpers.assert_eq(scheduler.hotstring_time(), 60)
			clock.absolute, clock.wall = SECOND_NS, "raise"
			helpers.assert_eq(scheduler.hotstring_time(), 61)
		end)
	end)

	helpers.it("sleeps up to the timer ceiling in microseconds, and refuses past it", function()
		with_clocks(function(scheduler, clock, log)
			local ceiling_us = 2 ^ 53 * 1000
			scheduler.sleep_us(ceiling_us)
			helpers.assert_eq(clock.slept, { math.tointeger(ceiling_us) })
			scheduler.sleep_us(ceiling_us * 1.0005)
			helpers.assert_eq(#clock.slept, 1)
			helpers.assert_eq(#log, 1)
		end)
	end)
end)

return true
