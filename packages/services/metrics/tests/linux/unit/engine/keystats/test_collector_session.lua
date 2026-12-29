--- tests/unit/metrics/engine/keystats/test_collector_session.lua

--- ==============================================================================
--- MODULE: The Session Figures The Collector Answers
--- DESCRIPTION:
--- The live words-per-minute, the session totals and the most frequent
--- sequences come from the collector. These cases fix what it counts, what it
--- ignores and what it answers before it is started.
--- ==============================================================================

local helpers = require("tests.helpers")
local Metrics = require("metrics.engine.metrics")

local COLLECTOR = "metrics.engine.collector"

--- A started collector of its own, with the errors and warnings it logged.
local function started(config, body)
	local Logger = require("core.logger.engine.shim")
	local saved_error, saved_warn = Logger.error, Logger.warn
	local logged = { error = 0, warn = 0 }
	Logger.error = function() logged.error = logged.error + 1 end
	Logger.warn = function() logged.warn = logged.warn + 1 end
	local ok, reason = xpcall(function()
		local collector = helpers.fresh_module(COLLECTOR)
		if config ~= false then collector.init(config) end
		body(collector, logged)
	end, debug.traceback)
	Logger.error, Logger.warn = saved_error, saved_warn
	if not ok then error(reason, 0) end
end

--- Types each character at its own instant.
local function type_keys(collector, text, first_ms, step_ms)
	for index = 1, #text do
		collector.on_keydown(text:sub(index, index), first_ms + (index - 1) * step_ms)
	end
end

local EMPTY = { keystrokes = 0, words = 0, start_time = 0, duration_ms = 0 }

helpers.describe("metrics collector: before it is started", function()
	helpers.it("answers empty figures, records nothing and reports each call", function()
		started(false, function(collector, logged)
			collector.on_keydown("a", 1000)
			helpers.assert_eq(collector.get_wpm(1000), 0)
			helpers.assert_eq(collector.get_session_stats(), EMPTY)
			helpers.assert_eq(collector.get_ngrams(3), {})
			helpers.assert_eq(logged.error, 4)
			collector.init()
			helpers.assert_eq(collector.get_session_stats(), EMPTY, "the early key was kept")
		end)
	end)
end)

helpers.describe("metrics collector: what a session counts", function()
	helpers.it("counts keys, whole words of five and the time between first and last", function()
		started({}, function(collector)
			type_keys(collector, "abcdefghijk", 1000, 100)
			helpers.assert_eq(collector.get_session_stats(),
				{ keystrokes = 11, words = 2, start_time = 1000, duration_ms = 1000 })
		end)
	end)

	helpers.it("ignores what is not a typed character or has no instant", function()
		started({}, function(collector)
			collector.on_keydown("", 1000)
			collector.on_keydown(7, 1100)
			collector.on_keydown(nil, 1200)
			collector.on_keydown("a", nil)
			collector.on_keydown("a", "1300")
			helpers.assert_eq(collector.get_session_stats(), EMPTY)
			helpers.assert_eq(collector.get_ngrams(5), {})
		end)
	end)

	helpers.it("keeps the running session when it is started a second time", function()
		started({}, function(collector, logged)
			type_keys(collector, "ab", 1000, 100)
			collector.init({ ngram_size = 3 })
			helpers.assert_eq(logged.warn, 1)
			helpers.assert_eq(collector.get_session_stats().keystrokes, 2)
			helpers.assert_eq(collector.get_ngrams(5), { { gram = "ab", count = 1 } })
		end)
	end)

	helpers.it("counts sequences of two characters unless another length is asked", function()
		started(nil, function(collector)
			type_keys(collector, "abab", 1000, 100)
			helpers.assert_eq(collector.get_ngrams(1), { { gram = "ab", count = 2 } })
		end)
		started({ ngram_size = 3 }, function(collector)
			type_keys(collector, "abab", 1000, 100)
			helpers.assert_eq(#collector.get_ngrams(5), 2)
			helpers.assert_eq(#collector.get_ngrams(5)[1].gram, 3)
		end)
	end)

	helpers.it("answers ten sequences when no usable number is asked", function()
		started({}, function(collector)
			type_keys(collector, "abcdefghijklmno", 1000, 100)
			for _, asked in ipairs({ false, "3", 0, -2 }) do
				helpers.assert_eq(#collector.get_ngrams(asked), 10, tostring(asked))
			end
			helpers.assert_eq(#collector.get_ngrams(nil), 10)
			helpers.assert_eq(#collector.get_ngrams(1), 1)
			helpers.assert_eq(#collector.get_ngrams(12), 12)
		end)
	end)
end)

helpers.describe("metrics collector: the live speed", function()
	helpers.it("falls to zero once the last key has left the window", function()
		started({ wpm_window_ms = 1000 }, function(collector)
			type_keys(collector, "abcdef", 1000, 100)
			local live = collector.get_wpm(1500)
			helpers.assert_true(live > 0, "a speed is answered while the keys are recent")
			helpers.assert_eq(collector.get_wpm(), live, "asking without an instant expires nothing")
			helpers.assert_eq(collector.get_wpm("60000"), live, "an instant that is not a number expires nothing")
			helpers.assert_eq(collector.get_wpm(60000), 0)
			helpers.assert_eq(collector.get_session_stats().keystrokes, 6, "the totals stay")
		end)
	end)

	helpers.it("measures no more than the newest keys its ring holds", function()
		local capacity = Metrics.DEFAULT_WPM_RING_CAPACITY
		-- A pause before the second of the newest keys: losing the first changes the speed.
		local newest = { 200000, 201000 }
		for index = 3, capacity do newest[index] = 201000 + (index - 2) * 10 end
		started({ wpm_window_ms = 10000000 }, function(collector)
			type_keys(collector, string.rep("b", 100), 0, 1000)
			for _, instant in ipairs(newest) do collector.on_keydown("a", instant) end
			helpers.assert_eq(collector.get_wpm(),
				Metrics.compute_wpm_from_ring(newest, Metrics.DEFAULT_CHARS_PER_WORD))
		end)
	end)

	helpers.it("drops the keys the window left behind as the next key arrives", function()
		started({ wpm_window_ms = 1000 }, function(collector)
			type_keys(collector, "abcdef", 0, 100)
			type_keys(collector, "gh", 60000, 500)
			helpers.assert_eq(collector.get_wpm(),
				Metrics.compute_wpm_from_ring({ 60000, 60500 }, Metrics.DEFAULT_CHARS_PER_WORD))
		end)
	end)
end)
