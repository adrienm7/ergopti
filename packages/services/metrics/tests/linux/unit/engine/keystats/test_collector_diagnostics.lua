--- tests/unit/metrics/engine/keystats/test_collector_diagnostics.lua

--- ==============================================================================
--- MODULE: What The Collector Says In The Log
--- DESCRIPTION:
--- A diagnostics report holds only the log. It has to show that the collector
--- started, when a session began, what it was asked and, when it was asked too
--- early, which call was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local MODULE = "metrics.engine.collector"

local function with_collector(body)
	World.with({}, { MODULE }, function(lines) body(require(MODULE), lines) end)
end

helpers.describe("metrics collector: its log", function()
	helpers.it("collector-log: every call before init names the call it refuses", function()
		with_collector(function(Collector, lines)
			Collector.on_keydown("a", 1)
			Collector.get_wpm(1)
			Collector.get_session_stats()
			Collector.get_ngrams(3)
			local errors = World.said(lines, "error")
			for _, name in ipairs({ "on_keydown", "get_wpm", "get_session_stats", "get_ngrams", "M.init()",
				"shared state not initialized" }) do
				helpers.assert_contains(errors, name)
			end
		end)
	end)

	helpers.it("collector-log: the start, the session, each key and each reading are told", function()
		with_collector(function(Collector, lines)
			Collector.init({ session_timeout_ms = 1234, wpm_window_ms = 5678, ngram_size = 3 })
			helpers.assert_true(World.said(lines, "start") ~= "", "the start is opened")
			local success = World.said(lines, "success")
			for _, figure in ipairs({ "1234", "5678", "3" }) do helpers.assert_contains(success, figure) end
			Collector.on_keydown("a", 100)
			Collector.on_keydown("b", 300)
			local debug_lines = World.said(lines, "debug")
			helpers.assert_contains(debug_lines, "Session started at t=100")
			helpers.assert_contains(debug_lines, "t=300 ks=2")
			Collector.get_wpm(300)
			Collector.get_ngrams(7)
			debug_lines = World.said(lines, "debug")
			helpers.assert_contains(debug_lines, "from 2 ring entries")
			helpers.assert_contains(debug_lines, "get_ngrams(7)")
			World.assert_tag(lines, MODULE)
		end)
	end)
end)
