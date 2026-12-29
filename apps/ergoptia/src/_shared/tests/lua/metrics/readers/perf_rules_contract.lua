--- _shared/tests/lua/metrics/readers/perf_rules_contract.lua

--- ==============================================================================
--- MODULE: Hot-path Profiler Rules Contract
--- DESCRIPTION:
--- The slow gate's counts, the nesting tracker's bound and abandoned frames and
--- the phase counters' own figures. hotpath_segments_contract.lua and
--- phase_stats_core_contract.lua replay the shared behavior.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers

local function fails(message, body, here)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
	if here then helpers.assert_true(tostring(failure):find("perf_rules_contract%.lua:%d+: ") ~= nil, tostring(failure)) end
end

--- A tracker and the reports it delivered; segments of `limits` are declared.
local function nesting(limits)
	local Segments = require("metrics.engine.perf.hotpath_segments")
	local reports = {}
	local tracker = Segments.new_nesting(function(name) return limits[name] end, function(report)
		reports[#reports + 1] = { report.segment, report.parent, report.total_ms, report.own_ms }
	end)
	return tracker, reports, Segments
end

local function gate_cases()
	local Segments = require("metrics.engine.perf.hotpath_segments")

	helpers.it("(metrics-perf) counts what one window withheld", function()
		helpers.assert_eq(Segments.LOG_WINDOW_MS, 10000)
		local admit = Segments.new_slow_gate()
		helpers.assert_eq({ admit("a", 0) }, { true, 0 })
		helpers.assert_eq({ admit("a", 1) }, { false, 0 })
		helpers.assert_eq({ admit("a", 9999) }, { false, 0 })
		helpers.assert_eq({ admit("a", 10000) }, { true, 2 })
		helpers.assert_eq({ admit("a", 20000) }, { true, 0 })
		helpers.assert_eq({ admit("b", 50000) }, { true, 0 })
		helpers.assert_eq({ admit("b", 50001) }, { false, 0 })
		helpers.assert_eq({ admit("b", 60000) }, { true, 1 })
	end)

	helpers.it("(metrics-perf) declares each driver\x27s segments", function()
		local names = {
			linux = { "hotstring.expand", "hotstring.match", "input.char", "input.dispatch", "keystats.ingest",
				"output.uinput_write", "taphold.process" },
			macos = { "hotstring.expand", "hotstring.match", "keydown", "preview.rebuild", "tooltip.show_predictions" },
		}
		for driver, expected in pairs(names) do
			local found = {}
			for name, segment in pairs(Segments.for_driver(driver)) do
				helpers.assert_eq(segment.name, name)
				helpers.assert_true(Segments.is_declared(name), name)
				found[#found + 1] = name
			end
			table.sort(found)
			helpers.assert_eq(found, expected, driver)
		end
		helpers.assert_eq(Segments.is_declared("nope"), false)
	end)

	helpers.it("(metrics-perf) writes one line per slow segment and window", function()
		helpers.assert_eq(Segments.SLOW_LINE,
			"Slow %s: %.2f ms own, %.2f ms total, parent %s (%d similar since the last line).")
		local lines = {}
		local report = Segments.new_slow_reporter(function(...) lines[#lines + 1] = { ... } end)
		local one = { segment = "keydown", own_ms = 6, total_ms = 9, parent = "none" }
		for _, at in ipairs({ 0, 1, 10001 }) do report(one, at) end
		helpers.assert_eq(lines, { { Segments.SLOW_LINE, "keydown", 6, 9, "none", 0 },
			{ Segments.SLOW_LINE, "keydown", 6, 9, "none", 1 } })
	end)

	helpers.it("(metrics-perf) needs a positive default threshold and its ports", function()
		for _, value in ipairs({ "5", 0, -1 }) do
			fails("threshold_ms needs the registry default in milliseconds", function() Segments.threshold_ms("keydown", value) end)
		end
		helpers.assert_eq(Segments.threshold_ms("keydown", 0.5), 0.5)
		helpers.assert_eq(Segments.threshold_ms("undeclared", 5), 5)
		fails("the slow-segment reporter needs its warning writer", function() Segments.new_slow_reporter() end)
		for _, ports in ipairs({ {}, { print }, { nil, print } }) do
			fails("new_nesting needs a threshold reader and a report sink", function() Segments.new_nesting(ports[1], ports[2]) end)
		end
		fails("undeclared hot-path segment: nope", function() Segments.phase("nope") end, true)
		helpers.assert_eq(Segments.phase("keydown"), "hotpath.keydown")
	end)
end

local function nesting_cases()
	helpers.it("(metrics-perf) refuses a span past its nesting bound", function()
		local tracker, _, Segments = nesting({})
		helpers.assert_eq(Segments.MAX_NESTING_DEPTH, 32)
		for at = 1, 32 do tracker.open(at) end
		helpers.assert_eq(tracker.depth(), 32)
		fails("hot-path nesting deeper than 32: a span was opened and never closed", function() tracker.open(33) end, true)
	end)

	helpers.it("(metrics-perf) takes a span its segments closed from the frame around it", function()
		local tracker, reports = nesting({ outer = 1, inner = 1 })
		local outer = tracker.open(0)
		local quiet = tracker.open(1)
		local inner = tracker.open(2)
		tracker.close("inner", inner, 12)
		helpers.assert_eq({ tracker.close("quiet", quiet, 20) }, { 19, 9, false })
		helpers.assert_eq({ tracker.close("outer", outer, 30) }, { 30, 20, true })
		helpers.assert_eq(reports, { { "inner", "outer", 10, 10 }, { "outer", "none", 30, 20 } })
	end)

	helpers.it("(metrics-perf) takes a child from its parent, slow only past its limit", function()
		local tracker, reports = nesting({ outer = 20, inner = 10 })
		local outer = tracker.open(0)
		local inner = tracker.open(5)
		helpers.assert_eq({ tracker.close("inner", inner, 15) }, { 10, 10, false })
		helpers.assert_eq({ tracker.close("outer", outer, 30) }, { 30, 20, false })
		helpers.assert_eq(reports, {})
	end)

	helpers.it("(metrics-perf) keeps every report waiting under transparent frames", function()
		local tracker, reports = nesting({ outer = 1000, inner = 1 })
		local outer = tracker.open(0)
		local quiet = tracker.open(0)
		for index = 1, 2 do
			local middle = tracker.open(index * 10)
			local inner = tracker.open(index * 10)
			tracker.close("inner", inner, index * 10 + 3)
			tracker.close("middle", middle, index * 10 + 4)
		end
		helpers.assert_eq(reports, {})
		tracker.close("quiet", quiet, 30)
		tracker.close("outer", outer, 30)
		helpers.assert_eq(reports, { { "inner", "outer", 3, 3 }, { "inner", "outer", 3, 3 } })
	end)

	helpers.it("(metrics-perf) counts an abandoned frame\x27s children against the span closing over it", function()
		local tracker, reports = nesting({ outer = 1, inner = 1 })
		local outer = tracker.open(0)
		tracker.open(1)
		local inner = tracker.open(2)
		tracker.close("inner", inner, 6)
		helpers.assert_eq({ tracker.close("outer", outer, 10) }, { 10, 6, true })
		helpers.assert_eq(tracker.depth(), 0)
		helpers.assert_eq(reports, { { "inner", "outer", 4, 4 }, { "outer", "none", 10, 6 } })
	end)

	helpers.it("(metrics-perf) takes a closed child out of an abandoned frame and out of its parent", function()
		local tracker, reports = nesting({ outer = 1, inner = 100 })
		local outer = tracker.open(0)
		tracker.open(1)
		tracker.open(2)
		local inner = tracker.open(3)
		tracker.close("inner", inner, 8)
		helpers.assert_eq({ tracker.close("outer", outer, 20) }, { 20, 15, true })
		helpers.assert_eq(reports, { { "outer", "none", 20, 15 } })
	end)

	helpers.it("(metrics-perf) closes a span that has no frame left without one", function()
		local tracker, reports = nesting({ outer = 1 })
		local outer = tracker.open(5)
		helpers.assert_eq({ tracker.close("other", 3, 9) }, { 6, 6, false })
		helpers.assert_eq(tracker.depth(), 0)
		helpers.assert_eq({ tracker.close("outer", outer, 9) }, { 4, 4, true })
		helpers.assert_eq(reports, { { "outer", "none", 4, 4 } })
		local late = tracker.open(0)
		helpers.assert_eq({ tracker.close("outer", late + 1, 3) }, { 2, 2, true })
		helpers.assert_eq(tracker.depth(), 1, "a stamp no frame holds closes none")
	end)
end

local function phase_cases()
	helpers.it("(metrics-perf) records a stopped phase and a zero duration as they are", function()
		local now = 0
		local stats = require("metrics.engine.perf.phase_stats_core").new({
			now_ns = function() return now end, info_enabled = function() return true end,
			evidence = function() end, memory_note = function() end,
		})
		stats.add("a.zero", 0)
		helpers.assert_eq(stats.figures("a.zero"), { n = 1, total_ms = 0, max_ms = 0 })
		local start = stats.now()
		now = 3000000
		helpers.assert_eq(stats.stop("a.run", start), 3)
		helpers.assert_eq(stats.figures("a.run"), { n = 1, total_ms = 3, max_ms = 3 })
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("hot-path profiler rules (metrics-perf)", function()
		gate_cases()
		nesting_cases()
		phase_cases()
	end)
end

return M
