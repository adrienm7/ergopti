--- tests/hardware/core/run_sqlite_event_id_cursor_receipts.lua
--- ==============================================================================
--- MODULE: Native Linux SQLite Event ID Cursor Receipts
--- DESCRIPTION:
--- Actual collector flushes refuse invalid or exhausted SQLite cursor text and
--- retain pending typing for recovery. Leading-zero legacy values and exact
--- Lua integer boundaries retain their native IDs without rounded arithmetic.
--- All profiles/databases are owned; no database or process adapter is mocked.
--- ==============================================================================

local uv = require("luv")
local root = assert(uv.fs_mkdtemp("/tmp/ergopti-event-cursor-receipts-XXXXXX"))
for _, name in ipairs({ "CONFIG", "DATA", "CACHE", "STATE" }) do
	assert(uv.os_setenv("XDG_" .. name .. "_HOME", root .. "/" .. name:lower()))
end
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
assert(uv.fs_mkdir(root .. "/config", 448))
local APP_FOLDER = require("core.fs.engine.app_dirs").linux.folder_name -- the application's XDG folder
assert(uv.fs_mkdir(root .. "/config/" .. APP_FOLDER, 448))
local config = assert(io.open(root .. "/config/" .. APP_FOLDER .. "/config.toml", "w"))
assert(config:write("[metrics]\nenabled = true\n") and config:close())
local Keystats = require("metrics.engine.keystats")
local Writer = require("metrics.engine.journal.sqlite_writer")
local Monotonic = require("core.logger.engine.monotonic")
local SESSION_TIMEOUT_MS = require("core.timing.engine.timings").ms("keystats", "session_timeout_ms")
local checks, failures = 0, 0
local serial = 0
local function check(name, test)
	checks = checks + 1
	local ok, err = xpcall(test, debug.traceback)
	if ok then print("PASS " .. name) else
		failures = failures + 1
		io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
	end
end
--- Flushes pending rows and waits until no native SQLite work remains owned.
--- @param purpose string What the settled writer must precede.
local function await_flush_settled(purpose)
	local deadline = uv.hrtime() + 10 * 1e9
	Keystats.flush()
	while (Keystats.has_flush_debt() or Keystats.is_flush_pending()) and uv.hrtime() < deadline do
		uv.run("nowait")
		Keystats.pump_flush()
		uv.sleep(1)
	end
	assert(not Keystats.has_flush_debt(), "the flush must settle before " .. purpose)
end
local function fresh(cursor)
	-- The previous case's rows belong to its own database: drain them there
	-- before the writer moves, so none lands in the new database before the
	-- cursor exists and the case sees a foreign low ID.
	if serial > 0 then await_flush_settled("the database changes") end
	require("tests.support.core.sqlite_flush_native").close(Writer)
	serial = serial + 1
	Keystats.init({ sqlite_path = root .. "/metrics-" .. serial .. ".sqlite", log_dir = root .. "/logs" })
	assert(Keystats.is_enabled())
	assert(Writer.set_meta("linux_next_event_id", cursor))
end
local function number(sql)
	return tonumber(assert(Writer.query_rows(sql))[1])
end
local function hex(text)
	return (text:gsub(".", function(byte) return string.format("%02X", byte:byte()) end))
