--- tests/unit/metrics/engine/capture_engine/test_perf_reporting.lua

--- ==============================================================================
--- MODULE: Hot-path Reporting Edge Tests
--- DESCRIPTION:
--- Refused profiler inputs, the span detail text, the clock fallback and the
--- refusals of the phase summary timer.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = { "core.logger.engine.logger", "core.events.timer_scheduler",
	"metrics.engine.perf.hotpath_profiler", "metrics.engine.perf.phase_stats" }

--- Runs with a recording logger, a settable clock and a settable scheduler.
local function with_world(scenario)
	helpers.with_stub_scope(OWNERS, function()
		local world = { ns = 0, lines = {}, armed = true, cancels = true }
		local function record(kind)
			return function(tag, fmt, ...)
				world.lines[#world.lines + 1] = { kind = kind, tag = tag, text = string.format(fmt, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = {
			info = record("info"), warn = record("warn"), debug = record("debug"), trace = record("trace"), done = record("done"),
			error = record("error"), start = record("start"), success = record("success"),
			evidence = record("evidence"), is_enabled = function() return true end,
			volume_interval = function() return {} end, volume_text = function() return "" end,
			LEVELS = { DEBUG = 1, INFO = 2 },
		}
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function() return world.ns end,
			every = function(interval) world.interval = interval; return {}, world.armed end,
			cancel = function() return world.cancels end,
		}
		scenario(world, require("metrics.engine.perf.hotpath_profiler"),
			require("metrics.engine.perf.phase_stats"))
	end)
end

--- The last line of one kind.
local function last(world, kind)
	for index = #world.lines, 1, -1 do
		if world.lines[index].kind == kind then return world.lines[index] end
	end
end

helpers.describe("hot-path profiler edges", function()
	helpers.it("measures in milliseconds, from zero without a stamp", function()
		with_world(function(world, Hot)
			world.ns = 7000000
			helpers.assert_eq(Hot.elapsed_ms(2000000), 5)
			helpers.assert_eq(Hot.elapsed_ms(nil), 7)
		end)
	end)

	helpers.it("accepts only a positive number as the threshold", function()
		with_world(function(world, Hot)
			for _, refused in ipairs({ 0, -1, "1" }) do Hot.set_threshold_ms(refused) end
			Hot.set_threshold_ms(nil)
			helpers.assert_eq(last(world, "debug"), nil)
			local start = Hot.now()
			world.ns = world.ns + 3000000
			Hot.log_if_slow("keydown", start)
			helpers.assert_eq(last(world, "warn"), nil, "3 ms stays under the default budget")
			Hot.set_threshold_ms(0.5)
			helpers.assert_eq(last(world, "debug").text, "Slow-keystroke threshold: 0.5 ms.")
		end)
	end)

	helpers.it("refuses to close a segment without its stamp", function()
		with_world(function(_, Hot)
			local ok, err = pcall(Hot.log_if_slow, "keydown", nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("keydown", 1, true) ~= nil)
		end)
	end)

	helpers.it("ends a span line with its detail when there is one", function()
		with_world(function(world, Hot)
			Hot.done("hotstring.expand", Hot.trace("hotstring.expand"), "3 keys")
			helpers.assert_eq(last(world, "done").text, "hotstring.expand done in 0.00 ms (3 keys).")
			helpers.assert_eq(last(world, "done").tag, "Span")
			for _, empty in ipairs({ "", 4 }) do
				Hot.done("hotstring.expand", Hot.trace("hotstring.expand"), empty)
				helpers.assert_eq(last(world, "done").text, "hotstring.expand done in 0.00 ms.")
			end
		end)
	end)
end)

helpers.describe("phase summary timer refusals", function()
	helpers.it("arms at the default interval and says when it cannot", function()
		with_world(function(world, _, Stats)
			world.armed = false
			helpers.assert_eq(Stats.start(), false)
			helpers.assert_eq(world.interval, Stats.DEFAULT_INTERVAL_SEC)
			helpers.assert_true(last(world, "error") ~= nil)
			world.armed = true
			helpers.assert_eq(Stats.start(5), true)
			helpers.assert_eq(world.interval, 5)
		end)
	end)

	helpers.it("stays owned until its timer is really cancelled", function()
		with_world(function(world, _, Stats)
			helpers.assert_eq(Stats.start(5), true)
			world.cancels = false
			helpers.assert_eq(Stats.stop_reporting(), false)
			helpers.assert_eq(Stats.start(5), false)
			world.cancels = true
			helpers.assert_eq(Stats.stop_reporting(), true)
			helpers.assert_eq(Stats.start(5), true)
		end)
	end)

	helpers.it("times with the CPU clock without the native one", function()
		with_world(function(_, _, Stats)
			local real_hs, real_clock = _G.hs, os.clock
			local seconds = 2
			_G.hs, os.clock = nil, function() return seconds end
			local ok, elapsed = pcall(function()
				local started = Stats.now()
				seconds = 2.5
				return Stats.stop("menu.rebuild", started)
			end)
			_G.hs, os.clock = real_hs, real_clock
			helpers.assert_eq({ ok, elapsed }, { true, 500 })
		end)
	end)
end)
