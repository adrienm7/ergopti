--- tests/unit/metrics/engine/journal/test_journal_trace_and_clock.lua

--- ==============================================================================
--- MODULE: Ingest Trace Limits And Journal Timestamp Tests
--- DESCRIPTION:
--- The exact limits of the slow-tick report and the exact text of the journal's
--- timestamp and calendar day.
---
--- FEATURES & RATIONALE:
--- 1. A scripted clock drives the trace, so each boundary is one millisecond.
--- ==============================================================================

local helpers = require("tests.helpers")

local MS = 1000000

local function load_trace()
	local Trace = helpers.load_with_stubs("metrics.engine.journal.ingest_trace")
	Trace.reset_for_tests()
	return Trace
end

--- A trace whose clock reads are taken from a settable cell.
local function manual(Trace, lines)
	local now = { ms = 0 }
	local trace = Trace.begin(function() return now.ms * MS end, function(line) lines[#lines + 1] = line end)
	return trace, now
end

--- Runs one tick lasting from start_ms to end_ms.
local function tick(Trace, lines, start_ms, end_ms)
	local now = { ms = start_ms }
	local trace = Trace.begin(function() return now.ms * MS end, function(line) lines[#lines + 1] = line end)
	now.ms = end_ms
	return trace.finish()
end





-- ====================================
-- ====================================
-- ======= 1/ Slow Tick Report ========
-- ====================================
-- ====================================

helpers.describe("ingest trace limits", function()
	helpers.it("reports from the threshold on, not one millisecond before", function()
		local Trace, lines = load_trace(), {}
		helpers.assert_eq(tick(Trace, lines, 0, 499), false)
		helpers.assert_eq(tick(Trace, lines, 1000, 1500), true)
		helpers.assert_eq(#lines, 1)
	end)

	helpers.it("reports again exactly one minute after the previous report", function()
		local Trace, lines = load_trace(), {}
		helpers.assert_eq(tick(Trace, lines, 0, 1000), true)
		helpers.assert_eq(tick(Trace, lines, 60000, 60999), false)
		helpers.assert_eq(tick(Trace, lines, 60000, 61000), true)
		helpers.assert_eq(#lines, 2)
	end)

	helpers.it("writes the whole line, with zeros for what never happened", function()
		local Trace, lines = load_trace(), {}
		local trace, now = manual(Trace, lines)
		trace.stages("append", { "lock" })
		now.ms = 100
		trace.mark("read")
		now.ms = 300
		trace.mark("build")
		now.ms = 600
		trace.mark("read")
		trace.finish()
		helpers.assert_eq(lines[1], "Slow ingest tick 600 ms (drain=0 foreign=0 outbox=0 read=400 build=200"
			.. " apply=0 commit=0 append=0 notify=0 ms; entries=0 statements=0).")
	end)

	helpers.it("adds up a repeated stage, names a group once and defaults the fork time", function()
		local Trace, lines = load_trace(), {}
		local trace, now = manual(Trace, lines)
		trace.stages("append", { "lock" })
		local stage = trace.stages("append", { "lock", "settle", "never" })
		now.ms = 200
		stage("lock")
		now.ms = 210
		stage("settle")
		now.ms = 700
		stage("lock")
		trace.count("metadata_commands", 3)
		trace.finish()
		helpers.assert_true(lines[1]:find("notify=700 ms; append: lock=690 settle=10 ms;"
			.. " metadata_commands=3 in 0 ms; entries=0", 1, true) ~= nil, lines[1])
		local _, groups = lines[1]:gsub("; append:", "")
		helpers.assert_eq(groups, 1)
	end)

	helpers.it("refuses a missing clock, sink, group or order", function()
		local Trace = load_trace()
		local function noop() return 0 end
		helpers.assert_eq(pcall(Trace.begin, nil, noop), false)
		helpers.assert_eq(pcall(Trace.begin, noop, nil), false)
		local trace = Trace.begin(noop, noop)
		helpers.assert_eq(pcall(trace.stages, nil, {}), false)
		helpers.assert_eq(pcall(trace.stages, "append", nil), false)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Journal Timestamp ========
-- =====================================
-- =====================================

helpers.describe("journal timestamp text", function()
	local Timestamp = helpers.load_with_stubs("metrics.engine.journal.timestamp")

	helpers.it("pads the milliseconds to three digits", function()
		helpers.assert_eq(Timestamp.format_epoch(1700000000.0078125),
			os.date("%Y-%m-%d %H:%M:%S", 1700000000) .. ".007")
	end)

	helpers.it("names the local day of an instant with a fraction", function()
		helpers.assert_eq(Timestamp.day(1700000000.5), os.date("%Y-%m-%d", 1700000000))
	end)

	helpers.it("refuses a clock reading that is not a number", function()
		for _, value in ipairs({ "1700000000", false }) do
			helpers.assert_eq(pcall(Timestamp.format_epoch, value), false)
			helpers.assert_eq(pcall(Timestamp.day, value), false)
		end
	end)
end)
