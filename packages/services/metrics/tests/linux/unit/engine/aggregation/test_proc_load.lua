--- tests/unit/metrics/engine/aggregation/test_proc_load.lua

--- ==============================================================================
--- MODULE: CPU And Memory Figures From The Kernel's Files
--- DESCRIPTION:
--- What the system_load event records from /proc/stat and /proc/meminfo: exact
--- percentages that never leave their range, nothing at all from a file that
--- cannot be read as it should, and no file left open.
--- ==============================================================================

local helpers = require("tests.helpers")
local Load = require("metrics.engine.system.proc_load")

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Runs body with a sampler over two fixture files it can rewrite.
--- @param body function body(sample): sample(stat, meminfo, previous) answers meta, cpu.
local function with_files(body)
	local stat, meminfo = os.tmpname(), os.tmpname()
	local ok, failure = pcall(body, function(stat_text, memory_text, previous)
		write(stat, stat_text or "")
		write(meminfo, memory_text or "")
		return Load.sample({ stat = stat, meminfo = meminfo }, previous)
	end)
	os.remove(stat)
	os.remove(meminfo)
	if not ok then error(failure, 0) end
end

local function memory(total, available)
	return "MemTotal:       " .. total .. " kB\nMemFree: 1 kB\nMemAvailable:   " .. available .. " kB\n"
end

helpers.describe("system load: the counters", function()
	helpers.it("proc-load: the eight CPU fields make the total, idle holds iowait, user holds nice", function()
		with_files(function(sample)
			local _, cpu = sample("cpu  10 20 30 40 50 60 70 80 900 900\ncpu0 1 1 1 1\n")
			helpers.assert_eq(cpu, { total = 360, idle = 90, user = 30 })
			_, cpu = sample("cpu  10 20 30 40\n")
			helpers.assert_eq(cpu, { total = 100, idle = 40, user = 30 })
		end)
	end)

	helpers.it("proc-load: a first line that is no CPU line gives no counters", function()
		with_files(function(sample)
			for _, text in ipairs({ "cpu  10 20 30\n", "intr 1 2 3 4\n", "" }) do
				local _, cpu = sample(text)
				helpers.assert_nil(cpu, text)
			end
			local _, cpu = Load.sample({ stat = "/nonexistent/stat", meminfo = "/nonexistent/meminfo" })
			helpers.assert_nil(cpu)
		end)
	end)

	helpers.it("proc-load: a read that fails gives no figure, whatever it carries", function()
		local cpu_line = "cpu  10 20 30 40\n"
		local original, closed = io.open, 0
		for label, read in pairs({
			["a failure quoting the line"] = function() error(cpu_line, 0) end,
			["a failure that is no text"] = function() error({}) end,
			["an answer that is no text"] = function() return 7 end,
			["no answer"] = function() return nil end,
		}) do
			closed = 0
			io.open = function() return { read = read, close = function() closed = closed + 1 end } end
			local ok, meta, cpu = pcall(Load.sample, Load.PATHS)
			io.open = original
			assert(ok, tostring(meta))
			helpers.assert_eq(meta, {}, label)
			helpers.assert_nil(cpu, label)
			helpers.assert_eq(closed, 2, label)
		end
	end)

	helpers.it("proc-load: the real kernel files are read, and closed again", function()
		local uv = require("luv")
		local function open_files()
			local scan, count = assert(uv.fs_scandir("/proc/self/fd")), 0
			while uv.fs_scandir_next(scan) do count = count + 1 end
			return count
		end
		collectgarbage("collect")
		collectgarbage("stop")
		local before = open_files()
		local meta, cpu = Load.sample(Load.PATHS)
		local after = open_files()
		collectgarbage("restart")
		helpers.assert_true(cpu.total > 0)
		helpers.assert_true(meta.ram_total_mb > 0)
		helpers.assert_eq(after, before)
	end)
end)

helpers.describe("system load: the CPU percentages", function()
	local function counters(total, idle, user) return { total = total, idle = idle, user = user } end

	helpers.it("proc-load: the share since the previous sample, to the percent and the tenth", function()
		with_files(function(sample)
			local meta = sample("cpu 300 0 400 300\n", nil, counters(0, 0, 0))
			helpers.assert_eq(meta.cpu_pct, 70)
			helpers.assert_eq(meta.cpu_user_percent, 30)
		end)
	end)

	helpers.it("proc-load: no span since the previous sample gives no figure", function()
		with_files(function(sample)
			local meta = sample("cpu 1 1 1 1\n", nil, counters(4, 1, 2))
			helpers.assert_nil(meta.cpu_pct)
			helpers.assert_nil(meta.cpu_user_percent)
		end)
	end)

	helpers.it("proc-load: counters that run backwards stay within 0 and 100", function()
		with_files(function(sample)
			-- iowait can be revised down, so idle may fall or outgrow the span.
			local meta = sample("cpu 500 0 0 500\n", nil, counters(900, 900, 0))
			helpers.assert_eq(meta.cpu_pct, 100)
			helpers.assert_eq(meta.cpu_user_percent, 100)
			meta = sample("cpu 0 0 0 1000\n", nil, counters(900, 0, 900))
			helpers.assert_eq(meta.cpu_pct, 0)
			helpers.assert_eq(meta.cpu_user_percent, 0)
		end)
	end)
end)

helpers.describe("system load: the memory", function()
	helpers.it("proc-load: used share and megabytes, rounded", function()
		with_files(function(sample)
			local meta = sample(nil, memory(8192000, 2048000))
			helpers.assert_eq({ meta.ram_used_pct, meta.ram_total_mb, meta.ram_free_mb }, { 75, 8000, 2000 })
			meta = sample(nil, memory(1, 1))
			helpers.assert_eq({ meta.ram_used_pct, meta.ram_total_mb, meta.ram_free_mb }, { 0, 0, 0 })
		end)
	end)

	helpers.it("proc-load: an impossible or missing figure records no memory at all", function()
		with_files(function(sample)
			for _, text in ipairs({ memory(0, 0), memory(100, 101), "MemTotal: 100 kB\n",
				"MemAvailable: 100 kB\n", "" }) do
				helpers.assert_eq(sample(nil, text), {}, text)
			end
		end)
	end)
end)
