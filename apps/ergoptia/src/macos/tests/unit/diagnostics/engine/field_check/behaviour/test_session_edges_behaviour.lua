--- tests/unit/diagnostics/engine/field_check/behaviour/test_session_edges_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Session Costs Exact Calls
--- DESCRIPTION:
--- What test_session_behaviour.lua leaves open: the exact log lines, the exact
--- commands of the FIFO check with their time limits and order, the limits of
--- the listed timers and segments, and the exact output of the awk summary.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_check.session" }

--- Runs one session check with a logger that records the evidence lines.
--- @param name string Check function of the session module.
--- @param ports table Ports.
--- @return table by_id, table logged, table steps
local function run(name, ports)
	local logged, finished, steps = {}, 0, nil
	helpers.with_stub_scope(MODULES, function()
		local logger = helpers.make_logger_stub()
		logger.evidence = function(tag, format, ...) logged[#logged + 1] = tag .. "|" .. string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["diagnostics.engine.field_check.session"] = nil
		local Session = require("diagnostics.engine.field_check.session")
		local report = require("diagnostics.engine.field_check.report").new_report("session")
		Session[name](ports, report, function() finished = finished + 1 end)
		steps = report.result().steps
	end)
	helpers.assert_eq(finished, 1)
	local by_id = {}
	for _, step in ipairs(steps) do by_id[step.id] = step end
	return by_id, logged, steps
end

local function load_session()
	return require("diagnostics.engine.field_check.session")
end





-- =============================
-- =============================
-- ======= 1/ Boot Cost ========
-- =============================
-- =============================

helpers.describe("field session: boot log", function()
	helpers.it("logs each slowest stage with its rank, name and time", function()
		local _, logged = run("boot_cost", { boot_facts = function()
			return { complete_ms = 10, slowest = { { name = "menu", ms = 300.25 }, { name = "keymap", ms = 5 } } }
		end })
		helpers.assert_eq(logged, {
			"field_check.session|Boot stage 1 of the slowest: menu in 300.2 ms.",
			"field_check.session|Boot stage 2 of the slowest: keymap in 5.0 ms.",
		})
	end)

	helpers.it("refuses a total that is not a number", function()
		local by_id = run("boot_cost", { boot_facts = function() return { complete_ms = "12", cpu_ms = "3" } end })
		helpers.assert_eq(by_id.boot_complete_ms.value, "not_complete")
		by_id = run("boot_cost", { boot_facts = function() return { complete_ms = 12, cpu_ms = "3" } end })
		helpers.assert_eq(by_id.boot_cpu_ms.value, "unknown")
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Idle Cost ========
-- =============================
-- =============================

--- Ports of an idle window of 1000 ms.
--- @param options table timers, holds_start, holds_end, heap_start, heap_end, rss_end.
--- @return table ports, table seen Commands run.
local function idle_ports(options)
	local seen, clock, cpu, holds, heap = {}, 0, 0, 0, 0
	return {
		pid = function() return 9 end,
		exec = function(executable, args, seconds, callback)
			seen[#seen + 1] = { executable, args, seconds }
			callback(0, #seen == 1 and "100" or (options.rss_end or "3583"))
		end,
		collect_garbage = function() end,
		now_ms = function()
			clock = clock + 1
			return clock < 4 and 0 or 1000
		end,
		cpu_ms = function()
			cpu = cpu + 1
			return cpu == 1 and 0 or 12.4
		end,
		hold_counts = function()
			holds = holds + 1
			if holds == 1 then return { over_250ms = options.holds_start } end
			return { over_250ms = options.holds_end }
		end,
		lua_heap_kb = function()
			heap = heap + 1
			if heap == 1 then return options.heap_start end
			return options.heap_end
		end,
		window_activity = function() return nil end,
		begin_callback_accounting = function() end,
		end_callback_accounting = function() return options.timers or {} end,
		keystats_recovering = function() return false end,
		after = function(_, callback) callback() end,
	}, seen
end

helpers.describe("field session: idle log and limits", function()
	helpers.it("bounds each memory read to ten seconds and floors the megabytes", function()
		local ports, seen = idle_ports({})
		local by_id = run("idle_cost", ports)
		helpers.assert_eq(seen, {
			{ "/bin/ps", { "-o", "rss=", "-p", "9" }, 10 },
			{ "/bin/ps", { "-o", "rss=", "-p", "9" }, 10 },
		})
		helpers.assert_eq(by_id.idle_rss_mb.value, "3")
		helpers.assert_eq(by_id.idle_rss_growth_kb.value, "3483")
	end)

	helpers.it("logs the window, then only the first eight timers", function()
		local timers = {}
		for index = 1, 9 do timers[index] = { site = "/u/t" .. index .. ".lua:" .. index, count = index, ms = 0.5 } end
		local by_id, logged = run("idle_cost", (idle_ports({ timers = timers })))
		helpers.assert_eq(#logged, 9)
		helpers.assert_eq(logged[1], "field_check.session|Idle window: 12 ms of CPU over 1000 ms (1.24 %).")
		helpers.assert_eq(logged[2], "field_check.session|Idle timer 1: t1.lua:1 ran 1 time(s) for 0.5 ms.")
		helpers.assert_eq(logged[9], "field_check.session|Idle timer 8: t8.lua:8 ran 8 time(s) for 0.5 ms.")
		-- The totals still cover the ninth timer.
		helpers.assert_eq(by_id.idle_timer_callbacks.value, "45")
		helpers.assert_eq(by_id.idle_timer_ms.value, "5")
		helpers.assert_eq(by_id.idle_other_cpu_ms.value, "8")
	end)

	helpers.it("reads absent hold and heap counters as zero", function()
		local by_id = run("idle_cost", (idle_ports({ holds_end = 5, heap_end = 40 })))
		helpers.assert_eq(by_id.idle_holds_over_250ms.value, "5")
		helpers.assert_eq(by_id.idle_heap_growth_kb.value, "40")
		by_id = run("idle_cost", (idle_ports({ holds_start = 3, heap_start = 50 })))
		helpers.assert_eq(by_id.idle_holds_over_250ms.value, "0")
		helpers.assert_eq(by_id.idle_heap_growth_kb.value, "-50")
	end)

	helpers.it("counts only the window wakers that grew", function()
		local Session = load_session()
		local probes, wakers = Session.window_activity_delta(
			{ probes = 5, retitle = 4, invalidations = { app = 3, space = 1 } },
			{ probes = 6, retitle = 2, invalidations = { app = 3, space = 2 } })
		helpers.assert_eq(probes, 1)
		helpers.assert_eq(wakers, "space:1")
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ FIFO Safety ========
-- ===============================
-- ===============================

--- Ports of a FIFO check, recording every operation in order.
--- @param fs_overrides table|nil Fields replacing the guarded adapter's.
--- @param rm_code integer|nil Exit status of the removal.
--- @return table ports, table trace
local function fifo_ports(fs_overrides, rm_code)
	local trace = {}
	local fs = {
		dir = "/tmp/d",
		mode = function(path)
			trace[#trace + 1] = "mode " .. path
			return "present", "named pipe"
		end,
		exists = function(path)
			trace[#trace + 1] = "exists " .. path
			return true
		end,
		append = function(path, text)
			trace[#trace + 1] = "append " .. path .. " " .. text
			return false
		end,
		write = function(path, text)
			trace[#trace + 1] = "write " .. path .. " " .. text
			return nil
		end,
	}
	for name, value in pairs(fs_overrides or {}) do fs[name] = value end
	return {
		fifo = function() return fs end,
		after = function(seconds, callback)
			trace[#trace + 1] = "after " .. seconds
			callback()
		end,
		exec = function(executable, args, seconds, callback)
			trace[#trace + 1] = executable .. " [" .. table.concat(args, "][") .. "] " .. seconds
			callback(executable == "/bin/rm" and rm_code or 0)
		end,
	}, trace
end

helpers.describe("field session: FIFO exact operations", function()
	helpers.it("attaches the reader before anything touches the pipe and releases it", function()
		local ports, trace = fifo_ports()
		local _, _, steps = run("fifo_safety", ports)
		helpers.assert_eq(trace, {
			"/bin/mkdir [-p][/tmp/d] 10",
			"/usr/bin/mkfifo [/tmp/d/pipe] 10",
			"/bin/sh [-c][exec /bin/cat \"$1\" > /dev/null][fifo_reader][/tmp/d/pipe] 8",
			"after 1",
			"mode /tmp/d/pipe",
			"exists /tmp/d/pipe",
			"append /tmp/d/pipe field run\n",
			"write /tmp/d/pipe field run\n",
			"mode /tmp/d/pipe",
			"/bin/sh [-c][: > \"$1\"][fifo_writer][/tmp/d/pipe] 10",
			"/bin/rm [-rf][/tmp/d] 10",
		})
		local states = {}
		for _, step in ipairs(steps) do states[#states + 1] = step.id .. "=" .. step.state end
		helpers.assert_eq(states, { "fifo_created=pass", "fifo_mode=pass", "fifo_exists=pass",
			"fifo_append_refused=pass", "fifo_write_refused=pass", "fifo_kept=pass", "fifo_cleanup=pass" })
		helpers.assert_eq(steps[2].value, "named_pipe")
	end)

	helpers.it("takes only an exact refusal from each guard", function()
		local by_id = run("fifo_safety", (fifo_ports({
			exists = function() return "yes" end,
			append = function() return nil end,
			write = function() return true end,
		})))
		helpers.assert_eq(by_id.fifo_exists.state, "fail")
		helpers.assert_eq(by_id.fifo_append_refused.state, "fail")
		helpers.assert_eq(by_id.fifo_write_refused.state, "fail")
	end)

	helpers.it("fails a pipe that is not present, whatever its mode says", function()
		local by_id = run("fifo_safety", (fifo_ports({
			mode = function() return "unreadable", "named pipe" end,
		})))
		helpers.assert_eq(by_id.fifo_mode.state, "fail")
		helpers.assert_eq(by_id.fifo_mode.value, "unreadable")
		helpers.assert_eq(by_id.fifo_kept.state, "fail")
		helpers.assert_eq(by_id.fifo_kept.value, "unreadable")
	end)

	helpers.it("fails a pipe replaced by a file", function()
		local reads = 0
		local by_id = run("fifo_safety", (fifo_ports({
			mode = function()
				reads = reads + 1
				return "present", reads == 1 and "named pipe" or "file"
			end,
		})))
		helpers.assert_eq(by_id.fifo_mode.state, "pass")
		helpers.assert_eq(by_id.fifo_kept.state, "fail")
	end)

	helpers.it("names a removal that failed after the guards", function()
		local by_id = run("fifo_safety", (fifo_ports(nil, 1)))
		helpers.assert_eq(by_id.fifo_cleanup.state, "fail")
		helpers.assert_eq(by_id.fifo_cleanup.value, "left_behind")
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Slow Lines ========
-- ==============================
-- ==============================

local TOTALS = "ingest 0 0\nprefs 0 0\nprobe 0 0\ndiagnostics 0 0\nlease_bound 0\nearly_layout 0\n"
	.. "db_locked 0\nshortcuts_unregistered 0\nshortcut_rebinds 0\n"

helpers.describe("field session: slow segments", function()
	helpers.it("logs only the five segments with the most own time", function()
		local lines = {}
		for index = 1, 6 do lines[index] = ("segment s%d %d %d.50 %d.25"):format(index, index, index, index) end
		local _, logged = run("slow_lines", {
			today_log_path = function() return "/l" end,
			exec = function(_, _, _, callback) callback(0, table.concat(lines, "\n") .. "\n" .. TOTALS) end,
		})
		helpers.assert_eq(#logged, 5)
		helpers.assert_eq(logged[1], "field_check.session|Slow segment s6: 6 line(s), 6.5 ms own in all, worst 6.2 ms.")
		helpers.assert_eq(logged[5], "field_check.session|Slow segment s2: 2 line(s), 2.5 ms own in all, worst 2.2 ms.")
	end)

	helpers.it("stores no counter it does not know and no line with text around it", function()
		local summary = load_session().parse_slow_summary(TOTALS .. "other 3\nsegment a 1 2 3 x\nx phase p 1\n"
			.. "stage ingest a b\n")
		helpers.assert_nil(summary.other)
		helpers.assert_eq(summary.segments, {})
		helpers.assert_eq(summary.phases, {})
		helpers.assert_eq(summary.ingest.stage, "none")
	end)

	helpers.it("matches the layout phase by its prefix only", function()
		local by_id = run("slow_lines", {
			today_log_path = function() return "/l" end,
			exec = function(_, _, _, callback)
				callback(0, TOTALS .. "phase x.menu_keyboard_layout.a 9\nphase menu_keyboard_layout_b 8\n")
			end,
		})
		helpers.assert_eq(by_id.slow_hold_phase.value, "x.menu_keyboard_layout.a:9")
		helpers.assert_eq(by_id.slow_layout_menu_phase.value, "none")
	end)
end)

--- Runs the awk program over log lines and returns its output lines, sorted
--- because awk walks its arrays in no defined order.
--- @param lines table Log lines.
--- @return table output
local function awk(lines)
	local base = os.tmpname()
	local log, program = base .. ".log", base .. ".awk"
	local function write(path, text)
		local handle = assert(io.open(path, "wb"))
		handle:write(text)
		handle:close()
	end
	write(program, load_session().SLOW_LINES_AWK)
	write(log, table.concat(lines, "\n") .. "\n")
	local pipe = assert(io.popen("/usr/bin/awk -f '" .. program .. "' '" .. log .. "'"))
	local output = {}
	for line in pipe:lines() do output[#output + 1] = line end
	pipe:close()
	os.remove(log)
	os.remove(program)
	os.remove(base)
	table.sort(output)
	return output
end

local function sorted(lines)
	table.sort(lines)
	return lines
end

helpers.describe("field session: the awk summary, line by line", function()
	helpers.it("prints only zero totals over a quiet log", function()
		helpers.assert_eq(awk({ "10:00 [INFO] nothing to see" }), sorted({
			"ingest 0 0", "prefs 0 0", "probe 0 0", "diagnostics 0 0", "lease_bound 0", "early_layout 0",
			"db_locked 0", "shortcuts_unregistered 0", "shortcut_rebinds 0",
		}))
	end)

	helpers.it("sums segments, phases and counters and keeps the worst line of each kind", function()
		local output = awk({
			"Slow a.b: 12.50 ms own, x",
			"Slow a.b: 30.25 ms own, x",
			"Slow a.b: 1.00 ms own, x",
			"Slow ingest tick 512 ms (first=400 ms).",
			"Slow ingest tick 512 ms (second=500 ms).",
			"Slow ingest tick 101 ms (third=900 ms).",
			"Slow preferences save 345 ms (low=1 high=20 tie=20 ms; metadata_commands=12 in 3456 ms).",
			"Slow ignored-window probe 678 ms (focused=600 title=19 ms).",
			"The synchronous diagnostics took 987.9 ms, over; slowest: system=180.2 ms, layout=30.1 ms.",
			"Phases inside the hold: alpha=100.5 ms, beta=20 ms. Lua heap 40->41 MB.",
			"Phases inside the hold: alpha=2.25 ms. Lua heap 40->41 MB.",
			"Lease-bound input startup failed: x", "Lease-bound input startup failed: y",
			"Layout poll detected change before its baseline", "Layout watch detected change before its baseline",
			"database is locked", "database is locked",
			"Some shortcuts are still unregistered after 3", "Some shortcuts are still unregistered after 4",
			"rebinding every shortcut (retry 1)", "rebinding every shortcut (retry 2)",
		})
		helpers.assert_eq(output, sorted({
			"segment a.b 3 43.75 30.25",
			"ingest 3 512", "stage ingest first", "forks ingest 0 0",
			"prefs 1 345", "stage prefs high", "forks prefs 12 3456",
			"probe 1 678", "stage probe focused", "forks probe 0 0",
			"diagnostics 1 987", "stage diagnostics system", "forks diagnostics 0 0",
			"phase alpha 102.75", "phase beta 20.00",
			"lease_bound 2", "early_layout 2", "db_locked 2", "shortcuts_unregistered 2", "shortcut_rebinds 2",
		}))
	end)

	helpers.it("never names a counter of the line as its stage", function()
		local output = awk({
			"Slow preferences save 88 ms (prepare=900 operations=900 proposed=900 metadata_commands=900 "
				.. "lua_heap=900 entries=900 statements=900 real=5).",
		})
		local found
		for _, line in ipairs(output) do found = line:match("^stage prefs (.+)$") or found end
		helpers.assert_eq(found, "real")
	end)
end)
