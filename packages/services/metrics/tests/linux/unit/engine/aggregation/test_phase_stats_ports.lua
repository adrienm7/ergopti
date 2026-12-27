--- tests/unit/metrics/engine/aggregation/test_phase_stats_ports.lua

--- ==============================================================================
--- MODULE: What Linux Gives The Phase Timings
--- DESCRIPTION:
--- The shared bookkeeping counts nanoseconds and writes its summary under the
--- name a search of the log uses; a reset forgets the figures and any clock put
--- in the driver's place.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local MODULE = "metrics.engine.perf.phase_stats"

--- A fresh module over a stopped clock and a recording logger.
local function with_stats(body)
	local Monotonic = require("core.logger.engine.monotonic")
	local now = Monotonic.now_ms
	Monotonic.now_ms = function() return 1234 end
	local ok, failure = pcall(World.with, {}, { MODULE }, function(lines)
		local logger = require("core.logger.engine.shim")
		logger.evidence = function(tag, format, ...)
			lines[#lines + 1] = { level = "evidence", tag = tag, text = string.format(format, ...) }
		end
		body(require(MODULE), lines)
	end)
	Monotonic.now_ms = now
	assert(ok, failure)
end

helpers.describe("phase timings: the Linux ports", function()
	helpers.it("phase-ports: the clock answers nanoseconds", function()
		with_stats(function(Stats)
			helpers.assert_eq(Stats.now(), 1234000000)
		end)
	end)

	helpers.it("phase-ports: the summary is filed under phase_stats", function()
		with_stats(function(Stats, lines)
			Stats.add_ms("process.sqlite3", 4)
			Stats.flush()
			World.assert_tag(lines, "phase_stats")
		end)
	end)

	helpers.it("phase-ports: a reset forgets the figures and the substituted clock", function()
		with_stats(function(Stats, lines)
			Stats.add_ms("process.sqlite3", 4)
			Stats.use_clock(function() return 7 end)
			Stats._reset_for_test()
			helpers.assert_eq(Stats.now(), 1234000000)
			Stats.flush()
			helpers.assert_true(not World.said(lines, "evidence"):find("sqlite3", 1, true))
		end)
	end)
end)
