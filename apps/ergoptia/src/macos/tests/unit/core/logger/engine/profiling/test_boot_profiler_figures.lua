--- tests/unit/core/logger/engine/profiling/test_boot_profiler_figures.lua

--- ==============================================================================
--- MODULE: Boot Profiler Figures and Ownership Tests
--- DESCRIPTION:
--- test_boot_profiler.lua replays the boot. This file pins the figures a slow
--- boot is diagnosed from when the sequence is irregular: a mark that closes
--- another stage, a wait in the middle of one, a module load that fails, a
--- budget overrun, and the state a second boot must not inherit.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = {
	"core.logger.engine.boot_profiler", "core.logger.engine.logger", "core.events.timer_scheduler",
	"core.logger.adapters.boot_journal", "metrics.engine.perf.phase_stats", "core.timing.engine.timings",
}
local MS = 1000000

--- Loads the real profiler over injected clocks, logger, journal and phase stats.
--- @param callback function Receives the profiler and the fixture.
local function with_profiler(callback)
	helpers.with_fresh_modules(OWNERS, function()
		local native_require = _G.require
		local f = { now_ms = 1000, cpu_ms = 50, budget_ms = 9000, log = {}, journal = {}, phases = {}, modules = {} }
		local function level(name)
			return function(tag, fmt, ...)
				f.log[#f.log + 1] = name .. " " .. tag .. ": " .. string.format(fmt, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = {
			debug = level("debug"), info = level("info"), start = level("start"), success = level("success"),
			warn = level("warn"), error = level("error"), evidence = level("evidence"),
		}
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return f.now_ms * MS end }
		package.loaded["core.logger.adapters.boot_journal"] = {
			append = function(variant, message) f.journal[#f.journal + 1] = variant .. " " .. message return true end,
		}
		package.loaded["metrics.engine.perf.phase_stats"] = {
			add = function(name, ns) f.phases[#f.phases + 1] = { name, ns / MS } end,
		}
		package.loaded["core.timing.engine.timings"] = {
			ms = function(section, key)
				assert(section == "budgets" and key == "boot_total_ms", "unknown budget " .. section .. "." .. key)
				return f.budget_ms
			end,
		}
		local boot = require("core.logger.engine.boot_profiler")
		boot.use_cpu_clock(function() return f.cpu_ms end)
		--- Declares a module that takes own_ms to load, plus what it requires.
		function f.module(name, own_ms, body)
			f.modules[#f.modules + 1] = name
			package.preload[name] = function()
				f.now_ms = f.now_ms + own_ms
				if body then body() end
				return { name = name }
			end
		end
		function f.advance(wall_ms, cpu_ms)
			f.now_ms, f.cpu_ms = f.now_ms + wall_ms, f.cpu_ms + (cpu_ms or 0)
		end
		--- Returns and clears the log lines of one level.
		function f.lines(name)
			local out = {}
			for _, line in ipairs(f.log) do
				local rest = line:match("^" .. name .. " BootProfile: (.*)$")
				if rest then out[#out + 1] = rest end
			end
			f.log = {}
			return out
		end
		local ok, err = xpcall(callback, debug.traceback, boot, f)
		_G.require = native_require
		for _, name in ipairs(f.modules) do package.preload[name], package.loaded[name] = nil, nil end
		if not ok then error(err, 0) end
	end)
end

--- The error a caller sees must name the caller's own line.
local function assert_blames_caller(fn, text)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false)
	helpers.assert_eq(err:match("([%w_]+%.lua):%d+: "), "test_boot_profiler_figures.lua", err)
	helpers.assert_contains(err, text)
end

helpers.describe("boot_profiler before a boot", function()
	helpers.it("reports nothing measured", function()
		with_profiler(function(boot)
			helpers.assert_eq(boot.is_complete(), false)
			helpers.assert_eq(boot.elapsed_ms(), 0)
			helpers.assert_eq(boot.cpu_ms(), 0)
			helpers.assert_eq(boot.user_wait_ms(), 0)
			helpers.assert_nil(boot.boot_complete_ms())
			helpers.assert_nil(boot.boot_cpu_ms())
			helpers.assert_eq(boot.slowest_stages(3), {})
			helpers.assert_eq(boot.current_stage(), "before boot timing")
			helpers.assert_nil(boot.sub("orphan"))
		end)
	end)

	helpers.it("waits for the user, and completes, without a started clock", function()
		with_profiler(function(boot, f)
			boot.pause_for_user("Accessibility")
			f.advance(250)
			helpers.assert_eq(boot.resume_after_user(), 250.0)
			helpers.assert_eq(boot.elapsed_ms(), 0)
			boot.complete()
			helpers.assert_eq(f.lines("success"), { "Boot complete in 0 ms." })
		end)
	end)

	helpers.it("begins a clean boot after stages opened too early", function()
		with_profiler(function(boot, f)
			boot.mark("Boot complete early")
			boot.stage("early")
			boot.complete()
			f.advance(100)
			boot.begin()
			helpers.assert_eq(boot.is_complete(), false)
			helpers.assert_eq(boot.current_stage(), "before boot timing")
			helpers.assert_nil(boot.boot_complete_ms())
			helpers.assert_nil(boot.boot_cpu_ms())
			helpers.assert_eq(boot.slowest_stages(3), {})
			f.advance(20, 5)
			helpers.assert_eq(boot.elapsed_ms(), 20.0)
			helpers.assert_eq(boot.cpu_ms(), 5)
		end)
	end)

	helpers.it("measures from the first mark when begin() never ran", function()
		with_profiler(function(boot, f)
			boot.mark("first")
			f.advance(40, 7)
			boot.mark("second")
			helpers.assert_eq(boot.elapsed_ms(), 40.0)
			helpers.assert_eq(boot.cpu_ms(), 7)
			helpers.assert_eq(f.lines("success"), {
				"Boot stage completed: first in 0.0 ms (+0.0 ms, total 0.0 ms, cpu 0.0 ms).",
				"Boot stage completed: second in 40.0 ms (+40.0 ms, total 40.0 ms, cpu 7.0 ms).",
			})
		end)
	end)

	helpers.it("reads the process CPU clock in milliseconds by default", function()
		with_profiler(function(boot)
			local original, seconds = os.clock, 1.5
			os.clock = function() return seconds end
			local ok, err = pcall(function()
				boot.use_cpu_clock(nil)
				boot.begin()
				seconds = 2.75
				helpers.assert_eq(boot.cpu_ms(), 1250.0)
			end)
			os.clock = original
			if not ok then error(err, 0) end
		end)
	end)
end)

helpers.describe("boot_profiler stages", function()
	helpers.it("logs and journals the start of the boot", function()
		with_profiler(function(boot, f)
			boot.begin()
			helpers.assert_eq(f.lines("info"), { "Boot timing started." })
			helpers.assert_eq(f.journal, { "INFO Boot timing started." })
			assert_blames_caller(function() boot.begin() end, "called twice")
		end)
	end)

	helpers.it("times a stage from its opening, and a foreign mark from the previous mark", function()
		with_profiler(function(boot, f)
			boot.begin()
			f.advance(10, 3)
			boot.stage("Core")
			f.advance(20, 4)
			boot.mark("Core")
			f.advance(5, 1)
			boot.stage("Menu")
			f.advance(30, 6)
			boot.mark("Other")
			helpers.assert_eq(f.lines("success"), {
				"Boot stage completed: Core in 20.0 ms (+30.0 ms, total 30.0 ms, cpu 4.0 ms).",
				"Boot stage completed: Other in 35.0 ms (+35.0 ms, total 65.0 ms, cpu 7.0 ms).",
			})
			helpers.assert_eq(f.phases, {
				{ "boot.stage", 20.0 }, { "boot.stage_cpu", 4.0 }, { "boot.stage", 35.0 }, { "boot.stage_cpu", 7.0 },
			})
			helpers.assert_eq(boot.slowest_stages(1), { { name = "Other", ms = 35.0 } })
			helpers.assert_eq(boot.slowest_stages(5), { { name = "Other", ms = 35.0 }, { name = "Core", ms = 20.0 } })
			helpers.assert_eq(boot.current_stage(), "after Other")
		end)
	end)

	helpers.it("lists every stage when many took the same time", function()
		with_profiler(function(boot, f)
			for index = 1, 12 do
				f.advance(5)
				boot.mark("Stage " .. index)
			end
			helpers.assert_eq(#boot.slowest_stages(12), 12)
		end)
	end)

	helpers.it("names a resumed stage once and starts no second one", function()
		with_profiler(function(boot, f)
			boot.stage_once("Core")
			boot.stage_once("Core")
			helpers.assert_eq(f.journal, { "START Boot stage started: Core." })
			helpers.assert_eq(f.lines("debug"), { "Boot stage 'Core' resumed." })
		end)
	end)
end)

helpers.describe("boot_profiler sub-stages and total", function()
	helpers.it("measures sub-stages from the opening of their own stage, as INFO from 25 ms", function()
		with_profiler(function(boot, f)
			boot.stage("One")
			f.advance(24)
			helpers.assert_eq(boot.sub("quick"), 24.0)
			f.advance(25)
			helpers.assert_eq(boot.sub("slow"), 25.0)
			boot.mark("One")
			f.advance(100)
			boot.stage("Two")
			f.advance(2)
			helpers.assert_eq(boot.sub("first"), 2.0, "the time between two stages belongs to neither")
			local log = f.log
			helpers.assert_eq(f.lines("debug"), {
				"Boot sub-stage: One / quick took 24.0 ms.", "Boot sub-stage: Two / first took 2.0 ms.",
			})
			f.log = log
			helpers.assert_eq(f.lines("evidence"), { "Boot sub-stage: One / slow took 25.0 ms." })
			helpers.assert_eq({ f.phases[1], f.phases[2], f.phases[5] },
				{ { "boot_sub.quick", 24.0 }, { "boot_sub.slow", 25.0 }, { "boot_sub.first", 2.0 } })
		end)
	end)

	helpers.it("freezes the boot total at the first completion label only", function()
		with_profiler(function(boot, f)
			boot.begin()
			f.advance(100)
			boot.mark("Boot completed?")
			helpers.assert_eq(boot.boot_complete_ms(), 100.0, "the label is a prefix")
			f.advance(50)
			boot.mark("Boot complete")
			helpers.assert_eq(boot.boot_complete_ms(), 100.0)
		end)
		with_profiler(function(boot, f)
			boot.begin()
			f.advance(100)
			boot.mark("Boot")
			boot.mark("After Boot complete")
			helpers.assert_nil(boot.boot_complete_ms())
		end)
	end)
end)

helpers.describe("boot_profiler wait for the user", function()
	helpers.it("leaves the wait out of the delta, the stage and the sub-stage", function()
		with_profiler(function(boot, f)
			boot.begin()
			f.advance(10)
			boot.stage("Permission")
			f.advance(5)
			boot.pause_for_user("Accessibility")
			assert_blames_caller(function() boot.pause_for_user("again") end, "called while 'Accessibility' waits")
			f.advance(60000)
			helpers.assert_eq(boot.resume_after_user(), 60000.0)
			f.advance(7)
			helpers.assert_eq(boot.sub("granted"), 12.0)
			boot.mark("Permission")
			helpers.assert_eq(boot.elapsed_ms(), 22.0)
			local log = f.log
			helpers.assert_eq(f.lines("success"),
				{ "Boot stage completed: Permission in 12.0 ms (+22.0 ms, total 22.0 ms, cpu 0.0 ms)." })
			f.log = log
			helpers.assert_eq(f.lines("info"), {
				"Boot timing started.",
				"Boot timing paused while waiting for the user: Accessibility.",
				"Boot timing resumed: the user took 60000 ms (Accessibility), left out of the boot time.",
			})
			helpers.assert_eq({ f.journal[3], f.journal[4] }, {
				"INFO Boot timing paused while waiting for the user: Accessibility.",
				"INFO Boot timing resumed after 60000 ms waiting for the user.",
			})
			boot.pause_for_user("Input Monitoring")
			f.advance(500)
			boot.resume_after_user()
			helpers.assert_eq(boot.user_wait_ms(), 60500.0, "waits add up")
		end)
	end)

	helpers.it("refuses a resume with no wait running", function()
		with_profiler(function(boot)
			assert_blames_caller(function() boot.resume_after_user() end, "called with no wait running")
		end)
	end)
end)

helpers.describe("boot_profiler completion", function()
	helpers.it("journals the total and the stage left open, and refuses a second completion", function()
		with_profiler(function(boot, f)
			boot.begin()
			boot.stage("Menu")
			f.advance(1234, 600)
			boot.complete()
			helpers.assert_eq(boot.is_complete(), true)
			helpers.assert_eq({ f.journal[3], f.journal[4] }, {
				"WARNING Boot completed with unclosed stage(s): Menu.", "SUCCESS Boot complete in 1234 ms.",
			})
			helpers.assert_eq(f.lines("warn"), { "Boot completed with unclosed stage(s): Menu." })
			f.advance(1000, 1000)
			helpers.assert_eq(boot.boot_cpu_ms(), 600, "the boot CPU is frozen at completion")
			assert_blames_caller(function() boot.complete() end, "called twice")
		end)
	end)

	helpers.it("judges the boot against its registry budget", function()
		for _, case in ipairs({ { 9000, {} }, { 9001, { "Over budget: boot took 9001 ms (budget 9000 ms)." } } }) do
			with_profiler(function(boot, f)
				boot.begin()
				f.advance(case[1])
				boot.complete()
				local log = f.log
				helpers.assert_eq(f.lines("warn"), case[2])
				f.log = log
				helpers.assert_eq(f.lines("error"), {}, "the budget must be readable")
			end)
		end
	end)

	helpers.it("forgets the whole boot on reset", function()
		with_profiler(function(boot, f)
			local native_require = _G.require
			boot.trace_requires()
			f.module("boot_figures.before_reset", 5)
			require("boot_figures.before_reset")
			boot.begin()
			boot.stage("Core")
			f.advance(30, 5)
			boot.mark("Boot complete")
			boot.stage("Late")
			boot.pause_for_user("Accessibility")
			f.advance(9)
			boot.resume_after_user()
			boot.pause_for_user("Input Monitoring")
			boot._reset_for_test()
			helpers.assert_eq(_G.require == native_require, true, "the trace ends with the boot")
			helpers.assert_eq(boot.current_stage(), "before boot timing")
			helpers.assert_eq({ boot.elapsed_ms(), boot.cpu_ms(), boot.user_wait_ms() }, { 0, 0, 0 })
			helpers.assert_nil(boot.boot_complete_ms())
			helpers.assert_eq(boot.slowest_stages(3), {})
			f.log = {}
			boot.pause_for_user("again")
			boot.resume_after_user()
			boot.begin()
			boot.mark("fresh")
			helpers.assert_eq(f.lines("evidence"), {}, "a module loaded before the reset is not this boot's")
			boot.complete()
			boot._reset_for_test()
			helpers.assert_eq(boot.is_complete(), false)
			helpers.assert_nil(boot.boot_cpu_ms())
		end)
	end)
end)

helpers.describe("boot_profiler require trace", function()
	helpers.it("names the modules of the stage with their own time, slowest first, from 3 ms", function()
		with_profiler(function(boot, f)
			f.module("boot_figures.inner", 7)
			f.module("boot_figures.outer", 3, function() require("boot_figures.inner") end)
			f.module("boot_figures.quick", 2.5)
			f.module("boot_figures.next", 4)
			boot.begin()
			boot.trace_requires()
			local value, detail = require("boot_figures.outer")
			helpers.assert_eq({ value, detail }, { { name = "boot_figures.outer" }, ":preload:" })
			require("boot_figures.quick")
			local again = require("boot_figures.outer")
			helpers.assert_eq(again == value, true, "a loaded module is the same value")
			boot.mark("One")
			boot.mark("Two")
			require("boot_figures.next")
			boot.mark("Three")
			helpers.assert_eq(f.lines("evidence"), {
				"Boot stage requires: One loaded 3 module(s) in 12.5 ms (own time); slowest: "
					.. "boot_figures.inner=7.0 ms, boot_figures.outer=3.0 ms.",
				"Boot stage requires: Three loaded 1 module(s) in 4.0 ms (own time); slowest: boot_figures.next=4.0 ms.",
			})
			local requires = {}
			for _, phase in ipairs(f.phases) do
				if phase[1] == "boot.requires" then requires[#requires + 1] = phase[2] end
			end
			helpers.assert_eq(requires, { 12.5, 4.0 })
		end)
	end)

	helpers.it("names at most eight modules, and none under the floor", function()
		with_profiler(function(boot, f)
			boot.trace_requires()
			for index = 1, 9 do
				f.module("boot_figures.many" .. index, 10 + index)
				require("boot_figures.many" .. index)
			end
			boot.mark("Many")
			f.module("boot_figures.small", 1)
			require("boot_figures.small")
			boot.mark("Small")
			local lines = f.lines("evidence")
			local _, named = lines[1]:gsub("boot_figures%.many%d=", "")
			helpers.assert_eq(named, 8)
			helpers.assert_eq(lines[1]:find("many1=", 1, true), nil, "the fastest one is left out")
			helpers.assert_eq(lines[2], "Boot stage requires: Small loaded 1 module(s) in 1.0 ms (own time).")
		end)
	end)
end)

helpers.describe("boot_profiler require wrapper", function()
	helpers.it("rethrows a load error unchanged and keeps timing the parent", function()
		with_profiler(function(boot, f)
			f.module("boot_figures.broken", 6, function() error("boom", 0) end)
			local native_message = select(2, pcall(require, "boot_figures.broken"))
			boot.trace_requires()
			local ok, err = pcall(require, "boot_figures.broken")
			helpers.assert_eq({ ok, err }, { false, native_message })
			f.module("boot_figures.after", 5)
			require("boot_figures.after")
			boot.mark("Stage")
			helpers.assert_eq(f.lines("evidence"), { "Boot stage requires: Stage loaded 2 module(s) in 11.0 ms "
				.. "(own time); slowest: boot_figures.broken=6.0 ms, boot_figures.after=5.0 ms." })
		end)
	end)

	helpers.it("wraps require once, restores it at completion, and can trace again", function()
		with_profiler(function(boot, f)
			local native_require = _G.require
			boot.trace_requires()
			boot.trace_requires()
			helpers.assert_eq(_G.require == native_require, false)
			boot.complete()
			helpers.assert_eq(_G.require == native_require, true)
			boot.trace_requires()
			helpers.assert_eq(_G.require == native_require, false, "a new boot traces its own loads")
			f.module("boot_figures.second", 4)
			require("boot_figures.second")
			f.log = {}
			boot.mark("Again")
			helpers.assert_eq(#f.lines("evidence"), 1)
		end)
	end)
end)

return true
