--- tests/hardware/core/run_sqlite_calendar_split.lua
--- Real libc DST/calendar and SQLite public collectors with a declared Lua
--- wall-clock input seam. No SQLite/process/database/provider mocks or hardware claims.
local uv = require("luv")
local ffi = require("ffi")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
ffi.cdef("void tzset(void);")
-- POSIX rules require no installed timezone database. libc does all calendar
-- normalization; only the instant supplied to Lua's no-argument clock is owned.
assert(uv.os_setenv("TZ", "CET-1CEST,M3.5.0/2,M10.5.0/3"))
ffi.C.tzset()
local native_date, native_time = os.date, os.time
local root = assert(uv.fs_mkdtemp("/tmp/ergopti-calendar-split-XXXXXX"))
for _, name in ipairs({ "CONFIG", "DATA", "CACHE", "STATE" }) do
	assert(uv.os_setenv("XDG_" .. name .. "_HOME", root .. "/" .. name:lower()))
end
assert(uv.fs_mkdir(root .. "/config", 448))
local APP_FOLDER = require("core.fs.engine.app_dirs").linux.folder_name -- the application's XDG folder
assert(uv.fs_mkdir(root .. "/config/" .. APP_FOLDER, 448))
local config = assert(io.open(root .. "/config/" .. APP_FOLDER .. "/config.toml", "w"))
assert(config:write("[metrics]\nenabled = true\n") and config:close())
local Keystats = require("metrics.engine.keystats")
local Writer = require("tests.support.metrics.engine.storage.writer_rows").over(require("metrics.engine.journal.sqlite_writer"))
local Reader = require("metrics.engine.reader.sqlite_reader")
local Calendar = require("metrics.engine.calendar")
local Monotonic = require("core.logger.engine.monotonic")
local native_capture = Calendar.capture
local fixtures = {
	{ name = "25-hour DST end late evening", year = 2026, month = 10, day = 25, hour = 23, min = 30, previous = "2026-10-24" },
	{ name = "midnight after 23-hour DST start", year = 2026, month = 3, day = 30, hour = 0, min = 30, previous = "2026-03-29" },
	{ name = "DST end early morning", year = 2026, month = 10, day = 25, hour = 0, min = 30, previous = "2026-10-24" },
	{ name = "ordinary day", year = 2026, month = 10, day = 24, hour = 12, min = 30, previous = "2026-10-23" },
	{ name = "midnight after DST end", year = 2026, month = 10, day = 26, hour = 0, min = 5, previous = "2026-10-25" },
	{ name = "leap year boundary", year = 2024, month = 3, day = 1, hour = 0, min = 5, previous = "2024-02-29" },
	{ name = "year boundary", year = 2027, month = 1, day = 1, hour = 0, min = 5, previous = "2026-12-31" },
	{ name = "month boundary", year = 2026, month = 5, day = 1, hour = 23, min = 30, previous = "2026-04-30" },
}
local checks, failures = 0, 0
local function count_today(payload, token)
	local count = 0
	for _, grams in pairs(payload.today) do count = count + (grams.c[token] and grams.c[token].c or 0) end
	return count
end
for i, fixture in ipairs(fixtures) do
	checks = checks + 1
	local instant = native_time({ year = fixture.year, month = fixture.month, day = fixture.day, hour = fixture.hour, min = fixture.min, sec = 0 })
	os.date = function(format, timestamp) return native_date(format, timestamp or instant) end
	os.time = function(date) return date and native_time(date) or instant end
	-- Capture reads the native wall clock (uv.gettimeofday), not os.time, so the
	-- owned instant must reach the collector through its calendar observation.
	Calendar.capture = function()
		return { wall_ms = instant * 1000, mono_ms = math.floor(Monotonic.now_ms()),
			date = native_date("%Y-%m-%d", instant), ts = native_date("!%Y-%m-%d %H:%M:%S", instant) }
	end
	local path = root .. "/owned-" .. i .. ".sqlite"
	require("tests.support.core.sqlite_flush_native").close(Writer)
	local ok, err = xpcall(function()
		Keystats.init({ sqlite_path = path, log_dir = root .. "/logs" })
		assert(Keystats.is_enabled() and Writer.is_available())
		Keystats.record_synthetic_output("owned-calendar", "aa", "other", 1000)
		require("tests.support.core.sqlite_flush_native").flush(Keystats)
		local rows = assert(Writer.query_rows("SELECT date,app,c FROM ngram_chars WHERE token='a';"))
		assert(#rows == 1 and rows[1]:match("|2$"))
		assert(Writer.upsert_ngrams("owned-history", fixture.previous, "owned-calendar", { h = { c = 7 } }, "ngram_chars"))
		local before = table.concat(assert(Writer.query_rows("SELECT date,app,token,c FROM ngram_chars ORDER BY date,token;")), "\n")
		local revision = Writer.get_revision()
		for _, payload in ipairs({ Reader.read_range_split_today(path), Keystats.get_range_payload() }) do
			assert(payload.historical.c.a == nil, "today's persisted row duplicated into historical")
			assert(payload.historical.c.h and payload.historical.c.h.c == 7, "previous calendar day's persisted row omitted")
			assert(count_today(payload, "a") == 2 and count_today(payload, "h") == 0)
		end
		-- The dashboard's live refresh reads today alone and names its day (MET-10).
		local live = assert(Keystats.get_today_payload())
		assert(live.historical == nil, "the live refresh must not resend the history")
		assert(live.today_date == native_date("%Y-%m-%d", instant))
		assert(count_today(live, "a") == 2 and count_today(live, "h") == 0)
		assert(Writer.get_revision() == revision)
		assert(table.concat(assert(Writer.query_rows("SELECT date,app,token,c FROM ngram_chars ORDER BY date,token;")), "\n") == before)
		-- Its persisted part is kept per revision: unflushed text is layered on a
		-- copy, and the flush that persists it is neither lost nor counted twice.
		Keystats.record_synthetic_output("owned-calendar", "a", "other", 1000)
		assert(count_today(assert(Keystats.get_today_payload()), "a") == 3, "unflushed text reaches the refresh")
		assert(count_today(assert(Keystats.get_today_payload()), "a") == 3, "the kept rows are never mutated")
		require("tests.support.core.sqlite_flush_native").flush(Keystats)
		assert(count_today(assert(Keystats.get_today_payload()), "a") == 3, "a flush is read once, not added twice")
	end, debug.traceback)
	os.date, os.time, Calendar.capture = native_date, native_time, native_capture
	if ok then print("PASS " .. fixture.name) else
		failures = failures + 1
		io.stderr:write("FAIL " .. fixture.name .. ": " .. tostring(err) .. "\n")
	end
end
require("tests.support.core.sqlite_flush_native").close(Writer)
local function remove_owned(path)
	local stat = assert(uv.fs_lstat(path))
	if stat.type == "directory" then
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(path)) do remove_owned(path .. "/" .. name) end
		assert(uv.fs_rmdir(path))
	else assert(uv.fs_unlink(path)) end
end
remove_owned(root)
assert(checks == 8, "the native calendar split matrix must execute all eight controls")
print(string.format("Native SQLite calendar split with owned clock input: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
