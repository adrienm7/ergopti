--- metrics/engine/journal/sqlite_writer.lua

--- ==============================================================================
--- MODULE: Keystats SQLite Writer (Linux)
--- DESCRIPTION:
--- Encapsulates SQLite interactions for the Linux keystats persistence layer.
--- Uses the `sqlite3` CLI binary (available on every Linux distro) via io.popen
--- — zero C-library vendoring required. Bootstraps the canonical schema from
--- _shared/metrics/data/db/schema.sql and provides INSERT helpers for the core event
--- and aggregate tables consumed by the shared metrics dashboard.
---
--- This module is the Linux counterpart to macOS's metrics/engine/journal/sqlite_writer.lua
--- (which uses hs.sqlite3). Both write to the same canonical schema; the raw
--- rows reach the other devices through ../ledger.lua, which projects them
--- to this device's by_device/<id>/data.sql, and the other devices' ledgers
--- come back through ../ledger_import.lua.
---
--- FEATURES & RATIONALE:
--- 1. CLI-based: every SQL statement is executed through `sqlite3 <db> "<sql>"`
---    so the daemon never links against a C library at runtime.  Slow for
---    per-keystroke writes, but flush() batches an entire session at once.
--- 2. Schema bootstrap: on first open, runs schema.sql through sqlite3 to
---    create all tables and initial meta rows.
--- 3. Minimal surface: only the tables that the Linux daemon populates are
---    wired (events_typing, ngram_chars, ngram_scancodes, agg_app_day, devices,
---    meta). Character rows carry a source histogram so generated output stays
---    distinguishable from physical typing.
---    Additional tables (bursts, sessions, ergo, etc.) live in the schema but
---    are not populated until the keystats-walker state machine is
---    wired on Linux.
--- 4. Graceful degradation: when the sqlite3 binary is absent, writer.is_available()
---    returns false and all write methods are silent no-ops — the daemon falls
---    back to JSON export.
--- ==============================================================================

local M = {}
local Errors = require("diagnostics.engine.adapter_errors")
local TextUtils = require("core.text.engine.utils_core")

local Logger        = require("core.logger.engine.shim")
local SqliteCommand = require("metrics.engine.journal.sqlite_command")
local SqliteChild   = require("metrics.engine.journal.sqlite_child")
local TextCipher    = require("metrics.engine.privacy.text_cipher")
local MigrationPlan = require("metrics.engine.privacy.text_migration_core")
local EventIdPolicy = require("core.fs.engine.sqlite.event_id_policy")
local Json          = require("core.text.engine.json")
local NativePath    = require("core.fs.engine.native_path")
local MediaStore    = require("metrics.engine.media.store")
local AppCategoryStore = require("metrics.engine.apps.category_store")
local RegularFileReader = require("core.fs.engine.regular_file_reader")
local FileSystem = require("core.fs.adapters.file_system")
local ErrorDescription = require("diagnostics.engine.reports.error_description")
local Queries = require("metrics.engine.queries")
local LocalTime = require("metrics.engine.local_time")
local HostZone = require("core.timing.host_zone")
local TokenEncoding = require("metrics.engine.privacy.token_encoding")
local PrivateSqlite = nil

-- How many session durations one application-day keeps. Read from the shared
-- accumulator rather than restated, because the walk caps the array it hands
-- over with the same number and two independent caps would disagree the day
-- either is tuned.
local SESSION_DURATIONS_CAP = require("metrics.engine.aggregator.helpers").SESSION_DURATIONS_CAP
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "metrics.engine.journal.sqlite_writer"


-- =========================================
-- =========================================
-- ======= 1/ State ========================
-- =========================================
-- =========================================

-- Path to the SQLite database file.
local _db_path = nil

-- Whether sqlite3 CLI is available on this system.
local _available = nil

-- Whether the schema has been bootstrapped for the current db_path.
local _bootstrapped = false

-- Source-admitted media policy is separate from native capture admission.
local _media_policy = nil
-- A failed terminal observation may follow COMMIT. Retain its exact pipe owner
-- and block replacement rather than replaying caller-owned events ambiguously.
local _media_terminal_debt = nil

-- Pure formatters shared by standalone upserts and the atomic typing batch.
local _derived_sql = {}
local _raw_sql = {}
local _flush_owner = nil
local unpack_values = table.unpack or unpack

-- Whether the synchronous statements go to the persistent sqlite3 child
-- (metrics/engine/journal/sqlite_child.lua) rather than one process each. Chosen by
-- open_db's owner; false on stock Lua, which has no FFI to start the child.
local _persistent_child = false


-- =========================================
-- =========================================
-- ======= 2/ Internal Helpers =============
-- =========================================
-- =========================================

--- Checks once whether the sqlite3 CLI binary is available.
--- @return boolean
local function _check_sqlite3()
	if _available ~= nil then return _available end
	-- The private runtime's sqlite3 (settings/engine/preferences/owned_programs.lua): every package
	-- carries it, so its absence is a broken install, not a missing host package.
	local Owned = require("settings.engine.preferences.owned_programs")
	_available = Owned.available("sqlite3")
	if not _available then
		Logger.error(LOG, "sqlite3 (%s) is not available — SQLite persistence disabled.", Owned.path("sqlite3"))
	end
	return _available
end

--- Escapes a string value for safe use inside a single-quoted SQL literal.
--- Preserves every text byte across SQLite's native CLI script boundary.
--- @param s string
--- @return string
local function _sql_escape(s)
	if type(s) ~= "string" then return "" end
	return SqliteCommand.escape_literal(s)
end

--- A value as the text a catalogue slot takes: a string stays, anything else is empty,
--- which is what the hand-built statements wrote for it.
--- @param value any
--- @return string
local function _text(value)
	if type(value) ~= "string" then return "" end
	return value
end

--- Runs a SQL statement against the database via the sqlite3 CLI.
--- @param sql string Complete SQL statement(s) to execute.
--- @return boolean True on success.
--- Runs one script on the persistent child (see _exec for the contract).
--- @return boolean True on success.
local function _exec_child(sql, media_owned, strict_terminal)
	local result = SqliteChild.run(require("settings.engine.preferences.owned_programs").path("sqlite3"), _db_path,
		".output /dev/null\n" .. sql, require("core.timing.engine.timings").ms("keystats", "sqlite_child_deadline_ms"))
	if result.status == "unavailable" then
		Logger.error(LOG, "Cannot spawn the sqlite3 CLI.")
		return false
	end
	if result.status == "lost" then
		-- Killed before its acknowledgement: whether COMMIT ran is unknown.
		if media_owned then
			_media_terminal_debt = { child = result.detail, close_acknowledged = true }
			_db_path = nil
			Logger.error(LOG, "Semantic media terminal observation failed; exact owner and pending events remain unresolved.")
		elseif strict_terminal then
			Logger.error(LOG, "SQLite backup process was not completely observed and closed.")
		else
			Logger.error(LOG, "SQLite write refused: %s.", Errors.SQLITE_EXIT_RECEIPT_MISSING)
		end
		return false
	end
	if result.status == "refused" then
		if result.stderr ~= "" then
			Logger.error(LOG, "SQLite error: %s", SqliteCommand.sanitise_error(result.stderr))
		else
			Logger.error(LOG, "SQLite write refused: SQLite CLI exited with status %s.", tostring(result.exit_code))
		end
		return false
	end
	-- Results go to /dev/null, so any output at all means the script failed.
	local err_out = result.output .. result.stderr
	if err_out ~= "" then
		if media_owned then
			_media_terminal_debt = { child = "output", close_acknowledged = true }
			_db_path = nil
		end
		Logger.error(LOG, "SQLite error: %s", SqliteCommand.sanitise_error(err_out))
		return false
	end
	return true
end

local function _exec(sql, media_owned, strict_terminal)
	if _flush_owner and not _flush_owner:is_settled() then return false end
	if not _db_path or not _available then return false end
	if _persistent_child then return _exec_child(sql, media_owned, strict_terminal) end

	-- The script carries the characters the user typed, so it travels on stdin.
	-- Staging it in /tmp is what turned this module into a keystroke leak.
	-- Results are discarded so that only errors reach the pipe: the schema's
	-- "PRAGMA journal_mode = DELETE" prints "delete", which read as a failure
	-- and put every first start on the JSON fallback.
	local cmd, reason = SqliteCommand.build(_db_path, ".output /dev/null\n" .. sql,
		{ capture_stderr = true, capture_exit = true })
	if not cmd then
		Logger.error(LOG, "Cannot compose the sqlite3 command: %s.", reason)
		return false
	end

	local pipe = io.popen(cmd, "r")
	if not pipe then
		Logger.error(LOG, "Cannot spawn the sqlite3 CLI.")
		return false
	end
	local output
	if media_owned or strict_terminal then
		local read_ok, body = pcall(pipe.read, pipe, "*a")
		local close_ok, closed = pcall(pipe.close, pipe)
		if not read_ok or type(body) ~= "string" or not close_ok or closed ~= true then
			if media_owned then
				_media_terminal_debt = { pipe = pipe, close_acknowledged = close_ok and closed == true }
				_db_path = nil
				Logger.error(LOG, "Semantic media terminal observation failed; exact owner and pending events remain unresolved.")
			else
				Logger.error(LOG, "SQLite backup process was not completely observed and closed.")
			end
			return false
		end
		output = body
	else
		output = pipe:read("*a")
		pipe:close()
	end
	local accepted, err_out, receipt_error = SqliteCommand.read_exit_receipt(output)
	if media_owned and ((not accepted and (receipt_error == Errors.SQLITE_EXIT_RECEIPT_MISSING
		or receipt_error == Errors.SQLITE_EXIT_RECEIPT_INVALID)) or (accepted and err_out ~= "")) then
		_media_terminal_debt = { pipe = pipe, close_acknowledged = true }
		_db_path = nil
	end

	if err_out ~= "" then
		-- These statements select nothing, and stderr is merged into stdout, so
		-- any output at all means the script failed.
		Logger.error(LOG, "SQLite error: %s", SqliteCommand.sanitise_error(err_out))
		return false
	end
	if not accepted then
		Logger.error(LOG, "SQLite write refused: %s.", receipt_error)
		return false
	end
	return true
end

--- Commits one raw or derived batch without exposing partially refused rows.
--- SQLite FAIL can retain earlier rows and trigger effects in autocommit mode.
--- A failed script exits before COMMIT and its connection rolls the batch back;
--- the existing receipt acknowledges COMMIT, not merely the INSERT statement.
--- @param sql string One composed raw or derived INSERT statement.
--- @return boolean
local function _exec_raw_batch(sql)
	return _exec("BEGIN IMMEDIATE;\n" .. sql .. "\nCOMMIT;")
end

--- Runs a read query and rejects any rows from a failed native CLI.
--- @param sql string Complete SELECT statement.
--- @return string|nil Complete output, or nil when the query fails.
local function _query_output(sql)
	if not _db_path or not _available then return nil end
	if _persistent_child then
		local result = SqliteChild.run(require("settings.engine.preferences.owned_programs").path("sqlite3"), _db_path,
			sql, require("core.timing.engine.timings").ms("keystats", "sqlite_child_deadline_ms"))
		if result.status == "ok" then return result.output end
		if result.status == "refused" then
			Logger.warn(LOG, "SQLite read refused: %s.", result.stderr ~= "" and SqliteCommand.sanitise_error(result.stderr)
				or ("SQLite CLI exited with status " .. tostring(result.exit_code)))
		else
			Logger.warn(LOG, "SQLite query could not be completely read and closed.")
		end
		return nil
	end
	local cmd = SqliteCommand.build(_db_path, sql, { flags = { "-noheader" }, capture_exit = true })
	if not cmd then return nil end
	local pipe = io.popen(cmd, "r")
	if not pipe then return nil end
	local read_ok, output = pcall(pipe.read, pipe, "*a")
	local close_ok, closed = pcall(pipe.close, pipe)
	if not read_ok or type(output) ~= "string" or not close_ok or closed ~= true then
		Logger.warn(LOG, "SQLite query could not be completely read and closed.")
		return nil
	end
	local accepted, body, reason = SqliteCommand.read_exit_receipt(output)
	if not accepted then
		Logger.warn(LOG, "SQLite read refused: %s.", reason)
		return nil
	end
	return body
end

--- Runs a scalar SELECT through the sqlite3 CLI.
--- @param sql string Complete SELECT statement.
--- @return string|nil First output line, or nil when the query fails.
local function _query_scalar(sql)
	local output = _query_output(sql)
	if output == nil or output == "" then return nil end
	return output:match("^([^\n]*)")
end

