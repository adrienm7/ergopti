--- tests/unit/metrics/engine/perf/test_phase_stats.lua

--- ==============================================================================
--- MODULE: Phase Stats Tests (Linux driver)
--- DESCRIPTION:
--- The Linux PhaseStats must keep the figures of the shared core, flush one
--- never-collapsed evidence line per family on the event loop's tick, and time
--- every child process the shell runner reports as process.<program>, the
--- phases the macOS driver already records.
--- ==============================================================================

local helpers = require("tests.support.core.logger_fixture").helpers({
	"metrics.engine.perf.phase_stats", "core.process.adapters.shell_runner", "menu.ui.builder.timed_build", "core.text.engine.toml.reader", "core.logger.engine.boot_profiler",
	"core.logger.engine.perf_counters", "core.text.engine.toml_codec.reader",
})

local MS = 1e6

--- Loads fresh stats and a logger capturing every delivered line.
--- @param level number Logger minimum level.
--- @return table stats, table lines
local function fixture(level)
	package.loaded["core.logger.engine"] = nil
	package.loaded["core.logger.engine.shim"] = nil
	local logger = require("core.logger.engine")
	local lines = {}
	logger.set_sink(function(line) lines[#lines + 1] = line end)
	logger.set_level(level)
	local stats = helpers.load_module("metrics.engine.perf.phase_stats")
	stats._reset_for_test()
	return stats, lines
end

helpers.describe("phase stats: recording", function()
	helpers.it("keeps count, total and maximum per phase", function()
		local stats = fixture(20)
		stats.add("process.curl", 1 * MS)
		stats.add("process.curl", 3 * MS)
		local figures = stats.figures("process.curl")
		helpers.assert_eq(figures.n, 2)
		helpers.assert_true(math.abs(figures.total_ms - 4) < 1e-9)
		helpers.assert_true(math.abs(figures.max_ms - 3) < 1e-9)
	end)

	helpers.it("reports a long phase to the millisecond", function()
		local stats = fixture(20)
		-- A thousand seconds: an inexact nanosecond ratio would be a second out.
		stats.add("boot.stage", 1e12)
		helpers.assert_eq(stats.figures("boot.stage").total_ms, 1000000)
	end)

	helpers.it("closes a phase opened with now() on the monotonic clock", function()
		local stats = fixture(20)
		local ns = 100 * MS
		stats.use_clock(function() return ns end)
		local started = stats.now()
		ns = 107 * MS
		helpers.assert_true(math.abs(stats.stop("boot.stage", started) - 7) < 1e-9)
	end)
end)

helpers.describe("phase stats: interval summary", function()
	helpers.it("emits one evidence line per family plus the memory line", function()
		local stats, lines = fixture(20)
		stats.add("process.xdotool", 2 * MS)
		stats.add("boot.stage", 40 * MS)
		stats.count("process.timeouts")
		helpers.assert_eq(stats.flush(300), 3, "boot, process and memory")
		helpers.assert_contains(lines[1], "Phase summary [boot] over 300 s")
		helpers.assert_contains(lines[2], "[process]")
		helpers.assert_contains(lines[2], "xdotool n=1")
		helpers.assert_contains(lines[2], "#timeouts=1")
		helpers.assert_contains(lines[3], "Memory snapshot")
	end)

	helpers.it("formats nothing below INFO but still clears the figures", function()
		local stats, lines = fixture(30)
		stats.add("process.curl", 1 * MS)
		helpers.assert_eq(stats.flush(300), 0)
		helpers.assert_eq(#lines, 0)
		helpers.assert_nil(stats.figures("process.curl"))
	end)

	helpers.it("flushes on the event loop tick once an interval has elapsed", function()
		local stats, lines = fixture(20)
		helpers.assert_eq(stats.maybe_flush(0), false, "the first tick only opens the interval")
		stats.add("process.curl", 1 * MS)
		helpers.assert_eq(stats.maybe_flush(stats.DEFAULT_INTERVAL_SEC * 1000 - 1), false)
		helpers.assert_eq(#lines, 0)
		helpers.assert_eq(stats.maybe_flush(stats.DEFAULT_INTERVAL_SEC * 1000), true)
		helpers.assert_contains(lines[1], "Phase summary [process]")
		helpers.assert_nil(stats.figures("process.curl"), "the interval starts empty")
	end)
end)

helpers.describe("phase stats: child processes", function()
	helpers.it("times a synchronous child as process.<program> through the shell runner", function()
		local stats = fixture(20)
		local runner = helpers.load_module("core.process.adapters.shell_runner")
		helpers.assert_true(runner.run("true"))
		local figures = stats.figures("process.true")
		helpers.assert_not_nil(figures, "the runner must record the child's duration")
		helpers.assert_eq(figures.n, 1)
	end)

	helpers.it("names the program, never the command line", function()
		local stats, lines = fixture(20)
		local runner = helpers.load_module("core.process.adapters.shell_runner")
		-- A marker without digits: the flushed lines carry durations and
		-- timestamps, and "4711" once matched one of them on a CI runner.
		runner.run("true --secret-argument-qzxwv")
		stats.flush(300)
		helpers.assert_true(not table.concat(lines, "\n"):find("qzxwv", 1, true),
			"an argument must not reach a phase name")
	end)
end)

helpers.describe("phase stats: the phases the macOS driver records (PAR-54)", function()
	helpers.it("times a tray menu rebuild as menu.rebuild, and the daemon's rebuild owner uses it", function()
		local stats = fixture(20)
		package.loaded["metrics.engine.perf.phase_stats"] = stats
		package.loaded["menu.ui.builder.timed_build"] = nil
		local items = require("menu.ui.builder.timed_build").run(function(ctx) return { ctx.title } end, { title = "Ergopti" })
		helpers.assert_eq(items, { "Ergopti" })
		helpers.assert_eq(stats.figures("menu.rebuild").n, 1)
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
		local source = file:read("*a")
		file:close()
		helpers.assert_not_nil(source:find('require("menu.ui.builder.timed_build").run(build, ctx)', 1, true),
			"the daemon's tray rebuild goes through the timed build")
	end)

	helpers.it("(linux-menu-rebuild-budget) writes the macOS rebuild line and judges menu_rebuild_ms", function()
		local stats, lines = fixture(20)
		local clock = 0
		stats.use_clock(function() return clock end)
		package.loaded["metrics.engine.perf.phase_stats"] = stats
		package.loaded["menu.ui.builder.timed_build"] = nil
		local Timings = require("core.timing.engine.timings")
		local held_ms = Timings.ms
		Timings.ms = function(section, key)
			if section == "budgets" and key == "menu_rebuild_ms" then return 250 end
			return held_ms(section, key)
		end
		local ok, failure = pcall(function()
			local TimedBuild = require("menu.ui.builder.timed_build")
			TimedBuild.run(function() clock = clock + 120 * MS; return { 1, 2, 3 } end, {})
			TimedBuild.run(function() clock = clock + 300 * MS; return { 1 } end, {})
		end)
		Timings.ms = held_ms
		if not ok then error(failure, 0) end
		local rebuilt, over = {}, {}
		for _, line in ipairs(lines) do
			if line:find("Menu tree rebuilt in ", 1, true) then rebuilt[#rebuilt + 1] = line end
			if line:find("Over budget: ", 1, true) then over[#over + 1] = line end
		end
		helpers.assert_eq(#rebuilt, 2, "every rebuild writes the line the field log analyser reads")
		helpers.assert_contains(rebuilt[1], "Menu tree rebuilt in 120.0 ms (3 top-level item(s)).")
		helpers.assert_eq(#over, 1, "only the rebuild past its budget is reported")
		helpers.assert_contains(over[1], "Over budget: menu.rebuild took 300 ms (budget 250 ms).")
	end)

	helpers.it("(linux-reload-budget) the successor reports the reload at its boot completion", function()
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
		local source = file:read("*a")
		file:close()
		local completed = source:find("local boot_ms = BootProfiler.complete()", 1, true)
		local reported = source:find('require("core.timing.engine.reload_timing").complete()', 1, true)
		helpers.assert_true(completed ~= nil and reported ~= nil and reported > completed,
			"the reload is reported once the boot it ends is complete")
	end)

	helpers.it("times each TOML parse as toml.parse and leaves the shared reader's other functions alone", function()
		local stats = fixture(20)
		package.loaded["core.text.engine.toml.reader"] = nil
		local Reader = require("core.text.engine.toml.reader")
		local shared = require("core.text.engine.toml_codec.reader")
		helpers.assert_eq(Reader.parse_text, shared.parse_text)
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		file:write("[llm]\nenabled = true\n")
		file:close()
		local document, committed = Reader.parse(path)
		local expected_document, expected_committed = shared.parse(path)
		os.remove(path)
		helpers.assert_eq(document, expected_document, "the same document as the shared reader")
		helpers.assert_eq(committed, expected_committed)
		helpers.assert_eq(stats.figures("toml.parse").n, 1)
	end)

	-- The tooltip constants, the timing registry and the two hotstring windows
	-- parsed through the shared reader itself, so the phase summary missed
	-- them; macOS reads each through its timed reader (parity TXT-01).
	helpers.it("every production module parses TOML through the timed reader (txt-01)", function()
		local root = (helpers.driver_root():gsub("[/\\]$", ""))
		local paths = assert(require("tests.lua.core.runner_discovery").files(root, function(file)
			return file:match("%.lua$") ~= nil
		end, { tests = true }))
		local shim, bypassing = 0, {}
		for _, path in ipairs(paths) do
			local handle = assert(io.open(path, "rb"))
			local body = assert(handle:read("*a"))
			handle:close()
			if body:find("MODULE: Timed TOML Reader (Linux)", 1, true) then
				shim = shim + 1
			elseif body:find("core.text.engine.toml_codec.reader", 1, true) then
				bypassing[#bypassing + 1] = path:sub(#root + 2)
			end
		end
		helpers.assert_eq(shim, 1, "the timed reader is found by its banner")
		helpers.assert_eq(table.concat(bypassing, ", "), "", "modules reading the shared reader untimed")
	end)

	helpers.it("records every closed boot stage as boot.stage with its CPU time as boot.stage_cpu", function()
		local stats = fixture(20)
		package.loaded["core.logger.engine.boot_profiler"] = nil
		local Boot = require("core.logger.engine.boot_profiler")
		Boot.begin()
		Boot.stage("config")
		Boot.stage_done("config")
		Boot.stage("hook")
		Boot.stage_done("hook")
		helpers.assert_eq(stats.figures("boot.stage").n, 2)
		helpers.assert_eq(stats.figures("boot.stage_cpu").n, 2)
	end)
end)
