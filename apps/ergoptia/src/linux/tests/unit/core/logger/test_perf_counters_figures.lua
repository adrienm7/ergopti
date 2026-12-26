--- tests/unit/core/logger/test_perf_counters_figures.lua

--- ==============================================================================
--- MODULE: Performance Counter Figures
--- DESCRIPTION:
--- The arithmetic of the counters and spans over a clock, a wall clock and a
--- logger the case owns: totals, maxima, slow counts, the interval boundary,
--- the summary text and the paired debug lines.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.core.module_doubles")

local MODULE = "core.logger.engine.perf_counters"

--- Runs one case against freshly loaded counters.
--- @param body function Receives (Perf, world).
local function with_perf(body)
	local W = { clock = 1000, level = 10, log = {}, wall = { 100, 0 }, slow_ms = 5 }
	local logger = { get_level = function() return W.level end }
	for _, level in ipairs({ "warn", "trace", "done", "evidence" }) do
		logger[level] = function(tag, format, ...) W.log[#W.log + 1] = { level, tag, format:format(...) } end
	end
	logger.volume_interval = function() return "volume" end
	logger.volume_text = function(volume) return "text of " .. volume end
	W.logger = logger
	local doubles = {
		["core.logger.engine.shim"] = logger,
		["core.logger.engine.monotonic"] = { now_ms = function() return W.clock end },
		["core.timing.engine.timings"] = { ms = function(section, key)
			assert(section == "logger" and key == "hotpath_slow_ms", "unknown threshold " .. tostring(key))
			W.asked = (W.asked or 0) + 1
			return W.slow_ms
		end },
		luv = { gettimeofday = function() return W.wall[1], W.wall[2] end },
	}
	Doubles.run(MODULE, doubles, function(Perf) body(Perf, W) end)
end

--- Times one span of a given duration.
--- @param Perf table
--- @param W table
--- @param name string
--- @param ms number
--- @return number elapsed
local function timed(Perf, W, name, ms)
	local started = Perf.clock()
	W.clock = W.clock + ms
	return Perf.span(name, started)
end

--- The lines of one level.
--- @param W table
--- @param level string
--- @return table
local function logged(W, level)
	local found = {}
	for _, line in ipairs(W.log) do if line[1] == level then found[#found + 1] = line end end
	return found
end

helpers.describe("linux-perf-figures", function()
	helpers.it("a fresh span and counter read zero", function()
		with_perf(function(Perf)
			local snapshot = Perf.snapshot()
			helpers.assert_eq(snapshot.counts["loop.idle_ticks"], 0)
			helpers.assert_eq(snapshot.spans["loop.idle"], { n = 0, sum_ms = 0, max_ms = 0, slow = 0 })
		end)
	end)

	helpers.it("counts, sums, keeps the maximum and counts the slow occurrences", function()
		with_perf(function(Perf, W)
			Perf.count("tray.rows", 3); Perf.count("tray.rows"); Perf.count("tray.rows", 0)
			helpers.assert_eq(timed(Perf, W, "input.dispatch", 3), 3)
			timed(Perf, W, "input.dispatch", 9)
			timed(Perf, W, "input.dispatch", 4)
			local snapshot = Perf.snapshot()
			helpers.assert_eq(snapshot.counts["tray.rows"], 4)
			helpers.assert_eq(snapshot.spans["input.dispatch"], { n = 3, sum_ms = 16, max_ms = 9, slow = 1 })
			local warned = logged(W, "warn")
			helpers.assert_eq(#warned, 1)
			helpers.assert_eq(warned[1][2], "HotPath")
			helpers.assert_contains(warned[1][3], "input.dispatch")
		end)
	end)

	helpers.it("the registry threshold decides what is slow, and only for a Linux segment", function()
		with_perf(function(Perf, W)
			W.slow_ms = 20
			timed(Perf, W, "input.dispatch", 20)
			timed(Perf, W, "input.dispatch", 21)
			timed(Perf, W, "tray.build", 500)
			helpers.assert_eq(Perf.snapshot().spans["input.dispatch"].slow, 1)
			helpers.assert_eq(Perf.snapshot().spans["tray.build"].slow, 0)
		end)
	end)

	helpers.it("records an outside duration without judging it, and refuses one that is not a number", function()
		with_perf(function(Perf, W)
			Perf.record("input.dispatch", 40)
			Perf.record("input.dispatch", 2)
			helpers.assert_eq(Perf.snapshot().spans["input.dispatch"], { n = 2, sum_ms = 42, max_ms = 40, slow = 0 })
			helpers.assert_eq(#logged(W, "warn"), 0)
			for _, bad in ipairs({ "4", 0 / 0, false }) do
				helpers.assert_eq(pcall(Perf.record, "input.dispatch", bad), false, tostring(bad))
			end
			helpers.assert_eq(pcall(Perf.record, "nope", 1), false)
			helpers.assert_eq(pcall(Perf.span, "nope", W.clock), false)
			helpers.assert_eq(pcall(Perf.span, "input.dispatch", "x"), false)
			helpers.assert_eq(pcall(Perf.count, "nope"), false)
			helpers.assert_eq(Perf.snapshot().spans["input.dispatch"].n, 2)
		end)
	end)

	helpers.it("an event's age is wall seconds and microseconds minus its stamp; a future stamp is dropped", function()
		with_perf(function(Perf, W)
			W.wall = { 100, 5000 }
			local now_us = 100005000
			Perf.record_age("input.latency", now_us - 2500)
			Perf.record_age("input.latency", now_us)
			Perf.record_age("input.latency", now_us + 1)
			helpers.assert_eq(Perf.snapshot().spans["input.latency"], { n = 2, sum_ms = 2.5, max_ms = 2.5, slow = 0 })
		end)
	end)

	helpers.it("without a sub-second wall clock no age is recorded", function()
		for label, double in pairs({ ["no function"] = {}, ["not a table"] = 1 }) do
			with_perf(function(Perf)
				package.loaded.luv = double
				Perf.record_age("input.latency", 0)
				Perf.record_age("input.latency", 0)
				helpers.assert_eq(Perf.snapshot().spans["input.latency"].n, 0, label)
			end)
		end
	end)

end)

helpers.describe("linux-perf-debug-lines", function()
	helpers.it("writes the TRACE and DONE pair at DEBUG and below only", function()
		for level, expected in pairs({ [0] = 1, [10] = 1, [11] = 0, [20] = 0, none = 0, no_reader = 0 }) do
			with_perf(function(Perf, W)
				W.level = level
				if level == "no_reader" then W.logger.get_level = nil end
				local started = Perf.trace("tray.fill")
				W.clock = W.clock + 2
				helpers.assert_eq(Perf.done("tray.fill", started), 2)
				helpers.assert_eq(#logged(W, "trace"), expected, tostring(level))
				helpers.assert_eq(#logged(W, "done"), expected, tostring(level))
				helpers.assert_eq(Perf.snapshot().spans["tray.fill"].n, 1)
			end)
		end
	end)

	helpers.it("the DONE line carries the detail only when there is one", function()
		with_perf(function(Perf, W)
			for _, detail in ipairs({ "3 rows", "", 7 }) do
				Perf.done("tray.fill", Perf.trace("tray.fill"), detail)
			end
			local done = logged(W, "done")
			helpers.assert_eq(done[1][3], "tray.fill done in 0.00 ms (3 rows).")
			helpers.assert_eq(done[2][3], "tray.fill done in 0.00 ms.")
			helpers.assert_eq(done[3][3], "tray.fill done in 0.00 ms.")
			helpers.assert_eq(logged(W, "trace")[1][3], "tray.fill…")
			helpers.assert_eq(logged(W, "trace")[1][2], "Span")
			helpers.assert_eq(pcall(Perf.trace, "nope"), false)
		end)
	end)
end)

helpers.describe("linux-perf-interval", function()
	helpers.it("the first tick opens the interval; it flushes when a whole interval has passed", function()
		with_perf(function(Perf, W)
			local interval = Perf.FLUSH_INTERVAL_MS
			helpers.assert_eq(interval, 60000)
			helpers.assert_eq(Perf.maybe_flush(), false)
			helpers.assert_eq(Perf.maybe_flush(W.clock + interval - 1), false)
			helpers.assert_eq(#logged(W, "evidence"), 0)
			W.clock = W.clock + interval
			helpers.assert_eq(Perf.maybe_flush(), true)
			helpers.assert_eq(#logged(W, "evidence"), 1)
			helpers.assert_eq(Perf.maybe_flush(W.clock + interval - 1), false, "the next interval starts at the flush")
			helpers.assert_eq(Perf.maybe_flush(W.clock + interval), true)
		end)
	end)

	helpers.it("the summary names only what happened, and a flush keeps lifetime figures", function()
		with_perf(function(Perf, W)
			Perf.maybe_flush()
			Perf.count("loop.idle_ticks", 2)
			timed(Perf, W, "input.dispatch", 7)
			timed(Perf, W, "input.dispatch", 1)
			timed(Perf, W, "tray.build", 3)
			W.clock = 31000
			Perf.flush_now()
			local first = logged(W, "evidence")[1]
			helpers.assert_eq(first[2], "PerfCounters")
			helpers.assert_true(first[3]:match("^Interval %(counts; spans as n/total/max%): window=30s heap=%d+KB "
				.. "loop%.idle_ticks=2 input%.dispatch=2/8%.00/7%.00ms input%.dispatch%.slow=1 tray%.build=1/3%.00/3%.00ms"
				.. " | log: text of volume$") ~= nil, first[3])
			Perf.flush_now()
			local second = logged(W, "evidence")[2][3]
			helpers.assert_true(second:match("window=0s heap=%d+KB | log:") ~= nil, second)
			local snapshot = Perf.snapshot()
			helpers.assert_eq(snapshot.counts["loop.idle_ticks"], 2)
			helpers.assert_eq(snapshot.spans["input.dispatch"], { n = 2, sum_ms = 8, max_ms = 7, slow = 1 })
			timed(Perf, W, "input.dispatch", 2)
			Perf.count("loop.idle_ticks")
			helpers.assert_eq(Perf.snapshot().spans["input.dispatch"], { n = 3, sum_ms = 10, max_ms = 7, slow = 1 })
			Perf.flush_now()
			Perf.flush_now()
			helpers.assert_eq(Perf.snapshot().spans["input.dispatch"], { n = 3, sum_ms = 10, max_ms = 7, slow = 1 })
			helpers.assert_eq(Perf.snapshot().counts["loop.idle_ticks"], 3)
		end)
	end)

	helpers.it("each interval starts from nothing, and its length is told in seconds", function()
		with_perf(function(Perf, W)
			Perf.maybe_flush()
			timed(Perf, W, "tray.build", 9)
			Perf.flush_now()
			timed(Perf, W, "tray.build", 0.25)
			W.clock = W.clock + 3600000 - 0.25
			Perf.flush_now()
			local second = logged(W, "evidence")[2][3]
			helpers.assert_contains(second, "window=3600s ")
			helpers.assert_contains(second, "tray.build=1/0.25/0.25ms")
		end)
	end)

	helpers.it("a flush before any tick covers an empty window", function()
		with_perf(function(Perf, W)
			Perf.flush_now()
			helpers.assert_contains(logged(W, "evidence")[1][3], "window=0s")
		end)
	end)

	helpers.it("a reset clears every figure and the open interval", function()
		with_perf(function(Perf, W)
			Perf.maybe_flush()
			Perf.count("tray.rows"); timed(Perf, W, "input.dispatch", 9); Perf.flush_now()
			Perf.count("tray.rows"); timed(Perf, W, "input.dispatch", 9)
			Perf._reset_for_test()
			helpers.assert_eq(Perf.snapshot().counts["tray.rows"], 0)
			helpers.assert_eq(Perf.snapshot().spans["input.dispatch"], { n = 0, sum_ms = 0, max_ms = 0, slow = 0 })
			W.clock = W.clock + 10 * Perf.FLUSH_INTERVAL_MS
			helpers.assert_eq(Perf.maybe_flush(), false)
		end)
	end)
end)

helpers.describe("performance counters: their one setting", function()
	helpers.it("asks the registry for its threshold at the first span, and never again on the key path", function()
		with_perf(function(Perf, W)
			helpers.assert_nil(W.asked)
			for _ = 1, 3 do timed(Perf, W, "input.dispatch", 9) end
			helpers.assert_eq(W.asked, 1)
		end)
	end)
end)