--- Reserves consecutive event IDs durably across independent writer processes.
--- @param count number Number of IDs required.
--- @return number|nil First reserved ID after the transaction commits.
local function _reservation_sql(count)
	return string.format([[
BEGIN IMMEDIATE;
INSERT OR IGNORE INTO meta (key, value) VALUES ('linux_next_event_id', '1');
UPDATE meta SET value = CAST(value AS INTEGER) + %d
WHERE key = 'linux_next_event_id'
  AND instr(value, char(0)) = 0
  AND trim(value) <> '' AND trim(value) NOT GLOB '*[^0-9]*'
  AND CAST(value AS INTEGER) > 0
  AND typeof(CAST(value AS INTEGER) + %d) = 'integer'
  AND CAST(value AS INTEGER) <= %d - %d;
SELECT CAST(value AS INTEGER) - %d FROM meta
WHERE key = 'linux_next_event_id' AND changes() = 1;
COMMIT;
]], count, count, EventIdPolicy.MAX_EXACT_LUA_CURSOR, count, count)
end

local function _reserve_event_ids(count)
	count = math.max(1, math.floor(tonumber(count) or 1))
	if not M.is_available() then return nil end
	-- Read and advance the shared cursor under one native write lock. A cached
	-- cursor reused another collector's IDs, and INSERT OR IGNORE then silently
	-- discarded acknowledged raw rows. The exit receipt also covers COMMIT:
	-- an emitted SELECT result alone never acknowledges the reservation.
	-- SQLite CAST accepts numeric prefixes and clamps overflowing integers. Admit
	-- decimal positive cursor text before casting, and keep the advanced cursor
	-- within Lua's exact integer range. A rejected UPDATE emits no allocated ID.
	local first = tonumber(_query_scalar(_reservation_sql(count)))
	if not first then Logger.error(LOG, "Event ID reservation was not acknowledged.") end
	return first
end

--- Renders one raw row of this device with its recorded offset: Linux stamps
--- `ts` in UTC, and the row stores the local UTC offset of that instant here
--- (maintainer decision KMD-1 of 11 November 2026), what hour-of-day, night
--- wakes and the other drivers' rebuilds read the lived local time from.
--- @param name string Catalogue statement (events.*).
--- @param dialect string Catalogue dialect.
--- @param params table The row's values, without utc_offset_min.
--- @return string sql
local function _render_event(name, dialect, params)
	assert(params.utc_offset_min == nil, "a Linux row's offset is the one of its UTC instant")
	params.utc_offset_min = LocalTime.offset_of_utc(params.ts, HostZone)
	return Queries.render(name, dialect, params)
end

--- Renders a row once a vault, when there is one, has sealed its texts.
--- @param name string Catalogue name of the INSERT.
--- @param table_name string One of the plan's sealed tables.
--- @param params table The row's values, changed in place.
--- @return string|nil sql nil when a text cannot be sealed: the row is not written in clear.
local function _render_sealed(name, table_name, params)
	if not MigrationPlan.seal_row(TextCipher, table_name, params.device_id, params.id, params) then
		Logger.error(LOG, "At-rest encryption failed — %s row %d dropped rather than stored in clear.", table_name, params.id)
		return nil
	end
	return _render_event(name, "cli_json", params)
end

--- Reads the canonical schema file from the _shared tree.
--- @return string|nil Schema SQL, or nil on failure.
local function _read_schema()
	-- Through the shared resolver. This used to walk "../../../" from the driver
	-- root — two levels too high — and fall back to a BARE RELATIVE path, which
	-- made schema loading depend on the process's current directory rather than
	-- on where the driver is installed. Started from anywhere but one exact
	-- directory, the keystats came up with no schema at all.
	local Paths = require("core.fs.engine.paths")
	local schema_path = Paths.shared("metrics/data/db/schema.sql")
	if not schema_path then
		Logger.error(LOG, "Cannot locate the shared tree — schema.sql is unreachable.")
		return nil
	end

	local content, status, detail = require("core.fs.adapters.file_system").read_with_status(schema_path)
	if status ~= "ok" or type(content) ~= "string" then
		Logger.error(LOG, "Cannot read schema.sql at %s: %s.", schema_path, ErrorDescription.describe(detail or status))
		return nil
	end
	return content
end

--- Reads packaged media data through the existing classified native file port.
local function _read_media_resource(relative)
	local path = require("core.fs.engine.paths").shared(relative)
	if type(path) ~= "string" then return nil end
	local body, status = require("core.fs.adapters.file_system").read_with_status(path)
	if status ~= "ok" or type(body) ~= "string" then
		Logger.error(LOG, "Cannot read packaged semantic media resource.")
		return nil
	end
	return body
end

