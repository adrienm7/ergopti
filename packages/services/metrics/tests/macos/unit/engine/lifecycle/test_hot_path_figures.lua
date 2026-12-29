--- tests/unit/metrics/engine/lifecycle/test_hot_path_figures.lua

--- The macOS half of the hot-path profiler: the exact durations it hands on,
--- the threshold in force for a segment, and the records it writes.
local helpers = require("tests.helpers")

local PROFILER, SEGMENTS = "metrics.engine.perf.hotpath_profiler", "metrics.engine.perf.hotpath_segments"
local NS_PER_MS = 1000000
local OWN_THRESHOLD_MS = 40

--- Loads a fresh profiler over a scripted clock and a recording logger.
--- @param own_threshold boolean Whether keydown has a measured threshold of its own.
--- @param body function Receives the profiler and its world { ns, records, added }.
local function with_profiler(own_threshold, body)
	local segments = require(SEGMENTS)
	-- The registry times its own reading, so it loads before the clock is scripted.
	require("core.timing.engine.timings")
	helpers.with_fresh_modules({ PROFILER, SEGMENTS, "core.logger.engine.logger", "core.events.timer_scheduler",
		"metrics.engine.perf.phase_stats" }, function()
		local world = { ns = NS_PER_MS, records = {}, added = {}, debug = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "debug", "trace", "done" }) do
			logger[level] = function(tag, message, ...)
				world.records[#world.records + 1] = { level, tag, string.format(message, ...) }
			end
		end
		logger.is_enabled = function(level) return level ~= logger.LEVELS.DEBUG or world.debug end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return world.ns end }
		package.loaded["metrics.engine.perf.phase_stats"] = {
			add = function(phase, elapsed_ns) world.added[#world.added + 1] = { phase, elapsed_ns } end }
		package.loaded[SEGMENTS] = own_threshold and setmetatable({
			for_driver = function(driver) return driver == "macos" and { keydown = {} } or {} end,
			threshold_ms = function(name, default_ms) return name == "keydown" and OWN_THRESHOLD_MS or default_ms end,
		}, { __index = segments }) or segments
		--- Runs one segment that lasts the given time and answers its duration.
		world.run = function(profiler, label, elapsed_ms)
			local opened = profiler.now()
			world.ns = world.ns + elapsed_ms * NS_PER_MS
			return profiler.log_if_slow(label, opened)
		end
		body(require(PROFILER), world)
	end)
end

helpers.describe("hot path durations", function()
	helpers.it("measures and credits a segment exactly", function()
		with_profiler(false, function(profiler, world)
			helpers.assert_eq(world.run(profiler, "keydown", 3), 3.0)
			helpers.assert_eq(world.run(profiler, "keydown", 2), 2.0)
			local phase = require(SEGMENTS).phase("keydown")
			helpers.assert_eq(world.added, { { phase, 3 * NS_PER_MS }, { phase, 2 * NS_PER_MS } })
			helpers.assert_eq(world.records, {})
		end)
	end)

	helpers.it("answers the time since a stamp, or since the clock's origin", function()
		with_profiler(false, function(profiler, world)
			world.ns = 7 * NS_PER_MS
			helpers.assert_eq(profiler.elapsed_ms(3 * NS_PER_MS), 4.0)
			helpers.assert_eq(profiler.elapsed_ms(), 7.0)
		end)
	end)

	helpers.it("points at the caller that closes a segment it never opened", function()
		with_profiler(false, function(profiler)
			local caller = assert(load("(...).log_if_slow('keydown', nil)", "@careless_caller.lua"))
			local ok, failure = pcall(function() caller(profiler) end)
			helpers.assert_eq({ ok, failure }, { false,
				"careless_caller.lua:1: hot-path segment 'keydown' closed without a now() stamp" })
		end)
	end)
end)

helpers.describe("hot path threshold", function()
	helpers.it("keeps a segment's own threshold whatever the default becomes", function()
		with_profiler(true, function(profiler, world)
			profiler.set_threshold_ms(1)
			world.records = {}
			world.run(profiler, "keydown", OWN_THRESHOLD_MS)
			helpers.assert_eq(world.records, {})
			world.run(profiler, "keydown", OWN_THRESHOLD_MS + 1)
			helpers.assert_eq({ #world.records, world.records[1][1], world.records[1][2] }, { 1, "warn", "HotPath" })
		end)
	end)

	helpers.it("logs a new default and ignores one that is no positive number", function()
		with_profiler(false, function(profiler, world)
			profiler.set_threshold_ms(10)
			helpers.assert_eq(world.records, { { "debug", "HotPath", "Slow-keystroke threshold: 10.0 ms." } })
			for _, refused in ipairs({ 0, -1, "2", false }) do profiler.set_threshold_ms(refused) end
			helpers.assert_eq(#world.records, 1)
			world.run(profiler, "keydown", 9)
			helpers.assert_eq(#world.records, 1)
		end)
	end)

	helpers.it("forgets the withheld reports and the open segments on a reset", function()
		with_profiler(false, function(profiler, world)
			world.run(profiler, "keydown", 50)
			world.run(profiler, "keydown", 50)
			helpers.assert_eq(#world.records, 1, "a repeated report is withheld")
			profiler._reset_for_test()
			world.run(profiler, "keydown", 50)
			helpers.assert_eq(#world.records, 2)
		end)
	end)
end)

helpers.describe("hot path spans", function()
	helpers.it("writes the pair under the name Linux uses, with an optional summary", function()
		with_profiler(false, function(profiler, world)
			for _, case in ipairs({ { "3 chars", " (3 chars)" }, { "", "" }, { false, "" } }) do
				world.records = {}
				local opened = profiler.trace("hotstring.expand")
				world.ns = world.ns + 2 * NS_PER_MS
				helpers.assert_eq(profiler.done("hotstring.expand", opened, case[1] or nil), 2.0)
				helpers.assert_eq(world.records, { { "trace", "Span", "hotstring.expand…" },
					{ "done", "Span", "hotstring.expand done in 2.00 ms" .. case[2] .. "." } })
			end
		end)
	end)
end)
