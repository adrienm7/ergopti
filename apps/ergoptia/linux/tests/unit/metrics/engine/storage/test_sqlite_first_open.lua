--- tests/unit/metrics/engine/storage/test_sqlite_first_open.lua

--- ==============================================================================
--- MODULE: The Metrics Database On A First Start
--- DESCRIPTION:
--- The schema sets "PRAGMA journal_mode = DELETE", which the sqlite3 CLI
--- answers by printing "delete". The writer read any output as an error, so
--- every first start logged "SQLite error: delete", dropped the database and
--- kept the session's metrics in a JSON file the metrics windows never read.
--- Runs against the real sqlite3 CLI when it is installed (CI installs it).
--- ==============================================================================

local helpers = require("tests.helpers")
-- Each ABI job must replay its actual interpreter; distribution package names differ.
local runtime = assert(require("core.process.interpreter").from_arguments(arg), "native fixtures require interpreter launch metadata")

--- Replays a native fixture with only its own interpreter ABI's provider paths.
--- The no-luv contract intentionally keeps its separate provider-free launcher.
--- @param interpreter string Actual native child interpreter.
--- @param same_abi boolean Whether the parent can lend its native search path.
--- @return string command Shell-quoted executable with admitted environment.
local function native_fixture_command(interpreter, same_abi)
	local quote = require("core.text.engine.utils_core").shell_quote
	local provider = same_abi and (" LUA_CPATH=" .. quote(package.cpath)) or ""
	return "env -u XDG_RUNTIME_DIR -u TMPDIR -u LUA_PATH -u LUA_CPATH" .. provider .. " " .. quote(interpreter) .. " "
end

local HAS_SQLITE = (function()
	local status = os.execute("command -v sqlite3 >/dev/null 2>&1")
	return status == true or status == 0
end)()