--- Reads, in one sqlite3 process, the two facts an open checks before writing:
--- the raw tables that lack utc_offset_min and the device registry's DDL. Each
--- sqlite3 query is a shell and a process (about 4 ms of boot), and neither
--- read depends on the other's upgrade: the registry rebuild touches devices
--- alone, never a raw table. The missing tables come first, one known name
--- per line, so the DDL is the exact remainder (multiline, as sqlite_master
--- keeps it) and can never be mistaken for one of them.
--- @return table|nil missing Raw table names without the column, nil when the read failed.
--- @return string|nil devices_sql The registry DDL as the CLI prints it, "" when absent.
local function _read_open_probe()
	local UtcOffsetColumn = require("metrics.engine.utc_offset_column")
	local output = _query_output(UtcOffsetColumn.missing_query()
		.. "\nSELECT sql FROM sqlite_master WHERE type='table' AND name='devices';")
	if output == nil then return nil, nil end
	local known = {}
	for _, name in ipairs(UtcOffsetColumn.TABLES) do known[name] = true end
	local missing, position = {}, 1
	while true do
		local line, after = output:match("^([^\n]*)\n()", position)
		if not line or not known[line] then break end
		missing[#missing + 1] = line
		position = after
	end
	return missing, output:sub(position)
end

--- Adds utc_offset_min to the raw tables of a store created before it (maintainer
--- decision KMD-1 of 11 November 2026) and retires the purge triggers written
--- before it, in one transaction; _ensure_media_schema, next in the same open,
--- creates the current triggers. A fresh store has the column from schema.sql.
--- @param missing table Raw table names without the column, from _read_open_probe.
--- @return boolean True once every raw table has the column.
local function _ensure_utc_offset_column(missing)
	local UtcOffsetColumn = require("metrics.engine.utc_offset_column")
	local statements = UtcOffsetColumn.statements(missing)
	if #statements == 0 then return true end
	if not _exec_raw_batch(table.concat(statements, "\n")) then
		Logger.error(LOG, "The UTC offset column could not be added; the store is unchanged.")
		return false
	end
	Logger.info(LOG, "Metrics store gained the UTC offset column on %d raw table(s); older rows keep none.", #missing)
	return true
end

--- Admits only the committed five-key policy and additive schema before writes.
--- The purge tombstone triggers (purge_schema.sql) join the same startup
--- transaction, so a store bootstrapped before them applies a tombstone too.
local function _ensure_media_schema()
	local schema = _read_media_resource("metrics/data/db/media_schema.sql")
	local purge = _read_media_resource("metrics/data/db/purge_schema.sql")
	local catalogue = _read_media_resource("layouts/data/keycodes/metrics_media_keys.json")
	if schema == nil or purge == nil or catalogue == nil then return false end
	local ok, policy, transaction = pcall(function()
		return MediaStore.policy(Json.decode(catalogue)), MediaStore.schema_transaction(schema .. "\n" .. purge)
	end)
	if not ok then
		Logger.error(LOG, "Semantic media schema or catalogue admission refused.")
		return false
	end
	if not _exec(transaction, true) then return false end
	_media_policy = policy
	return true
end

-- Exact SQL emitted into sqlite_master by the shipped pre-Linux schema, plus
-- the equivalent legacy registry used by the native migration fixture.
-- A whitelist avoids guessing which unrecognized CHECK or column constraint
-- is safe to discard during the table rebuild.
local LEGACY_DEVICE_SCHEMAS = {
	[ [==[CREATE TABLE devices (
	device_id                  TEXT PRIMARY KEY,
	name                       TEXT NOT NULL,
	os                         TEXT NOT NULL CHECK (os IN ('darwin','windows')),
	os_version                 TEXT,
	host_signature             TEXT NOT NULL,
	created_at                 TEXT NOT NULL,
	updated_at                 TEXT NOT NULL,
	-- Watermark of the data.sql file under by_device/<device_id>/ that the
	-- LOCAL db.sqlite has already ingested. Tracked per device because the
	-- local sqlite cumulates events from every device's data.sql.
	imported_data_sql_size     INTEGER NOT NULL DEFAULT 0,
	imported_data_sql_sha256   TEXT
)]==] .. "\n" ] = true,
	[ [==[CREATE TABLE devices (
 device_id TEXT PRIMARY KEY, name TEXT NOT NULL,
 os TEXT NOT NULL CHECK(os IN ('darwin','windows')), os_version TEXT,
 host_signature TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 imported_data_sql_size INTEGER NOT NULL DEFAULT 0, imported_data_sql_sha256 TEXT
)]==] .. "\n" ] = true,
}

--- Upgrades databases created before Linux was accepted by devices.os.
--- The raw event tables deliberately have no foreign keys, but registration
--- must still succeed so the database remains portable across all three OSes.
--- @param current_sql string The registry DDL read by _read_open_probe.
local function _ensure_linux_device_schema(current_sql)
	-- sqlite_master preserves multiline DDL. The scalar helper reads only its
	-- first line, so it missed the existing Linux CHECK and rebuilt the current
	-- registry on every start, dropping indexes and requiring a write lock.
	if current_sql:find("linux", 1, true) then return true end
	if not LEGACY_DEVICE_SCHEMAS[current_sql] then
		Logger.error(LOG, "Cannot safely upgrade an unrecognized legacy device registry schema.")
		return false
	end
	-- The shipped purge triggers read devices, so the rename below would point
	-- them at the dropped table. Every driver installs them on its store, and
	-- they made every legacy store they reached look user-extended, so the
	-- upgrade was refused for good. They are this schema's own: the rebuild
	-- drops them and _ensure_media_schema, next in the same open, creates them.
	local purge = _read_media_resource("metrics/data/db/purge_schema.sql")
	if purge == nil then return false end
	local owned_triggers, owned_names, drops = {}, {}, {}
	for name in purge:gmatch("CREATE TRIGGER IF NOT EXISTS ([%w_]+)") do
		if not owned_triggers[name] then
			owned_triggers[name] = true
			owned_names[#owned_names + 1] = "'" .. _sql_escape(name) .. "'"
			drops[#drops + 1] = "DROP TRIGGER IF EXISTS " .. name .. ";"
		end
	end
	if #owned_names == 0 then
		Logger.error(LOG, "The packaged purge schema declares no trigger — the device registry is not upgraded.")
		return false
	end
	-- Rebuilding drops indexes and triggers attached to devices, and SQLite's
	-- rename can rewrite dependent foreign keys or views to the old name.
	-- Refuse when such schema or an extra column may exist; preserve user extensions.
	local dependencies = _query_scalar([[
SELECT (SELECT count(*) FROM sqlite_master
        WHERE (type='index' AND tbl_name='devices' AND sql IS NOT NULL)
           OR (type IN ('trigger','view') AND name NOT IN (]] .. table.concat(owned_names, ",") .. [[)))
     + (SELECT count(*) FROM sqlite_master AS m JOIN pragma_foreign_key_list(m.name) AS f
        WHERE m.type='table' AND f."table"='devices')
     + (SELECT count(*) FROM pragma_index_list('devices') WHERE origin='u')
     + (SELECT CASE WHEN group_concat(name, '|') =
          'device_id|name|os|os_version|host_signature|created_at|updated_at|imported_data_sql_size|imported_data_sql_sha256'
          THEN 0 ELSE 1 END FROM pragma_table_xinfo('devices'));
]])
	if dependencies ~= "0" then
		Logger.error(LOG, "Cannot safely upgrade the device registry with dependent or unreadable schema.")
		return false
	end
	return _exec([[
BEGIN;
]] .. table.concat(drops, "\n") .. [[

ALTER TABLE devices RENAME TO devices_pre_linux;
CREATE TABLE devices (
  device_id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  os TEXT NOT NULL CHECK (os IN ('darwin','windows','linux')),
  os_version TEXT,
  host_signature TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  imported_data_sql_size INTEGER NOT NULL DEFAULT 0,
  imported_data_sql_sha256 TEXT
);
INSERT INTO devices (device_id,name,os,os_version,host_signature,created_at,updated_at,imported_data_sql_size,imported_data_sql_sha256)
SELECT device_id,name,os,os_version,host_signature,created_at,updated_at,imported_data_sql_size,imported_data_sql_sha256 FROM devices_pre_linux;
DROP TABLE devices_pre_linux;
COMMIT;
]])
end


-- =========================================
-- =========================================
-- ======= 3/ Public API ===================
-- =========================================
-- =========================================

--- Returns true when the SQLite backend is available (binary found + db opened).
--- @return boolean
function M.is_available()
	return _available == true and _db_path ~= nil and not M.has_private_file_debt()
end

--- Reports retained file admission debt independently of logical SQL availability.
--- @return boolean pending
function M.has_private_file_debt() return PrivateSqlite ~= nil and PrivateSqlite.is_settled() ~= true end

--- Reports the separate capability required for owned asynchronous flushes.
--- A minimal daemon without luv may still read the last committed database.
--- @return boolean
function M.flush_transport_available()
	return require("core.fs.engine.sqlite_batch_process").is_available() == true
end

--- Ends the worker that ran the flushes, which holds the store open. The end is
--- observed on the event loop: call again until it is acknowledged.
--- @return boolean ended True when no flush process is left.
function M.release_flush_transport()
	local Process = require("core.fs.engine.sqlite_batch_process")
	if not Process.is_available() then return true end
	return Process.close(require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms"))
end

--- Reserves a private, unique folder for this attempt. Earlier backups are
--- retained: their existence does not prove they describe the current store.
local function reserve_migration_backup()
	local loaded, uv = pcall(require, "luv")
	if not loaded or type(uv.fs_mkdtemp) ~= "function" or type(uv.fs_lstat) ~= "function"
		or type(uv.getuid) ~= "function" then return nil end
	local uid_ok, uid = pcall(uv.getuid)
	if not uid_ok or type(uid) ~= "number" then return nil end
	local prefix = _db_path .. TokenEncoding.BACKUP_SUFFIX .. "."
	local made, dir = pcall(uv.fs_mkdtemp, prefix .. "XXXXXX")
	if not made or type(dir) ~= "string" or dir:sub(1, #prefix) ~= prefix or #dir ~= #prefix + 6
		or dir:sub(#prefix + 1):find("[/%z]") then return nil end
	local checked, stat = pcall(uv.fs_lstat, dir)
	if not checked or type(stat) ~= "table" or stat.type ~= "directory" or stat.uid ~= uid
		or type(stat.mode) ~= "number" or stat.mode % 512 ~= 448
		or type(stat.dev) ~= "number" or stat.dev < 0 or stat.dev % 1 ~= 0 or stat.dev >= 2 ^ 53
		or type(stat.ino) ~= "number" or stat.ino < 0 or stat.ino % 1 ~= 0 or stat.ino >= 2 ^ 53 then return nil end
	return { path = dir .. "/snapshot.sqlite", dir = dir, dev = stat.dev, ino = stat.ino, uid = uid, uv = uv }
end

--- Rechecks the reserved directory and the completed private snapshot before
--- changing the original. Metadata checks fence observed replacement; they do
--- not claim an atomic compare-and-swap against same-user concurrent changes.
local function migration_backup_current(backup)
	local uv = backup.uv
	local checked, directory, file = pcall(function()
		return uv.fs_lstat(backup.dir), uv.fs_lstat(backup.path)
	end)
	return checked and type(directory) == "table" and directory.type == "directory"
		and directory.dev == backup.dev and directory.ino == backup.ino and directory.uid == backup.uid
		and type(directory.mode) == "number" and directory.mode % 512 == 448
		and type(file) == "table" and file.type == "file" and file.uid == backup.uid
		and type(file.mode) == "number" and file.mode % 512 == 384
		and file.nlink == 1 and type(file.size) == "number" and file.size > 0
end

--- Moves a store to the current n-gram token encoding, once. This database is
--- the only copy of its derived keys: the Linux ledger carries raw rows only and
--- nothing rebuilds aggregates from it, so the keys are rewritten in place. VACUUM INTO first leaves a
--- consistent backup beside it, the update is one transaction that also records
--- the version. The caller stops using a store this refuses: writing new keys
--- beside old ones would make a later retry escape them twice.
--- @return boolean True once the store holds the current encoding.
function M.ensure_token_encoding()
	-- Hex preserves embedded NUL/newline and a prefix distinguishes an absent
	-- row from a present empty or NULL marker.
	local version_output = _query_output("SELECT 'version:' || hex(CAST(value AS BLOB)) FROM meta WHERE key='ngram_token_encoding';")
	if version_output == nil then
		Logger.error(LOG, "Cannot read the n-gram key migration version.")
		return false
	end
	local current_hex = tostring(TokenEncoding.VERSION):gsub(".", function(ch) return string.format("%02X", ch:byte()) end)
	if version_output == "version:" .. current_hex .. "\n" then return true end
	if version_output ~= "" and version_output ~= "version:31\n" then
		Logger.error(LOG, "The n-gram key migration version is unsupported.")
		return false
	end
	local keys = {}
	for table_name in pairs(TokenEncoding.MIGRATED_FAMILIES) do
		local output = _query_output("SELECT DISTINCT hex(token) FROM " .. table_name .. " WHERE instr(token,'[')>0;")
		if output == nil then
			Logger.error(LOG, "Cannot read the n-gram keys of %s for their migration.", table_name)
			return false
		end
		local family = {}
		for hex in output:gmatch("[^\n]+") do
			family[#family + 1] = (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
		end
		keys[table_name] = family
	end
	local statements = TokenEncoding.migration_statements(keys)
	if #statements > 0 then
		local backup = reserve_migration_backup()
		if not backup then
			Logger.error(LOG, "Cannot reserve a private metrics migration backup.")
			return false
		end
		if not _exec("VACUUM INTO '" .. backup.path:gsub("'", "''") .. "';", false, true)
			or not migration_backup_current(backup) then
			Logger.error(LOG, "Cannot back the metrics store up before migrating its n-gram keys.")
			return false
		end
	end
	statements[#statements + 1] = string.format(
		"INSERT OR REPLACE INTO meta (key, value) VALUES ('ngram_token_encoding','%d');", TokenEncoding.VERSION)
	if not _exec_raw_batch(table.concat(statements, "\n")) then
		Logger.error(LOG, "The n-gram key migration was refused; the store is unchanged.")
		return false
	end
	Logger.info(LOG, "Metrics store moved to n-gram token encoding %d (%d statement(s)).",
		TokenEncoding.VERSION, #statements - 1)
	return true
end

--- The meta keys of the awake_ms definition (maintainer decision KMD-3 of
--- 11 November 2026): awake_ms is the time of finished keep-awake sessions, as
--- on Windows and macOS, no longer sampled unlocked uptime.
M.AWAKE_DEFINITION = { key = "linux_awake_ms_definition", value = "keep_awake_sessions",
	since_key = "linux_awake_ms_since" }

--- Moves a store's awake_ms to the keep-awake definition, once. The days this
--- device recorded before hold sampled unlocked uptime, which no other driver
--- measures and no rebuild reproduces (every rebuild sums the keep-awake
--- passive periods): they are set to what a rebuild gives, 0, in the same
--- transaction that records the definition and the first local date it holds
--- for, so a reader tells the two periods apart and never adds them.
--- @param device_id string This device's id.
--- @param today string The local date, "YYYY-MM-DD".
--- @return boolean True once the store holds the current definition.
function M.ensure_awake_definition(device_id, today)
	assert(type(device_id) == "string" and device_id ~= "", "the awake_ms migration needs the device id")
	assert(type(today) == "string" and today:match("^%d%d%d%d%-%d%d%-%d%d$"), "the awake_ms migration needs the local date")
	local definition = M.AWAKE_DEFINITION
	local recorded = _query_output(string.format("SELECT 'definition:' || hex(CAST(value AS BLOB)) FROM meta WHERE key='%s';",
		definition.key))
	if recorded == nil then
		Logger.error(LOG, "Cannot read the awake_ms definition of the metrics store.")
		return false
	end
	local expected = definition.value:gsub(".", function(ch) return string.format("%02X", ch:byte()) end)
	if recorded == "definition:" .. expected .. "\n" then return true end
	if recorded ~= "" then
		Logger.error(LOG, "The metrics store names an unknown awake_ms definition.")
		return false
	end
	local quoted = device_id:gsub("'", "''")
	local batch = table.concat({
		string.format("UPDATE agg_system_day SET awake_ms = 0 WHERE device_id = '%s';", quoted),
		string.format("INSERT OR REPLACE INTO meta (key, value) VALUES ('%s','%s');", definition.key, definition.value),
		string.format("INSERT OR REPLACE INTO meta (key, value) VALUES ('%s','%s');", definition.since_key, today),
	}, "\n")
	if not _exec_raw_batch(batch) then
		Logger.error(LOG, "The awake_ms migration was refused; the store is unchanged.")
		return false
	end
	Logger.info(LOG, "Metrics store moved to the keep-awake awake_ms definition (from %s; earlier sampled uptime cleared).",
		today)
	return true
end

--- Opens (or creates) the SQLite database at the given path and bootstraps the
--- canonical schema on first open.
--- @param db_path string Absolute path to the .sqlite file (e.g. ~/.local/share/<app folder>/metrics.sqlite).
--- @param opts table|nil `{ persistent_child = boolean }`: run the synchronous
---   statements on one long-lived sqlite3 (LuaJIT only; the daemon asks for it).
--- @return boolean True on success.
--- @return string|nil failure "sqlite_unavailable" or "store_refused".
local function _open_db(db_path, opts)
	if M.has_private_file_debt() then
		Logger.error(LOG, "Private SQLite file cleanup remains unresolved; reopening is refused.")
		return false, "store_refused"
	end
	if _flush_owner and not _flush_owner:is_settled() then return false, "store_refused" end
	if _media_terminal_debt ~= nil then
		Logger.error(LOG, "Cannot reopen SQLite while semantic media terminal ownership is unresolved.")
		return false, "store_refused"
	end
	if type(db_path) ~= "string" or db_path == "" then
		Logger.error(LOG, "open_db(): db_path must be a non-empty string.")
		return false, "store_refused"
	end

	-- Bootstrap and schema admission belong to the open store. Repointing it
	-- would reuse the old admission and a later refusal would lose that owner.
	if _db_path ~= nil and _db_path ~= db_path then
		Logger.error(LOG, "Cannot switch SQLite stores before explicitly closing the current store.")
		return false, "store_refused"
	end

	if not _check_sqlite3() then return false, "sqlite_unavailable" end

	if opts ~= nil and type(opts) ~= "table" then
		Logger.error(LOG, "open_db(): opts must be a table.")
		return false, "store_refused"
	end
	local wants_child = opts ~= nil and opts.persistent_child == true
	if wants_child and not SqliteChild.available() then
		Logger.info(LOG, "No LuaJIT FFI: SQLite runs one sqlite3 process per statement.")
	end
	_persistent_child = wants_child and SqliteChild.available()
	_db_path = db_path

	-- Ensure the parent directory exists. The metadata probe runs in process;
	-- the shell and mkdir it spares were a process on every start.
	local dir = NativePath.dirname(db_path) or "."
	if not FileSystem.exists(dir) then
		os.execute(string.format("%s -p %s 2>/dev/null", SystemCommands.path("mkdir"), TextUtils.shell_quote(dir)))
	end

	-- Typed records stay private even when the selected parent is shared.
	PrivateSqlite = PrivateSqlite or require("core.fs.engine.private_sqlite_file")
	local private, privacy_error = PrivateSqlite.admit(_db_path)
	if not private then
		Logger.error(LOG, "SQLite permissions admission refused: %s.", privacy_error)
		_db_path = nil
		return false, "store_refused"
	end

	-- Bootstrap schema on first open.
	if not _bootstrapped then
		local schema = _read_schema()
		if not schema then
			Logger.error(LOG, "Schema bootstrap failed — cannot open database.")
			_db_path = nil
			return false, "store_refused"
		end

		-- Check if the DB file already exists (has a non-zero size).
		local fh, detail, code = RegularFileReader.open(_db_path)
		local existed = false
		if fh then
			local seek_ok, size, seek_error = pcall(fh.seek, fh, "end")
			local close_ok, closed, close_error = pcall(fh.close, fh)
			if not seek_ok or type(size) ~= "number" or size < 0 or not close_ok or closed ~= true then
				local detail = not seek_ok and size or (type(size) ~= "number" and seek_error)
					or (not close_ok and closed) or close_error
				Logger.error(LOG, "Cannot inspect and close the existing SQLite database at %s: %s.",
					_db_path, ErrorDescription.describe(detail))
				_db_path = nil
				return false, "store_refused"
			end
			existed = size > 0
		elseif code ~= RegularFileReader.ENOENT then
			Logger.error(LOG, "Cannot inspect the SQLite database at %s: %s.", _db_path, ErrorDescription.describe(detail))
			_db_path = nil
			return false, "store_refused"
		end

		if not existed then
			Logger.info(LOG, "Bootstrapping schema into %s …", _db_path)
			if not _exec(schema) then
				Logger.error(LOG, "Schema execution failed.")
				_db_path = nil
				return false, "store_refused"
			end
			Logger.success(LOG, "Schema bootstrapped successfully.")
		end
	end
	local missing_utc, devices_sql = _read_open_probe()
	if missing_utc == nil then
		Logger.error(LOG, "Cannot inspect the device registry and the raw tables' UTC offset column.")
		_bootstrapped = false
		_db_path = nil
		return false, "store_refused"
	end
	if not _ensure_linux_device_schema(devices_sql) then
		Logger.error(LOG, "Unable to upgrade device registry for Linux support.")
		_bootstrapped = false
		_db_path = nil
		return false, "store_refused"
	end

	if not _ensure_utc_offset_column(missing_utc) then
		_bootstrapped = false
		_db_path = nil
		return false, "store_refused"
	end

	if not _ensure_media_schema() then
		_media_policy = nil
		_bootstrapped = false
		_db_path = nil
		return false, "store_refused"
	end

	-- This admission belongs to the successfully opened store. A failed
	-- initializer must never let another path skip its canonical bootstrap.
	_bootstrapped = true
	Logger.debug(LOG, "SQLite database open: %s", _db_path)
	return true
end

function M.open_db(db_path, opts)
	local opened, failure = _open_db(db_path, opts)
	-- A refused open leaves no store, so no child may keep one open.
	if not opened and _db_path == nil then SqliteChild.close() end
	return opened, failure
end

--- Closes the database connection (no-op for CLI-based backend, but cleans up state).
function M.close_db()
	if M.has_private_file_debt() then
		Logger.error(LOG, "Private SQLite file cleanup remains unresolved; close cannot acknowledge it.")
		return false
	end
	if _flush_owner and not _flush_owner:is_settled() then return false end
	if _media_terminal_debt ~= nil then
		Logger.error(LOG, "Semantic media terminal cleanup remains unresolved; ambiguous pipe close is not retried.")
		return false
	end
	_media_policy = nil
	_db_path = nil
	_bootstrapped = false
	_persistent_child = false
	-- The flush worker holds the store open too; it ends on the event loop.
	M.release_flush_transport()
	-- The child holds the store open: end it and wait for it.
	SqliteChild.close(require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms"))
	Logger.debug(LOG, "SQLite database closed.")
end

--- Returns the current database path (for diagnostics).
--- @return string|nil
function M.get_db_path()
	return _db_path
end

--- Returns the dashboard cache revision, or nil when no database is open.
function M.get_revision()
	if not M.is_available() then return nil end
	return tonumber(_query_scalar(Queries.render("meta.rev", "cli_json")))
end

--- Registers (or updates) the current device in the devices table.
--- @param device_id      string Unique device identifier (e.g. hostname).
--- @param device_name    string Human-readable device name.
--- @param os_name        string "linux".
--- @param os_version     string Kernel version or distro name.
--- @param host_signature string Host-specific fingerprint.
--- @return boolean True only when the native registration write is acknowledged.
function M.register_device(device_id, device_name, os_name, os_version, host_signature)
	if not M.is_available() then return false end

	local now = os.date("!%Y-%m-%dT%H:%M:%SZ")
	local sql = "BEGIN IMMEDIATE;\n" .. Queries.render("devices.upsert", "cli_json", {
		device_id = device_id, name = device_name or device_id, os = os_name or "linux",
		os_version = os_version or "", host_signature = host_signature or device_id,
		created_at = now, updated_at = now,
	}) .. "\nCOMMIT;\n"
	-- Refresh host metadata without replacing creation/import fields or schema
	-- extensions this registration does not own. REPLACE deleted that history.
	-- FAIL in an AFTER trigger can retain a partial autocommit update. Keep the
	-- registration in one explicit transaction; -bail closes and rolls it back
	-- after a refused statement or COMMIT, before the terminal receipt returns.
	local accepted = _exec(sql)
	if accepted then Logger.debug(LOG, "Device registered.") end
	return accepted
end

--- Whether semantic media entries can be stored now: an open database whose media
--- schema and five-key catalogue were admitted, with no unresolved media terminal.
--- @return boolean available
function M.media_available()
	return M.is_available() and _media_policy ~= nil and _media_terminal_debt == nil
end

--- Stores already admitted semantic media entries in one native transaction.
--- This port grants no native capture authority and never mutates pending input.
--- @param device_id string Persisted collector partition, not a fabricated source device.
--- @param events table Caller-owned admitted media press/release entries.
--- @param threshold_ms integer Shared inclusive tap threshold.
--- @return boolean committed Exact terminal COMMIT and pipe-close acknowledgement.
function M.insert_media_events(device_id, events, threshold_ms)
	if not M.is_available() or _media_policy == nil or _media_terminal_debt ~= nil then return false end
	local ok, plan = pcall(function()
		assert(type(events) == "table" and #events > 0, "Media batch requires events")
		local captured = {}
		for key in pairs(events) do
			assert(type(key) == "number" and key % 1 == 0 and key >= 1 and key <= #events, "Media batch must be dense")
		end
		for index = 1, #events do
			local source = events[index]
			assert(type(source) == "table", "Media event is missing")
			local event = {}
			for key, value in pairs(source) do event[key] = value end
			captured[index] = event
			MediaStore.raw_sql(device_id, index, event, Json.encode)
		end
		local batch = { media_ngram = {}, media_hold = {} }
		MediaStore.replay(_media_policy, batch, captured, threshold_ms)
		local derived = {}
		for _, row in pairs(batch.media_ngram) do derived[#derived + 1] = MediaStore.press_sql(device_id, row) end
		for _, row in pairs(batch.media_hold) do derived[#derived + 1] = MediaStore.hold_sql(device_id, row) end
		return { events = captured, derived = derived }
	end)
	if not ok then
		Logger.error(LOG, "Semantic media input admission refused.")
		return false
	end
	local first_id = _reserve_event_ids(#plan.events)
	if not first_id then return false end
	local statements = {}
	for index, event in ipairs(plan.events) do
		statements[#statements + 1] = MediaStore.raw_sql(device_id, first_id + index - 1, event, Json.encode)
	end
	for _, sql in ipairs(plan.derived) do statements[#statements + 1] = sql end
	statements[#statements + 1] = Queries.render("meta.rev_bump", "cli_json")
	return _exec("BEGIN IMMEDIATE;\n" .. table.concat(statements, "\n") .. "\nCOMMIT;", true)
end

--- Rebuilds only one collector's semantic projections under the shared SQL lock.
--- @param device_id string Exact collector partition.
--- @param threshold_ms integer Shared inclusive tap threshold.
--- @return boolean committed
function M.rebuild_media(device_id, threshold_ms)
	if not M.is_available() or _media_policy == nil or _media_terminal_debt ~= nil then return false end
	local ok, sql = pcall(MediaStore.rebuild_sql, device_id, threshold_ms)
	if not ok then return false end
	return _exec("BEGIN IMMEDIATE;\n" .. sql
		.. "\n" .. Queries.render("meta.rev_bump", "cli_json") .. "\nCOMMIT;", true)
end

--- Inserts a batch of keystroke events into the events_typing table.
--- Renders one raw batch through its builder, refusing a batch the statement
--- catalogue cannot render. A slot the catalogue refuses (a non-finite rate, a
--- value of the wrong type) raises there by design; uncontained, that raise
--- escaped insert_* as a Lua error where callers expect a false receipt and the
--- pending source to stay unacknowledged for a retry.
--- @param family string Key of _raw_sql.
--- @return string|false sql
local function _compose_raw(family, ...)
	local composed, sql = pcall(_raw_sql[family], ...)
	if not composed then
		Logger.error(LOG, "Raw %s batch refused: a row cannot be rendered as its statement (%s).",
			family, ErrorDescription.describe(sql))
		return false
	end
	return sql
end

--- Each event is a single keystroke row.
---
--- NOTE: the full keystats-walker processes individual keystrokes into
--- bursts, sessions, and ergo stats. Until that walker is wired on Linux, this
--- method records a single summary row per flush cycle — enough for the
--- dashboard to show daily totals and n-grams.
---
--- @param device_id  string   Device identifier.
--- @param events     table    Array of { ts, date, app, text, wpm?, layout? } event tables.
--- @param derived table|nil Optional { ngrams, daily } rows committed with their raw source.
_raw_sql.typing = function(device_id, events, first_id, derived)

	local statements = {}
	for i, ev in ipairs(events) do
		local event_id = first_id + i - 1

		-- `text` and `events_json` are the only columns holding what the user
		-- literally typed, so they are the only ones encrypted. Everything else
		-- is aggregate data the dashboard computes over, and encrypting it would
		-- cost every query a decryption it does not need.
		local raw_text = ev.text or ""
		local raw_json = ev.events_json or "[]"
		local text_id = MigrationPlan.iv_event_id(event_id, "text")
		local json_id = MigrationPlan.iv_event_id(event_id, "events_json")
		if not text_id or not json_id then return nil end
		local enc_text = TextCipher.encrypt(device_id, text_id, raw_text)
		local enc_json = TextCipher.encrypt(device_id, json_id, raw_json)
		if enc_text == nil or enc_json == nil then
			-- Encryption is on but could not run. Storing the plaintext would
			-- silently defeat the setting the user turned on, so drop the batch.
			Logger.error(LOG, "At-rest encryption failed — %d typing event(s) dropped rather than stored in clear.",
				#events)
			return false
		end

		-- WPM is a fractional rate in a REAL column, not an integer counter. The
		-- pointer activity is since the application's previous row (pointer_metrics).
		statements[i] = _render_event("events.typing", "cli_json", {
			device_id = device_id, id = event_id,
			ts = ev.ts or os.date("!%Y-%m-%d %H:%M:%S"), date = ev.date or os.date("%Y-%m-%d"),
			app = ev.app or "unknown", title = ev.title or "", url = "", field_role = "",
			layout = ev.layout or "", document_path = "",
			is_fullscreen = 0, in_meeting = 0,
			mouse_clicks = tonumber(ev.mouse_clicks) or 0, mouse_scrolls = tonumber(ev.mouse_scrolls) or 0,
			mouse_distance_px = tonumber(ev.mouse_distance_px) or 0,
			pause_before_ms = 0, battery_level = 0, audio_volume = 0,
			wpm = tonumber(ev.wpm) or 0, text = enc_text, rich_text = "", events_json = enc_json,
		})
	end

	local sql = table.concat(statements, "\n")
	if derived ~= nil then
		local composed, statements = pcall(function()
			assert(type(derived) == "table" and type(derived.ngrams) == "table" and type(derived.daily) == "table")
			local out = { sql }
			for _, group in ipairs(derived.ngrams) do
				out[#out + 1] = assert(_derived_sql.ngrams(device_id, group.date, group.app, group.ngrams, group.table_name))
			end
			local families = {
				chars_class = "chars_class", errors = "errors", hourly = "hourly", hourly_min5 = "hourly_min5",
				app_buckets = "app_bucket", bursts = "burst", sessions = "session", ergo = "ergo", layouts = "layout",
			}
			for family, rows in pairs(derived.daily) do
				local formatter = assert(_derived_sql[assert(families[family])])
				assert(type(rows) == "table")
				for _, row in ipairs(rows) do out[#out + 1] = assert(formatter(device_id, row)) end
			end
			return table.concat(out, "\n")
		end)
		if not composed then
			Logger.error(LOG, "Typing batch derived SQL composition refused; pending source remains unacknowledged.")
			return false
		end
		sql = statements
	end
	return sql
end

--- Commits one canonical raw typing batch and returns its native receipt.
function M.insert_typing_events(device_id, events, derived)
	if not M.is_available() then return end
	if type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("typing", device_id, events, first_id, derived)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Inserts canonical hotstring events matching the macOS/Windows table shape.
--- @param device_id string Device identifier.
--- @param events table Array of {ts,date,app,kind,trigger,replacement,h_type,net_saved_chars}.
_raw_sql.hotstrings = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		statements[#statements + 1] = _render_sealed("events.hotstring", "events_hotstring", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts or os.date("!%Y-%m-%d %H:%M:%S")),
			date = _text(ev.date or os.date("%Y-%m-%d")),
			app = _text(ev.app or "unknown"),
			kind = _text(ev.kind or "fired"),
			trigger = _text(ev.trigger or ""),
			replacement = _text(ev.replacement or ""),
			h_type = _text(ev.h_type or "unknown"),
			net_saved_chars = math.floor(tonumber(ev.net_saved_chars) or 0),
		})
	end
	return table.concat(statements, "\n")
end

--- Commits one canonical raw hotstrings batch and returns its native receipt.
function M.insert_hotstring_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("hotstrings", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- The nullable text, number and list values of an events_llm row. A column the event does
--- not carry is NULL, exactly as the other two drivers write it: the dashboard tells a
--- generation that reported no token count from one that reported zero.
local function _llm_text(value)
	if type(value) == "string" then return value end
end

local function _llm_number(value)
	if type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
		return value
	end
end

local function _llm_list(value)
	if type(value) == "table" then return Json.encode(Json.array(value)) end
end

--- Inserts LLM prediction events in the canonical events_llm shape macOS and Windows write.
---
--- kind is one of the table's CHECK values (generation, suggested, dismissed, accepted);
--- a fifth value would be dropped silently by INSERT OR IGNORE, so it is refused here.
--- @param device_id string Device identifier.
--- @param events table Array of { ts, date, app, kind, count?, prediction?, predictions?,
---   all_predictions?, chosen_index?, deletes?, deleted_text?, net_saved_chars?,
---   prompt_tokens?, completion_tokens?, total_tokens?, est_cost_usd? }.
_raw_sql.llm = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		local kind = ev.kind
		if kind ~= "generation" and kind ~= "suggested" and kind ~= "dismissed" and kind ~= "accepted" then
			Logger.error(LOG, "LLM event batch refused: '%s' is not an events_llm kind.", tostring(kind))
			return nil
		end
		statements[#statements + 1] = _render_sealed("events.llm", "events_llm", {
			device_id = device_id, id = first_id + i - 1,
			ts = ev.ts or os.date("!%Y-%m-%d %H:%M:%S"), date = ev.date or os.date("%Y-%m-%d"),
			app = ev.app or "unknown", kind = kind,
			context = _llm_text(ev.context), predictions_json = _llm_list(ev.predictions),
			prediction = _llm_text(ev.prediction), all_predictions_json = _llm_list(ev.all_predictions),
			chosen_index = _llm_number(ev.chosen_index), deletes = _llm_number(ev.deletes),
			deleted_text = _llm_text(ev.deleted_text), net_saved_chars = _llm_number(ev.net_saved_chars),
			count = _llm_number(ev.count), prompt_tokens = _llm_number(ev.prompt_tokens),
			completion_tokens = _llm_number(ev.completion_tokens), total_tokens = _llm_number(ev.total_tokens),
			est_cost_usd = _llm_number(ev.est_cost_usd),
		})
	end
	return table.concat(statements, "\n")
end

--- Commits one canonical raw LLM batch and returns its native receipt.
function M.insert_llm_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("llm", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Inserts shortcut firings — the actions a user triggers that type no text.
---
--- macOS has written this table since its keystats existed; this driver wrote
--- nothing, so CapsWord, the selection transforms, the wrapping pairs and every
--- action an extension registers were invisible in the metrics. "What did I
--- actually use" is the question the dashboard exists to answer, and it could
--- only ever answer it about hotstrings here.
---
--- Both columns are TEXT NOT NULL: an event with no key name still records that
--- something fired, which is worth more than a row lost to INSERT OR IGNORE.
--- @param device_id string
--- @param events table Array of { ts, date, app, key }.
--- @return boolean|nil
_raw_sql.shortcuts = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		statements[#statements + 1] = _render_event("events.shortcut", "cli_json", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts or os.date("!%Y-%m-%d %H:%M:%S")),
			date = _text(ev.date or os.date("%Y-%m-%d")),
			app = _text(ev.app or "unknown"),
			key = _text(ev.key or ""),
		})
	end
	return table.concat(statements, "\n")
end

--- Commits one canonical raw shortcuts batch and returns its native receipt.
function M.insert_shortcut_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("shortcuts", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Inserts foreground transitions in the shared events_app_switch format.
--- @param device_id string Device identifier.
--- @param events table Array of {ts,date,prev_app,next_app,duration_ms}.
_raw_sql.switches = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		statements[#statements + 1] = _render_event("events.app_switch", "cli_json", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts or os.date("!%Y-%m-%d %H:%M:%S")),
			date = _text(ev.date or os.date("%Y-%m-%d")),
			prev_app = _text(ev.prev_app or ""),
			next_app = _text(ev.next_app or ""),
			duration_ms = math.floor(tonumber(ev.duration_ms) or 0),
		})
	end
	return table.concat(statements, "\n")
end

--- Inserts window title changes in the shared events_window_switch format.
--- @param device_id string Device identifier.
--- @param events table Array of {ts,date,app,prev_title,next_title,duration_ms}.
_raw_sql.windows = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		statements[#statements + 1] = _render_event("events.window_switch", "cli_json", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts), date = _text(ev.date), app = _text(ev.app),
			prev_title = _text(ev.prev_title), next_title = _text(ev.next_title),
			duration_ms = math.floor(ev.duration_ms),
		})
	end
	return table.concat(statements, "\n")
end

--- Inserts typing session events in the shared events_session format.
--- kind is one of the table's CHECK values; another would be dropped silently by
--- INSERT OR IGNORE, so the batch is refused.
--- @param device_id string Device identifier.
--- @param events table Array of {ts,date,kind,duration_ms?}.
_raw_sql.sessions = function(device_id, events, first_id)
	local kinds = { session_start = true, session_end = true, idle_start = true, idle_end = true }
	local statements = {}
	for i, ev in ipairs(events) do
		if not kinds[ev.kind] then
			Logger.error(LOG, "Session event batch refused: '%s' is not an events_session kind.", tostring(ev.kind))
			return nil
		end
		statements[#statements + 1] = _render_event("events.session", "cli_json", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts), date = _text(ev.date), kind = ev.kind,
			duration_ms = type(ev.duration_ms) == "number" and math.floor(ev.duration_ms) or nil,
		})
	end
	return table.concat(statements, "\n")
end

--- Inserts machine transitions in the shared events_system format.
--- @param device_id string Device identifier.
--- @param events table Array of {ts,date,action,metadata?}.
_raw_sql.system = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		assert(type(ev.action) == "string" and ev.action ~= "", "a system event needs its action")
		statements[#statements + 1] = _render_event("events.system", "cli_json", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts), date = _text(ev.date), action = ev.action,
			metadata_json = type(ev.metadata) == "table" and Json.encode(ev.metadata) or nil,
		})
	end
	return table.concat(statements, "\n")
end

--- Renders connectivity transitions as the Windows events_network rows.
--- @param events table Array of { ts, date, kind, app, meta }.
_raw_sql.network = function(device_id, events, first_id)
	local statements = {}
	for i, ev in ipairs(events) do
		assert(type(ev.kind) == "string" and ev.kind ~= "", "a network event needs its kind")
		statements[#statements + 1] = _render_event("events.network", "cli_json", {
			device_id = device_id, id = first_id + i - 1,
			ts = _text(ev.ts), date = _text(ev.date), kind = ev.kind, app = _text(ev.app),
			meta_json = Json.encode(type(ev.meta) == "table" and ev.meta or {}),
		})
	end
	return table.concat(statements, "\n")
end

--- Renders clipboard copy, paste and burst rows as the Windows events_clipboard
--- rows, through the one statement both Lua drivers share.
--- @param events table Array of { ts, date, kind, app, meta }.
_raw_sql.clipboard = function(device_id, events, first_id)
	local ClipboardEvents = require("metrics.engine.capture.clipboard_events")
	local statements = {}
	for i, ev in ipairs(events) do
		assert(ClipboardEvents.KINDS[ev.kind] and type(ev.meta) == "table", "Invalid clipboard event")
		local ts = _text(ev.ts)
		statements[#statements + 1] = ClipboardEvents.insert_sql({
			device_id = device_id, id = first_id + i - 1,
			ts = ts, date = _text(ev.date), kind = ev.kind, app = _text(ev.app),
			meta_json = Json.encode(ev.meta), utc_offset_min = LocalTime.offset_of_utc(ts, HostZone),
		})
	end
	return table.concat(statements, "\n")
end

--- Renders one family of the Windows generic (kind, app, meta_json) rows.
--- @param statement string Catalogue statement.
--- @param kinds table The family's kinds and their metadata keys.
--- @return function renderer (device_id, events, first_id) -> sql
local function _kind_meta_rows(statement, kinds)
	return function(device_id, events, first_id)
		local statements = {}
		for i, ev in ipairs(events) do
			assert(kinds[ev.kind] ~= nil and type(ev.meta) == "table", "Invalid " .. statement .. " event")
			statements[i] = _render_event(statement, "cli_json", {
				device_id = device_id, id = first_id + i - 1,
				ts = _text(ev.ts), date = _text(ev.date), kind = ev.kind, app = _text(ev.app),
				meta_json = Json.encode(ev.meta),
			})
		end
		return table.concat(statements, "\n")
	end
end

--- Window geometry, state and monitor changes as the Windows events_window_topo rows.
_raw_sql.window_topo = _kind_meta_rows("events.window_topo", require("metrics.engine.system.window_topology").KINDS)

--- Capture-program presence as the Windows events_av rows.
_raw_sql.av = _kind_meta_rows("events.av", require("metrics.engine.system.capture_presence").KINDS)

--- Renders the portable trigger ROI payload without dropping its typed metadata.
--- @param events table Array of { ts, date, kind, app, meta }.
_raw_sql.roi = function(device_id, events, first_id)
	local statements = {}
	local kinds = { roi_snapshot = true, new_trigger_candidate = true, trigger_halflife = true }
	for index, event in ipairs(events) do
		assert(kinds[event.kind] == true and type(event.meta) == "table", "Invalid trigger ROI event")
		if event.kind == "roi_snapshot" then
			for key, value in pairs(event.meta) do
				assert((key == "session_saved" or key == "session_fired") and type(value) == "number"
					and value == value and value >= 0 and value < math.huge, "Invalid numeric ROI snapshot")
			end
			assert(type(event.meta.session_saved) == "number" and type(event.meta.session_fired) == "number", "Incomplete ROI snapshot")
		end
		statements[#statements + 1] = _render_sealed("events.roi", "events_roi", {
			device_id = device_id, id = first_id + index - 1,
			ts = event.ts, date = event.date, kind = event.kind, app = event.app,
			meta_json = Json.encode(event.meta),
		})
	end
	return table.concat(statements, "\n")
end

--- Plans admitted semantic media entries as raw events_system rows and their
--- derived press and hold rows, so the flush that owns the raw source commits
--- its projections in the same transaction (media never reaches the numeric
--- heatmap tables).
--- @param device_id string Persisted collector partition.
--- @param events table Ordered physical_media_press/release entries.
--- @param first_id integer First reserved raw-event identifier.
--- @param threshold_ms integer Shared inclusive tap threshold.
_raw_sql.media = function(device_id, events, first_id, threshold_ms)
	assert(_media_policy ~= nil, "Semantic media policy is not admitted")
	local statements, batch = {}, { media_ngram = {}, media_hold = {} }
	MediaStore.replay(_media_policy, batch, events, threshold_ms)
	for index, event in ipairs(events) do
		statements[#statements + 1] = MediaStore.raw_sql(device_id, first_id + index - 1, event, Json.encode)
	end
	for _, row in pairs(batch.media_ngram) do statements[#statements + 1] = MediaStore.press_sql(device_id, row) end
	for _, row in pairs(batch.media_hold) do statements[#statements + 1] = MediaStore.hold_sql(device_id, row) end
	return table.concat(statements, "\n")
end

--- Commits one canonical raw system-event batch and returns its native receipt.
function M.insert_system_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("system", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw connectivity batch and returns its native receipt.
function M.insert_network_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("network", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw clipboard batch and returns its native receipt.
function M.insert_clipboard_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("clipboard", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw window-topology batch and returns its native receipt.
function M.insert_window_topo_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("window_topo", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw capture-presence batch and returns its native receipt.
function M.insert_av_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("av", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw session-event batch and returns its native receipt.
function M.insert_session_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("sessions", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw window-switch batch and returns its native receipt.
function M.insert_window_switch_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("windows", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Commits one canonical raw switches batch and returns its native receipt.
function M.insert_app_switch_events(device_id, events)
	if not M.is_available() or type(events) ~= "table" or #events == 0 then return end
	local first_id = _reserve_event_ids(#events)
	if not first_id then return false end
	local sql = _compose_raw("switches", device_id, events, first_id)
	if not sql then return false end
	return _exec_raw_batch(sql)
end

--- Upserts per-app daily aggregate counters into agg_app_day.
--- @param device_id string Device identifier.
--- @param date      string "YYYY-MM-DD".
--- @param app       string Application name.
--- @param fields    table  Field→value map (e.g. {chars=500, time_ms=120000}).
_derived_sql.app_day = function(device_id, date, app, fields)
	if type(fields) ~= "table" then return end

	local allowed = {
		chars = true, time_ms = true, app_time_ms = true,
		hs_chars = true, hs_triggers = true, hs_input_chars = true,
		llm_chars = true, llm_triggers = true, llm_input_chars = true,
		-- How many suggestions were OFFERED, as against the triggers above, which
		-- count the ones taken. The acceptance rate is the ratio of the two, and
		-- with the denominator never written it read as zero on a driver whose
		-- suggestions were being accepted all day.
		hs_suggested = true, llm_suggested = true,
	}
	-- Only a positive counter is added; any other field adds nothing.
	local any = false
	local function counted(name)
		local v = fields[name]
		if allowed[name] and type(v) == "number" and v > 0 then
			any = true
			return math.floor(v)
		end
		return 0
	end

	local sql = Queries.render("agg.app_day", "cli_json", {
		device_id = device_id, date = date, app = app,
		chars = counted("chars"), pauses = 0, time_ms = counted("time_ms"), think_time_ms = 0,
		hs_chars = counted("hs_chars"), llm_chars = counted("llm_chars"),
		hs_triggers = counted("hs_triggers"), llm_triggers = counted("llm_triggers"),
		hs_suggested = counted("hs_suggested"), llm_suggested = counted("llm_suggested"),
		hs_input_chars = counted("hs_input_chars"), llm_input_chars = counted("llm_input_chars"),
		app_time_ms = counted("app_time_ms"),
	})
	if not any then return end
	return sql
end

--- Commits one canonical app day upsert and returns its native receipt.
function M.upsert_app_day(device_id, date, app, fields)
	if not M.is_available() then return end
	local sql = _derived_sql.app_day(device_id, date, app, fields)
	if not sql then return end
	return _exec(sql)
end

--- Upserts the per-app-day character-class breakdown.
---
--- The five counts are summed because a flush lands every few seconds and the
--- day's composition is their total. The first and last typed minute are not:
--- they are a MIN and a MAX, taken in SQL so a late flush cannot move the first
--- keystroke of the morning forward.
--- @param row table { date, app, letter, digit, punct, space, other,
---        first_typed_min?, last_typed_min? }
_derived_sql.chars_class = function(device_id, row)
	if type(row) ~= "table" then return end
	-- An empty minute is no minute: NULL, which the MIN and MAX in SQL ignore.
	local function text_or_nil(value)
		if type(value) ~= "string" or value == "" then return nil end
		return value
	end
	local sql = Queries.render("agg.chars_class", "cli_json", {
		device_id = device_id, date = row.date, app = row.app,
		letter = math.floor(tonumber(row.letter) or 0), digit = math.floor(tonumber(row.digit) or 0),
		punct = math.floor(tonumber(row.punct) or 0), space = math.floor(tonumber(row.space) or 0),
		other = math.floor(tonumber(row.other) or 0),
		first_typed_min = text_or_nil(row.first_typed_min), last_typed_min = text_or_nil(row.last_typed_min),
	})
	return sql
end

--- Commits one canonical chars class upsert and returns its native receipt.
function M.upsert_chars_class(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.chars_class(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts the per-app-day error analysis.
---
--- `cascade_max_len` is a MAX and everything else a sum, for the same reason:
--- the longest correction of the day does not get longer by being flushed twice.
--- @param row table { date, app, bs_total, cascade_count, cascade_max_len,
---        recovery_sum_ms, recovery_count }
_derived_sql.errors = function(device_id, row)
	if type(row) ~= "table" then return end
	local sql = Queries.render("agg.errors", "cli_json", {
		device_id = device_id, date = row.date, app = row.app,
		bs_total = math.floor(tonumber(row.bs_total) or 0),
		cascade_count = math.floor(tonumber(row.cascade_count) or 0),
		cascade_max_len = math.floor(tonumber(row.cascade_max_len) or 0),
		recovery_sum_ms = math.floor(tonumber(row.recovery_sum_ms) or 0),
		recovery_count = math.floor(tonumber(row.recovery_count) or 0),
	})
	return sql
end

--- Commits one canonical errors upsert and returns its native receipt.
function M.upsert_errors(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.errors(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts one hour of the activity histogram.
--- @param row table { date, app, hour, c, e, em, es, e_buckets? }
_derived_sql.hourly = function(device_id, row)
	if type(row) ~= "table" then return end
	local sql = Queries.render("agg.hourly", "cli_json", {
		device_id = device_id, date = row.date, app = row.app, hour = tostring(row.hour or ""),
		c = math.floor(tonumber(row.c) or 0), e = math.floor(tonumber(row.e) or 0),
		em = math.floor(tonumber(row.em) or 0), es = math.floor(tonumber(row.es) or 0),
		e_buckets_json = Json.encode(row.e_buckets or {}),
	})
	return sql
end

--- Commits one canonical hourly upsert and returns its native receipt.
function M.upsert_hourly(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.hourly(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts one five-minute slot of the fine-grained activity histogram.
--- @param row table { date, app, slot, c, e, es, e_buckets? }
_derived_sql.hourly_min5 = function(device_id, row)
	if type(row) ~= "table" then return end
	local sql = Queries.render("agg.hourly_min5", "cli_json", {
		device_id = device_id, date = row.date, app = row.app, slot = tostring(row.slot or ""),
		c = math.floor(tonumber(row.c) or 0), e = math.floor(tonumber(row.e) or 0),
		es = math.floor(tonumber(row.es) or 0), e_buckets_json = Json.encode(row.e_buckets or {}),
	})
	return sql
end

--- Commits one canonical hourly min5 upsert and returns its native receipt.
function M.upsert_hourly_min5(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.hourly_min5(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts one pause-threshold bucket for an application-day.
---
--- The buckets are cumulative: a row for 5000 ms holds every delay at or below
--- five seconds, so the dashboard's "ignore pauses longer than…" control reads
--- one row and gets a total rather than a slice.
--- @param row table { date, app, bucket_ms, time_sum, credited, hs_in_t, hs_in_c,
---        llm_in_t, llm_in_c } — the last four are the trigger keystrokes a
---        hotstring or a prediction erased, credited the same way.
_derived_sql.app_bucket = function(device_id, row)
	if type(row) ~= "table" then return end
	local sql = Queries.render("agg.buckets", "cli_json", {
		device_id = device_id, date = row.date, app = row.app,
		bucket_ms = math.floor(tonumber(row.bucket_ms) or 0), time_sum = math.floor(tonumber(row.time_sum) or 0),
		credited = math.floor(tonumber(row.credited) or 0),
		hs_input_time_sum = math.floor(tonumber(row.hs_in_t) or 0),
		hs_input_credited = math.floor(tonumber(row.hs_in_c) or 0),
		llm_input_time_sum = math.floor(tonumber(row.llm_in_t) or 0),
		llm_input_credited = math.floor(tonumber(row.llm_in_c) or 0),
	})
	return sql
end

--- Commits one canonical app bucket upsert and returns its native receipt.
function M.upsert_app_bucket(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.app_bucket(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts the per-app-day burst record.
---
--- `max_cpm` and `max_chars` are records and take a MAX; the counts and the
--- moment sums add. The length histogram is a JSON object merged in SQL, since
--- each flush only knows about the bursts it saw.
--- @param row table { date, app, count_total, max_cpm, max_chars, length_buckets,
---        inter_count, inter_sum, inter_sumsq }
_derived_sql.burst = function(device_id, row)
	if type(row) ~= "table" then return end
	local parts = {}
	for label, count in pairs(row.length_buckets or {}) do
		if type(count) == "number" and count > 0 then
			parts[#parts + 1] = string.format('%s:%d',
				Json.encode(tostring(label)), math.floor(count))
		end
	end
	local buckets_json = "{" .. table.concat(parts, ",") .. "}"
	local sql = Queries.render("agg.burst", "cli_json", {
		device_id = device_id, date = row.date, app = row.app,
		count_total = math.floor(tonumber(row.count_total) or 0), max_cpm = tonumber(row.max_cpm) or 0,
		max_chars = math.floor(tonumber(row.max_chars) or 0), length_buckets_json = buckets_json,
		inter_delay_count = math.floor(tonumber(row.inter_count) or 0),
		inter_delay_sum = math.floor(tonumber(row.inter_sum) or 0),
		inter_delay_sumsq = math.floor(tonumber(row.inter_sumsq) or 0),
	})
	return sql
end

--- Commits one canonical burst upsert and returns its native receipt.
function M.upsert_burst(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.burst(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Deletes the scores the previous category store kept in `meta`, once the
--- shared category file holds them (keystats/app_category_file).
--- @return boolean deleted
function M.drop_legacy_category_scores()
	if not M.is_available() then return false end
	local prefix = AppCategoryStore.LEGACY_SCORE_PREFIX
	return _exec(string.format("DELETE FROM meta WHERE substr(key, 1, %d) = '%s';", #prefix, _sql_escape(prefix)))
end

-- How many window titles one application-day keeps. From the shared accumulator
-- so the three drivers cap at the same place; the schema's own comment says the
-- trimming belongs to the ingest pipeline, which is here.
local TITLE_CAP_PER_APP_DAY =
	require("metrics.engine.aggregator.helpers").TITLE_CAP_PER_APP_DAY

--- Upserts one window title's counters for an application-day.
---
--- Trimmed after the insert rather than before: which titles survive depends on
--- every title of the day, and the caller only knows the ones in this flush.
--- Lowest (c + ms) first, so a window the user glanced at loses to one they
--- worked in.
--- @param row table { date, app, title, c, ms }
_derived_sql.title = function(device_id, row)
	if type(row) ~= "table" then return end
	if type(row.title) ~= "string" or row.title == "" then return end
	local sql = Queries.render("agg.title", "cli_json", {
		device_id = device_id, date = row.date, app = row.app, title = row.title,
		c = math.floor(tonumber(row.c) or 0), ms = math.floor(tonumber(row.ms) or 0),
	}) .. "\n" .. Queries.render("agg.title_prune", "cli_json", {
		device_id = device_id, date = row.date, app = row.app, cap = math.floor(TITLE_CAP_PER_APP_DAY),
	})
	return sql
end

--- Commits one canonical title upsert and returns its native receipt.
function M.upsert_title(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.title(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Reads the exact collector device/day baseline without aggregating devices.
--- @param device_id string Collector identity.
--- @param date string Calendar day.
--- @return table|nil row Persisted cumulative row, or nil when absent.
--- @return boolean accepted False when the native read or row is refused.
function M.read_system_day(device_id, date)
	if not M.is_available() or type(device_id) ~= "string" or device_id == ""
		or type(date) ~= "string" or date == "" then return nil, false end
	local fields = {
		"wifi_changes", "space_switches", "battery_sum", "battery_count", "battery_min",
		"battery_max", "audio_muted_ms", "locked_ms", "sleep_ms", "awake_ms",
		"passive_count", "night_wake_count",
	}
	local pairs = { "'date',date" }
	for _, field in ipairs(fields) do pairs[#pairs + 1] = "'" .. field .. "'," .. field end
	local body = _query_output("SELECT json_object(" .. table.concat(pairs, ",")
		.. ") FROM agg_system_day WHERE device_id='" .. _sql_escape(device_id)
		.. "' AND date='" .. _sql_escape(date) .. "';")
	if body == nil then return nil, false end
	if body == "" then return nil, true end
	local ok, row = pcall(Json.decode_lossless, body)
	if not ok or type(row) ~= "table" or Json.is_array(row) or Json.is_null(row)
		or row.date ~= date then return nil, false end
	for _, field in ipairs(fields) do
		local value = row[field]
		if Json.is_null(value) then value = nil end
		if value == nil and (field == "battery_sum" or field == "battery_count") then value = 0 end
		if value == nil and (field == "battery_min" or field == "battery_max") then
			row[field] = nil
		elseif type(value) == "number" then
			row[field] = value
		else
			return nil, false
		end
	end
	return row, true
end

--- Upserts the machine's own state for a day.
---
--- Every duration sums; the battery bounds are a MIN and a MAX. Sent as the
--- running total rather than as a delta, and the row REPLACES rather than adds,
--- because the sampler holds one accumulating day in memory — adding would
--- count every earlier minute again on each flush.
--- @param row table The accumulated day from system_metrics.
_derived_sql.system_day = function(device_id, row)
	if type(row) ~= "table" then return end
	if type(row.date) ~= "string" or row.date == "" then return end
	local function number_or_null(value)
		local n = tonumber(value)
		if not n then return "NULL" end
		return string.format("%d", math.floor(n))
	end
	local sql = string.format(
		"INSERT INTO agg_system_day (device_id, date, wifi_changes, space_switches, "
		.. "battery_sum, battery_count, battery_min, battery_max, audio_muted_ms, "
		.. "locked_ms, sleep_ms, awake_ms, passive_count, night_wake_count) "
		.. "VALUES ('%s','%s',%d,%d,%s,%s,%s,%s,%d,%d,%d,%d,%d,%d) "
		.. "ON CONFLICT(device_id, date) DO UPDATE SET "
		.. "wifi_changes = excluded.wifi_changes, space_switches = excluded.space_switches, "
		.. "battery_sum = excluded.battery_sum, battery_count = excluded.battery_count, "
		.. "battery_min = excluded.battery_min, battery_max = excluded.battery_max, "
		.. "audio_muted_ms = excluded.audio_muted_ms, locked_ms = excluded.locked_ms, "
		.. "sleep_ms = excluded.sleep_ms, awake_ms = excluded.awake_ms, "
		.. "passive_count = excluded.passive_count, night_wake_count = excluded.night_wake_count;",
		_sql_escape(device_id), _sql_escape(row.date),
		math.floor(tonumber(row.wifi_changes) or 0),
		math.floor(tonumber(row.space_switches) or 0),
		number_or_null(row.battery_sum), number_or_null(row.battery_count),
		number_or_null(row.battery_min), number_or_null(row.battery_max),
		math.floor(tonumber(row.audio_muted_ms) or 0),
		math.floor(tonumber(row.locked_ms) or 0),
		math.floor(tonumber(row.sleep_ms) or 0),
		math.floor(tonumber(row.awake_ms) or 0),
		math.floor(tonumber(row.passive_count) or 0),
		math.floor(tonumber(row.night_wake_count) or 0))
	return sql
end

--- Commits one canonical system day upsert and returns its native receipt.
function M.upsert_system_day(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.system_day(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts one key's hold statistics for an application-day.
---
--- The tap and hold counts are what make this table worth having on a keyboard
--- whose whole design is dual-role keys: the average alone cannot say whether a
--- key is being used both ways or neither.
--- @param row table { date, app, keycode, sum_ms, count, max_ms, tap_count, hold_count }
_derived_sql.kc_hold = function(device_id, row)
	if type(row) ~= "table" then return end
	local keycode = tonumber(row.keycode)
	if not keycode then return end
	local sql = Queries.render("agg.kc_hold", "cli_json", {
		device_id = device_id, date = row.date, app = row.app, keycode = math.floor(keycode),
		sum_ms = math.floor(tonumber(row.sum_ms) or 0), count = math.floor(tonumber(row.count) or 0),
		max_ms = math.floor(tonumber(row.max_ms) or 0), tap_count = math.floor(tonumber(row.tap_count) or 0),
		hold_count = math.floor(tonumber(row.hold_count) or 0),
	})
	return sql
end

--- Commits one canonical kc hold upsert and returns its native receipt.
function M.upsert_kc_hold(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.kc_hold(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts how many keystrokes an application-day saw under one layout.
---
--- One row per (app, layout) rather than a single "current layout" column: a
--- day spent switching between two of them is two rows, and a column would have
--- to pick one and call the rest of the day a lie.
--- @param row table { date, app, layout, count }
_derived_sql.layout = function(device_id, row)
	if type(row) ~= "table" then return end
	if type(row.layout) ~= "string" or row.layout == "" then return end
	local sql = Queries.render("agg.layouts", "cli_json", {
		device_id = device_id, date = row.date, app = row.app, layout = row.layout,
		count = math.floor(tonumber(row.count) or 0),
	})
	return sql
end

--- Commits one canonical layout upsert and returns its native receipt.
function M.upsert_layout(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.layout(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts the per-app-day ergonomic record.
---
--- The two streak columns are records and take a MAX; the focus latency sums.
--- A day's longest same-finger run does not get longer by being flushed twice.
--- @param row table { date, app, same_finger_streak_max, same_hand_streak_max,
---        auto_repeat_count, focus_to_first_key_sum_ms, focus_to_first_key_count }
_derived_sql.ergo = function(device_id, row)
	if type(row) ~= "table" then return end
	local sql = Queries.render("agg.ergo", "cli_json", {
		device_id = device_id, date = row.date, app = row.app,
		same_finger_streak_max = math.floor(tonumber(row.same_finger_streak_max) or 0),
		same_hand_streak_max = math.floor(tonumber(row.same_hand_streak_max) or 0),
		auto_repeat_count = math.floor(tonumber(row.auto_repeat_count) or 0),
		focus_to_first_key_sum_ms = math.floor(tonumber(row.focus_to_first_key_sum_ms) or 0),
		focus_to_first_key_count = math.floor(tonumber(row.focus_to_first_key_count) or 0),
	})
	return sql
end

--- Commits one canonical ergo upsert and returns its native receipt.
function M.upsert_ergo(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.ergo(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts one application-to-application transition count for a day.
---
--- The pair is the key, not just the destination: the panel this feeds asks
--- which application the user leaves to reach another, and a count keyed on the
--- destination alone cannot answer that.
--- @param row table { date, app_from, app_to, count }
_derived_sql.switch_to = function(device_id, row)
	if type(row) ~= "table" then return end
	local sql = Queries.render("agg.switches_to", "cli_json", {
		device_id = device_id, date = row.date, app_from = row.app_from, app_to = row.app_to,
		count = math.floor(tonumber(row.count) or 0),
	})
	return sql
end

--- Commits one canonical switch to upsert and returns its native receipt.
function M.upsert_switch_to(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.switch_to(device_id, row)
	if not sql then return end
	return _exec(sql)
end

--- Upserts the per-app-day typing-session record.
---
--- The durations array is capped by the walk before it gets here, and truncated
--- again in SQL: a day of short sessions would otherwise grow one JSON array
--- without bound, and the dashboard only plots a sample of them.
--- @param row table { date, app, count_total, longest_ms, longest_chars,
---        total_active_ms, durations }
_derived_sql.session = function(device_id, row)
	if type(row) ~= "table" then return end
	local parts = {}
	for _, duration in ipairs(row.durations or {}) do
		parts[#parts + 1] = string.format("%d", math.floor(tonumber(duration) or 0))
	end
	local durations_json = "[" .. table.concat(parts, ",") .. "]"
	local sql = Queries.render("agg.session", "cli_json", {
		device_id = device_id, date = row.date, app = row.app,
		count_total = math.floor(tonumber(row.count_total) or 0),
		longest_ms = math.floor(tonumber(row.longest_ms) or 0),
		longest_chars = math.floor(tonumber(row.longest_chars) or 0),
		total_active_ms = math.floor(tonumber(row.total_active_ms) or 0),
		durations_json = durations_json, duration_cap = SESSION_DURATIONS_CAP,
	})
	return sql
end

--- Commits one canonical session upsert and returns its native receipt.
function M.upsert_session(device_id, row)
	if not M.is_available() then return end
	local sql = _derived_sql.session(device_id, row)
	if not sql then return end
	return _exec(sql)
end

-- Every n-gram family the shared schema declares, and the only names this
-- writer will target. A whitelist rather than a formatted parameter: the table
-- name cannot be escaped as a value, so an unchecked caller is an injection —
-- and the nine names are known at authoring time.
local NGRAM_TABLES = {
	ngram_chars = true, ngram_bigrams = true, ngram_trigrams = true,
	ngram_quadgrams = true, ngram_pentagrams = true, ngram_hexagrams = true,
	ngram_heptagrams = true, ngram_words = true, ngram_word_bigrams = true,
}

M.NGRAM_TABLES = NGRAM_TABLES

--- Inserts or upserts n-gram counts into one of the shared n-gram tables.
---
--- Took no table name until 2026-08-06 and always wrote ngram_chars, so this
--- driver produced single characters and nothing else. Eight of the nine
--- families the dashboard reads were empty by construction: the same-finger
--- bigram analysis, the word lists, the error analysis and the heatmap's
--- first/last counts all had nothing to read on Linux and rendered blank.
--- @param device_id string Device identifier.
--- @param date      string "YYYY-MM-DD".
--- @param app       string Application name.
--- @param ngrams    table  { [token] = count|{c=count,sources={source=count}} } map.
--- @param table_name string|nil One of NGRAM_TABLES; defaults to ngram_chars.
_derived_sql.ngrams = function(device_id, date, app, ngrams, table_name)
	if type(ngrams) ~= "table" then return end
	local target = table_name or "ngram_chars"
	if not NGRAM_TABLES[target] then
		Logger.error(LOG, "upsert_ngrams(): '%s' is not an n-gram table — nothing written.",
			tostring(target))
		return
	end

	-- One statement per token, in a script the caller runs as one batch: the rows
	-- are those one multi-row INSERT left, and the statement is the catalogue's.
	local statements = {}
	for token, value in pairs(ngrams) do
		local is_row  = type(value) == "table"
		local count   = is_row and value.c or value
		local sources = is_row and value.sources or nil
		-- Total delay, delay sample count and error count. Hardcoded to zero
		-- until 2026-08-06, which made every token read as free: the panel that
		-- ranks sequences by what they cost ranked a column of zeroes.
		local total_delay  = is_row and tonumber(value.td) or 0
		local delay_count  = is_row and tonumber(value.cd) or 0
		local error_count  = is_row and tonumber(value.e) or 0
		if type(count) == "number" and count > 0 then
			local source_parts = {}
			for source, source_count in pairs(sources or {}) do
				if type(source) == "string" and type(source_count) == "number" and source_count > 0 then
					source_parts[#source_parts + 1] = string.format('%s:%d',
					Json.encode(source), math.floor(source_count))
				end
			end
			statements[#statements + 1] = Queries.render("agg.ngram", "cli_json", {
				table = target, device_id = device_id, date = date, app = app, token = token,
				c = math.floor(count), td = math.floor(total_delay or 0),
				cd = math.floor(delay_count or 0), e = math.floor(error_count or 0),
				esrc_json = "{" .. table.concat(source_parts, ",") .. "}",
			})
		end
	end
	-- Keep the existing positive-row filter unchanged. Only a group that emits
	-- nothing takes the new no-op admission path used when an open walk settles.
	if #statements == 0 then
		local function nonnegative(number)
			return type(number) == "number" and number == number and number >= 0 and number < math.huge
		end
		for token, value in pairs(ngrams) do
			local is_row = type(value) == "table"
			local count = is_row and value.c or value
			local sources = is_row and value.sources or nil
			if type(token) ~= "string" or count ~= 0 or (sources ~= nil and type(sources) ~= "table") then return nil end
			if is_row then
				for _, field in ipairs({ "td", "cd", "e" }) do
					if value[field] ~= nil and not nonnegative(tonumber(value[field])) then return nil end
				end
			end
			for source, source_count in pairs(sources or {}) do
				if type(source) ~= "string" or not nonnegative(source_count) then return nil end
			end
		end
	end
	return table.concat(statements, "\n")
end

function M.upsert_ngrams(device_id, date, app, ngrams, table_name)
	if not M.is_available() then return end
	local sql = _derived_sql.ngrams(device_id, date, app, ngrams, table_name)
	if not sql or sql == "" then return end
	return _exec_raw_batch(sql)
end

--- Upserts physical Linux evdev scancodes. This is intentionally distinct
--- from ngram_chars: one key may emit different glyphs by layout/modifier, but
--- the scancode is the invariant physical location used by the heatmap.
--- @param scancodes table { [evdev_code] = count }.
_derived_sql.scancodes = function(device_id, date, app, scancodes)
	if type(scancodes) ~= "table" then return end
	local statements = {}
	for scancode, count in pairs(scancodes) do
		local code = tonumber(scancode)
		if code and code > 0 and type(count) == "number" and count > 0 then
			statements[#statements + 1] = Queries.render("agg.ngram_scancode", "cli_json", {
				device_id = device_id, date = date, app = app, scancode = code, c = count,
			})
		end
	end
	return table.concat(statements, "\n")
end

--- Commits one canonical scancodes upsert and returns its native receipt.
function M.upsert_scancodes(device_id, date, app, scancodes)
	if not M.is_available() then return end
	local sql = _derived_sql.scancodes(device_id, date, app, scancodes)
	if not sql then return end
	if sql == "" then return true end
	return _exec(sql)
end

--- The meta key holding one device's still-open sessions and bursts.
--- @param device_id string
--- @return string
local function open_walk_key(device_id)
	return "open_walk:" .. device_id
end

--- Replaces the device's open-walk record inside the flush transaction, so the
--- record and the rows it was cut from commit or roll back together.
--- @param encoded string JSON array produced by the collector (no raw NUL).
_derived_sql.open_walk = function(device_id, encoded)
	assert(type(encoded) == "string" and not encoded:find("[%z\n]"), "Invalid open-walk record")
	return Queries.render("meta.upsert", "cli_json", { key = open_walk_key(device_id), value = encoded })
end

--- Commits one open-walk record outside a flush and returns its native receipt.
function M.upsert_open_walk(device_id, encoded)
	if not M.is_available() then return end
	return _exec(_derived_sql.open_walk(device_id, encoded))
end

--- Reads the open-walk record the last committed flush left for this device.
--- @param device_id string
--- @return string|nil encoded JSON text, nil when no record exists.
--- @return boolean ok False when the read itself failed.
function M.read_open_walk(device_id)
	if not M.is_available() or type(device_id) ~= "string" or device_id == "" then return nil, false end
	local body = _query_output("SELECT value FROM meta WHERE key='" .. _sql_escape(open_walk_key(device_id)) .. "';")
	if body == nil then return nil, false end
	body = body:gsub("\n$", "")
	if body == "" then return nil, true end
	return body, true
end

--- Starts an immutable flush snapshot with one raw/derived transaction.
--- Reservation gaps are harmless; acknowledged IDs and SQL remain stable across
--- data-write retries. Only a unique durable marker resolves a lost COMMIT reply.
--- @param device_id string Device identifier.
--- @param payload table { raw = { typing, hotstrings, shortcuts, switches, llm, windows, sessions, system },
---   upserts }.
--- @return table|nil Owned logical operation; nil refuses before SQL dispatch.
function M.start_flush(device_id, payload)
	if not M.is_available() or (_flush_owner and not _flush_owner:is_settled()) then return nil end
	assert(type(device_id) == "string" and device_id ~= "")
	assert(type(payload) == "table" and type(payload.raw) == "table" and type(payload.upserts) == "table")
	local Process = require("core.fs.engine.sqlite_batch_process")
	if not Process.is_available() then return nil end
	local timeout_ms = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
	local function array(values)
		assert(type(values) == "table", "Invalid SQLite flush array")
		local length, entries = #values, 0
		for key, value in pairs(values) do
			assert(type(key) == "number" and key % 1 == 0 and key >= 1 and key <= length
				and type(value) == "table", "Invalid SQLite flush entry")
			entries = entries + 1
		end
		assert(entries == length, "Sparse SQLite flush array")
	end
	array(payload.upserts)
	for _, entry in ipairs(payload.upserts) do
		assert(type(entry.kind) == "string" and type(_derived_sql[entry.kind]) == "function"
			and type(entry.args) == "table", "Invalid SQLite flush intent")
	end
	-- A payload built before the LLM, window, session and system families existed
	-- carries none: that is an empty family.
	payload.raw.llm = payload.raw.llm or {}
	payload.raw.windows = payload.raw.windows or {}
	payload.raw.sessions = payload.raw.sessions or {}
	payload.raw.system = payload.raw.system or {}
	payload.raw.media = payload.raw.media or {}
	payload.raw.network = payload.raw.network or {}
	payload.raw.clipboard = payload.raw.clipboard or {}
	payload.raw.window_topo = payload.raw.window_topo or {}
	payload.raw.av = payload.raw.av or {}
	payload.raw.roi = payload.raw.roi or {}
	array(payload.raw.roi)
	-- New ROI text cannot enter an owned persistence operation under encryption.
	-- Historical ledger rows keep the capture policy under which they were saved.
	if not require("metrics.engine.privacy.roi_policy").current() then
		for index = #payload.raw.roi, 1, -1 do
			if payload.raw.roi[index].kind ~= "roi_snapshot" then table.remove(payload.raw.roi, index) end
		end
	end
	-- Media rows need the admitted policy and the tap threshold their holds are split by.
	if #payload.raw.media > 0 and (not M.media_available() or type(payload.media_threshold_ms) ~= "number") then
		return nil
	end
	local media_threshold_ms = payload.media_threshold_ms
	local path, count = _db_path, 0
	local families = { "typing", "hotstrings", "shortcuts", "switches", "llm", "windows", "sessions", "system", "media",
		"network", "clipboard", "window_topo", "av", "roi" }
	for _, name in ipairs(families) do
		array(payload.raw[name])
		count = count + #payload.raw[name]
	end
	count = math.max(1, count)
	local operation, state = {}, { phase = "reservation", child = nil, stopped = false, done = false }
	local sql, token, first_id

	local function dispatch(phase, body)
		state.phase = phase
		state.read_safe = false
		local called, child = pcall(Process.start, path, body, { timeout_ms = timeout_ms })
		if not called then state.phase = "uncertain"; return end
		state.child = child
		if not child then state.phase = phase .. "_retry" end
	end

	local function finish(committed, reason)
		state.done = true
		operation.result = { committed = committed == true, error = reason }
		-- The receipt has been consumed; no callback or diagnostic retains SQL.
		sql, payload = nil, nil
	end

	local function compose()
		local statements, cursor = {}, first_id
		for _, name in ipairs(families) do
			local rows = payload.raw[name]
			if #rows > 0 then
				statements[#statements + 1] = assert(_raw_sql[name](device_id, rows, cursor,
					name == "media" and media_threshold_ms or nil))
				cursor = cursor + #rows
			end
		end
		for _, entry in ipairs(payload.upserts) do
			local formatter = assert(_derived_sql[entry.kind])
			local args = { device_id }
			for _, value in ipairs(entry.args) do args[#args + 1] = value end
			local statement = formatter(unpack_values(args))
			assert(type(statement) == "string", "Invalid SQLite flush statement")
			if statement ~= "" then statements[#statements + 1] = statement end
		end
		statements[#statements + 1] = Queries.render("meta.rev_bump", "cli_json")
		statements[#statements + 1] = "INSERT INTO meta(key,value) VALUES ('" .. token .. "','committed');"
		return ".output /dev/null\nBEGIN IMMEDIATE;\n" .. table.concat(statements, "\n")
			.. "\nCOMMIT;\n.output stdout\nSELECT 1;\n"
	end

	local function resolve()
		dispatch("resolve", "SELECT COUNT(*) FROM meta WHERE key='" .. token .. "' AND value='committed';")
	end

	local function cleanup()
		state.committed = true
		dispatch("cleanup", "DELETE FROM meta WHERE key='" .. token .. "';")
		if state.phase == "cleanup_retry" then finish(true) end
	end

	function operation:is_settled() return state.done end
	function operation:phase() return state.phase end
	function operation:is_read_safe()
		return (state.done and state.committed == true) or state.read_safe == true
			or state.phase == "reservation_retry" or state.phase == "commit_retry"
			or state.phase == "compose_retry"
	end
	function operation:is_retryable()
		return not state.done and not state.stopped and state.phase:match("_retry$") ~= nil and state.child == nil
	end
	function operation:has_native_operation() return state.child ~= nil end
	function operation:cancel()
		state.stopped = true
		if state.child then state.child:cancel() end
		return self:is_settled()
	end
	function operation:retry()
		if not self:is_retryable() or state.stopped then return false end
		if state.phase == "reservation_retry" then dispatch("reservation", _reservation_sql(count))
		elseif state.phase == "commit_retry" then dispatch("commit", sql)
		elseif state.phase == "resolve_retry" then resolve()
		elseif state.phase == "cleanup_retry" then cleanup()
		elseif state.phase == "compose_retry" then
			local composed, body = pcall(compose)
			if composed then sql = body; dispatch("commit", sql) end
		end
		return true
	end
	function operation:pump()
		if state.done or state.phase == "uncertain" then return state.done end
		if not state.child then
			if state.stopped then
				if state.committed then finish(true)
				else finish(false, "SQLite persistence stopped without a conclusive commit receipt") end
			end
			return state.done
		end
		local result = state.child:poll()
		if not result then return false end
		-- poll() admits only exact child/pipe/group/timer settlement. A failed
		-- process can have committed; outcome is resolved on a fresh connection.
		state.child = nil
		if state.phase == "reservation" then
			local digits = result.ok and type(result.output) == "string" and result.output:match("^([1-9]%d*)\n$")
			local value = digits and tonumber(digits)
			if not value or value % 1 ~= 0 or value > EventIdPolicy.MAX_EXACT_LUA_CURSOR - count then
				state.phase = "reservation_retry"
				if state.stopped then finish(false, "SQLite ID reservation was not acknowledged") end
				return state.done
			end
			first_id = value
			token = "linux_flush_commit:" .. string.format("%.0f:%.0f", first_id, count)
			local composed, body = pcall(compose)
			if not composed then
				state.phase = "compose_retry"
				if state.stopped then finish(false, "SQLite flush composition was refused") end
				return state.done
			end
			sql = body
			if state.stopped then finish(false, "SQLite flush stopped before its data transaction")
			else dispatch("commit", sql) end
		elseif state.phase == "commit" then
			if result.ok and result.output == "1\n" then cleanup() else resolve() end
		elseif state.phase == "resolve" then
			if not result.ok or (result.output ~= "0\n" and result.output ~= "1\n") then
				state.phase = "resolve_retry"
				if state.stopped then finish(false, "SQLite COMMIT outcome remains unknown after native retirement") end
			elseif result.output == "1\n" then cleanup()
			elseif state.stopped then state.read_safe = true; finish(false, "SQLite flush was rolled back before shutdown")
			else state.phase = "commit_retry" end
		elseif state.phase == "cleanup" then
			-- Failed marker retirement leaves harmless durable evidence, never a
			-- reason to replay already committed data. Physical retirement is ACK.
			finish(true)
		end
		return state.done
	end

	_flush_owner = operation
	dispatch("reservation", _reservation_sql(count))
	return operation
end

--- Renders one derived upsert without running it, so a caller composing its
--- own transaction (the foreign ledger rebuild) writes exactly the rows a
--- local flush would.
--- @param kind string Derived family, such as "chars_class" or "ngrams".
--- @param device_id string Device the row belongs to.
--- @return string|nil sql Nil when the row writes nothing (an all-zero app day).
function M.derived_statement(kind, device_id, ...)
	local formatter = _derived_sql[kind]
	assert(type(formatter) == "function", "unknown derived family " .. tostring(kind))
	return formatter(device_id, ...)
end

--- Runs an arbitrary SQL script through the same stdin path as every write.
--- Exposed for the at-rest migration, which rewrites rows this module wrote and
--- must not open a second, less careful route to the database: the script it
--- builds embeds the characters the user typed, so it may never touch /tmp.
--- @param sql string Complete SQL script.
--- @return boolean True on success.
function M.exec_sql(sql)
	if not M.is_available() then return false end
	if type(sql) ~= "string" or sql == "" then return false end
	return _exec(sql)
end

--- Runs a SELECT and returns its output lines.
--- @param sql string Complete SELECT statement.
--- @return table|nil One entry per output line, or nil when unavailable/failed.
function M.query_rows(sql)
	if not M.is_available() then return nil end
	if type(sql) ~= "string" or sql == "" then return nil end
	local output = _query_output(sql)
	if output == nil then return nil end
	local lines = {}
	if output ~= "" then
		local framed = output:sub(-1) == "\n" and output or (output .. "\n")
		for line in framed:gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
	end
	return lines
end

--- Reads one meta key. Used by the migration to resume where it stopped rather
--- than re-reading every row of a year-long history at each daemon start.
--- @param key string
--- @return string|nil The stored value, or nil when absent.
function M.get_meta(key)
	if not M.is_available() or type(key) ~= "string" or key == "" then return nil end
	-- Native raw TEXT output stops at NUL and scalar line framing stops at LF.
	-- Quote just this value so the existing checked scalar path carries one line
	-- while the shared decoder restores every byte, including an empty string.
	local encoded = _query_scalar(Queries.render("meta.get", "cli_json", { key = key }))
	if encoded == nil then return nil end
	local ok, value = pcall(Json.decode, encoded)
	if not ok or type(value) ~= "string" then
		Logger.warn(LOG, "SQLite metadata read returned an invalid JSON string.")
		return nil
	end
	return value
end

--- Writes one meta key.
--- @param key   string
--- @param value string
--- @return boolean True on success.
function M.set_meta(key, value)
	if not M.is_available() or type(key) ~= "string" or key == "" then return false end
	return _exec(Queries.render("meta.set", "cli_json", { key = key, value = tostring(value) }))
end

--- Bumps the meta.rev counter so the view cache knows new data is available.
function M.bump_rev()
	if not M.is_available() then return end
	return _exec(Queries.render("meta.rev_bump", "cli_json"))
end

return M
