--- tests/unit/diagnostics/engine/field_check/test_session.lua

--- ==============================================================================
--- MODULE: Field Check, Session Costs and Edge Cases
--- DESCRIPTION:
--- The hardware session's program-answerable lines: the boot's figures, the
--- idle CPU share over a quiet window (failing above its bound) and the FIFO the
--- file system adapter must never open (field-session-checks).
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Session = require("diagnostics.engine.field_check.session")

local function steps_of(report)
	local steps = {}
	for _, step in ipairs(report.result().steps) do steps[step.id] = step end
	return steps
end

--- Ports whose clock and CPU advance only when the window's timer fires.
local function idle_ports(cpu_used_ms)
	local clock = { cpu = 1000, now = 50000 }
	return {
		pid = function() return 42 end,
		cpu_ms = function() return clock.cpu end,
		now_ms = function() return clock.now end,
		exec = function(_, _, _, callback) callback(0, "  20480\n") end,
		after = function(seconds, callback)
			clock.now = clock.now + seconds * 1000
			clock.cpu = clock.cpu + cpu_used_ms
			callback()
		end,
		hold_counts = function() return { over_250ms = 0 } end,
		lua_heap_kb = function() return 4096 end,
		collect_garbage = function() end,
		begin_callback_accounting = function() end,
		end_callback_accounting = function() return {} end,
		keystats_recovering = function() return false end,
		window_activity = function() return nil end,
	}
end