helpers.describe("sqlite_writer: bootstrapping a new database", function()
	helpers.it("sqlite-private-identities: preserves unit spacing across native ABI boundaries", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_sqlite_private_identities.lua"
		local status = os.execute(native_fixture_command(runtime, true) .. quote(fixture) .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "private inode identity precision failed in " .. runtime)
	end)

	helpers.it("sqlite-private-no-luv: preserves the genuine synchronous FFI contract", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		-- The child removes lfs together with luv. Absolute loader coordinates
		-- preserve canonical constructor admission without a native cwd module.
		if root:sub(1, 1) ~= "/" then root = assert(require("core.fs.engine.paths").current_directory()) .. "/" .. root end
		local fixture = root .. "/tests/hardware/core/run_sqlite_private_no_luv.lua"
		local status = os.execute("env -u LUA_PATH " .. quote(runtime) .. " " .. quote(fixture) .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "public SQLite descriptor contract failed in " .. runtime)
	end)

	helpers.it("sqlite-private-native-files: retains private bytes under both ambient masks", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_sqlite_private_files.lua"
		-- Default Integration sessions may omit TMPDIR; libuv owns temp resolution.
		for _, mask in ipairs({ "022", "077" }) do
			local command = "umask " .. mask .. "; exec " .. native_fixture_command(runtime, true) .. quote(fixture) .. " " .. quote(root)
			local status = os.execute(command)
			helpers.assert_true(status == true or status == 0, "native SQLite privacy failed under umask " .. mask)
		end
		local status = os.execute(native_fixture_command(runtime, true) .. quote(fixture) .. " " .. quote(root) .. " close-refusal")
		helpers.assert_true(status == true or status == 0, "terminal private-file close debt must retain exact native authority")
	end)

	helpers.it("system-unbound-native-recovery: retains actual samples across first successful database binding", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_system_bind_recovery.lua"
		local native_runtime = rawget(_G, "jit") and runtime or "luajit"
		local status = os.execute(native_fixture_command(native_runtime, rawget(_G, "jit") ~= nil)
			.. quote(fixture) .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "same-path native recovery must preserve captured system history")
	end)


	helpers.it("refuses special native startup sources without blocking (sqlite-native-file-admission)", function()
		local fixture = helpers.driver_root() .. "/tests/hardware/core/test_sqlite_file_admission.py"
		local quote = require("core.text.engine.utils_core").shell_quote
		-- Lend this provider only to the exact interpreter that admitted it.
		local status = os.execute("python3 " .. quote(fixture) .. " " .. quote("--runtime=" .. runtime)
			.. " " .. quote("--cpath=" .. package.cpath))
		helpers.assert_true(status == 0 or status == true, "Native SQLite file admission must refuse without hanging")
	end)

	for _, fault in ipairs({ "seek", "close" }) do
		helpers.it("refuses an unacknowledged database probe " .. fault .. " (sqlite-native-file-admission)", function()
			local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
			local reader = require("core.fs.engine.regular_file_reader")
			local original = reader.open
			local path = os.tmpname()
			local seeks, closes = 0, 0
			reader.open = function(candidate)
				if candidate ~= path then return original(candidate) end
				return {
					seek = function()
						seeks = seeks + 1
						if fault == "seek" then return nil, "seek refused" end
						return 0
					end,
					close = function()
						closes = closes + 1
						if fault == "close" then return nil, "close refused" end
						return true
					end,
				}
			end
			local ok, failure = xpcall(function()
				helpers.assert_eq(writer.open_db(path), false, "a failed probe must not authorize bootstrap")
				helpers.assert_eq(seeks, 1)
				helpers.assert_eq(closes, 1, "a failed seek must still close its exact stream")
				helpers.assert_nil(writer.get_db_path())
				helpers.assert_eq(writer.is_available(), false)
				reader.open = original
				helpers.assert_true(writer.open_db(path), "the same empty file must admit a healthy retry")
			end, debug.traceback)
			reader.open = original
			writer.close_db()
			os.remove(path)
			if not ok then error(failure, 0) end
		end)
	end

	for _, phase in ipairs({ "initial", "reopen", "registry" }) do
		helpers.it("releases failed " .. phase .. " bootstrap admission before a new store (sqlite-failed-open-state)", function()
			local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
			local control = helpers.load_module("metrics.engine.journal.sqlite_writer")
			local paths = require("core.fs.engine.paths")
			local shared = paths.shared
			local root = os.tmpname()
			os.remove(root)
			local quote = require("core.text.engine.utils_core").shell_quote
			local made = os.execute(helpers.program("mkdir") .. " -p " .. quote(root))
			helpers.assert_true(made == true or made == 0)
			local original, replacement = root .. "/original.sqlite", root .. "/replacement.sqlite"
			local bad_catalogue = root .. "/invalid.json"
			local file = assert(io.open(bad_catalogue, "w"))
			assert(file:write("{}") and file:close())
			local ok, failure = xpcall(function()
				if phase == "reopen" then
					helpers.assert_true(writer.open_db(original))
					helpers.assert_true(writer.exec_sql("CREATE TABLE owned_original (value TEXT); INSERT INTO owned_original VALUES ('preserved');"))
				elseif phase == "registry" then
					helpers.assert_true(control.open_db(original))
					helpers.assert_true(control.exec_sql("DROP TABLE devices; CREATE TABLE devices (device_id TEXT PRIMARY KEY);"))
					control.close_db()
				end
				if phase ~= "registry" then
					paths.shared = function(relative)
						if relative == "layouts/data/keycodes/metrics_media_keys.json" then return bad_catalogue end
						return shared(relative)
					end
				end
				helpers.assert_eq(writer.open_db(original), false, "the real native startup must reject its invalid resource")
				helpers.assert_nil(writer.get_db_path())
				helpers.assert_eq(writer.is_available(), false)
				paths.shared = shared
				if phase == "reopen" then
					helpers.assert_true(control.open_db(original))
					helpers.assert_eq(control.query_rows("SELECT value FROM owned_original;")[1], "preserved")
					control.close_db()
				end
				helpers.assert_true(control.open_db(root .. "/healthy-control.sqlite"), "native prerequisites must remain healthy")
				control.close_db()
				helpers.assert_true(writer.open_db(replacement), "a refused open must not reuse another store's bootstrap admission")
				helpers.assert_true(writer.exec_sql("CREATE TABLE owned_retry (value TEXT); INSERT INTO owned_retry VALUES ('retained');"))
				helpers.assert_eq(writer.query_rows("SELECT value FROM owned_retry;")[1], "retained")
			end, debug.traceback)
			paths.shared = shared
			writer.close_db()
			control.close_db()
			os.execute(helpers.program("rm") .. " -rf " .. quote(root))
			if not ok then error(failure, 0) end
		end)
	end

	for _, mode in ipairs({ "encrypt", "decrypt" }) do
		helpers.it("resumes accepted " .. mode .. " migration before its first slice (migration-before-first-slice)", function()
			local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
			local previous_migration = package.loaded["metrics.engine.privacy.text_migration"]
			local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
			local migration = helpers.load_module("metrics.engine.privacy.text_migration")
			local path = os.tmpname()
			local ok, failure = xpcall(function()
				helpers.assert_true(writer.open_db(path))
				helpers.assert_true(writer.exec_sql("INSERT INTO events_typing "
					.. "(device_id,id,ts,date,app,is_fullscreen,in_meeting,mouse_clicks,mouse_scrolls,mouse_distance_px,text,events_json) "
					.. "VALUES ('owned-device',1,'2026-10-25 12:00:00','2026-10-25','owned-app',0,0,0,0,0,'not-converted','[]');"))
				helpers.assert_true(migration.start(mode, "owned-device"))
				-- Rebuild the actual runner before any periodic pump, as a daemon
				-- restart does. The same native database is its only durable state.
				migration._set_backend(nil)
				helpers.assert_true(migration.resume(mode, "owned-device"), "an acknowledged pass must survive a restart before its first slice")
				helpers.assert_eq(migration.get_progress().cursor, 0)
				helpers.assert_eq(writer.query_rows("SELECT text FROM events_typing;")[1], "not-converted")
			end, debug.traceback)
			migration.cancel()
			writer.close_db()
			package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
			package.loaded["metrics.engine.privacy.text_migration"] = previous_migration
			os.remove(path)
			if not ok then error(failure, 0) end
		end)
	end

	for _, mode in ipairs({ "encrypt", "decrypt" }) do
		helpers.it("refuses accepted " .. mode .. " migration without its first cursor receipt (migration-start-write-refusal)", function()
			local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
			local previous_migration = package.loaded["metrics.engine.privacy.text_migration"]
			local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
			local migration = helpers.load_module("metrics.engine.privacy.text_migration")
			local key = require("metrics.engine.privacy.text_migration_runner").CURSOR_META_KEY
			local path = os.tmpname()
			local ok, failure = xpcall(function()
				helpers.assert_true(writer.open_db(path))
				helpers.assert_true(writer.exec_sql("CREATE TRIGGER owned_cursor_refusal BEFORE INSERT ON meta "
					.. "WHEN NEW.key='" .. key .. "' BEGIN SELECT RAISE(FAIL,'owned refusal'); END;"))
				helpers.assert_eq(migration.start(mode, "owned-device"), false, "native cursor refusal must reject acceptance")
				helpers.assert_eq(migration.is_running(), false)
				helpers.assert_nil(writer.get_meta(key))
				helpers.assert_true(writer.exec_sql("DROP TRIGGER owned_cursor_refusal;"))
				helpers.assert_true(migration.start(mode, "owned-device"))
				helpers.assert_eq(writer.get_meta(key), mode .. ":0", "a healthy retry must durably own its first slice")
			end, debug.traceback)
			migration.cancel()
			writer.close_db()
			package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
			package.loaded["metrics.engine.privacy.text_migration"] = previous_migration
			os.remove(path)
			if not ok then error(failure, 0) end
		end)
	end

	helpers.it("keeps published encryption posture while refusing historical work (migration-public-consumer)", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_text_migration_consumer.lua"
		-- Reuse admitted JIT providers; a stock-Lua parent cannot export its ABI.
		local status = os.execute(native_fixture_command(rawget(_G, "jit") and runtime or "luajit", rawget(_G, "jit") ~= nil) .. quote(fixture) .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "native settings posture and migration acceptance must remain distinct")
	end)

	helpers.it("retains capture days through native receipts and DST (sqlite-capture-calendar)", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/metrics/run_calendar.lua"
		local status = os.execute("TZ=Europe/Paris " .. native_fixture_command(rawget(_G, "jit") and runtime or "luajit", rawget(_G, "jit") ~= nil) .. quote(fixture) .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "native calendar sources must survive delayed persistence")
	end)

	helpers.it("admits raw system transitions at capture time (system-event-capture-policy)", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_system_event_capture.lua"
		local receipt = os.tmpname()
		local status = os.execute(native_fixture_command(rawget(_G, "jit") and runtime or "luajit", rawget(_G, "jit") ~= nil) .. quote(fixture) .. " " .. quote(root) .. " " .. quote(receipt))
		os.remove(receipt)
		helpers.assert_true(status == true or status == 0, "capture admission must preserve permitted raw events and independent machine aggregates")
	end)

	helpers.it("system-capture-integer-origin: fractional raw clocks preserve canonical native aggregates", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_system_event_capture_origin.lua"
		local receipt = os.tmpname()
		local status = os.execute(native_fixture_command(rawget(_G, "jit") and runtime or "luajit", rawget(_G, "jit") ~= nil)
			.. quote(fixture) .. " " .. quote(root) .. " " .. quote(receipt))
		os.remove(receipt)
		helpers.assert_true(status == true or status == 0,
			"the real Calendar origin must preserve exact COMMIT, privacy and system aggregate assertions")
	end)

	-- The fixture's sample gaps last minutes: started at 23:59:26 (a CI run at that
	-- time), a gap crossed midnight and the day read back held 86000 of its
	-- 120000 ms of sleep (system-capture-before-midnight).
	helpers.it("system-capture-before-midnight: the capture fixture keeps its gaps inside one local day", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/core/run_system_event_capture.lua"
		local receipt = os.tmpname()
		local today = os.date("*t")
		local before_midnight = os.time({ year = today.year, month = today.month, day = today.day, hour = 23, min = 59, sec = 26 })
		local status = os.execute("ERGOPTI_FIXTURE_WALL_S=" .. before_midnight .. " "
			.. native_fixture_command(rawget(_G, "jit") and runtime or "luajit", rawget(_G, "jit") ~= nil)
			.. quote(fixture) .. " " .. quote(root) .. " " .. quote(receipt))
		os.remove(receipt)
		helpers.assert_true(status == true or status == 0,
			"a run started just before midnight must keep every committed sleep interval on one day")
	end)

	helpers.it("retains the actual physical family at input capture (layout-capture-context)", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/metrics/run_layout_capture.lua"
		local receipt = os.tmpname()
		local status = os.execute(native_fixture_command(rawget(_G, "jit") and runtime or "luajit", rawget(_G, "jit") ~= nil) .. quote(fixture) .. " " .. quote(root) .. " " .. quote(receipt))
		os.remove(receipt)
		helpers.assert_true(status == true or status == 0, "captured layout and finger context must survive later provider publication")
	end)

	helpers.it("opens a fresh database and creates the schema", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/metrics.sqlite"
		local opened = writer.open_db(path)
		if not HAS_SQLITE then
			helpers.assert_true(not opened, "without sqlite3 the writer refuses, it does not pretend")
			return
		end
		helpers.assert_true(opened, "the first open succeeds")
		helpers.assert_true(writer.is_available())
		local pipe = io.popen("sqlite3 '" .. path .. "' \"SELECT count(*) FROM sqlite_master WHERE type='table';\"")
		local tables = tonumber(pipe:read("*l"))
		pipe:close()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		helpers.assert_true(tables and tables > 5, "the schema's tables exist: " .. tostring(tables))
	end)

	helpers.it("reopens the canonical Linux schema without rebuilding the device registry", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/metrics.sqlite"
		local opened = writer.open_db(path)
		if not HAS_SQLITE then
			helpers.assert_eq(opened, false, "without sqlite3 opening must be refused")
			return
		end
		local ok, failure = xpcall(function()
			helpers.assert_true(opened, "native schema must bootstrap")
			local before = assert(writer.query_rows("PRAGMA schema_version;"))[1]
			writer.close_db()
			helpers.assert_true(writer.open_db(path), "existing Linux schema must reopen")
			local after = assert(writer.query_rows("PRAGMA schema_version;"))[1]
			helpers.assert_eq(after, before, "opening a current registry must not execute schema migrations")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	-- Each sqlite3 call is a shell and a process, about 4 ms of every boot. The
	-- open read the registry and the raw tables' UTC column in two of them and
	-- created the existing folder through a third (keystats-open-processes).
	helpers.it("keystats-open-processes: reopens a current store with one probe, one schema write and no mkdir", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/metrics.sqlite"
		local opened = writer.open_db(path)
		if not HAS_SQLITE then
			helpers.assert_eq(opened, false, "without sqlite3 opening must be refused")
			return
		end
		local real_popen, real_execute = io.popen, os.execute
		local sqlite_processes, shell_commands = 0, 0
		local ok, failure = xpcall(function()
			helpers.assert_true(opened, "native schema must bootstrap")
			writer.close_db()
			io.popen = function(command, mode)
				sqlite_processes = sqlite_processes + 1
				return real_popen(command, mode)
			end
			os.execute = function(command)
				shell_commands = shell_commands + 1
				return real_execute(command)
			end
			local reopened = writer.open_db(path)
			io.popen, os.execute = real_popen, real_execute
			helpers.assert_true(reopened, "the current store must reopen")
			helpers.assert_eq(sqlite_processes, 2, "one read probes the registry and the UTC column, one writes the media schema")
			helpers.assert_eq(shell_commands, 0, "an existing folder needs no shell mkdir")
		end, debug.traceback)
		io.popen, os.execute = real_popen, real_execute
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	-- The shared probe returns the raw tables lacking the column before the
	-- registry's multiline DDL; both upgrades must still see their own part.
	helpers.it("keystats-open-processes: one probe upgrades a legacy registry and a raw table without the UTC column", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/nested/metrics.sqlite"
		local opened = writer.open_db(path)
		if not HAS_SQLITE then
			helpers.assert_eq(opened, false, "without sqlite3 opening must be refused")
			return
		end
		local UtcOffsetColumn = require("metrics.engine.utc_offset_column")
		local ok, failure = xpcall(function()
			helpers.assert_true(opened, "a store in a folder that does not exist yet must bootstrap")
			local drops = {}
			for _, trigger in ipairs(UtcOffsetColumn.purge_triggers()) do
				drops[#drops + 1] = "DROP TRIGGER IF EXISTS " .. trigger .. ";"
			end
			helpers.assert_true(writer.exec_sql(table.concat(drops, "\n") .. [[

ALTER TABLE events_roi DROP COLUMN utc_offset_min;
ALTER TABLE events_clipboard DROP COLUMN utc_offset_min;
DROP TABLE devices;
CREATE TABLE devices (
 device_id TEXT PRIMARY KEY, name TEXT NOT NULL,
 os TEXT NOT NULL CHECK(os IN ('darwin','windows')), os_version TEXT,
 host_signature TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 imported_data_sql_size INTEGER NOT NULL DEFAULT 0, imported_data_sql_sha256 TEXT
);]]), "the legacy fixture must apply")
			writer.close_db()
			helpers.assert_true(writer.open_db(path), "the legacy store must upgrade on open")
			for _, name in ipairs({ "events_roi", "events_clipboard" }) do
				local rows = assert(writer.query_rows("SELECT count(*) FROM pragma_table_info('" .. name
					.. "') WHERE name='utc_offset_min';"))
				helpers.assert_eq(rows[1], "1", name .. " must regain the UTC offset column")
			end
			local registry = assert(writer.query_rows("SELECT sql FROM sqlite_master WHERE type='table' AND name='devices';"))
			helpers.assert_true(table.concat(registry, "\n"):find("'linux'", 1, true) ~= nil, "the registry must accept Linux")
			helpers.assert_true(writer.register_device("linux-probe", "probe", "linux", "", "probe"))
			local triggers = assert(writer.query_rows("SELECT count(*) FROM sqlite_master WHERE type='trigger' AND name='"
				.. UtcOffsetColumn.purge_triggers()[1] .. "';"))
			helpers.assert_eq(triggers[1], "1", "the purge triggers must be recreated after both upgrades")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native event ID reservations retain batches across independent writer instances", function()
		local first = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local second = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/metrics.sqlite"
		local ok, failure = xpcall(function()
			local opened = first.open_db(path)
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite the native writer must refuse")
				return
			end
			helpers.assert_true(opened)
			helpers.assert_true(second.open_db(path))
			helpers.assert_true(first.insert_typing_events("owned-device", { { app = "owned-app", text = "a" } }))
			helpers.assert_true(second.insert_typing_events("owned-device", { { app = "owned-app", text = "b" } }))
			helpers.assert_true(first.insert_typing_events("owned-device", { { app = "owned-app", text = "c" } }))
			local rows = assert(first.query_rows("SELECT id,text FROM events_typing ORDER BY id;"))
			helpers.assert_eq(table.concat(rows, ","), "1|a,2|b,3|c", "each acknowledged native batch requires its own durable ID")
		end, debug.traceback)
		first.close_db()
		second.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native event ID refusal rolls back a partially changed allocator cursor", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/metrics.sqlite"
		local ok, failure = xpcall(function()
			local opened = writer.open_db(path)
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite the native writer must refuse")
				return
			end
			helpers.assert_true(opened)
			helpers.assert_true(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" } }))
			local before = writer.get_meta("linux_next_event_id")
			helpers.assert_true(writer.exec_sql("CREATE TRIGGER owned_refusal AFTER UPDATE ON meta "
				.. "WHEN NEW.key='linux_next_event_id' BEGIN SELECT RAISE(FAIL,'owned refusal'); END;"))
			helpers.assert_eq(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "b" } }), false)
			helpers.assert_eq(writer.get_meta("linux_next_event_id"), before, "a refused reservation must roll back the native cursor")
			helpers.assert_true(writer.exec_sql("DROP TRIGGER owned_refusal;"))
			helpers.assert_true(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "b" } }))
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT id,text FROM events_typing ORDER BY id;")), ","), "1|a,2|b")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native event cursor guard refuses malformed metadata without consuming a raw batch", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local ok, failure = xpcall(function()
			local opened = writer.open_db(dir .. "/metrics.sqlite")
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite the native writer must refuse")
				return
			end
			helpers.assert_true(opened)
			for _, cursor in ipairs({ "oops", "0", "-7", "12oops", "9223372036854775807" }) do
				helpers.assert_true(writer.set_meta("linux_next_event_id", cursor))
				helpers.assert_eq(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" } }), false)
				helpers.assert_eq(writer.get_meta("linux_next_event_id"), cursor, "refusal must preserve unusable metadata")
			end
			helpers.assert_eq(assert(writer.query_rows("SELECT count(*) FROM events_typing;"))[1], "0")
			helpers.assert_true(writer.set_meta("linux_next_event_id", "00041"))
			helpers.assert_true(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" } }))
			helpers.assert_eq(assert(writer.query_rows("SELECT id,text FROM events_typing;"))[1], "41|a")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native event cursor guard retains the exact boundary and refuses an exhausted range", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local ok, failure = xpcall(function()
			local opened = writer.open_db(dir .. "/metrics.sqlite")
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite the native writer must refuse")
				return
			end
			helpers.assert_true(opened)
			helpers.assert_true(writer.set_meta("linux_next_event_id", "9007199254740989"))
			helpers.assert_true(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "a" }, { app = "owned-app", text = "b" } }))
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT id,text FROM events_typing ORDER BY id;")), ","),
				"9007199254740989|a,9007199254740990|b")
			helpers.assert_eq(writer.insert_typing_events("owned-device", { { app = "owned-app", text = "c" } }), false)
			helpers.assert_eq(writer.get_meta("linux_next_event_id"), "9007199254740991")
			helpers.assert_eq(assert(writer.query_rows("SELECT count(*) FROM events_typing;"))[1], "2")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native device registration retains existing creation and import metadata", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local ok, failure = xpcall(function()
			local opened = writer.open_db(dir .. "/metrics.sqlite")
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite opening must be refused")
				return
			end
			helpers.assert_true(opened)
			writer.register_device("owned-device", "Original", "linux", "1", "signature")
			helpers.assert_true(writer.exec_sql("UPDATE devices SET created_at='original-created',imported_data_sql_size=37,"
				.. "imported_data_sql_sha256='owned-digest';"))
			writer.register_device("owned-device", "Updated", "linux", "2", "new-signature")
			local rows = assert(writer.query_rows("SELECT name,os_version,host_signature,created_at,imported_data_sql_size,imported_data_sql_sha256 FROM devices;"))
			helpers.assert_eq(rows[1], "Updated|2|new-signature|original-created|37|owned-digest")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native device registration refuses an update and acknowledges its healthy retry", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local ok, failure = xpcall(function()
			local opened = writer.open_db(dir .. "/metrics.sqlite")
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite opening must be refused")
				return
			end
			helpers.assert_true(opened)
			writer.register_device("owned-device", "Original", "linux", "1", "signature")
			helpers.assert_true(writer.exec_sql("CREATE TRIGGER owned_refusal BEFORE UPDATE ON devices BEGIN SELECT RAISE(FAIL,'owned refusal'); END;"))
			helpers.assert_eq(writer.register_device("owned-device", "Refused", "linux", "2", "new-signature"), false)
			helpers.assert_eq(assert(writer.query_rows("SELECT name,os_version,host_signature FROM devices;"))[1], "Original|1|signature")
			helpers.assert_true(writer.exec_sql("DROP TRIGGER owned_refusal;"))
			helpers.assert_eq(writer.register_device("owned-device", "Updated", "linux", "2", "new-signature"), true)
			helpers.assert_eq(assert(writer.query_rows("SELECT name,os_version,host_signature FROM devices;"))[1], "Updated|2|new-signature")
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("native AFTER UPDATE refusal rolls back device fields and trigger writes", function()
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local dir = os.tmpname()
		os.remove(dir)
		local ok, failure = xpcall(function()
			local opened = writer.open_db(dir .. "/metrics.sqlite")
			if not HAS_SQLITE then
				helpers.assert_eq(opened, false, "without SQLite opening must be refused")
				return
			end
			helpers.assert_true(opened)
			helpers.assert_true(writer.register_device("owned-device", "Original", "linux", "1", "signature"))
			local before = table.concat(assert(writer.query_rows("SELECT hex(name),hex(os_version),hex(host_signature),hex(created_at),hex(updated_at) FROM devices;")))
			helpers.assert_true(writer.exec_sql("CREATE TABLE owned_trigger_writes (name TEXT); "
				.. "CREATE TRIGGER owned_after_refusal AFTER UPDATE ON devices BEGIN "
				.. "INSERT INTO owned_trigger_writes VALUES(NEW.name); SELECT RAISE(FAIL,'owned refusal'); END;"))
			helpers.assert_eq(writer.register_device("owned-device", "Refused", "linux", "2", "refused-signature"), false)
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT hex(name),hex(os_version),hex(host_signature),hex(created_at),hex(updated_at) FROM devices;"))), before)
			helpers.assert_eq(assert(writer.query_rows("SELECT count(*) FROM owned_trigger_writes;"))[1], "0")
			helpers.assert_true(writer.exec_sql("DROP TRIGGER owned_after_refusal;"))
			helpers.assert_true(writer.register_device("owned-device", "Updated", "linux", "2", "new-signature"))
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(failure, 0) end
	end)

	helpers.it("finds sqlite3 on a system that has no `which`", function()
		-- Arch's base image ships sqlite3 but not `which`; the probe used it and
		-- disabled SQLite there. Any command starting with it fails here.
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local real_execute = os.execute
		os.execute = function(cmd)
			if type(cmd) == "string" and cmd:match("^%s*which%s") then return 127 end
			return real_execute(cmd)
		end
		local dir = os.tmpname()
		os.remove(dir)
		local ok, opened = pcall(writer.open_db, dir .. "/metrics.sqlite")
		os.execute = real_execute
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		helpers.assert_true(ok, tostring(opened))
		helpers.assert_eq(opened == true, HAS_SQLITE, "sqlite3 is found exactly when it is installed")
	end)

end)

helpers.describe("semantic media: native SQLite storage and dashboard parity", function()
	if not HAS_SQLITE then
		helpers.it("semantic media: SQLite unavailable is an explicit native prerequisite refusal", function()
			local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
			helpers.assert_eq(writer.open_db("/tmp/ergopti-media-unavailable.sqlite"), false)
		end)
		return
	end

	local IDS = { "media.play_pause", "media.next_track", "media.previous_track", "media.brightness_up", "media.brightness_down" }
	local function fixture(body)
		local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local reader = helpers.load_module("metrics.engine.reader.sqlite_reader")
		local dir = os.tmpname()
		os.remove(dir)
		local path = dir .. "/metrics.sqlite"
		local ok, err = xpcall(function()
			helpers.assert_true(writer.open_db(path), "actual SQLite CLI must acknowledge opening")
			local file = assert(io.open(require("core.fs.engine.paths").shared("metrics/data/db/media_schema.sql"), "r"))
			local schema = assert(file:read("*a"))
			assert(file:close() == true)
			helpers.assert_true(writer.exec_sql(schema), "independent fixture provisions the committed additive schema")
			body(writer, reader, path)
		end, debug.traceback)
		writer.close_db()
		os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'")
		if not ok then error(err, 0) end
	end

	local function events()
		local out = {}
		for index, id in ipairs(IDS) do
			for _ = 1, index == 1 and 3 or 1 do
				out[#out + 1] = { action = "physical_media_press", media_id = id,
					capture = "owned-capture", device = "18446744073709551615", app = "Owned App",
					timestamp = "2026-10-15 12:00:00.000" }
			end
			out[#out + 1] = { action = "physical_media_release", media_id = id,
				capture = "owned-capture", device = "18446744073709551615", app = "Owned App",
				timestamp = "2026-10-15 12:00:00.500", hold_ms = ({ 50, 200, 201, 0, 300 })[index] }
		end
		return out
	end

	helpers.it("semantic media: projects independently seeded media without numeric aliases", function()
		fixture(function(writer, reader, path)
			for index, id in ipairs(IDS) do
				helpers.assert_true(writer.exec_sql(string.format(
					"INSERT INTO ngram_media_keys VALUES ('fixture','2026-10-15','Owned App','%s',%d);"
					.. "INSERT INTO agg_app_day_media_hold VALUES ('fixture','2026-10-15','Owned App','%s',200,1,200,1,0);",
					id, index, id)))
			end
			helpers.assert_true(writer.exec_sql("INSERT INTO agg_app_day_kc_hold VALUES ('fixture','2026-10-15','Owned App',122,77,1,77,1,0);"))
			local manifest, complete = reader.read_manifest(path, "2026-10-15", "2026-10-15", { "Owned App" })
			helpers.assert_true(complete, "all native query receipts must be accepted")
			local entry = manifest["2026-10-15"]["Owned App"]
			helpers.assert_eq(type(entry.media_keys), "table", "existing reader must expose the separate semantic bucket")
			for index, id in ipairs(IDS) do
				helpers.assert_eq(entry.media_keys[id], index)
				helpers.assert_eq(entry.media_hold[id].tap, 1)
				helpers.assert_eq(entry.media_hold[id].hold, 0)
			end
			helpers.assert_eq(entry.kc_hold["122"].s, 77, "original numeric/volume identity is unchanged")
			helpers.assert_nil(entry.kc_hold["media.play_pause"])
			helpers.assert_eq(entry.chars, 0, "media is never typed text")
		end)
	end)

	helpers.it("semantic media: reader sums devices and respects dates and applications", function()
		fixture(function(writer, reader, path)
			helpers.assert_true(writer.exec_sql([[
INSERT INTO ngram_media_keys VALUES ('a','2026-10-15','Owned App','media.play_pause',2),('b','2026-10-15','Owned App','media.play_pause',3),('a','2026-10-14','Owned App','media.play_pause',11),('a','2026-10-15','Other App','media.play_pause',17);
INSERT INTO agg_app_day_media_hold VALUES ('a','2026-10-15','Owned App','media.play_pause',100,1,100,1,0),('b','2026-10-15','Owned App','media.play_pause',300,1,300,0,1);
]]))
			local manifest, complete = reader.read_manifest(path, "2026-10-15", "2026-10-15", { "Owned App" })
			helpers.assert_true(complete)
			local entry = manifest["2026-10-15"]["Owned App"]
			helpers.assert_eq(type(entry.media_keys), "table", "filtered media projection must exist")
			helpers.assert_eq(entry.media_keys["media.play_pause"], 5)
			local hold = entry.media_hold["media.play_pause"]
			helpers.assert_eq(hold.s, 400)
			helpers.assert_eq(hold.n, 2)
			helpers.assert_eq(hold.m, 300, "maxima must not be summed across devices")
			helpers.assert_eq(hold.tap, 1)
			helpers.assert_eq(hold.hold, 1)
			helpers.assert_nil(manifest["2026-10-14"])
			helpers.assert_nil(manifest["2026-10-15"]["Other App"])
		end)
	end)

	helpers.it("semantic media: writes raw and derived rows with the shared inclusive threshold", function()
		fixture(function(writer, reader, path)
			helpers.assert_eq(type(writer.insert_media_events), "function", "native media storage port must be enrolled")
			local input = events()
			local before = require("core.text.engine.json").encode(input)
			helpers.assert_true(writer.insert_media_events("owned-device", input, 200))
			helpers.assert_eq(require("core.text.engine.json").encode(input), before, "writer must not clear or replace caller-owned pending events")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM events_system;"))), "12")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys;"))), "7")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(count),SUM(tap_count),SUM(hold_count) FROM agg_app_day_media_hold;"))), "5|3|2")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM ngram_scancodes;"))), "0")
			local manifest, complete = reader.read_manifest(path)
			helpers.assert_true(complete)
			helpers.assert_eq(manifest["2026-10-15"]["Owned App"].media_keys["media.play_pause"], 3)
			writer.close_db()
			helpers.assert_true(writer.open_db(path))
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys;"))), "7", "reopening must not replay a committed batch")
		end)
	end)

	helpers.it("semantic media: the session flush commits media with its raw source, once (linux-media-key-metrics)", function()
		fixture(function(writer)
			helpers.assert_true(writer.media_available(), "an opened database with the media schema stores media")
			local function payload(threshold)
				return { raw = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {}, media = events() },
					upserts = {}, media_threshold_ms = threshold }
			end
			helpers.assert_nil(writer.start_flush("owned-device", payload(nil)), "media needs its tap threshold")
			local operation = assert(writer.start_flush("owned-device", payload(200)))
			local uv = require("luv")
			local deadline = uv.hrtime() + 20e9
			while not operation:is_settled() and uv.hrtime() < deadline do uv.run("nowait"); operation:pump(); uv.sleep(5) end
			helpers.assert_true(operation:is_settled(), "the flush settles")
			helpers.assert_eq(operation.result.error, nil)
			helpers.assert_true(operation.result.committed, "the flush COMMIT is acknowledged")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM events_system;"))), "12")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys;"))), "7")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(count),SUM(tap_count),SUM(hold_count) FROM agg_app_day_media_hold;"))), "5|3|2")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM ngram_scancodes;"))), "0",
				"media never reaches the numeric heatmap")
		end)
	end)

	helpers.it("semantic media: native derived refusal rolls back raw rows and permits an unchanged retry", function()
		fixture(function(writer)
			helpers.assert_eq(type(writer.insert_media_events), "function", "native media port API admission")
			local input = events()
			local before = require("core.text.engine.json").encode(input)
			helpers.assert_true(writer.exec_sql("CREATE TRIGGER media_refusal AFTER INSERT ON ngram_media_keys BEGIN SELECT RAISE(FAIL,'owned media refusal'); END;"))
			helpers.assert_eq(writer.insert_media_events("owned-device", input, 200), false)
			helpers.assert_eq(require("core.text.engine.json").encode(input), before, "failed native write must retain exact pending data")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM events_system;"))), "0", "derived refusal must roll back the whole raw batch")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM ngram_media_keys;"))), "0")
			helpers.assert_true(writer.exec_sql("DROP TRIGGER media_refusal;"))
			helpers.assert_true(writer.insert_media_events("owned-device", input, 200))
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM events_system;"))), "12")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys;"))), "7")
		end)
	end)

	helpers.it("semantic media: rebuild is partitioned and malformed raw rows cannot erase good projections", function()
		fixture(function(writer)
			helpers.assert_eq(type(writer.rebuild_media), "function", "native media rebuild API admission")
			helpers.assert_true(writer.insert_media_events("owned-device", events(), 200))
			helpers.assert_true(writer.exec_sql("INSERT INTO ngram_media_keys VALUES ('foreign','2026-10-15','Owned App','media.play_pause',19);"))
			helpers.assert_true(writer.rebuild_media("owned-device", 200))
			helpers.assert_true(writer.rebuild_media("owned-device", 200), "rebuild replay must be idempotent")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys WHERE device_id='owned-device';"))), "7")
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys WHERE device_id='foreign';"))), "19")
			helpers.assert_true(writer.exec_sql("CREATE TRIGGER media_rebuild_refusal AFTER INSERT ON ngram_media_keys BEGIN SELECT RAISE(FAIL,'owned rebuild refusal'); END;"))
			helpers.assert_eq(writer.rebuild_media("owned-device", 200), false)
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys WHERE device_id='owned-device';"))), "7", "a refused native rebuild must roll back its preceding derived deletion")
			helpers.assert_true(writer.exec_sql("DROP TRIGGER media_rebuild_refusal;"))
			helpers.assert_true(writer.exec_sql([[INSERT INTO events_system(device_id,id,ts,date,action,metadata_json) VALUES ('owned-device',999,'2026-10-15 12:00:00','2026-10-15','physical_media_press','{"capture":"owned","device":"1","app":"Owned App","media_id":"media.unknown"}');]]))
			helpers.assert_eq(writer.rebuild_media("owned-device", 200), false)
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT SUM(c) FROM ngram_media_keys WHERE device_id='owned-device';"))), "7", "failed rebuild retains the original admitted projection")
		end)
	end)

	helpers.it("semantic media: rejects fabricated numeric aliases before native ID allocation", function()
		fixture(function(writer)
			helpers.assert_eq(type(writer.insert_media_events), "function", "native media port API admission")
			local before = writer.get_meta("linux_next_event_id")
			for _, invalid in ipairs({ { media_id = "media.unknown" }, { keycode = 164 }, { scancode = 164 }, { device = "collector-uuid" }, { capture = "" } }) do
				local input = events()
				for key, value in pairs(invalid) do input[1][key] = value end
				local ok, accepted = pcall(writer.insert_media_events, "owned-device", input, 200)
				helpers.assert_true(ok, "bad data must become a truthful refusal")
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(writer.get_meta("linux_next_event_id"), before, "invalid data cannot consume native ID authority")
			end
			helpers.assert_eq(table.concat(assert(writer.query_rows("SELECT COUNT(*) FROM events_system;"))), "0")
		end)
	end)

	for _, failure in ipairs({ "close-refusal", "read-throw", "receipt-loss", "diagnostic-noise" }) do
		helpers.it("semantic media: retains commit uncertainty after native " .. failure, function()
			fixture(function(writer, _, path)
				local input = events()
				local before = require("core.text.engine.json").encode(input)
				local original = io.popen
				local close_calls = 0
				io.popen = function(command, mode)
					local pipe = original(command, mode)
					if not command:find("ngram_media_keys", 1, true) then return pipe end
					return {
						read = function(_, format)
							local body = pipe:read(format)
							if failure == "read-throw" then error("owned terminal read refusal") end
							if failure == "receipt-loss" then return "missing terminal marker" end
							if failure == "diagnostic-noise" then return "owned unexpected diagnostic\n" .. body end
							return body
						end,
						close = function()
							close_calls = close_calls + 1
							local accepted, kind, status = pipe:close()
							if failure == "close-refusal" then return nil, "owned close refusal" end
							return accepted, kind, status
						end,
					}
				end
				local ok, accepted = pcall(writer.insert_media_events, "owned-device", input, 200)
				io.popen = original
				helpers.assert_true(ok, "uncertain terminal I/O must become a truthful refusal")
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(close_calls, 1)
				helpers.assert_eq(require("core.text.engine.json").encode(input), before)
				helpers.assert_eq(writer.close_db(), false, "unknown terminal ownership cannot be acknowledged as clean")
				helpers.assert_eq(writer.open_db(path), false, "unknown COMMIT cannot authorize replacement/replay")
				helpers.assert_eq(writer.insert_media_events("owned-device", input, 200), false)
				helpers.assert_eq(close_calls, 1, "an ambiguously consumed pipe is never closed twice")
				local independent = original("sqlite3 '" .. path .. "' 'SELECT COUNT(*) FROM events_system;'", "r")
				local actual = independent:read("*l")
				assert(independent:close() == true)
				helpers.assert_eq(actual, "12", "actual SQLite COMMIT may precede a lost observer receipt")
			end)
		end)
	end


	for _, failure in ipairs({ "nil", "throw" }) do
		helpers.it("semantic media: reader refuses valid native rows after close " .. failure, function()
			fixture(function(writer, reader, path)
				helpers.assert_true(writer.exec_sql("INSERT INTO ngram_media_keys VALUES ('fixture','2026-10-15','Owned App','media.play_pause',3);"
					.. "INSERT INTO agg_app_day_kc_hold VALUES ('fixture','2026-10-15','Owned App',122,77,1,77,1,0);"))
				local original = io.popen
				local closes = 0
				io.popen = function(command, mode)
					local pipe = original(command, mode)
					if not command:find("ngram_media_keys", 1, true)
						and not command:find("agg_app_day_media_hold", 1, true) then return pipe end
					return {
						read = function(_, format) return pipe:read(format) end,
						close = function()
							closes = closes + 1
							assert(pipe:close() == true)
							if failure == "throw" then error("owned media reader close threw") end
							return nil, "owned media reader close refused"
						end,
					}
				end
				local called, manifest, complete = pcall(reader.read_manifest, path, "2026-10-15", "2026-10-15")
				io.popen = original
				helpers.assert_true(called, "media reader close failure must become an incomplete projection")
				helpers.assert_eq(complete, false, "valid stdout is not native cleanup acknowledgement")
				local entry = manifest["2026-10-15"]["Owned App"]
				helpers.assert_nil(entry.media_keys["media.play_pause"], "unretired media query may not publish rows")
				helpers.assert_eq(entry.kc_hold["122"].s, 77, "old numeric read path remains independent")
				helpers.assert_eq(closes, 1, "first ambiguous pipe blocks further media query acquisition")
				local again, accepted = reader.read_manifest(path, "2026-10-15", "2026-10-15")
				helpers.assert_eq(accepted, false, "retained exact pipe debt cannot qualify a later media cache")
				helpers.assert_nil(again["2026-10-15"]["Owned App"].media_keys["media.play_pause"])
				helpers.assert_eq(closes, 1, "an ambiguous consumed pipe is never closed twice")
			end)
		end)
	end

end)
