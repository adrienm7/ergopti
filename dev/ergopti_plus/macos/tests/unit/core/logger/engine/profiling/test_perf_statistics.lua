--- tests/unit/core/logger/engine/profiling/test_perf_statistics.lua

--- ==============================================================================
--- MODULE: Perf Sampling and Statistics Tests
--- DESCRIPTION:
--- test_perf.lua proves the API is callable. This file pins its figures: the
--- clock it falls back to, what a disabled sampler records, the 500-sample ring
--- and the exact statistics and line a measurement session is read from.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the module over a given hs and clock; it captures `hs` when loaded.
--- @param native table|nil Injected hs, nil for a runtime without one.
--- @param callback function Receives the module.
local function with_perf(native, callback)
	helpers.with_fresh_modules({ "core.logger.engine.perf" }, function()
		local previous_hs, previous_time = rawget(_G, "hs"), os.time
		_G.hs = native
		os.time = function() return 1700000000 end
		local ok, err = xpcall(function() callback(require("core.logger.engine.perf")) end, debug.traceback)
		_G.hs, os.time = previous_hs, previous_time
		if not ok then error(err, 0) end
	end)
end

--- A module whose clock returns the value the case sets.
local function with_clock(callback)
	local clock = { ns = 0 }
	with_perf({ timer = { absoluteTime = function() return clock.ns end } }, function(perf)
		callback(perf, function(name, elapsed)
			clock.ns = clock.ns + 1000
			local started = clock.ns
			clock.ns = started + elapsed
			perf.sample(name, started)
		end)
	end)
end

helpers.describe("perf clock", function()
	helpers.it("takes the first clock the runtime has, in nanoseconds", function()
		for _, case in ipairs({
			{ "monotonic", { timer = { absoluteTime = function() return 42 end, secondsSinceEpoch = function() return 7 end } }, 42 },
			{ "wall clock", { timer = { secondsSinceEpoch = function() return 7.5 end } }, 7.5e9 },
			{ "raising wall clock", { timer = { secondsSinceEpoch = function() error("no clock") end } }, 1.7e18 },
			{ "textual wall clock", { timer = { secondsSinceEpoch = function() return "7" end } }, 1.7e18 },
			{ "timer without a clock", { timer = {} }, 1.7e18 },
			{ "no timer", {}, 1.7e18 },
			{ "no hs", nil, 1.7e18 },
		}) do
			with_perf(case[2], function(perf) helpers.assert_eq(perf.now(), case[3], case[1]) end)
		end
	end)
end)

helpers.describe("perf sampling", function()
	helpers.it("records nothing until it is enabled with true", function()
		with_clock(function(perf, sample)
			helpers.assert_eq(perf.is_enabled(), false)
			sample("a", 10)
			perf.set_enabled("yes")
			helpers.assert_eq(perf.is_enabled(), false)
			sample("a", 10)
			helpers.assert_nil(perf.report("a"))
			perf.set_enabled(true)
			helpers.assert_eq(perf.is_enabled(), true)
			sample("a", 10)
			perf.set_enabled(false)
			sample("a", 10)
			helpers.assert_eq(perf.report("a").count, 1)
		end)
	end)

	helpers.it("reports exact statistics whatever the order of the samples", function()
		with_clock(function(perf, sample)
			perf.set_enabled(true)
			for _, elapsed in ipairs({ 5000000, 1000000, 4000000, 2000000 }) do sample("a", elapsed) end
			sample("b", 7000000)
			helpers.assert_eq(perf.report("a"), {
				count = 4, mean_us = 3000.0, p50_us = 2000.0, p99_us = 5000.0, max_us = 5000.0, total_ms = 12.0,
			})
			helpers.assert_eq(perf.report("b"), {
				count = 1, mean_us = 7000.0, p50_us = 7000.0, p99_us = 7000.0, max_us = 7000.0, total_ms = 7.0,
			})
			helpers.assert_nil(perf.report("never sampled"))
		end)
	end)

	helpers.it("separates the 50th, the 99th percentile and the maximum", function()
		with_clock(function(perf, sample)
			perf.set_enabled(true)
			for index = 200, 1, -1 do sample("a", index * 1000) end
			local report = perf.report("a")
			helpers.assert_eq({ report.p50_us, report.p99_us, report.max_us }, { 100.0, 198.0, 200.0 })
		end)
	end)
end)

helpers.describe("perf ring and report", function()
	helpers.it("keeps the 500 newest samples and drops the oldest first", function()
		with_clock(function(perf, sample)
			perf.set_enabled(true)
			sample("a", 9000000)
			sample("a", 8000000)
			for _ = 1, 498 do sample("a", 1000) end
			helpers.assert_eq(perf.report("a").count, 500)
			helpers.assert_eq(perf.report("a").max_us, 9000.0)
			sample("a", 1000)
			helpers.assert_eq(perf.report("a").count, 500)
			helpers.assert_eq(perf.report("a").max_us, 8000.0, "the 501st sample replaces the oldest one")
			sample("a", 1000)
			helpers.assert_eq(perf.report("a").max_us, 1.0)
		end)
	end)

	helpers.it("resets one bucket, or all of them", function()
		with_clock(function(perf, sample)
			perf.set_enabled(true)
			for _, name in ipairs({ "a", "b", "c" }) do sample(name, 1000) end
			perf.reset("a")
			helpers.assert_nil(perf.report("a"))
			helpers.assert_eq(perf.report("b").count, 1)
			perf.reset()
			helpers.assert_nil(perf.report("b"))
			helpers.assert_nil(perf.report("c"))
		end)
	end)

	helpers.it("writes one line per bucket through the given logger, and ignores a missing one", function()
		with_clock(function(perf, sample)
			perf.set_enabled(true)
			sample("scan", 1500000)
			local lines = {}
			perf.report_all(function(tag, fmt, ...) lines[#lines + 1] = tag .. ": " .. string.format(fmt, ...) end)
			helpers.assert_eq(lines, {
				"perf: [scan] n=1  mean=1500.0µs  p50=1500.0µs  p99=1500.0µs  max=1500.0µs  total=1.50ms",
			})
			helpers.assert_nil(perf.report_all(nil))
			perf.reset()
			perf.report_all(function() error("an empty profiler has nothing to write") end)
		end)
	end)
end)

return true