end
local invalid = {
	{ "nonnumeric", "oops" }, { "empty", "" }, { "zero", "0" }, { "negative", "-7" },
	{ "numeric prefix", "12oops" }, { "embedded NUL", "41\0oops" }, { "fraction", "1.5" }, { "exponent", "1e3" },
	{ "hexadecimal", "0x29" }, { "whitespace", " " },
	{ "exhausted exact Lua cursor", "9007199254740991" },
	{ "inexact Lua cursor", "9007199254740993" },
	{ "native integer ceiling", "9223372036854775807" },
	{ "native integer overflow", "9223372036854775808" },
}
for _, item in ipairs(invalid) do
	fresh(item[2])
	-- The session tracker measures silence on the monotonic clock the driver
	-- passes here. A key older than the session timeout makes every case open and
	-- end its own session, whatever the host's uptime and whatever the previous
	-- case typed; a key typed now would continue that case's session instead and
	-- leave this one without any session row.
	Keystats.on_keydown("a", math.floor(Monotonic.now_ms()) - SESSION_TIMEOUT_MS - 1, "owned-cursor-app")
	require("tests.support.core.sqlite_flush_native").flush(Keystats)
	require("tests.support.core.sqlite_flush_native").flush(Keystats)
	check("native " .. item[1] .. " cursor refuses without mutation", function()
		assert(assert(Writer.query_rows("SELECT hex(value) FROM meta WHERE key='linux_next_event_id';"))[1] == hex(item[2]),
			"invalid or exhausted cursor was rewritten")
		assert(number("SELECT count(*) FROM events_typing;") == 0, "invalid cursor acknowledged raw typing")
		assert(number("SELECT count(*) FROM ngram_chars;") == 0, "refused raw stream acquired derived metrics")
	end)
	assert(require("tests.support.core.sqlite_flush_native").control(Writer, "UPDATE meta SET value='41' WHERE key='linux_next_event_id';"))
	require("tests.support.core.sqlite_flush_native").flush(Keystats)
	require("tests.support.core.sqlite_flush_native").flush(Keystats)
	check("native " .. item[1] .. " cursor recovery retains pending typing once", function()
		local rows = assert(Writer.query_rows("SELECT id,text FROM events_typing ORDER BY id;"))
		assert(#rows == 1 and rows[1] == "41|a", "refusal consumed pending typing or acknowledged an unusable ID")
		-- The retained stream also carries the typing session's start and end
		-- rows, which take the next IDs of the same reserved range: the typing
		-- row keeps 41 and no ID is skipped or reissued.
		local sessions = number("SELECT count(*) FROM events_session;")
		assert(sessions >= 1 and number("SELECT min(id) FROM events_session;") == 42)
		assert(number("SELECT max(id) FROM events_session;") == 41 + sessions)
		assert(Writer.get_meta("linux_next_event_id") == tostring(42 + sessions))
		assert(number("SELECT c FROM ngram_chars WHERE token='a';") == 1)
	end)
end
for _, cursor in ipairs({ "41", "00041", " 00041 " }) do
	fresh(cursor)
	check("native positive serialized cursor " .. cursor .. " retains its exact ID", function()
		assert(Writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" } }))
		local rows = assert(Writer.query_rows("SELECT id,text FROM events_typing;"))
		assert(#rows == 1 and rows[1] == "41|a")
		assert(Writer.get_meta("linux_next_event_id") == "42")
	end)
end
fresh("9007199254740989")
check("native exact-boundary batch allocates every ID without rounded arithmetic", function()
	assert(Writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" }, { app = "owned-app", text = "b" } }))
	local rows = assert(Writer.query_rows("SELECT id,text FROM events_typing ORDER BY id;"))
	assert(table.concat(rows, ",") == "9007199254740989|a,9007199254740990|b")
	assert(Writer.get_meta("linux_next_event_id") == "9007199254740991")
end)
check("native exact-boundary exhaustion refuses the next ID without changing accepted rows", function()
	assert(Writer.insert_typing_events("owned-device", { { app = "owned-app", text = "c" } }) == false)
	assert(Writer.get_meta("linux_next_event_id") == "9007199254740991")
	assert(number("SELECT count(*) FROM events_typing;") == 2)
end)
fresh("9007199254740990")
check("native addition beyond the exact bound refuses the entire requested range", function()
	assert(Writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" }, { app = "owned-app", text = "b" } }) == false)
	assert(Writer.get_meta("linux_next_event_id") == "9007199254740990")
	assert(number("SELECT count(*) FROM events_typing;") == 0)
end)

require("tests.support.core.sqlite_flush_native").close(Writer)
local function remove_owned_tree(path)
	local attributes = assert(uv.fs_lstat(path))
	if attributes.type == "directory" then
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(path)) do remove_owned_tree(path .. "/" .. name) end
		assert(uv.fs_rmdir(path))
	else
		assert(uv.fs_unlink(path))
	end
end
remove_owned_tree(root)
print(string.format("Native SQLite event ID cursor receipts: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