helpers.describe("field check session: costs and edge cases a program can answer (field-session-checks)", function()
	helpers.it("passes an idle share under the bound and fails a spinning driver", function()
		local report = Report.new_report("idle_cost")
		local finished = 0
		Session.idle_cost(idle_ports(30), report, function() finished = finished + 1 end)
		local steps = steps_of(report)
		helpers.assert_eq(finished, 1)
		helpers.assert_eq(steps.idle_cpu_percent.state, Report.STATE_PASS)
		helpers.assert_eq(steps.idle_cpu_percent.value, "0.10")
		helpers.assert_eq(steps.idle_rss_mb.value, "20")
		local spinning = Report.new_report("idle_cost")
		Session.idle_cost(idle_ports(Session.IDLE_WINDOW_SECONDS * 1000 * 0.2), spinning, function() end)
		helpers.assert_eq(steps_of(spinning).idle_cpu_percent.state, Report.STATE_FAIL)
	end)

	helpers.it("names a running keystats rebuild without excusing the share (idle-keystats-recovery)", function()
		local ports = idle_ports(Session.IDLE_WINDOW_SECONDS * 1000 * 0.2)
		ports.keystats_recovering = function() return true end
		local report = Report.new_report("idle_cost")
		Session.idle_cost(ports, report, function() end)
		local steps = steps_of(report)
		helpers.assert_eq(steps.idle_keystats_recovery.value, "running")
		helpers.assert_eq(steps.idle_cpu_percent.state, Report.STATE_FAIL)
	end)

	helpers.it("(idle-window-wakers) starts from a collected heap and names the timers that ran", function()
		local ports = idle_ports(90)
		local events = {}
		local cpu_ms = ports.cpu_ms
		ports.cpu_ms = function()
			events[#events + 1] = "cpu"
			return cpu_ms()
		end
		ports.collect_garbage = function() events[#events + 1] = "collect" end
		ports.begin_callback_accounting = function() events[#events + 1] = "begin" end
		ports.end_callback_accounting = function()
			events[#events + 1] = "end"
			return {
				{ site = "/Users/someone/ergopti/macos/keyboard/engine/runtime/watchers.lua:1201", count = 15, ms = 60.4 },
				{ site = "/Users/someone/ergopti/macos/diagnostics/engine/hid_diagnostic_mailbox.lua:271",
					count = 120, ms = 12.2 },
			}
		end
		local report = Report.new_report("idle_cost")
		Session.idle_cost(ports, report, function() end)
		local steps = steps_of(report)
		-- The field run's own garbage is collected before the CPU clock starts,
		-- and the accounting window closes before it stops.
		helpers.assert_eq(table.concat(events, ","), "collect,cpu,begin,end,cpu")
		helpers.assert_eq(steps.idle_timer_1.value, "watchers.lua:1201:15:60")
		helpers.assert_eq(steps.idle_timer_2.value, "hid_diagnostic_mailbox.lua:271:120:12")
		helpers.assert_eq(steps.idle_timer_3.value, "none")
		helpers.assert_eq(steps.idle_timer_callbacks.value, "135")
		helpers.assert_eq(steps.idle_timer_ms.value, "73")
		helpers.assert_eq(steps.idle_other_cpu_ms.value, "17")
		helpers.assert_true(steps.idle_pre_collect_ms ~= nil, "the collection's cost is reported")
		helpers.assert_eq(steps.idle_window_probes.value, "unreadable",
			"a keymap that is not loaded is said, not counted as zero")
	end)

	helpers.it("(idle-title-probe-2026-11-15) names what woke the window classification in the window", function()
		local ports = idle_ports(90)
		local snapshots = {
			{ probes = 7, retitle = 2, invalidations = { element = 1 } },
			{ probes = 10, retitle = 16, invalidations = { element = 2, app = 2 } },
		}
		ports.window_activity = function() return table.remove(snapshots, 1) end
		local report = Report.new_report("idle_cost")
		Session.idle_cost(ports, report, function() end)
		local steps = steps_of(report)
		helpers.assert_eq(steps.idle_window_probes.value, "3")
		helpers.assert_eq(steps.idle_window_wakers.value, "app:2+element:1+retitle:14")
		helpers.assert_eq(#snapshots, 0, "one snapshot opens the window and one closes it")
	end)

	helpers.it("names the boot's totals, and fails a boot that never completed", function()
		local report = Report.new_report("boot_cost")
		Session.boot_cost({ boot_facts = function()
			return { complete_ms = 2450.4, cpu_ms = 1800.2, slowest = { { name = "hotstrings", ms = 900.5 } } }
		end }, report, function() end)
		local steps = steps_of(report)
		helpers.assert_eq(steps.boot_complete_ms.value, "2450")
		helpers.assert_eq(steps.boot_slowest_stage_ms.value, "900")
		local unfinished = Report.new_report("boot_cost")
		Session.boot_cost({ boot_facts = function() return {} end }, unfinished, function() end)
		helpers.assert_eq(steps_of(unfinished).boot_complete_ms.state, Report.STATE_FAIL)
	end)

	helpers.it("names the dominant slow segment of the day log, through the awk summary", function()
		local summary = assert(Session.parse_slow_summary(
			"segment keymap.keydown 2 15.75 12.50\nsegment hotstrings.match 1 40.00 40.00\ningest 1 230\n"
				.. "stage ingest read\nforks ingest 0 0\nprefs 0 0\nprobe 0 0\ndiagnostics 0 0\n"
				.. "lease_bound 0\nearly_layout 0\ndb_locked 0\nshortcuts_unregistered 0\nshortcut_rebinds 0\n"))
		helpers.assert_eq(summary.segments[1].name, "hotstrings.match")
		helpers.assert_eq(summary.prefs.count, 0)
		helpers.assert_nil(Session.parse_slow_summary("segment x 1 1.00 1.00\n"), "a summary without its totals is refused")
		helpers.assert_nil(Session.parse_slow_summary("ingest 1 230\nprefs 0 0\nprobe 0 0\ndiagnostics 0 0\n"
			.. "lease_bound 0\nearly_layout 0\ndb_locked 0\nshortcuts_unregistered 0\nshortcut_rebinds 0\n"),
			"a kind seen without its stage line is refused")
		local report = Report.new_report("slow_lines")
		Session.slow_lines({
			today_log_path = function() return "/logs/today.log" end,
			exec = function(executable, args, _, callback)
				helpers.assert_eq(executable, "/usr/bin/awk")
				helpers.assert_eq(args[2], "/logs/today.log")
				callback(0, "segment keymap.keydown 2 15.75 12.50\ningest 3 230\nstage ingest read\nforks ingest 2 90\n"
					.. "prefs 1 88\nstage prefs write\nforks prefs 4 70\nprobe 1 400\nstage probe title\nforks probe 0 0\n"
					.. "diagnostics 2 230\nstage diagnostics system\nforks diagnostics 0 0\n"
					.. "phase menu_item.keyboard_layout 500.00\nphase menu_keyboard_layout.rows 300.50\n"
					.. "phase menu_keyboard_layout.sources 20.00\nlease_bound 2\nearly_layout 0\n"
					.. "db_locked 1\nshortcuts_unregistered 0\nshortcut_rebinds 3\n")
			end,
		}, report, function() end)
		local steps = steps_of(report)
		helpers.assert_eq(steps.slow_dominant.value, "keymap.keydown")
		helpers.assert_eq(steps.slow_ingest_ticks.value, "3:230")
		helpers.assert_eq(steps.slow_preferences_saves.value, "1:88")
		-- (main-thread-holds-field-decisions) each part waiting on field data has its deciding step.
		helpers.assert_eq(steps.slow_ingest_stage.value, "read")
		helpers.assert_eq(steps.slow_ingest_forks.value, "2:90")
		helpers.assert_eq(steps.slow_preferences_save_stage.value, "write")
		helpers.assert_eq(steps.slow_preferences_save_forks.value, "4:70")
		helpers.assert_eq(steps.slow_ignored_window_probes.value, "1:400")
		helpers.assert_eq(steps.slow_ignored_window_stage.value, "title")
		helpers.assert_eq(steps.slow_diagnostics.value, "2:230")
		helpers.assert_eq(steps.slow_diagnostics_collector.value, "system")
		helpers.assert_eq(steps.slow_hold_phase.value, "menu_item.keyboard_layout:500")
		helpers.assert_eq(steps.slow_layout_menu_phase.value, "menu_keyboard_layout.rows:300")
		helpers.assert_eq(steps.log_lease_bound_failures.state, Report.STATE_FAIL)
		helpers.assert_eq(steps.log_lease_bound_failures.value, "2")
		helpers.assert_eq(steps.log_layout_change_before_baseline.state, Report.STATE_PASS)
		-- The day log answers the Mac field report's [PHYS-M] lines (2026-10-30 21:01)
		helpers.assert_eq(steps.log_keystats_database_locked.state, Report.STATE_FAIL)
		helpers.assert_eq(steps.log_keystats_database_locked.value, "1")
		helpers.assert_eq(steps.log_shortcuts_still_unregistered.state, Report.STATE_PASS)
		helpers.assert_eq(steps.log_shortcut_rebind_retries.state, Report.STATE_INFO)
		helpers.assert_eq(steps.log_shortcut_rebind_retries.value, "3")
	end)

	helpers.it("the awk program reads the three line shapes the drivers write", function()
		local awk = io.open("/usr/bin/awk", "rb")
		if not awk then return end
		awk:close()
		local dir = os.tmpname()
		os.remove(dir)
		local log, program = dir .. ".log", dir .. ".awk"
		local function write(path, text)
			local handle = assert(io.open(path, "wb"))
			handle:write(text)
			handle:close()
		end
		write(program, Session.SLOW_LINES_AWK)
		write(log, table.concat({
			"10:00 [WARN] HotPath: Slow keymap.keydown: 12.50 ms own, 14.00 ms total, parent none (0 similar since the last line).",
			"10:01 [WARN] HotPath: Slow keymap.keydown: 3.25 ms own, 4.00 ms total, parent none (2 similar since the last line).",
			"10:02 [WARN] keystats: Slow ingest tick 230 ms (12 ms; entries=4 statements=9).",
			"10:03 [WARN] preferences: Slow preferences save 88 ms (prepare=1 write=80 ms; operations=2).",
			"10:03 [WARN] preferences: Slow preferences save 900 ms (prepare=300 write=600 ms; operations=1; "
				.. "prepare: snapshot=2 decode=5 models=0 sparse=280 wrap=1 rows=0 gestures=0 llm=0 shortcuts=0 "
				.. "hotstrings=12 ms; proposed=3; metadata_commands=4 in 590 ms; lua_heap=40->41 MB).",
			"10:02 [WARN] keystats: Slow ingest tick 340 ms (drain=1 foreign=0 outbox=2 read=40 build=3 apply=4 "
				.. "commit=5 append=280 notify=0 ms; append: write=270 ms; metadata_commands=2 in 260 ms; "
				.. "entries=4 statements=9).",
			"10:07 [WARN] layouts.engine.utils: Slow ignored-window probe 420 ms (frontmost=1 focused=400 title=19 ms).",
			"10:08 [INFO] healthcheck: The synchronous diagnostics took 230.6 ms, over the 5 ms budget; "
				.. "slowest: system=180.2 ms, layout=30.1 ms.",
			"10:09 [WARN] runtime: An hs.timer.doAfter callback (ui/menu/menu_builder.lua:12) held the main thread "
				.. "for 1200 ms; event taps, the Karabiner lease heartbeat and typed keys waited meanwhile. Phases "
				.. "inside the hold: menu_item.keyboard_layout=900.0 ms, menu_keyboard_layout.rows=700.5 ms. "
				.. "Lua heap 40->41 MB.",
			"10:10 [INFO] runtime: Main-thread hold of 300 ms in an hs.timer.doAfter callback (x.lua:1). Phases "
				.. "inside the hold: menu_keyboard_layout.sources=250.0 ms. Lua heap 40->40 MB.",
			"10:04 [ERROR] remap: Lease-bound input startup failed: lease-stopping.",
			"10:05 [INFO] remap.watchers: Layout poll detected change before its baseline: 'A' → 'B'.",
			"10:06 [INFO] remap.watchers: Layout poll detected change: 'B' → 'C'.",
			"10:07 [ERROR] keystats: Ingest batch rolled back: database is locked.",
			"10:08 [WARN] shortcuts: A refused shortcut may be held by a chord of the previous layout; "
				.. "rebinding every shortcut (retry 1).",
			"10:09 [WARN] shortcuts: Some shortcuts are still unregistered after 3 retries; the next "
				.. "keyboard-layout change retries them.",
		}, "\n") .. "\n")
		local pipe = assert(io.popen("/usr/bin/awk -f '" .. program .. "' '" .. log .. "'"))
		local output = pipe:read("*a")
		pipe:close()
		os.remove(log)
		os.remove(program)
		local summary = assert(Session.parse_slow_summary(output), "the awk summary does not parse: " .. output)
		helpers.assert_eq(summary.segments[1].name, "keymap.keydown")
		helpers.assert_eq(summary.segments[1].count, 2)
		helpers.assert_eq(summary.segments[1].worst_ms, 12.5)
		helpers.assert_eq(summary.prefs.count, 2)
		-- (main-thread-holds-field-decisions) the worst line of each kind names its largest stage.
		helpers.assert_eq(summary.prefs.worst_ms, 900)
		helpers.assert_eq(summary.prefs.stage, "write")
		helpers.assert_eq(summary.prefs.forks, 4)
		helpers.assert_eq(summary.prefs.fork_ms, 590)
		helpers.assert_eq(summary.ingest.worst_ms, 340)
		helpers.assert_eq(summary.ingest.stage, "append")
		helpers.assert_eq(summary.ingest.forks, 2)
		helpers.assert_eq(summary.probe.count, 1)
		helpers.assert_eq(summary.probe.stage, "focused")
		helpers.assert_eq(summary.diagnostics.worst_ms, 230)
		helpers.assert_eq(summary.diagnostics.stage, "system")
		helpers.assert_eq(summary.phases[1].name, "menu_item.keyboard_layout")
		helpers.assert_eq(summary.phases[2].name, "menu_keyboard_layout.rows")
		helpers.assert_eq(summary.phases[3].name, "menu_keyboard_layout.sources")
		helpers.assert_eq(summary.phases[3].ms, 250)
		helpers.assert_eq(summary.lease_bound, 1)
		helpers.assert_eq(summary.early_layout, 1, "only the change before the baseline is the misread")
		helpers.assert_eq(summary.db_locked, 1)
		helpers.assert_eq(summary.shortcuts_unregistered, 1)
		helpers.assert_eq(summary.shortcut_rebinds, 1)
	end)

	helpers.it("fails a FIFO the adapter opens, and removes its folder", function()
		local commands = {}
		local function ports(guarded)
			return {
				exec = function(executable, args, _, callback)
					commands[#commands + 1] = executable .. " " .. table.concat(args, " ")
					callback(0, "")
				end,
				after = function(_, callback) callback() end,
				fifo = function()
					return {
						dir = "/tmp/f",
						mode = function() return "present", "named pipe" end,
						exists = function() return true end,
						append = function() return not guarded end,
						write = function() return not guarded end,
					}
				end,
			}
		end
		local report = Report.new_report("fifo_safety")
		Session.fifo_safety(ports(true), report, function() end)
		local steps = steps_of(report)
		for _, id in ipairs({ "fifo_created", "fifo_mode", "fifo_exists", "fifo_append_refused", "fifo_write_refused",
			"fifo_kept", "fifo_cleanup" }) do
			helpers.assert_eq(steps[id].state, Report.STATE_PASS, id)
		end
		helpers.assert_eq(commands[#commands], "/bin/rm -rf /tmp/f")
		local regressed = Report.new_report("fifo_safety")
		Session.fifo_safety(ports(false), regressed, function() end)
		helpers.assert_eq(steps_of(regressed).fifo_append_refused.state, Report.STATE_FAIL)
		helpers.assert_eq(steps_of(regressed).fifo_write_refused.state, Report.STATE_FAIL)
	end)
end)
