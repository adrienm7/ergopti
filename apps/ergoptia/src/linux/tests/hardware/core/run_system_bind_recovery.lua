--- tests/hardware/core/run_system_bind_recovery.lua
--- ==============================================================================
--- MODULE: Native System Metrics First-Bind Recovery
--- DESCRIPTION:
--- Samples the actual machine while the intended database path is refused,
--- then merges that retained history with a real preexisting SQLite baseline.
--- No clock, filesystem, sensor or database API is replaced; only the wait between
--- two samples is shortened, which cost each suite 30 s of sleep.
--- ==============================================================================

local root = assert(arg[1])
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. root .. "/../common/?.lua;"
	.. root .. "/../common/?/init.lua;" .. package.path
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
local uv = require("luv")
local Fixture = require("tests.support.metrics.native_fixture")
local Preferences = require("tests.support.metrics.preferences_fixture")
local dir = assert(uv.fs_mkdtemp(assert(uv.os_tmpdir()) .. "/system-bind-recovery-XXXXXX"))
local database = dir .. "/metrics.sqlite"
-- A private ledger folder: the baseline below is written for the device this
-- host registers in SQLite, and a ledger identity an earlier suite left in the
-- shared <config>/metrics would bind the collector to that other device.
local metrics_dir = dir .. "/metrics"
assert(uv.fs_mkdir(database, 448))

--- The sampling interval of this process: long enough for elapsed time to be counted.
local FIXTURE_INTERVAL_MS = 300

--- Shortens the sampler's own interval, which every one of its functions shares.
--- @param system table The system metrics module.
local function shorten_interval(system)
	assert(debug.setupvalue(system._sample_interval_ms, 1, FIXTURE_INTERVAL_MS) == "SAMPLE_INTERVAL_MS",
		"the sampler keeps its interval elsewhere")
end

local ok, failure = xpcall(function()
	Preferences.with(function()
		Fixture.with(function(k)
			k.init({ sqlite_path = database, log_dir = dir, metrics_dir = metrics_dir })
			local writer = require("tests.support.metrics.engine.storage.writer_rows").over(require("metrics.engine.journal.sqlite_writer"))
			assert(not writer.is_available(), "an actual directory must refuse database admission")
			local system = require("metrics.engine.system.metrics")
			shorten_interval(system)
			assert(system.sample())
			local started = uv.hrtime()
			uv.sleep(system._sample_interval_ms() + 100)
			local current = assert(system.sample())
			-- Unlocked time is no field of its own (awake_ms is keep-awake time,
			-- KMD-3): the genuine elapsed interval is credited as one session.
			assert(system.record_awake_session((uv.hrtime() - started) / 1e6))
			local before, total = system.snapshot().values, 0
			for _, day in pairs(before) do total = total + day.awake_ms + day.locked_ms + day.sleep_ms end
			assert(total >= system._sample_interval_ms(), "the fixture must capture genuine elapsed machine time")
			assert(uv.fs_rmdir(database))
			assert(writer.open_db(database))
			local hostname = assert(uv.os_gethostname()):gsub("%s+", "")
			local device = "linux-" .. hostname
			assert(writer.register_device(device, hostname, "linux", "", hostname))
			-- A store already on the keep-awake definition: its baseline is no
			-- sampled uptime for the KMD-3 migration to clear.
			assert(writer.ensure_awake_definition(device, current.date))
			local baseline = 4000
			assert(writer.upsert_system_day(device, { date = current.date, awake_ms = baseline }))
			writer.close_db()
			k.init({ sqlite_path = database, log_dir = dir, metrics_dir = metrics_dir })
			assert(writer.is_available() and writer.get_db_path() == database)
			local after = system.snapshot().values
			for date, day in pairs(before) do
				assert(after[date], "first binding discarded a captured calendar day")
				local expected = day.awake_ms + (date == current.date and baseline or 0)
				assert(after[date].awake_ms == expected, "first binding must merge retained deltas and persisted baseline once")
				assert(after[date].locked_ms == day.locked_ms and after[date].sleep_ms == day.sleep_ms)
			end
			assert(system.current() == system.snapshot().owners[current.date], "current day must retain the merged owner")
			Fixture.flush(k)
			local rows = assert(writer.query_rows("SELECT SUM(awake_ms+locked_ms+sleep_ms) FROM agg_system_day;"))
			assert(tonumber(rows[1]) == total + baseline, "the actual SQLite row must retain every captured elapsed interval")
			print("Native system binding recovery: captured_ms=" .. total .. "; persisted_ms=" .. rows[1] .. "; no failures")
		end)
	end)
end, debug.traceback)
--- Removes a folder this fixture created, the ledger's nested folders included.
--- @param path string
local function remove_tree(path)
	for name in uv.fs_scandir_next, assert(uv.fs_scandir(path)) do
		local child = path .. "/" .. name
		if uv.fs_lstat(child).type == "directory" then remove_tree(child) else assert(uv.fs_unlink(child)) end
	end
	assert(uv.fs_rmdir(path))
end
remove_tree(dir)
assert(ok, failure)
