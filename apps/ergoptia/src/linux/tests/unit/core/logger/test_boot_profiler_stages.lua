--- tests/unit/core/logger/test_boot_profiler_stages.lua

--- ==============================================================================
--- MODULE: Boot Profiler Stages And Totals
--- DESCRIPTION:
--- The figures behind the boot lines, over a clock, a CPU counter, a process
--- age and a logger the case owns: stage durations, totals, the load phase,
--- ownership errors, and the reading of /proc.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.logger.engine.boot_profiler"

--- Runs one case against a freshly loaded profiler.
--- @param body function Receives (Profiler, world).
local function with_profiler(body)
	local W = { clock = 5000, cpu = 300, age = 700, log = {}, phases = {}, judged = {}, budget = 2500 }
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error", "start", "success", "evidence" }) do
		logger[level] = function(tag, format, ...) W.log[#W.log + 1] = { level, format:format(...), tag } end
	end
	local doubles = {
		["core.logger.engine.shim"] = logger,
		["core.logger.engine.monotonic"] = { now_ms = function() return W.clock end },
		["metrics.engine.perf.phase_stats"] = { add_ms = function(name, ms) W.phases[#W.phases + 1] = { name, ms } end },
		["core.logger.engine.perf_budget"] = { judge = function(log, tag, what, ms, read)
			W.judged[#W.judged + 1] = { log == logger, tag, what, ms, read() }
		end },
		["core.timing.engine.timings"] = { ms = function(section, key)
			assert(section == "budgets" and key == "boot_total_ms", "unknown budget " .. tostring(key))
			return W.budget
		end },
	}
	local saved, previous = {}, package.loaded[MODULE]
	for name, double in pairs(doubles) do saved[name] = package.loaded[name]; package.loaded[name] = double end
	package.loaded[MODULE] = nil
	local ok, err = xpcall(function()
		local Profiler = require(MODULE)
		Profiler._use_cpu_clock(function() return W.cpu end)
		Profiler._use_process_age(function() return W.age end)
		body(Profiler, W)
	end, debug.traceback)
	package.loaded[MODULE] = previous
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- The messages of one level.
--- @param W table
--- @param level string
--- @return table
local function logged(W, level)
	local found = {}
	for _, line in ipairs(W.log) do if line[1] == level then found[#found + 1] = line[2] end end
	return found
end

helpers.describe("linux-boot-profiler-figures", function()
	helpers.it("answers nothing measured before begin", function()
		with_profiler(function(Profiler)
			helpers.assert_eq(Profiler.elapsed_ms(), 0)
			helpers.assert_eq(Profiler.cpu_ms(), 0)
			helpers.assert_nil(Profiler.uptime_ms())
			helpers.assert_nil(Profiler.boot_ms())
		end)
	end)

	helpers.it("measures from begin, and uptime adds the process age", function()
		with_profiler(function(Profiler, W)
			Profiler.begin()
			W.clock, W.cpu = 5040, 309
			helpers.assert_eq(Profiler.elapsed_ms(), 40)
			helpers.assert_eq(Profiler.cpu_ms(), 9)
			helpers.assert_eq(Profiler.uptime_ms(), 740)
			helpers.assert_eq(logged(W, "info")[1], "Boot timing started.")
			helpers.assert_contains(logged(W, "info")[2], "700 ms")
			helpers.assert_eq(#logged(W, "warn"), 0)
		end)
		with_profiler(function(Profiler, W)
			W.age = nil
			Profiler.begin()
			W.clock = 5040
			helpers.assert_eq(Profiler.uptime_ms(), 40)
			helpers.assert_eq(#logged(W, "warn"), 1)
		end)
	end)

	helpers.it("begins once", function()
		with_profiler(function(Profiler, W)
			Profiler.begin()
			W.clock = 6000
			helpers.assert_eq(pcall(Profiler.begin), false)
			helpers.assert_eq(Profiler.elapsed_ms(), 1000, "the refused second begin moves nothing")
		end)
	end)

	helpers.it("a stage reports its own wall and CPU time, and its detail only when there is one", function()
		with_profiler(function(Profiler, W)
			Profiler.begin()
			W.clock, W.cpu = 5100, 310
			Profiler.stage("config")
			helpers.assert_contains(logged(W, "start")[1], "'config'")
			W.clock, W.cpu = 5130, 317
			Profiler.stage_done("config", "3 rows")
			helpers.assert_eq(logged(W, "success")[1], "Boot stage 'config' done in 30 ms (cpu 7 ms): 3 rows (total 130 ms).")
			helpers.assert_eq(W.phases, { { "boot.stage", 30 }, { "boot.stage_cpu", 7 } })
			for _, detail in ipairs({ "", 4, false }) do
				Profiler.stage("x")
				Profiler.stage_done("x", detail or nil)
				helpers.assert_eq(logged(W, "success")[#logged(W, "success")],
					"Boot stage 'x' done in 0 ms (cpu 0 ms) (total 130 ms).")
			end
		end)
	end)

	helpers.it("closing a stage that is not open is an error and records nothing", function()
		with_profiler(function(Profiler, W)
			Profiler.begin()
			Profiler.stage_done("ghost")
			Profiler.stage("once"); Profiler.stage_done("once"); Profiler.stage_done("once")
			helpers.assert_eq(#logged(W, "error"), 2)
			helpers.assert_contains(logged(W, "error")[1], "ghost")
			helpers.assert_eq(#W.phases, 2, "only the one real closing is measured")
			helpers.assert_eq(#logged(W, "success"), 1)
		end)
	end)

	helpers.it("the total is the load plus the stages, judged against the boot budget, once", function()
		with_profiler(function(Profiler, W)
			Profiler.begin()
			Profiler.stage("a"); W.clock, W.cpu = 5020, 305; Profiler.stage_done("a")
			Profiler.stage("b"); W.clock, W.cpu = 5050, 320; Profiler.stage_done("b")
			helpers.assert_eq(Profiler.complete(), 750)
			helpers.assert_eq(Profiler.boot_ms(), 750)
			helpers.assert_eq(W.judged, { { true, "BootProfile", "boot", 750, 2500 } })
			helpers.assert_eq(#logged(W, "warn"), 0)
			helpers.assert_eq(logged(W, "info")[3], "Boot complete in 750 ms (cpu 320 ms) since the process started.")
			local summary = logged(W, "evidence")[1]
			helpers.assert_true(summary:match("^Boot summary: total=750ms %(cpu 320ms%) heap=%d+KB load=700ms "
				.. "stages: a=20ms%(cpu 5ms%) b=30ms%(cpu 15ms%)%.$") ~= nil, summary)
			helpers.assert_eq(pcall(Profiler.complete), false)
			helpers.assert_eq(#W.judged, 1)
		end)
	end)

	helpers.it("without a load figure the total starts at begin, and open stages are named in order", function()
		with_profiler(function(Profiler, W)
			W.age = nil
			Profiler.begin()
			Profiler.stage("zeta"); Profiler.stage("alpha")
			W.clock, W.cpu = 5060, 311
			helpers.assert_eq(Profiler.complete(), 60)
			helpers.assert_contains(logged(W, "warn")[2], "alpha, zeta")
			helpers.assert_contains(logged(W, "info")[2], "(cpu 11 ms) since boot timing")
			helpers.assert_contains(logged(W, "evidence")[1], "total=60ms (cpu 11ms)")
			helpers.assert_contains(logged(W, "evidence")[1], "load=unknown stages: .")
		end)
	end)

	helpers.it("a reset returns to the real clocks and an unstarted profiler", function()
		with_profiler(function(Profiler, W)
			Profiler.begin(); Profiler.stage("a"); Profiler.stage_done("a"); Profiler.complete()
			Profiler._reset_for_test()
			helpers.assert_nil(Profiler.boot_ms())
			helpers.assert_eq(Profiler.elapsed_ms(), 0)
			local real = os.clock
			os.clock = function() return 2 end
			local ages = 0
			Profiler.process_age_ms = function() ages = ages + 1; return 5 end
			local ok, err = pcall(function()
				Profiler.begin()
				os.clock = function() return 2.5 end
				helpers.assert_eq(Profiler.cpu_ms(), 500, "CPU seconds become milliseconds")
				helpers.assert_eq(ages, 1)
				helpers.assert_eq(Profiler.complete(), 5)
				helpers.assert_contains(logged(W, "evidence")[2], "stages: .")
			end)
			os.clock = real
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("passing nil restores each real reader", function()
		with_profiler(function(Profiler)
			Profiler.process_age_ms = function() return 42 end
			Profiler._use_process_age(nil)
			Profiler._use_cpu_clock(nil)
			local real = os.clock
			os.clock = function() return 1 end
			local ok, err = pcall(function()
				Profiler.begin()
				os.clock = function() return 3 end
				helpers.assert_eq(Profiler.cpu_ms(), 2000)
				helpers.assert_eq(Profiler.uptime_ms(), 42)
			end)
			os.clock = real
			if not ok then error(err, 0) end
		end)
	end)
end)

--- A /proc reader over a given uptime and start tick.
--- @param uptime string|nil
--- @param stat string|nil
--- @return function
local function proc(uptime, stat)
	return function(path)
		if path == "/proc/uptime" then return uptime end
		if path == "/proc/self/stat" then return stat end
	end
end

--- A stat line whose field 22 is the given text.
--- @param start string
--- @return string
local function stat_line(start)
	local fields = {}
	for index = 3, 21 do fields[#fields + 1] = tostring(index) end
	return "7 (name ) with) " .. table.concat(fields, " ") .. " " .. start .. " 23 24"
end

helpers.describe("linux-boot-profiler-process-age", function()
	helpers.it("is the uptime minus the start tick at 100 ticks a second, never negative", function()
		with_profiler(function(Profiler)
			helpers.assert_eq(Profiler.process_age_ms(proc("12.50 3.0", stat_line("1000"))), 2500)
			helpers.assert_eq(Profiler.process_age_ms(proc("12 3", stat_line("1200"))), 0)
			helpers.assert_nil(Profiler.process_age_ms(proc("12 3", stat_line("1201"))))
		end)
	end)

	helpers.it("says nothing when either file does not tell", function()
		with_profiler(function(Profiler)
			for label, reader in pairs({
				["no uptime"] = proc(nil, stat_line("1000")),
				["uptime not a number"] = proc("soon", stat_line("1000")),
				["no stat"] = proc("12.5", nil),
				["stat without a name"] = proc("12.5", "7 name S 1"),
				["stat too short"] = proc("12.5", "7 (name) S 1 2"),
				["start not a number"] = proc("12.5", stat_line("x")),
			}) do
				helpers.assert_nil(Profiler.process_age_ms(reader), label)
			end
		end)
	end)

	helpers.it("reads the real files, closing each", function()
		with_profiler(function(Profiler)
			local open, opened, closed = io.open, {}, 0
			io.open = function(path, mode)
				opened[#opened + 1] = { path, mode }
				if path == "/proc/uptime" then
					return { read = function(_, format) assert(format == "*a"); return "20.00 1" end,
						close = function() closed = closed + 1 end }
				end
				return nil
			end
			local ok, age = pcall(Profiler.process_age_ms)
			io.open = open
			helpers.assert_true(ok)
			helpers.assert_nil(age)
			helpers.assert_eq(opened, { { "/proc/uptime", "r" }, { "/proc/self/stat", "r" } })
			helpers.assert_eq(closed, 1)
		end)
	end)
end)
