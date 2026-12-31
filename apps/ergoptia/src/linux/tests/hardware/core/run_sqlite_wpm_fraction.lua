--- tests/hardware/core/run_sqlite_wpm_fraction.lua
--- ==============================================================================
--- MODULE: Native SQLite Fractional WPM Persistence
--- DESCRIPTION:
--- Exercises public collector and writer APIs using synthetic owned test text,
--- real sqlite3 processes, and a private database. Software entry calls do not
--- claim evdev injection or hardware observation. No database/process stubs.
--- ==============================================================================

--- Returns a typing time on the driver's own clock (ergopti_hotstrings passes
--- Monotonic.now_ms()). A fixed 1000 ms made the session tracker's verdict
--- depend on the host's uptime; one origin keeps the scripted gaps exact.
--- @param offset_ms number Scripted time of the keystroke.
--- @return number typed_ms
local typing_origin_ms
local function typed_at(offset_ms)
	typing_origin_ms = typing_origin_ms or math.floor(require("core.logger.engine.monotonic").now_ms()) - 10000
	return typing_origin_ms + offset_ms
end

local uv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
local root = assert(uv.fs_mkdtemp("/tmp/ergopti-sqlite-wpm-XXXXXX"))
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
local Metrics = require("metrics.engine.metrics")
local Json = require("core.text.engine.json")
local path = root .. "/metrics.sqlite"
local checks, failures = 0, 0

local function check(name, test)
	checks = checks + 1
	local ok, err = xpcall(test, debug.traceback)
	if ok then print("PASS " .. name) else
		failures = failures + 1
		io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
	end
end

local function unhex(value)
	return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function row_count()
	return tonumber(assert(Writer.query_rows("SELECT COUNT(*) FROM events_typing;"))[1])
end

Keystats.init({ sqlite_path = path, log_dir = root .. "/logs" })
assert(Keystats.is_enabled() and Writer.is_available())
Keystats.on_keydown("a", typed_at(1000), "owned-wpm")
Keystats.on_keydown("b", typed_at(2300), "owned-wpm")
require("tests.support.core.sqlite_flush_native").flush(Keystats)
local original = assert(Writer.query_rows("SELECT wpm,hex(text),hex(events_json) FROM events_typing;"))[1]

check("public collector flush preserves fractional event-derived WPM and raw bytes", function()
	assert(row_count() == 1)
	local rate, text, packed = original:match("^([^|]+)|([^|]+)|([^|]+)$")
	assert(unhex(text) == "ab")
	local events = assert(Json.decode(unhex(packed)))
	assert(#events == 2 and events[1][1] == "a" and events[2][1] == "b")
	assert(events[1][2] == 0 and events[2][2] == 1300)
	local expected = Metrics.compute_wpm_from_events(#events, events[1][2] + events[2][2])
	assert(math.abs(tonumber(rate) - expected) < 1e-12, "fractional WPM was truncated")
end)

check("second collector flush cannot duplicate the accepted raw batch", function()
	require("tests.support.core.sqlite_flush_native").flush(Keystats)
	assert(row_count() == 1)
	assert(Writer.query_rows("SELECT wpm,hex(text),hex(events_json) FROM events_typing;")[1] == original)
end)

local fixtures = {
	{ 0.125, 0.125 }, { "2.75", 2.75 }, { 60, 60 }, { 0, 0 },
	{ "not numeric", 0 }, { 123456789.125, 123456789.125 }, { -0.125, -0.125 },
}
for index, fixture in ipairs(fixtures) do
	check("native writer retains admitted WPM control " .. index, function()
		assert(Writer.insert_typing_events("owned", {
			{ app = "owned-control-" .. index, text = "owned é", events_json = "[]", wpm = fixture[1] },
		}))
		local stored = assert(Writer.query_rows("SELECT wpm FROM events_typing WHERE app='owned-control-" .. index .. "';"))[1]
		assert(tonumber(stored) == fixture[2], "finite native scalar changed: " .. stored)
	end)
end

for _, nonfinite in ipairs({ math.huge, -math.huge, 0 / 0 }) do
	check("nonfinite " .. tostring(nonfinite) .. " is refused without raw-row mutation", function()
		local before = table.concat(assert(Writer.query_rows("SELECT id,wpm,hex(text),hex(events_json) FROM events_typing ORDER BY id;")), "\n")
		assert(Writer.insert_typing_events("owned", {
			{ app = "owned-invalid", text = "owned", events_json = "[]", wpm = nonfinite },
		}) == false, "nonfinite native WPM was acknowledged")
		assert(table.concat(assert(Writer.query_rows("SELECT id,wpm,hex(text),hex(events_json) FROM events_typing ORDER BY id;")), "\n") == before)
	end)
end

-- The other raw families render through the same catalogue: a row it cannot
-- render must come back as a false receipt, never as a raised Lua error.
local function count_of(table_name)
	return tonumber(assert(Writer.query_rows("SELECT COUNT(*) FROM " .. table_name .. ";"))[1])
end
check("(raw-batch-render-refusal) an unrenderable app switch is a false receipt", function()
	local before = count_of("events_app_switch")
	local accepted = Writer.insert_app_switch_events("owned", {
		{ ts = "2026-10-30 10:00:00", date = "2026-10-30", prev_app = "a", next_app = "b", duration_ms = math.huge },
	})
	assert(accepted == false, "a non-finite duration was acknowledged")
	assert(count_of("events_app_switch") == before)
end)
check("(raw-batch-render-refusal) the writer stays usable after a refused batch", function()
	local before = row_count()
	assert(Writer.insert_typing_events("owned", { { app = "owned-after", text = "owned", events_json = "[]", wpm = 3.5 } }))
	assert(row_count() == before + 1)
end)

check("actual native trigger refusal preserves accepted rows and healthy retry", function()
	local before = row_count()
	assert(Writer.exec_sql("CREATE TRIGGER owned_refusal BEFORE INSERT ON events_typing BEGIN SELECT RAISE(ABORT,'owned refusal'); END;"))
	local batch = { { app = "owned-retry", text = "owned", events_json = "[]", wpm = 10.25 } }
	assert(Writer.insert_typing_events("owned", batch) == false and row_count() == before)
	assert(Writer.exec_sql("DROP TRIGGER owned_refusal;"))
	assert(Writer.insert_typing_events("owned", batch) and row_count() == before + 1)
	assert(tonumber(Writer.query_rows("SELECT wpm FROM events_typing WHERE app='owned-retry';")[1]) == 10.25)
end)

require("tests.support.core.sqlite_flush_native").close(Writer)
local function remove_owned(file_path)
	local stat = assert(uv.fs_lstat(file_path))
	if stat.type == "directory" then
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(file_path)) do remove_owned(file_path .. "/" .. name) end
		assert(uv.fs_rmdir(file_path))
	else assert(uv.fs_unlink(file_path)) end
end
remove_owned(root)
print(string.format("Native SQLite fractional WPM: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
