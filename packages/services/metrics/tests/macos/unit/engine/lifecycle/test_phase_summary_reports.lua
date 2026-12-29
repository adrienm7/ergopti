--- tests/unit/metrics/engine/lifecycle/test_phase_summary_reports.lua

--- The macOS half of the phase statistics: the clock it reads, the records of
--- its timer's life, and the interval a tick and a stop write out.
local helpers = require("tests.helpers")

local TAG = "phase_stats"
local NS_PER_MS = 1000000
local INTERVAL_SEC = 60

--- Loads fresh statistics over a logger and a timer that both record.
local function with_stats(callback)
	helpers.with_fresh_modules({ "metrics.engine.perf.phase_stats", "core.logger.engine.logger",
		"core.events.timer_scheduler" }, function()
		local world = { records = {}, evidence = {}, info = true, arms = true, cancels = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "error" }) do
			logger[level] = function(tag, message, ...)
				world.records[#world.records + 1] = { level, tag, string.format(message, ...) }
			end
		end
		logger.evidence = function(tag, message, ...)
			helpers.assert_eq(tag, TAG)
			world.evidence[#world.evidence + 1] = string.format(message, ...)
		end
		logger.is_enabled = function(level) return world.info and level == logger.LEVELS.INFO end
		logger.volume_interval = function() return 12 end
		logger.volume_text = function(count) return count .. " lines" end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			every = function(seconds, tick) world.seconds, world.tick = seconds, tick; return {}, world.arms end,
			cancel = function() return world.cancels end,
		}
		world.levels = function()
			local levels = {}
			for index, record in ipairs(world.records) do
				helpers.assert_eq(record[2], TAG)
				helpers.assert_true(record[3] ~= "")
				levels[index] = record[1]
			end
			return levels
		end
		callback(require("metrics.engine.perf.phase_stats"), world)
	end)
end

--- Runs a callback with another host table, then puts the first one back.
local function with_host(host, callback)
	local previous = rawget(_G, "hs")
	rawset(_G, "hs", host)
	local ok, failure = pcall(callback)
	rawset(_G, "hs", previous)
	if not ok then error(failure, 0) end
end

helpers.describe("phase statistics clock", function()
	helpers.it("reads the host's absolute time", function()
		with_stats(function(stats)
			local now = 5 * NS_PER_MS
			with_host({ timer = { absoluteTime = function() return now end } }, function()
				local opened = stats.now()
				now = now + 3 * NS_PER_MS
				helpers.assert_eq(stats.stop("keymap.match", opened), 3.0)
			end)
		end)
	end)

	helpers.it("falls back to the process clock without a host timer", function()
		with_stats(function(stats)
			for _, host in ipairs({ false, {}, { timer = {} } }) do
				with_host(host or nil, function()
					local before = os.clock() * 1e9
					local read = stats.now()
					helpers.assert_true(read >= before and read <= os.clock() * 1e9)
				end)
			end
		end)
	end)
end)

helpers.describe("phase statistics reports", function()
	helpers.it("writes each tick with its interval and the log volume, only at INFO", function()
		with_stats(function(stats, world)
			helpers.assert_eq(stats.start(INTERVAL_SEC), true)
			helpers.assert_eq(world.seconds, INTERVAL_SEC)
			stats.add("keymap.match", NS_PER_MS)
			world.tick()
			helpers.assert_eq(#world.evidence, 2)
			helpers.assert_contains(world.evidence[1], "over 60 s")
			helpers.assert_contains(world.evidence[2], "Log volume over 60 s: 12 lines.")
			world.info = false
			stats.add("keymap.match", NS_PER_MS)
			world.tick()
			helpers.assert_eq(#world.evidence, 2)
		end)
	end)

	helpers.it("writes the last interval on stop and pairs every record", function()
		with_stats(function(stats, world)
			stats.start(INTERVAL_SEC)
			stats.add("keymap.match", NS_PER_MS)
			helpers.assert_eq(stats.stop_reporting(), true)
			helpers.assert_eq(#world.evidence, 2)
			helpers.assert_nil(stats.figures("keymap.match"))
			helpers.assert_eq(world.levels(), { "start", "success", "start", "success" })
			helpers.assert_contains(world.records[1][3], "every 60 s")
			helpers.assert_eq(stats.stop_reporting(), true)
			helpers.assert_eq(#world.records, 4, "nothing runs, so nothing is reported")
		end)
	end)

	helpers.it("uses the default interval when none is given", function()
		with_stats(function(stats, world)
			stats.start()
			helpers.assert_eq(world.seconds, stats.DEFAULT_INTERVAL_SEC)
		end)
	end)

	helpers.it("reports a refused second start and a timer that never armed", function()
		with_stats(function(stats, world)
			world.arms = false
			helpers.assert_eq(stats.start(INTERVAL_SEC), false)
			helpers.assert_eq(world.levels(), { "start", "error" })
			world.arms = true
			helpers.assert_eq(stats.start(INTERVAL_SEC), true)
			helpers.assert_eq(stats.start(INTERVAL_SEC), false)
			helpers.assert_eq(world.levels(), { "start", "error", "start", "success", "error" })
		end)
	end)

	helpers.it("keeps the timer it could not stop, so a later stop can retry", function()
		with_stats(function(stats, world)
			stats.start(INTERVAL_SEC)
			world.cancels = false
			helpers.assert_eq(stats.stop_reporting(), false)
			helpers.assert_eq(world.levels(), { "start", "success", "start", "error" })
			world.cancels = true
			helpers.assert_eq(stats.stop_reporting(), true)
			helpers.assert_eq(world.levels()[6], "success")
		end)
	end)
end)
