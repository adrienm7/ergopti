--- tests/unit/metrics/engine/journal/test_ingest_trace_use.lua

--- ==============================================================================
--- MODULE: Wrong Use Of The Slow Tick Trace
--- DESCRIPTION:
--- A trace begun or staged without what it needs says which call was wrong: the
--- ingest catches the error, and its message is all the log keeps of it.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = { "metrics.engine.journal.ingest_trace" }

local function ignore() end

--- A clock that moves by a slow tick at each look.
local function slow_clock()
	local now = 0
	return function() now = now + 1e9 return now end
end

--- @return string message What the refused call raises.
local function refusal(call, ...)
	local ran, message = pcall(call, ...)
	helpers.assert_eq(ran, false)
	return tostring(message)
end

helpers.describe("the slow tick trace", function()
	helpers.it("names what its caller forgot", function()
		helpers.with_fresh_modules(SLOTS, function()
			local Trace = require("metrics.engine.journal.ingest_trace")
			for _, given in ipairs({ { nil, ignore }, { ignore, nil } }) do
				local message = refusal(Trace.begin, given[1], given[2])
				helpers.assert_true(message:find("clock and emit", 1, true) ~= nil, message)
			end
			local trace = Trace.begin(slow_clock(), ignore)
			for _, given in ipairs({ { nil, {} }, { "append", nil } }) do
				local message = refusal(trace.stages, given[1], given[2])
				helpers.assert_true(message:find("group and order", 1, true) ~= nil, message)
			end
		end)
	end)

	helpers.it("reports again at once when its limit is forgotten", function()
		helpers.with_fresh_modules(SLOTS, function()
			local Trace = require("metrics.engine.journal.ingest_trace")
			local clock, lines = slow_clock(), {}
			local function tick() return Trace.begin(clock, function(line) lines[#lines + 1] = line end).finish() end
			helpers.assert_eq({ tick(), tick(), #lines }, { true, false, 1 })
			Trace.reset_for_tests()
			helpers.assert_eq({ tick(), #lines }, { true, 2 })
		end)
	end)
end)
