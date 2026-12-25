--- tests/unit/diagnostics/engine/field_check/behaviour/test_session_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Session Costs Behaviour
--- DESCRIPTION:
--- The session checks at their edges: parsers, the idle share at its bound,
--- the counters that restart, unreadable memory, each refusal of the FIFO
--- setup and every counter of the slow-line summary.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Session = require("diagnostics.engine.field_check.session")

local function step(id, state, value) return { id = id, state = state, value = value } end

local function run(check, ports)
	local report, finished = Report.new_report("session"), 0
	check(ports, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	local by_id = {}
	for _, recorded in ipairs(report.result().steps) do by_id[recorded.id] = recorded end
	return by_id, report.result().steps
end

helpers.describe("field session: parsers", function()
	helpers.it("reads one kilobyte figure and nothing else", function()
		helpers.assert_eq(Session.parse_rss("  2048 \n"), 2048)
		for _, bad in ipairs({ "", "a", "12 13", "-1", "1.5", "12k" }) do
			helpers.assert_nil(Session.parse_rss(bad), bad)
		end
		helpers.assert_nil(Session.parse_rss(nil))
	end)

	helpers.it("names a timer site by file and line, never by folder", function()
		helpers.assert_eq(Session.timer_site_name("/Users/x/a/b.lua:12"), "b.lua:12")
		for _, bad in ipairs({ "b.lua", "b.c:12", "b.lua:x", "" }) do
			helpers.assert_eq(Session.timer_site_name(bad), "unknown", bad)
		end
		helpers.assert_eq(Session.timer_site_name(nil), "unknown")
		helpers.assert_eq(Session.timer_site_token({ site = "/a/t.lua:3", count = 4, ms = 2.5 }), "t.lua:3:4:3")
		helpers.assert_eq(Session.timer_site_token({ site = "/a/t.lua:3", ms = 2.4 }), "t.lua:3:0:2")
		helpers.assert_eq(Session.timer_site_token({}), "unknown:0:0")
	end)

	helpers.it("subtracts two window snapshots, sources in name order", function()
		local probes, wakers = Session.window_activity_delta(
			{ probes = 2, retitle = 1, invalidations = { focus = 3, app = 1 } },
			{ probes = 7, retitle = 4, invalidations = { focus = 5, app = 1, space = 2 } })
		helpers.assert_eq(probes, 5)
		helpers.assert_eq(wakers, "focus:2+retitle:3+space:2")
		probes, wakers = Session.window_activity_delta({}, {})
		helpers.assert_eq(probes, 0)
		helpers.assert_eq(wakers, "none")
		for _, pair in ipairs({ { nil, {} }, { {}, nil } }) do
			probes, wakers = Session.window_activity_delta(pair[1], pair[2])
			helpers.assert_eq(probes, "unreadable")
			helpers.assert_eq(wakers, "unreadable")
		end
	end)
end)

helpers.describe("field session: boot cost", function()
	local function boot(facts) return run(Session.boot_cost, { boot_facts = function() return facts end }) end

	helpers.it("floors the totals and the slowest stage", function()
		local _, steps = boot({ complete_ms = 1500.9, cpu_ms = 700.9,
			slowest = { { name = "menu", ms = 300.9 }, { name = "x", ms = 5 } } })
		helpers.assert_eq(steps, {
			step("boot_complete_ms", "info", "1500"),
			step("boot_cpu_ms", "info", "700"),
			step("boot_slowest_stage_ms", "info", "300"),
		})
	end)

	helpers.it("names an unknown CPU figure and no stage as zero", function()
		local by_id = boot({ complete_ms = 1 })
		helpers.assert_eq(by_id.boot_cpu_ms.value, "unknown")
		helpers.assert_eq(by_id.boot_slowest_stage_ms.value, "0")
	end)

	helpers.it("fails a boot without a total and reports nothing else", function()
		local _, steps = boot({ cpu_ms = 3 })
		helpers.assert_eq(steps, { step("boot_complete_ms", "fail", "not_complete") })
	end)
end)

--- Runs the idle window over figures given at its two ends.
local function idle(options)
	local after_delay, reads, ps = nil, {}, {}
	local function twice(key, first, second)
		return function()
			reads[key] = (reads[key] or 0) + 1
			if reads[key] == 1 then return first end
			return second
		end
	end
	local clock = 0
	local rss = options.rss or { "1024", "3072" }
	local ports = {
		pid = function() return 77 end,
		exec = function(executable, args, _, callback)
			ps[#ps + 1] = executable .. " " .. table.concat(args, " ")
			callback(options.ps_code or 0, rss[#ps])
		end,
		collect_garbage = function() end,
		now_ms = function()
			clock = clock + 1
			if clock == 1 then return 0 end
			if clock == 2 then return 2.5 end
			if clock == 3 then return 1000 end
			return 1000 + (options.wall or 30000)
		end,
		cpu_ms = twice("cpu", 100, 100 + (options.cpu or 900)),
		hold_counts = twice("holds", { over_250ms = options.holds_start or 1 }, { over_250ms = options.holds_end or 4 }),
		lua_heap_kb = twice("heap", 1000, 1250.7),
		window_activity = twice("window", nil, nil),
		begin_callback_accounting = function() end,
		end_callback_accounting = function() return options.timers or {} end,
		keystats_recovering = function() return options.recovering == true end,
		after = function(seconds, callback)
			after_delay = seconds
			callback()
		end,
	}
	local by_id = run(Session.idle_cost, ports)
	return by_id, ps, after_delay
end

helpers.describe("field session: idle cost", function()
	helpers.it("waits thirty seconds between two memory reads of this process", function()
		local by_id, ps, delay = idle({})
		helpers.assert_eq(delay, 30)
		helpers.assert_eq(ps, { "/bin/ps -o rss= -p 77", "/bin/ps -o rss= -p 77" })
		helpers.assert_eq(by_id.idle_rss_mb, step("idle_rss_mb", "info", "3"))
		helpers.assert_eq(by_id.idle_rss_growth_kb.value, "2048")
		helpers.assert_eq(by_id.idle_pre_collect_ms.value, "3")
		helpers.assert_eq(by_id.idle_heap_growth_kb.value, "250")
		helpers.assert_eq(by_id.idle_holds_over_250ms.value, "3")
		helpers.assert_eq(by_id.idle_window_probes.value, "unreadable")
		helpers.assert_eq(by_id.idle_keystats_recovery.value, "none")
	end)

	helpers.it("passes a share at three percent and fails just above", function()
		helpers.assert_eq(idle({ cpu = 900 }).idle_cpu_percent, step("idle_cpu_percent", "pass", "3.00"))
		helpers.assert_eq(idle({ cpu = 903 }).idle_cpu_percent, step("idle_cpu_percent", "fail", "3.01"))
		helpers.assert_eq(idle({ cpu = 900, wall = 0 }).idle_cpu_percent, step("idle_cpu_percent", "pass", "0.00"))
	end)

	helpers.it("sums the timers and leaves the rest of the CPU, never below zero", function()
		local timers = { { site = "/a/x.lua:1", count = 2, ms = 100.6 }, { site = "/a/y.lua:2", count = 3, ms = 50 } }
		local by_id = idle({ cpu = 200, timers = timers, recovering = true })
		helpers.assert_eq(by_id.idle_timer_callbacks.value, "5")
		helpers.assert_eq(by_id.idle_timer_ms.value, "151")
		helpers.assert_eq(by_id.idle_other_cpu_ms.value, "49")
		helpers.assert_eq(by_id.idle_timer_1.value, "x.lua:1:2:101")
		helpers.assert_eq(by_id.idle_timer_2.value, "y.lua:2:3:50")
		helpers.assert_eq(by_id.idle_timer_3.value, "none")
		helpers.assert_nil(by_id.idle_timer_4)
		helpers.assert_eq(by_id.idle_keystats_recovery.value, "running")
		helpers.assert_eq(idle({ cpu = 10, timers = timers }).idle_other_cpu_ms.value, "0")
	end)

	helpers.it("takes the end count of holds when the counters restarted", function()
		helpers.assert_eq(idle({ holds_start = 9, holds_end = 2 }).idle_holds_over_250ms.value, "2")
		helpers.assert_eq(idle({ holds_start = 4, holds_end = 4 }).idle_holds_over_250ms.value, "0")
	end)

	helpers.it("fails memory unreadable at either end", function()
		for _, rss in ipairs({ { "x", "10" }, { "10", "x" } }) do
			local by_id = idle({ rss = rss })
			helpers.assert_eq(by_id.idle_rss_mb, step("idle_rss_mb", "fail", "unreadable"))
			helpers.assert_nil(by_id.idle_rss_growth_kb)
		end
		helpers.assert_eq(idle({ ps_code = 1 }).idle_rss_mb.state, "fail")
	end)
end)

helpers.describe("field session: FIFO setup refusals", function()
	local function fifo(codes, fs)
		local calls = {}
		local ports = {
			fifo = function() return fs or { dir = "/d" } end,
			after = function(_, callback) callback() end,
			exec = function(executable, args, _, callback)
				calls[#calls + 1] = executable .. " " .. table.concat(args, " ")
				callback(codes[executable] or 0)
			end,
		}
		local _, steps = run(Session.fifo_safety, ports)
		return steps, calls
	end

	helpers.it("fails without a folder and runs nothing more", function()
		local steps, calls = fifo({ ["/bin/mkdir"] = 1 })
		helpers.assert_eq(steps, { step("fifo_created", "fail", "no_folder") })
		helpers.assert_eq(calls, { "/bin/mkdir -p /d" })
	end)

	helpers.it("removes the folder after a refused mkfifo, and names a failed removal", function()
		local steps, calls = fifo({ ["/usr/bin/mkfifo"] = 3, ["/bin/rm"] = 1 })
		helpers.assert_eq(steps, {
			step("fifo_created", "fail", "mkfifo_3"),
			step("fifo_cleanup", "fail", "left_behind"),
		})
		helpers.assert_eq(calls, { "/bin/mkdir -p /d", "/usr/bin/mkfifo /d/pipe", "/bin/rm -rf /d" })
	end)

	helpers.it("fails every guard that let the pipe be opened or lost it", function()
		local modes = 0
		local steps = fifo({}, {
			dir = "/d",
			mode = function()
				modes = modes + 1
				if modes == 1 then return "present", "file" end
				return "missing", nil
			end,
			exists = function() return false end,
			append = function() return true end,
			write = function() return true end,
		})
		helpers.assert_eq(steps, {
			step("fifo_created", "pass"),
			step("fifo_mode", "fail", "file"),
			step("fifo_exists", "fail"),
			step("fifo_append_refused", "fail"),
			step("fifo_write_refused", "fail"),
			step("fifo_kept", "fail", "missing"),
			steps[7],
		})
		helpers.assert_eq(steps[7].id, "fifo_cleanup")
		helpers.assert_eq(steps[7].state, "pass")
	end)
end)

local BASE = { "ingest 0 0", "prefs 0 0", "probe 0 0", "diagnostics 0 0", "lease_bound 0", "early_layout 0",
	"db_locked 0", "shortcuts_unregistered 0", "shortcut_rebinds 0" }

local function text(skip, extra)
	local lines = {}
	for index, line in ipairs(BASE) do
		if index ~= skip then lines[#lines + 1] = line end
	end
	for _, line in ipairs(extra or {}) do lines[#lines + 1] = line end
	return table.concat(lines, "\n")
end

local function slow(path, code, output)
	return run(Session.slow_lines, {
		today_log_path = function() return path end,
		exec = function(executable, args, seconds, callback)
			helpers.assert_eq(executable, "/usr/bin/awk")
			helpers.assert_eq(args, { Session.SLOW_LINES_AWK, path })
			helpers.assert_eq(seconds, 10)
			callback(code, output)
		end,
	})
end

helpers.describe("field session: the slow-line summary", function()
	helpers.it("refuses a summary missing any kind or counter", function()
		helpers.assert_not_nil(Session.parse_slow_summary(text()))
		for index = 1, #BASE do
			helpers.assert_nil(Session.parse_slow_summary(text(index)), "accepted without " .. BASE[index])
		end
	end)

	helpers.it("requires the stage and forks of a kind that was seen", function()
		for _, extra in ipairs({ { "stage ingest a" }, { "forks ingest 1 2" } }) do
			extra[#extra + 1] = "ingest 1 5"
			helpers.assert_nil(Session.parse_slow_summary(text(1, extra)))
		end
		local summary = Session.parse_slow_summary(text(1, { "ingest 2 5", "stage ingest a", "forks ingest 1 2" }))
		helpers.assert_eq(summary.ingest, { count = 2, worst_ms = 5, stage = "a", forks = 1, fork_ms = 2 })
		helpers.assert_eq(summary.prefs, { count = 0, worst_ms = 0, stage = "none", forks = 0, fork_ms = 0 })
	end)

	helpers.it("orders segments by own time and phases by time", function()
		local summary = Session.parse_slow_summary(text(nil, { "segment a 1 2.50 2.00", "segment b 3 9.00 4.00",
			"phase p 1.00", "phase q 8.50" }))
		helpers.assert_eq(summary.segments, {
			{ name = "b", count = 3, own_ms = 9, worst_ms = 4 },
			{ name = "a", count = 1, own_ms = 2.5, worst_ms = 2 },
		})
		helpers.assert_eq(summary.phases, { { name = "q", ms = 8.5 }, { name = "p", ms = 1 } })
	end)
end)

helpers.describe("field session: the slow-line figures", function()
	helpers.it("fails without a log, on a timeout and on a refused answer", function()
		for _, path in ipairs({ "", false }) do
			local _, steps = slow(path, 0, text())
			helpers.assert_eq(steps, { step("slow_log", "fail", "no_log") })
		end
		for _, case in ipairs({ { nil, text(), "timeout" }, { 1, text(), "unreadable" }, { 0, "", "unreadable" } }) do
			local _, steps = slow("/l", case[1], case[2])
			helpers.assert_eq(steps, { step("slow_log", "fail", case[3]) })
		end
	end)

	helpers.it("reports each figure of its own kind and phase", function()
		local by_id = slow("/l", 0, table.concat({
			"segment big 2 90.90 60.00", "segment small 1 3.00 3.00",
			"ingest 1 11", "stage ingest si", "forks ingest 2 3",
			"prefs 4 44", "stage prefs sp", "forks prefs 5 6",
			"probe 7 77", "stage probe sr", "forks probe 0 0",
			"diagnostics 8 88", "stage diagnostics sd", "forks diagnostics 0 0",
			"phase other 50.90", "phase menu_keyboard_layout.build 20.10",
			"lease_bound 0", "early_layout 0", "db_locked 0", "shortcuts_unregistered 0", "shortcut_rebinds 9",
		}, "\n"))
		local expected = {
			slow_log = { "pass" }, slow_dominant = { "info", "big" }, slow_dominant_own_ms = { "info", "90" },
			slow_ingest_ticks = { "info", "1:11" }, slow_ingest_stage = { "info", "si" },
			slow_ingest_forks = { "info", "2:3" }, slow_preferences_saves = { "info", "4:44" },
			slow_preferences_save_stage = { "info", "sp" }, slow_preferences_save_forks = { "info", "5:6" },
			slow_ignored_window_probes = { "info", "7:77" }, slow_ignored_window_stage = { "info", "sr" },
			slow_diagnostics = { "info", "8:88" }, slow_diagnostics_collector = { "info", "sd" },
			slow_hold_phase = { "info", "other:50" },
			slow_layout_menu_phase = { "info", "menu_keyboard_layout.build:20" },
			log_lease_bound_failures = { "pass", "0" }, log_layout_change_before_baseline = { "pass", "0" },
			log_keystats_database_locked = { "pass", "0" }, log_shortcuts_still_unregistered = { "pass", "0" },
			log_shortcut_rebind_retries = { "info", "9" },
		}
		for id, want in pairs(expected) do helpers.assert_eq(by_id[id], step(id, want[1], want[2]), id) end
	end)

	helpers.it("names « none » and zero with a quiet log", function()
		local by_id = slow("/l", 0, text())
		helpers.assert_eq(by_id.slow_dominant.value, "none")
		helpers.assert_eq(by_id.slow_dominant_own_ms.value, "0")
		helpers.assert_eq(by_id.slow_hold_phase.value, "none")
		helpers.assert_eq(by_id.slow_layout_menu_phase.value, "none")
	end)

	helpers.it("fails each counter on its own", function()
		local ids = { lease_bound = "log_lease_bound_failures", early_layout = "log_layout_change_before_baseline",
			db_locked = "log_keystats_database_locked", shortcuts_unregistered = "log_shortcuts_still_unregistered" }
		for counter, failing in pairs(ids) do
			local by_id = slow("/l", 0, (text():gsub(counter .. " 0", counter .. " 2")))
			for other, id in pairs(ids) do
				helpers.assert_eq(by_id[id].state, other == counter and "fail" or "pass", counter .. " " .. id)
			end
			helpers.assert_eq(by_id[failing].value, "2")
		end
	end)
end)
