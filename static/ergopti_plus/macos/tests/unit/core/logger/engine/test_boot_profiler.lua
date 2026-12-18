--- tests/unit/core/logger/engine/test_boot_profiler.lua

--- ==============================================================================
--- MODULE: boot_profiler Unit Tests
--- DESCRIPTION:
--- Validates the boot-phase profiler: begin() sets the origin once, stage() opens
--- a named stage with a START line, mark() closes it with a SUCCESS line that
--- carries the stage duration, the delta since the previous mark and the
--- running total, and every one of those lines also reaches the synchronous
--- boot journal. current_stage() names the stage a fatal abort interrupted
--- (boot-stage-trail).
---
--- These encode the contract that lets the boot log alone reveal which startup
--- phase dominates, and where a boot died.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Capture every Logger call the profiler makes so we can assert on level + args.
-- The fake is COMPLETE (all 8 variants + helpers) so any other module that loads
-- through it during this test never crashes on a missing method.
local captured = {}
local function reset_capture() captured = {} end
local _real_logger = package.loaded["core.logger.engine.logger"]
local function capture(lvl)
	return function(tag, fmt, ...)
		captured[#captured + 1] = { lvl = lvl, tag = tag, fmt = fmt, args = { ... } }
	end
end
local function noop() end
package.loaded["core.logger.engine.logger"] = {
	info    = capture("info"),
	warn    = capture("warn"),
	start   = capture("start"),
	success = capture("success"),
	debug   = noop, trace = noop, done = noop, error = noop,
	is_enabled = function() return true end,
	LEVELS  = { DEBUG = 1, INFO = 2, WARNING = 3, ERROR = 4 },
	redact_message = function(text) return text end,
	FALLBACK_BOOT_LOG_FILE = "/journal/fallback.log",
}

-- Journal writes are captured by path instead of touching real files.
local journal = {}
local function fake_open(path)
	return {
		write = function(_, text)
			journal[#journal + 1] = { path = path, text = text }
			return true
		end,
		flush = function() return true end,
		close = function() return true end,
	}
end

-- Drive independent wall and monotonic clocks. The wall clock deliberately
-- jumps during the first scenario so a duration consumer wired to
-- secondsSinceEpoch() fails while absoluteTime() remains deterministic.
local WALL_SEC = 0
local CLOCK_NS = 0
local orig_sse = hs.timer.secondsSinceEpoch
local orig_abs = hs.timer.absoluteTime
hs.timer.secondsSinceEpoch = function() return WALL_SEC end
hs.timer.absoluteTime = function() return CLOCK_NS end

-- Force fresh modules so the profiler state, the journal and TimerScheduler's
-- monotonic source mapper all start from these controlled clocks.
package.loaded["core.events.timer_scheduler"] = nil
package.loaded["core.logger.adapters.boot_journal"] = nil
package.loaded["core.logger.engine.boot_profiler"] = nil
local BootJournal = require("core.logger.adapters.boot_journal")
local boot = require("core.logger.engine.boot_profiler")

local LAUNCHER_LOG = "/journal/launcher.log"
local function configure_journal()
	journal = {}
	BootJournal.configure_for_tests({
		open = fake_open,
		clock = function() return "T" end,
		getenv = function(name)
			if name == BootJournal.LAUNCHER_LOG_ENV then return LAUNCHER_LOG end
			return nil
		end,
	})
end

--- Journal lines written to one path.
local function journal_lines(path)
	local lines = {}
	for _, entry in ipairs(journal) do
		if entry.path == path then lines[#lines + 1] = entry.text end
	end
	return lines
end

--- First captured record of one level.
local function first(lvl)
	for _, record in ipairs(captured) do
		if record.lvl == lvl then return record end
	end
	return nil
end

helpers.describe("core.logger.engine.boot_profiler stages (boot-stage-trail)", function()
	helpers.it("closes each stage with its duration, delta and total in ms", function()
		configure_journal()
		reset_capture()
		WALL_SEC = 100.0
		CLOCK_NS = 1e12
		boot._reset_for_test()
		boot.begin()
		boot.stage("Phase A")
		WALL_SEC = 50.0              -- NTP correction must not affect duration.
		CLOCK_NS = CLOCK_NS + 20e6   -- +20 ms monotonic.
		boot.mark("Phase A")
		boot.stage("Phase B")
		WALL_SEC = 1000.0            -- A later wall-clock jump is also irrelevant.
		CLOCK_NS = CLOCK_NS + 50e6   -- +50 ms (total 70 ms).
		boot.mark("Phase B")

		local successes = {}
		for _, record in ipairs(captured) do
			if record.lvl == "success" then successes[#successes + 1] = record end
		end
		local a, b = successes[1], successes[2]
		helpers.assert_eq(a.args[1], "Phase A")
		helpers.assert_true(math.abs(a.args[2] - 20) < 0.5, "Phase A duration ≈ 20 ms")
		helpers.assert_true(math.abs(a.args[3] - 20) < 0.5, "Phase A delta ≈ 20 ms")
		helpers.assert_true(math.abs(a.args[4] - 20) < 0.5, "Phase A total ≈ 20 ms")
		helpers.assert_eq(b.args[1], "Phase B")
		helpers.assert_true(math.abs(b.args[3] - 50) < 0.5, "Phase B delta ≈ 50 ms")
		helpers.assert_true(math.abs(b.args[4] - 70) < 0.5, "Phase B total ≈ 70 ms")
	end)

	helpers.it("every stage produces a START and a SUCCESS line in the log and the journal", function()
		configure_journal()
		reset_capture()
		CLOCK_NS = 3e9
		boot._reset_for_test()
		boot.begin()
		boot.stage("Path: log file open")
		CLOCK_NS = CLOCK_NS + 4e6
		boot.mark("Path: log file open")

		local start = first("start")
		helpers.assert_true(start ~= nil and start.args[1] == "Path: log file open",
			"stage() must emit a START line naming the stage")
		helpers.assert_eq(first("success").args[1], "Path: log file open")
		local fallback = table.concat(journal_lines("/journal/fallback.log"))
		helpers.assert_contains(fallback, "T [START] [init] Boot stage started: Path: log file open.\n")
		helpers.assert_contains(fallback, "T [SUCCESS] [init] Boot stage completed: Path: log file open in 4.0 ms")
		helpers.assert_contains(table.concat(journal_lines(LAUNCHER_LOG)),
			"[T] embedded Hammerspoon boot START: Boot stage started: Path: log file open.\n")
	end)

	helpers.it("stops copying stages to launcher.log once the user log folder is ready", function()
		configure_journal()
		boot._reset_for_test()
		boot.begin()
		BootJournal.set_user_log_ready(true)
		boot.stage("Keymap engine started")
		boot.mark("Keymap engine started")
		helpers.assert_eq(#journal_lines(LAUNCHER_LOG), 1, "only begin() preceded readiness")
		helpers.assert_contains(table.concat(journal_lines("/journal/fallback.log")),
			"Boot stage completed: Keymap engine started")
	end)

	helpers.it("names the interrupted stage for a fatal report", function()
		configure_journal()
		package.loaded["core.logger.engine.boot_profiler"] = nil
		local fresh = require("core.logger.engine.boot_profiler")
		helpers.assert_eq(fresh.current_stage(), "before boot timing")
		fresh.begin()
		fresh.stage("UI: karabiner.init")
		helpers.assert_eq(fresh.current_stage(), "UI: karabiner.init")
		fresh.mark("UI: karabiner.init")
		helpers.assert_eq(fresh.current_stage(), "after UI: karabiner.init")
		helpers.assert_eq(fresh.is_complete(), false)
		fresh.complete()
		helpers.assert_eq(fresh.is_complete(), true)
	end)

	helpers.it("records the whole boot duration once", function()
		configure_journal()
		reset_capture()
		CLOCK_NS = 7e9
		boot._reset_for_test()
		boot.begin()
		CLOCK_NS = CLOCK_NS + 1234e6
		boot.complete()
		local done = first("success")
		helpers.assert_eq(done.fmt, "Boot complete in %.0f ms.")
		helpers.assert_true(math.abs(done.args[1] - 1234) < 0.5, "boot complete ≈ 1234 ms")
		helpers.assert_contains(table.concat(journal_lines("/journal/fallback.log")), "Boot complete in 1234 ms.")
	end)

	-- issue #104: the Accessibility wait runs the boot again inside its own
	-- stage once the grant arrives; reopening it warned and lost the wait time.
	helpers.it("resumes a stage the boot is already inside (boot-stage-resume)", function()
		reset_capture()
		configure_journal()
		boot._reset_for_test()
		boot.begin()
		boot.stage_once("Waited stage")
		CLOCK_NS = CLOCK_NS + 24000e6
		boot.stage_once("Waited stage")
		CLOCK_NS = CLOCK_NS + 9e6
		boot.mark("Waited stage")
		for _, call in ipairs(captured) do
			helpers.assert_true(call.lvl ~= "warn", "a resumed stage is not a double open: " .. tostring(call.fmt))
		end
		local starts, completed = 0, nil
		for _, call in ipairs(captured) do
			if call.lvl == "start" then starts = starts + 1 end
			if call.lvl == "success" and call.args[1] == "Waited stage" then completed = call.args[2] end
		end
		helpers.assert_eq(starts, 1, "one START line for one stage")
		helpers.assert_true(completed ~= nil and math.abs(completed - 24009) < 0.01,
			"the stage keeps the wait it was resumed after")
		boot.stage_once("Other stage")
		boot.stage_once("Third stage")
		local warned = false
		for _, call in ipairs(captured) do if call.lvl == "warn" then warned = true end end
		helpers.assert_true(warned, "opening a different stage over an open one still warns")
		boot.mark("Third stage")
	end)

	helpers.it("warns when a mark closes no matching open stage", function()
		configure_journal()
		reset_capture()
		boot._reset_for_test()
		boot.begin()
		boot.mark("Never opened")
		local warning = first("warn")
		helpers.assert_true(warning ~= nil and warning.args[1] == "Never opened",
			"an unpaired mark must be visible in the log")
	end)

	helpers.it("elapsed_ms reports the running total without logging", function()
		CLOCK_NS = 200e9
		boot._reset_for_test()
		boot.begin()
		reset_capture()
		CLOCK_NS = CLOCK_NS + 250e6
		local e = boot.elapsed_ms()
		helpers.assert_true(math.abs(e - 250) < 0.5, "elapsed ≈ 250 ms")
		helpers.assert_eq(#captured, 0, "elapsed_ms must not emit a log line")
	end)

	helpers.it("a mark before begin() anchors the origin (no huge/negative total)", function()
		-- Fresh module instance to guarantee _start == 0 (never began).
		package.loaded["core.logger.engine.boot_profiler"] = nil
		local fresh = require("core.logger.engine.boot_profiler")
		reset_capture()
		CLOCK_NS = 999e9
		fresh.mark("Orphan mark")
		local m = first("success")
		helpers.assert_true(m.args[3] >= 0 and m.args[3] < 0.5, "delta anchored to ~0")
		helpers.assert_true(m.args[4] >= 0 and m.args[4] < 0.5, "total anchored to ~0")
	end)
end)

helpers.describe("core.logger.engine.boot_profiler ownership (bpf-04)", function()
	helpers.it("refuses a second begin() instead of restarting the boot", function()
		configure_journal()
		boot._reset_for_test()
		boot.begin()
		boot.stage("Core module requires")
		boot.mark("Core module requires")
		local ok, err = pcall(boot.begin)
		helpers.assert_true(not ok, "a second begin() must raise, as on Linux")
		helpers.assert_true(tostring(err):find("single owner", 1, true) ~= nil, tostring(err))
		helpers.assert_eq(#boot.slowest_stages(5), 1, "the closed stage survives the refused restart")
	end)

	helpers.it("refuses a second complete() instead of judging the boot again", function()
		configure_journal()
		boot._reset_for_test()
		boot.begin()
		boot.complete()
		local ok, err = pcall(boot.complete)
		helpers.assert_true(not ok, "a second complete() must raise")
		helpers.assert_true(tostring(err):find("completes once", 1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("core.logger.engine.boot_profiler CPU time beside wall time", function()
	helpers.it("reports each stage's CPU milliseconds after its wall time", function()
		configure_journal()
		reset_capture()
		local cpu = 500
		boot.use_cpu_clock(function() return cpu end)
		CLOCK_NS = 40e9
		boot._reset_for_test()
		boot.begin()
		boot.stage("Compute")
		CLOCK_NS = CLOCK_NS + 100e6   -- 100 ms of wall time ...
		cpu = cpu + 90                -- ... of which 90 ms were CPU: the stage computes.
		boot.mark("Compute")
		boot.stage("Wait")
		CLOCK_NS = CLOCK_NS + 200e6   -- 200 ms of wall time ...
		cpu = cpu + 5                 -- ... with 5 ms of CPU: the stage waits.
		boot.mark("Wait")
		local compute, wait
		for _, record in ipairs(captured) do
			if record.lvl == "success" and record.args[1] == "Compute" then compute = record end
			if record.lvl == "success" and record.args[1] == "Wait" then wait = record end
		end
		helpers.assert_true(math.abs(compute.args[5] - 90) < 1e-6, "Compute CPU is 90 ms")
		helpers.assert_true(math.abs(wait.args[5] - 5) < 1e-6, "Wait CPU is 5 ms")
		helpers.assert_contains(table.concat(journal_lines("/journal/fallback.log")), "cpu 90.0 ms)")
		helpers.assert_true(math.abs(boot.cpu_ms() - 95) < 1e-6, "boot CPU total spans begin() to now")
		boot.use_cpu_clock(nil)
	end)

	helpers.it("writes the boot CPU total as one never-collapsed evidence line", function()
		configure_journal()
		local lines = {}
		package.loaded["core.logger.engine.logger"].evidence = function(_, fmt, ...)
			lines[#lines + 1] = string.format(fmt, ...)
			return true
		end
		local cpu = 10
		boot.use_cpu_clock(function() return cpu end)
		CLOCK_NS = 60e9
		boot._reset_for_test()
		boot.begin()
		CLOCK_NS = CLOCK_NS + 300e6
		cpu = cpu + 120
		boot.complete()
		helpers.assert_eq(lines[1], "Boot CPU: 120 ms of process CPU over 300 ms of boot.")
		boot.use_cpu_clock(nil)
		package.loaded["core.logger.engine.logger"].evidence = nil
	end)

	helpers.it("names a stage still open when the boot completes (bpf-02)", function()
		configure_journal()
		reset_capture()
		CLOCK_NS = 70e9
		boot._reset_for_test()
		boot.begin()
		boot.stage("Hotstring groups registered")
		boot.complete()
		local warned
		for _, record in ipairs(captured) do
			if record.lvl == "warn" and record.fmt:find("unclosed stage", 1, true) then warned = record end
		end
		helpers.assert_not_nil(warned, "a boot that leaves a stage open says which, as Windows and Linux do")
		helpers.assert_eq(warned.args[1], "Hotstring groups registered")
		local journaled = table.concat(journal_lines("/journal/fallback.log"), "")
		helpers.assert_true(journaled:find("unclosed stage(s): Hotstring groups registered", 1, true) ~= nil,
			"the warning survives an os.exit() in the boot journal")
	end)

	helpers.it("writes one boot summary with every closed stage (bpf-03)", function()
		configure_journal()
		local lines = {}
		package.loaded["core.logger.engine.logger"].evidence = function(_, fmt, ...)
			lines[#lines + 1] = string.format(fmt, ...)
			return true
		end
		local cpu = 5
		boot.use_cpu_clock(function() return cpu end)
		CLOCK_NS = 80e9
		boot._reset_for_test()
		boot.begin()
		boot.stage("Core module requires")
		CLOCK_NS = CLOCK_NS + 40e6; cpu = cpu + 30
		boot.mark("Core module requires")
		boot.stage("TOML discovery")
		CLOCK_NS = CLOCK_NS + 10e6; cpu = cpu + 4
		boot.mark("TOML discovery")
		boot.complete()
		local summary
		for _, line in ipairs(lines) do
			if line:find("Boot summary: ", 1, true) == 1 then summary = line end
		end
		helpers.assert_not_nil(summary, "no boot summary line")
		helpers.assert_true(summary:match("^Boot summary: total=50ms %(cpu 34ms%) heap=%d+KB stages: "
			.. "Core module requires=40ms%(cpu 30ms%) TOML discovery=10ms%(cpu 4ms%)%.$") ~= nil, summary)
		boot.use_cpu_clock(nil)
		package.loaded["core.logger.engine.logger"].evidence = nil
	end)

	helpers.it("keeps the boot CPU and the slowest stages for the field run (field-session-checks)", function()
		configure_journal()
		package.loaded["core.logger.engine.logger"].evidence = function() return true end
		local cpu = 0
		boot.use_cpu_clock(function() return cpu end)
		CLOCK_NS = 90e9
		boot._reset_for_test()
		boot.begin()
		for _, stage in ipairs({ { "short", 5e6 }, { "long", 40e6 }, { "middle", 20e6 } }) do
			boot.stage(stage[1])
			CLOCK_NS = CLOCK_NS + stage[2]
			boot.mark(stage[1])
		end
		cpu = 70
		boot.complete()
		cpu = 500
		helpers.assert_eq(boot.boot_cpu_ms(), 70, "the boot CPU must not grow after the boot")
		local slowest = boot.slowest_stages(2)
		helpers.assert_eq(#slowest, 2)
		helpers.assert_eq(slowest[1].name, "long")
		helpers.assert_eq(slowest[2].name, "middle")
		boot._reset_for_test()
		boot.begin()
		helpers.assert_nil(boot.boot_cpu_ms(), "a new boot starts without the previous figures")
		helpers.assert_eq(#boot.slowest_stages(3), 0)
		boot.use_cpu_clock(nil)
		package.loaded["core.logger.engine.logger"].evidence = nil
	end)
end)

helpers.describe("core.logger.engine.boot_profiler sub-stages and require trace", function()
	helpers.it("names the slowest first-time requires of a stage with their own time", function()
		configure_journal()
		local lines = {}
		package.loaded["core.logger.engine.logger"].evidence = function(_, fmt, ...)
			lines[#lines + 1] = string.format(fmt, ...)
			return true
		end
		package.preload["boot_trace_parent"] = function()
			CLOCK_NS = CLOCK_NS + 10e6
			require("boot_trace_child")
			CLOCK_NS = CLOCK_NS + 5e6
			return {}
		end
		package.preload["boot_trace_child"] = function()
			CLOCK_NS = CLOCK_NS + 30e6
			return {}
		end
		local native_require = require
		boot._reset_for_test()
		boot.begin()
		boot.trace_requires()
		boot.stage("Traced stage")
		require("boot_trace_parent")
		boot.mark("Traced stage")
		boot.complete()
		helpers.assert_true(require == native_require, "complete() restores the native require")
		local text = table.concat(lines, " | ")
		helpers.assert_true(text:find("boot_trace_child=30.0 ms", 1, true) ~= nil, "child own time")
		helpers.assert_true(text:find("boot_trace_parent=15.0 ms", 1, true) ~= nil,
			"parent time excludes the nested load")
		helpers.assert_true(text:find("loaded 2 module(s)", 1, true) ~= nil)
		package.loaded["boot_trace_parent"], package.loaded["boot_trace_child"] = nil, nil
		package.loaded["core.logger.engine.logger"].evidence = nil
	end)

	helpers.it("sub() reports the time since the stage opened or the previous sub-stage", function()
		configure_journal()
		local lines = {}
		package.loaded["core.logger.engine.logger"].evidence = function(_, fmt, ...)
			lines[#lines + 1] = string.format(fmt, ...)
			return true
		end
		boot._reset_for_test()
		boot.begin()
		helpers.assert_eq(boot.sub("orphan"), nil, "no open stage, no sub-stage")
		boot.stage("Long stage")
		CLOCK_NS = CLOCK_NS + 40e6
		local first_ms = boot.sub("first part")
		CLOCK_NS = CLOCK_NS + 5e6
		local second_ms = boot.sub("second part")
		helpers.assert_true(math.abs(first_ms - 40) < 0.01 and math.abs(second_ms - 5) < 0.01)
		helpers.assert_eq(#lines, 1, "only the sub-stage over the INFO floor is evidence")
		helpers.assert_true(lines[1]:find("Long stage / first part took 40.0 ms", 1, true) ~= nil)
		boot.mark("Long stage")
		package.loaded["core.logger.engine.logger"].evidence = nil
	end)
end)

helpers.describe("core.logger.engine.boot_profiler leaves the user's wait out", function()
	-- Field report 2026-12-18: a boot that waited 220 s for the Accessibility
	-- grant was judged « Over budget: boot took 221745 ms (budget 2500 ms) ».
	helpers.it("counts no stage, total or budget time while the boot waits for the user", function()
		configure_journal()
		local lines = {}
		package.loaded["core.logger.engine.logger"].evidence = function(_, fmt, ...)
			lines[#lines + 1] = string.format(fmt, ...)
			return true
		end
		boot.use_cpu_clock(function() return 0 end)
		CLOCK_NS = 120e9
		boot._reset_for_test()
		boot.begin()
		boot.stage("Accessibility permission")
		CLOCK_NS = CLOCK_NS + 10e6
		boot.pause_for_user("Accessibility permission")
		CLOCK_NS = CLOCK_NS + 220e9
		local waited = boot.resume_after_user()
		helpers.assert_true(math.abs(waited - 220000) < 0.01, tostring(waited))
		CLOCK_NS = CLOCK_NS + 5e6
		boot.mark("Accessibility permission")
		CLOCK_NS = CLOCK_NS + 5e6
		helpers.assert_true(math.abs(boot.elapsed_ms() - 20) < 0.01, tostring(boot.elapsed_ms()))
		boot.complete()
		local summary
		for _, line in ipairs(lines) do
			if line:find("Boot summary: ", 1, true) == 1 then summary = line end
		end
		helpers.assert_true(summary ~= nil and summary:find("total=20ms", 1, true) ~= nil
			and summary:find("Accessibility permission=15ms", 1, true) ~= nil, tostring(summary))
		helpers.assert_true(math.abs(boot.user_wait_ms() - 220000) < 0.01)
		boot.use_cpu_clock(nil)
		package.loaded["core.logger.engine.logger"].evidence = nil
	end)

	helpers.it("refuses a second pause and a resume with no pause", function()
		boot._reset_for_test()
		boot.begin()
		boot.pause_for_user("first")
		helpers.assert_eq((pcall(boot.pause_for_user, "second")), false)
		boot.resume_after_user()
		helpers.assert_eq((pcall(boot.resume_after_user)), false)
	end)
end)

-- Restore the real stub clocks, journal and logger so later test files are
-- unaffected; drop the adapters so they re-capture the real logger on next load.
BootJournal.configure_for_tests(nil)
hs.timer.secondsSinceEpoch = orig_sse
hs.timer.absoluteTime = orig_abs
package.loaded["core.logger.engine.logger"] = _real_logger
package.loaded["core.events.timer_scheduler"] = nil
package.loaded["core.logger.adapters.boot_journal"] = nil
package.loaded["core.logger.engine.boot_profiler"] = nil
