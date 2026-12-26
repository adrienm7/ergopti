--- tests/unit/metrics/engine/aggregation/test_phase_stats_interval.lua

--- ==============================================================================
--- MODULE: When The Phase Timings Are Summarized
--- DESCRIPTION:
--- The event loop offers each tick: a summary goes out once a whole interval
--- has passed, the next interval starts there, and none while the log level
--- hides it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.perf.phase_stats"

--- Runs a body with a module of its own over a stand-in clock and logger.
--- @param level number|nil The log level; nil for a logger without levels.
local function with_stats(level, body)
	local Logger = require("core.logger.engine.shim")
	local Monotonic = require("core.logger.engine.monotonic")
	local get_level, evidence, now = Logger.get_level, Logger.evidence, Monotonic.now_ms
	local clock, lines = { ms = 1000 }, {}
	Logger.get_level = level and function() return level end or nil
	Logger.evidence = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
	Monotonic.now_ms = function() return clock.ms end
	local ok, reason = xpcall(function() body(helpers.fresh_module(MODULE), clock, lines) end, debug.traceback)
	Logger.get_level, Logger.evidence, Monotonic.now_ms = get_level, evidence, now
	if not ok then error(reason, 0) end
end

--- Measures one phase of the given length.
local function measure(Stats, clock, ms)
	local started = Stats.now()
	clock.ms = clock.ms + ms
	Stats.stop("key", started)
end

helpers.describe("phase timings: the interval", function()
	helpers.it("summarizes after each whole interval, read from its own clock when none is given", function()
		local Logger = require("core.logger.engine.shim")
		with_stats(Logger.LEVELS.INFO, function(Stats, clock, lines)
			local interval = Stats.DEFAULT_INTERVAL_SEC * 1000
			helpers.assert_eq(Stats.maybe_flush(), false, "the first tick opens the interval")
			measure(Stats, clock, 4)
			clock.ms = 1000 + interval - 1
			helpers.assert_eq(Stats.maybe_flush(), false)
			clock.ms = 1000 + interval
			helpers.assert_eq(Stats.maybe_flush(), true)
			local first = #lines
			helpers.assert_true(first > 0, "a summary is written")
			helpers.assert_true(table.concat(lines, "\n"):find("n=1 mean=4.00", 1, true) ~= nil, table.concat(lines, "\n"))
			measure(Stats, clock, 4)
			helpers.assert_eq(Stats.maybe_flush(clock.ms), false, "the next interval starts at the summary")
			Stats._reset_for_test()
			helpers.assert_eq(Stats.maybe_flush(clock.ms + 10 * interval), false, "a reset opens a new interval")
		end)
	end)

	helpers.it("measures in milliseconds of the monotonic clock", function()
		with_stats(nil, function(Stats, clock, lines)
			Stats.maybe_flush(0)
			measure(Stats, clock, 250)
			Stats.maybe_flush(Stats.DEFAULT_INTERVAL_SEC * 1000)
			helpers.assert_true(table.concat(lines, "\n"):find("250", 1, true) ~= nil, table.concat(lines, "\n"))
		end)
	end)

	helpers.it("writes nothing while the log level hides it", function()
		local Logger = require("core.logger.engine.shim")
		with_stats(Logger.LEVELS.INFO + 1, function(Stats, clock, lines)
			Stats.maybe_flush(0)
			measure(Stats, clock, 4)
			Stats.maybe_flush(Stats.DEFAULT_INTERVAL_SEC * 1000)
			helpers.assert_eq(lines, {})
		end)
	end)
end)
