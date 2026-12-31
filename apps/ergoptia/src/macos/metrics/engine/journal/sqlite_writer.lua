--- metrics/engine/journal/sqlite_writer.lua

--- ==============================================================================
--- MODULE: Keystats SQLite Writer
--- DESCRIPTION:
--- Encapsulates all SQLite interactions for the keystats persistence layer.
--- Handles opening (or bootstrapping) db.sqlite from the canonical schema.sql,
--- building type-specific INSERT OR IGNORE statements for every event kind, and
--- maintaining the per-device sequential event-id counter.
---
--- DESIGN CONTRACT:
--- Callers must invoke M.init(deps) before any other function. The module
--- exposes a single open_db/close pair used by the log manager lifecycle, plus
--- the build_inserts dispatcher used by the ingest tick.
---
--- DEPENDENCIES:
--- - lib.logger (project-wide logger).
--- - hs.json, hs.sqlite3, hs.fs.
--- - Canonical SQLite schema: apps/ergoptia/src/common/metrics/data/db/schema.sql.
--- ==============================================================================

local M = {}

--- The cache's durable commit mode. The fresh-cache ledger replay turns it off
--- for its own batches and restores this value (log_manager, L64).
M.SYNCHRONOUS_PRAGMA = "PRAGMA synchronous = FULL;"

local hs      = hs
local fs      = require("hs.fs")
local json    = require("hs.json")
local sqlite3 = require("hs.sqlite3")

local Logger = require("core.logger.engine.logger")
local Paths  = require("core.fs.engine.paths")
local Queries = require("metrics.engine.queries")
local LocalTime = require("metrics.engine.local_time")
local HostZone = require("core.timing.host_zone")
local WindowTopology = require("metrics.engine.system.window_topology")
local CapturePresence = require("metrics.engine.system.capture_presence")
local NetworkTransitions = require("metrics.engine.system.network_transitions")
-- At-rest encryption of the typed-text columns. Hard require: the setting must
-- never silently degrade into "stored in clear".
local TextCipher = require("metrics.engine.privacy.text_cipher")
-- Statement shapes for the at-rest migration (section 8). Shared with Linux so
-- the two drivers cannot drift on which columns a conversion may rewrite.
local Migration  = require("metrics.engine.privacy.text_migration_core")
local NetworkName = require("metrics.engine.privacy.network_name")
local StoredRowChanges = require("metrics.engine.journal.stored_row_changes")
local Crypto = require("core.crypto.crypto")
local MediaStore = require("metrics.engine.media.store")
local Literal = require("core.fs.engine.sqlite.literal")
local LOG    = "keystats.sqlite_writer"





-- ===============================
-- ===============================
-- ======= 1/ Module State =======
-- ===============================
-- ===============================

--- Resolved path bundle (set by M.init).
local _paths = nil

--- Device object (set by M.init).
local _device_obj = nil

--- Device id shortcut (set by M.init).
local _device_id = nil

--- Open SQLite handle. nil until M.open_db() succeeds.
local _db = nil
-- A native backup keeps this exact source handle live across paced steps.
local _backup_source_lease = nil

--- Unadmitted startup handle whose native SQLite close refused cleanup.
local _startup_db_debt = nil

--- A failed close whose native wrapper was consumed or cannot be probed.
--- It cannot be closed again safely; only a fresh runtime can retire this debt.
local _terminal_db_close_debt = nil

--- A file close can consume its descriptor before reporting failure. Retain its
--- exact owner as unresolved debt, but never retry that ambiguous close.
local _schema_close_debt = nil

--- Per-device sequential event id counter.
local _next_event_id = 1

--- Whether M.init has been called.
local _initialized = false

--- events_system.action discriminator for a failed LLM generation.
--- These two event types have no dedicated table. events_llm cannot host the
--- failure because its `kind` column carries
--- CHECK (kind IN ('generation','suggested','dismissed','accepted')) — a row
--- with a fifth kind is SILENTLY dropped by INSERT OR IGNORE, which would
--- reproduce the very data loss this builder exists to stop. events_system.action
--- is a plain TEXT NOT NULL with no CHECK, so it stores the event durably today
--- without a schema change or a migration for already-created databases.
local ACTION_LLM_GENERATION_FAILED = "llm_generation_failed"

--- events_system.action discriminator for a native macOS autocorrect substitution.
local ACTION_SYS_AUTOCORRECT = "sys_autocorrect"

--- Optional accounting fields carried by every events_llm serializer and by
--- the existing-cache migration. Keeping both consumers on this one ordered
--- declaration prevents a field from being writable only on fresh installs or
--- being migrated without ever reaching an INSERT.
local LLM_ACCOUNTING_COLUMNS = {
	{ "prompt_tokens", "INTEGER" },
	{ "completion_tokens", "INTEGER" },
	{ "total_tokens", "INTEGER" },
	{ "est_cost_usd", "REAL" },
}





-- =======================================================
-- =======================================================
-- ======= 2/ Guards and Internal Timestamp Helper =======
-- =======================================================
-- =======================================================

--- Guards public functions against being called before M.init().
local function _require_init(func_name)
	if not _initialized then
		Logger.error(LOG, "'%s' called before M.init() — module non-functional.", func_name)
		return false
	end
	return true
end

--- Returns a "%Y-%m-%d HH:MM:SS.mmm" timestamp string (local time).
-- Single-sourced in metrics/engine/journal/timestamp.lua so the seconds and the .mmm
-- fraction share one wall clock (F-L1).
local _now_ts = require("metrics.engine.journal.timestamp").now_ts





-- ===================================
-- ===================================
-- ======= 3/ Schema Bootstrap =======
-- ===================================
-- ===================================

--- Resolve the canonical schema.sql path through the single shared-tree
--- resolver (Paths.shared) so the shared root lives in exactly one place.
local _SCHEMA_SQL_PATH = Paths.shared("metrics/data/db/schema.sql")

--- Read and retire one schema stream before admitting its SQL.
--- @param path string Canonical schema path.
--- @param label string Non-sensitive schema label for diagnostics.
--- @return string|nil body Full DDL only after read and close both succeed.
local function _read_schema_file(path, label)
	local opened, file, open_error = pcall(io.open, path, "r")
	if not opened or file == nil then
		Logger.error(LOG, "Cannot open %s: %s.", label, tostring(opened and open_error or file))
		return nil
	end
	local read_ok, body, read_error = pcall(file.read, file, "*a")
	local close_ok, closed, close_error = pcall(file.close, file)
	if not read_ok or type(body) ~= "string" then
		Logger.error(LOG, "Cannot read %s: %s.", label, tostring(read_ok and read_error or body))
	end
	if not close_ok or closed ~= true then
		_schema_close_debt = file
		Logger.error(LOG, "Cannot close %s; exact owner retained without retry: %s.",
			label, tostring(close_ok and close_error or closed))
		return nil
	end
	if not read_ok or type(body) ~= "string" then return nil end
	return body
end

--- Indexes schema.sql gained after caches already existed; the migration in
--- _initialize_db creates them from the schema's own statement.
local LATE_SCHEMA_INDEXES = { "idx_events_typing_device_ts_id" }

--- Read the canonical schema.sql from disk.
--- @return string|nil The full DDL text, or nil on IO error.
local function _read_schema_sql()
	return _read_schema_file(_SCHEMA_SQL_PATH, "schema.sql")
end





-- ===================================
-- ===================================
-- ======= 4/ SQLite Lifecycle =======
-- ===================================
-- ===================================

--- Close an owned handle, distinguishing retryable ownership from consumption.
--- The native binding consumes its database wrapper even when close returns an
--- error. Retrying that wrapper raises instead of retrying the native close.
--- @param db userdata Exact database owner.
--- @return boolean closed True only after the close reports success.
--- @return boolean retryable True only when the native probe confirms it is open.
local function _close_owned_db(db)
	local close_ok, close_result = pcall(db.close, db)
	if close_ok and (close_result == true or close_result == sqlite3.OK) then return true, false end
	local probe_ok, still_open = pcall(function() return db:isopen() end)
	if probe_ok and still_open == true then
		Logger.error(LOG, "SQLite close failed; open handle retained for retry: %s.", tostring(close_result))
		return false, true
	end
	_terminal_db_close_debt = db
	Logger.error(LOG, "SQLite close failed; consumed or unconfirmed handle quarantined until restart: %s (probe=%s).",
		tostring(close_result), tostring(still_open))
	return false, false
end

--- Retire the unadmitted database acquired for writer startup.
--- @param db userdata Exact candidate, never exposed through get_db.
local function _retire_startup_db(db)
	local closed, retryable = _close_owned_db(db)
	if not closed and retryable then _startup_db_debt = db end
end

--- Require the SQLite success code before admitting a startup write.
--- @param db userdata Candidate SQLite handle.
--- @param sql string Statement that must succeed.
--- @param phase string Non-sensitive operation label.
local function _exec_startup_sql(db, sql, phase)
	local rc = db:exec(sql)
	if rc ~= sqlite3.OK then
		error("SQLite startup " .. phase .. " failed: " .. tostring(db:errmsg()), 0)
	end
end

--- Check the canonical completion seed rather than mere file existence.
--- Opening SQLite creates a file before bootstrap can read or apply the schema.
--- The schema-version seed is written after every canonical table and index.
--- @param db userdata Candidate SQLite handle.
--- @return boolean complete True when the canonical bootstrap reached its seeds.
local function _schema_bootstrap_completed(db)
	local has_meta = false
	for _ in db:nrows("SELECT name FROM sqlite_master WHERE type='table' AND name='meta'") do
		has_meta = true
	end
	if not has_meta then return false end
	local complete = false
	for _ in db:nrows("SELECT value FROM meta WHERE key='schema_version'") do
		complete = true
	end
	return complete
end

--- Initialize an acquired database without publishing it to ingest consumers.
--- @param db userdata Candidate SQLite handle.
--- @param existed boolean Whether the cache already existed.
--- @return boolean initialized True after all startup operations completed.
--- @return number|nil next_event_id Persisted counter, published with the handle.
local function _initialize_db(db, existed)
	_exec_startup_sql(db, "PRAGMA journal_mode = DELETE;", "journal mode")
	_exec_startup_sql(db, M.SYNCHRONOUS_PRAGMA, "synchronous mode")
	_exec_startup_sql(db, "PRAGMA encoding = \"UTF-8\";", "encoding")
	-- A purge, this computer's or another's, deletes through this connection: its
	-- rows are overwritten, so no purged word stays in the pages SQLite frees
	_exec_startup_sql(db, Migration.SECURE_DELETE_SQL, "overwriting deleted text")

	if not existed or not _schema_bootstrap_completed(db) then
		Logger.start(LOG, "Bootstrapping fresh db.sqlite at %s…", _paths.sqlite_path)
		local schema = _read_schema_sql()
		if not schema then
			return false
		end
		local rc = db:exec(schema)
		if rc ~= sqlite3.OK then
			Logger.error(LOG, "Schema apply failed: %s.", db:errmsg())
			return false
		end
		Logger.success(LOG, "Schema applied (version 1).")
	end

	local media_schema = _read_schema_file(Paths.shared("metrics/data/db/media_schema.sql"), "semantic media schema")
	if media_schema == nil then
		return false
	end
	local apply_ok, apply_result = pcall(function()
		return db:exec(MediaStore.schema_transaction(media_schema))
	end)
	if not apply_ok or apply_result ~= sqlite3.OK then
		Logger.error(LOG, "Cannot apply semantic media schema: %s.", tostring(apply_result))
		local rollback_ok, rollback_result = pcall(db.exec, db, "ROLLBACK;")
		if not rollback_ok or rollback_result ~= sqlite3.OK then
			Logger.error(LOG, "Semantic media schema rollback failed: %s.", tostring(rollback_result))
		end
		return false
	end

	-- A cache built before the UTC offset column (maintainer decision KMD-1 of
	-- 2026-11-11) gains it on every raw table, and its purge triggers written
	-- before it are retired, in one transaction; the purge schema below then
	-- creates the current ones.
	local UtcOffsetColumn = require("metrics.engine.utc_offset_column")
	local missing = {}
	for row in db:nrows(UtcOffsetColumn.missing_query()) do missing[#missing + 1] = row.name end
	local offset_statements = UtcOffsetColumn.statements(missing)
	if #offset_statements > 0 then
		_exec_startup_sql(db, "BEGIN IMMEDIATE;\n" .. table.concat(offset_statements, "\n") .. "\nCOMMIT;",
			"UTC offset column")
		Logger.info(LOG, "db.sqlite gained the UTC offset column on %d raw table(s); older rows keep none.", #missing)
	end

	-- The purge tombstone triggers run on every open, so a cache built before
	-- them still applies a tombstone, from this writer or a replayed ledger.
	local purge_schema = _read_schema_file(Paths.shared("metrics/data/db/purge_schema.sql"), "metrics purge schema")
	if purge_schema == nil then
		return false
	end
	_exec_startup_sql(db, purge_schema, "metrics purge triggers")

	-- schema.sql applies only to fresh caches. An index it gained later is
	-- created on an existing cache from the schema's own statement (L19).
	local index_schema = nil
	for _, name in ipairs(LATE_SCHEMA_INDEXES) do
		local present = false
		for _ in db:nrows("SELECT name FROM sqlite_master WHERE type='index' AND name='" .. name .. "'") do
			present = true
		end
		if not present then
			index_schema = index_schema or _read_schema_sql()
			if not index_schema then return false end
			local statement = index_schema:match("CREATE INDEX IF NOT EXISTS " .. name .. " ON [^;]+;")
			if not statement then
				Logger.error(LOG, "schema.sql has no statement for index %s.", name)
				return false
			end
			if db:exec(statement) ~= sqlite3.OK then
				Logger.error(LOG, "Cannot create index %s: %s.", name, db:errmsg())
				return false
			end
			Logger.info(LOG, "Created cache index %s on an existing db.sqlite.", name)
		end
	end

	-- schema.sql applies only to fresh caches. Keep older caches writable when
	-- optional LLM accounting columns are introduced; duplicate-column errors are
	-- avoided by inspecting the published table shape first.
	local llm_columns = {}
	for row in db:nrows("PRAGMA table_info(events_llm)") do
		llm_columns[row.name] = true
	end
	for _, column in ipairs(LLM_ACCOUNTING_COLUMNS) do
		if not llm_columns[column[1]] then
			local rc = db:exec("ALTER TABLE events_llm ADD COLUMN " .. column[1] .. " " .. column[2])
			if rc ~= sqlite3.OK then
				Logger.error(LOG, "Cannot migrate events_llm.%s: %s.", column[1], db:errmsg())
				return false
			end
		end
	end

	-- Ensure meta keys exist (INSERT OR IGNORE is idempotent on replay). This set MUST
	-- stay in lockstep with the meta seeds in common/metrics/data/db/schema.sql: the schema
	-- block runs only on a fresh DB, so any key missing here is never back-filled into
	-- an existing/older DB, and writes to it become silent no-op UPDATEs. 'rev' was the
	-- omitted key — its UPDATE froze the UI cache-invalidation counter at 0 (F-L2).
	for _, kv in ipairs({
		{ "next_event_id",    "1"  },
		{ "today_log_offset", "0"  },
		{ "today_log_date",   ""   },
		{ "ngram_ctx_json",   "{}" },
		{ "local_data_sql_outbox", "" },
		{ "aggregate_cache_revision", "0" },
		{ "rev",              "0"  },
		{ "last_applied_data_sql_off", "0" },
	}) do
		_exec_startup_sql(db, Queries.render("meta.seed", "native", { key = kv[1], value = kv[2] }),
			"meta seed " .. kv[1])
	end

	local next_event_id = 1
	-- Restore persisted counter. Only a positive decimal integer is a cursor: a
	-- silent restart at 1 would make INSERT OR IGNORE drop every colliding new
	-- event, and a float would raise later in the insert builders.
	local cursor_refused = false
	for r in db:nrows(Queries.render("meta.get", "native", { key = "next_event_id" })) do
		local text = math.type(r.value) == "integer" and tostring(r.value) or r.value
		local value = type(text) == "string" and text:match("^[1-9]%d*$")
			and math.tointeger(tonumber(text)) or nil
		if value and tostring(value) == text then
			next_event_id = value
		else
			cursor_refused = true
		end
	end
	if cursor_refused then
		Logger.error(LOG, "Persisted next_event_id is not a positive integer; SQLite ingest refused.")
		return false
	end

	-- Upsert the local device row so name / os_version stay fresh. The conflict
	-- clause keeps created_at and the imported ledger watermark: a REPLACE here
	-- deleted the watermark at every start and made the foreign import begin again.
	local device_rc = db:exec(Queries.render("devices.upsert", "native", {
		device_id = _device_obj.device_id, name = _device_obj.name, os = _device_obj.os,
		os_version = _device_obj.os_version or "", host_signature = _device_obj.host_signature,
		created_at = _device_obj.created_at, updated_at = _now_ts(),
	}))
	if device_rc ~= sqlite3.OK then
		Logger.error(LOG, "Local device startup failed: %s.", tostring(db:errmsg()))
		return false
	end

	return true, next_event_id
end

--- Open db.sqlite in tmpdir, applying the schema when the file is fresh.
--- Restores persisted counters only after the complete startup transaction.
--- @return boolean True on success, false on unrecoverable error.
function M.open_db()
	if not _require_init("open_db") then return false end
	if _db ~= nil or _startup_db_debt ~= nil or _terminal_db_close_debt ~= nil or _schema_close_debt ~= nil then
		Logger.error(LOG, "Cannot reopen SQLite while a database or startup cleanup is owned.")
		return false
	end

	local existed = fs.attributes(_paths.sqlite_path) ~= nil
	local opened, db, err = pcall(sqlite3.open, _paths.sqlite_path)
	if not opened or db == nil then
		Logger.error(LOG, "Cannot open SQLite at %s: %s.",
			_paths.sqlite_path, tostring(opened and err or db))
		return false
	end

	local ok, initialized, next_event_id = xpcall(function()
		return _initialize_db(db, existed)
	end, debug.traceback)
	if not ok or initialized ~= true then
		if not ok then Logger.error(LOG, "SQLite startup failed: %s.", tostring(initialized)) end
		_retire_startup_db(db)
		return false
	end
	_next_event_id = next_event_id
	_db = db
	return true
end

--- Close the SQLite handle cleanly without losing retry ownership.
--- @return boolean closed True only after SQLite accepted close and no startup file debt remains.
function M.close_db()
	if _backup_source_lease ~= nil or _terminal_db_close_debt ~= nil then return false end
	local db = _startup_db_debt or _db
	if db == nil then return _schema_close_debt == nil end
	local closed, retryable = _close_owned_db(db)
	if not closed then
		if not retryable then
			if _db == db then _db = nil end
			if _startup_db_debt == db then _startup_db_debt = nil end
		end
		return false
	end
	if _db == db then _db = nil end
	if _startup_db_debt == db then _startup_db_debt = nil end
	return _db == nil and _startup_db_debt == nil and _schema_close_debt == nil
end

--- Retain the exact source while native SQLite backup steps may yield.
function M.acquire_backup_source(expected)
	if _db == nil or _db ~= expected or _backup_source_lease ~= nil then return false end
	_backup_source_lease = expected
	return true
end

--- Release only the lease whose backup handle has been consumed.
function M.release_backup_source(expected)
	if _backup_source_lease ~= expected or expected == nil then return false end
	_backup_source_lease = nil
	if _startup_db_debt == expected then
		local closed, retryable = _close_owned_db(expected)
		if closed or not retryable then _startup_db_debt = nil end
		-- The lease is released; get_db() still refuses the quarantined owner.
		return true
	end
	return true
end

--- Quarantine the exact writer after an uncertain transaction. No other writer
--- method may observe it while native cleanup is pending.
--- @param expected userdata The exact handle whose rollback or detach failed.
--- @return boolean retired True only when native close confirmed retirement.
function M.quarantine_db(expected)
	if _db == nil or _db ~= expected then return false end
	local db = _db
	_db = nil
	_startup_db_debt = db
	-- Never close a source while a backup retains it. The lease release retires
	-- this unpublished exact owner as soon as finish consumes the backup.
	if _backup_source_lease == db then return false end
	local closed, retryable = _close_owned_db(db)
	if closed or not retryable then _startup_db_debt = nil end
	return closed
end

--- Return the raw SQLite handle. Log manager uses this for ingest transactions.
--- @return userdata|nil The open sqlite3 handle, or nil.
function M.get_db()
	return _db
end

--- Persist the next_event_id counter back into meta.
--- @return boolean True only when SQLite accepted the update.
function M.persist_next_event_id()
	if not _db then return false end
	local rc = _db:exec(string.format(
		"UPDATE meta SET value='%d' WHERE key='next_event_id';", _next_event_id))
	return rc == sqlite3.OK
end

--- Returns the current event-id counter. Used to snapshot it before an ingest
--- transaction so it can be restored on rollback.
--- @return number
function M.get_next_event_id()
	return _next_event_id
end

--- Restores the event-id counter. build_inserts() allocates ids via
--- _alloc_event_id() BEFORE the transaction commits; on a rolled-back batch the
--- in-memory counter would stay advanced while the persisted meta value is undone,
--- so the retried (offset-unchanged) batch would re-key the same entries with NEW
--- ids and bypass the (device_id, id) INSERT OR IGNORE idempotency — leaving a
--- permanent id gap that desyncs a peer replaying data.sql. Restoring on rollback
--- makes the retry reuse the exact same ids.
--- @param n number
function M.set_next_event_id(n)
	if type(n) == "number" then _next_event_id = n end
end





-- =================================
-- =================================
-- ======= 5/ SQL Primitives =======
-- =================================
-- =================================

--- Raw event JSON is replay source data: an empty fallback would permanently
--- discard the event's keystrokes or system metadata from reconstruction.
local function _required_event_json(value, label)
	if value == nil then return "{}" end
	local ok, encoded = pcall(json.encode, value)
	if not ok or type(encoded) ~= "string" or encoded == "" then
		error(label .. " JSON encoding failed", 0)
	end
	return encoded
end

--- Allocate the next event id (per-device autoincrement).
local function _alloc_event_id()
	local id = _next_event_id
	_next_event_id = _next_event_id + 1
	return id
end





-- ==================================
-- ==================================
-- ======= 6/ INSERT Builders =======
-- ==================================
-- ==================================

local _builders = {}

--- A value as the text of a nullable text column: nil stays absent (NULL), anything else is its text.
local function _opt_text(value)
	if value == nil then return nil end
	return tostring(value)
end

--- A row's instant in UTC and the offset in force when it was recorded
--- (maintainer decision KMD-1 of 11 November 2026): today.log stamps local
--- time, the stored row carries `ts` in UTC and `utc_offset_min`, while `date`
--- stays the local day the timestamp names. The conversion uses this Mac's
--- zone rules for that instant (keystats.local_time.from_local).
--- @param e table The decoded JSONL entry, its timestamp admitted by build_inserts.
--- @return string ts
local function _utc_ts(e)
	return (LocalTime.from_local(e.timestamp, HostZone))
end

--- @param e table The decoded JSONL entry.
--- @return integer offset Minutes east of UTC.
local function _utc_offset(e)
	local _, offset = LocalTime.from_local(e.timestamp, HostZone)
	return offset
end

--- Takes away the id that says every stored row is sealed, before a row goes in in
--- clear: the next opening of the vault then seals data.sql again.
local function _note_unsealed()
	if TextCipher.is_enabled() then return end
	local key = require("metrics.engine.privacy.vault_data").migration.ledger_meta
	local stored = M.get_meta(key)
	if stored == nil or stored == "" or M.set_meta(key, "") then return end
	error("the metrics cache kept the mark of a sealed ledger")
end

function _builders.typing(e, id)
	_note_unsealed()
	-- `text` and `events_json` are the only columns holding what the user
	-- literally typed, so they are the only ones encrypted. The aggregates the
	-- dashboard computes over stay in clear, which is what keeps reads fast.
	local text_id = Migration.iv_event_id(id, "text")
	local json_id = Migration.iv_event_id(id, "events_json")
	if not text_id or not json_id then return nil end
	-- A text that may not be written in clear leaves its row, not its counts
	local enc_text = TextCipher.encrypt(_device_id, text_id, e.text or "") or ""
	local enc_json = TextCipher.encrypt(_device_id, json_id, _required_event_json(e.events, "typing event")) or ""

	-- The formatted copy has no reader that decrypts it, so an encrypted
	-- database stores nothing there, as Windows and Linux always do.
	local rich_text = nil
	if not TextCipher.is_sealing() then rich_text = _opt_text(e.rich_text) end

	return Queries.render("events.typing", "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		app = tostring(e.app or "Unknown"), title = _opt_text(e.title), url = _opt_text(e.url),
		field_role = _opt_text(e.field_role), layout = _opt_text(e.layout),
		document_path = _opt_text(e.document_path),
		-- events_typing declares these INTEGER NOT NULL, and the slots refuse an
		-- absent value rather than lose the whole event to INSERT OR IGNORE.
		-- hs.window:isFullScreen() returns nil for a window without the attribute.
		is_fullscreen = e.is_fullscreen and 1 or 0, in_meeting = e.in_meeting and 1 or 0,
		mouse_clicks = tonumber(e.mouse_clicks) or 0, mouse_scrolls = tonumber(e.mouse_scrolls) or 0,
		mouse_distance_px = tonumber(e.mouse_distance_px) or 0,
		pause_before_ms = tonumber(e.pause_before_ms),
		battery_level = tonumber(e.battery_level), audio_volume = tonumber(e.audio_volume),
		wpm = tonumber(e.wpm), text = enc_text, rich_text = rich_text, events_json = enc_json,
	})
end

function _builders.app_switch(e, id)
	return Queries.render("events.app_switch", "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		prev_app = _opt_text(e.prev_app), next_app = _opt_text(e.next_app),
		duration_ms = tonumber(e.duration_ms) or 0,
	})
end

function _builders.window_switch(e, id)
	return Queries.render("events.window_switch", "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		-- events_window_switch.app is TEXT NOT NULL; a nil would make INSERT OR
		-- IGNORE drop the whole row. Same "Unknown" fallback the typing builder uses.
		app = tostring(e.app or "Unknown"),
		prev_title = _opt_text(e.prev_title), next_title = _opt_text(e.next_title),
		duration_ms = tonumber(e.duration_ms) or 0,
	})
end

function _builders.shortcut(e, id)
	return Queries.render("events.shortcut", "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		-- Both columns are TEXT NOT NULL. Losing the key name degrades one field;
		-- emitting NULL loses the entire shortcut event to INSERT OR IGNORE.
		app = tostring(e.app or "Unknown"), key = tostring(e.key or ""),
	})
end

--- Build the events_system INSERT for an entry.
--- @param e table The decoded JSONL entry.
--- @param id number The allocated event id.
--- @param action_override string|nil Discriminator for event types that carry no
---   `action` field of their own. events_system.action is NOT NULL, so an entry
---   without one would be silently swallowed by INSERT OR IGNORE.
--- @return string One SQL statement.
function _builders.system(e, id, action_override)
	local meta = {}
	for k, v in pairs(e) do
		if k ~= "type" and k ~= "timestamp" and k ~= "action" then
			meta[k] = v
		end
	end
	-- today.log may still hold a line of an earlier version, with a readable name.
	local hashed = NetworkName.scrub(meta, Crypto.sha256)
	if hashed then meta = hashed else meta[NetworkName.FIELD] = nil end
	return Queries.render("events.system", "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		-- The override covers the types that carry no `action` of their own, but a
		-- bare "system_event" entry still relies on e.action being present — and the
		-- column is NOT NULL, the exact swallow this function's docstring warns
		-- about. Fall back to a sentinel so the event survives as an anomaly rather
		-- than vanishing entirely.
		action = tostring(action_override or e.action or "unknown"), metadata_json = _required_event_json(meta, "system event"),
	})
end

--- Renders a row once a vault, when there is one, has sealed its texts.
--- @param statement string Catalogue name of the INSERT.
--- @param table_name string One of the plan's sealed tables.
--- @param values table Column values, changed in place.
--- @return string
local function _render_sealed(statement, table_name, values)
	_note_unsealed()
	Migration.seal_row(TextCipher, table_name, _device_id, values.id, values)
	return Queries.render(statement, "native", values)
end

--- Persists the three software trigger events using the Windows metadata shape.
--- @param e table Admitted ROI event.
--- @param id number Allocated event identity.
--- @return string
function _builders.roi(e, id)
	local meta = {}
	for key, value in pairs(e) do
		if key ~= "type" and key ~= "timestamp" and key ~= "app" then meta[key] = value end
	end
	return _render_sealed("events.roi", "events_roi", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		kind = e.type, app = tostring(e.app or "Unknown"),
		meta_json = _required_event_json(meta, "trigger ROI event"),
	})
end

--- Persists clipboard copy, paste and burst rows in the Windows metadata shape,
--- through the statement keystats.clipboard_events shares with Linux.
--- @param e table Admitted clipboard event.
--- @param id number Allocated event identity.
--- @return string
function _builders.clipboard(e, id)
	local meta = {}
	for key, value in pairs(e) do
		if key ~= "type" and key ~= "timestamp" and key ~= "app" then meta[key] = value end
	end
	return require("metrics.engine.capture.clipboard_events").insert_sql({
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		kind = e.type, app = tostring(e.app or "Unknown"),
		meta_json = _required_event_json(meta, "clipboard event"),
	})
end

--- Persists a window-topology, capture-presence or connectivity entry as the Windows
--- generic (kind, app, meta_json) row of its table.
--- @param statement string "events.window_topo", "events.av" or "events.network".
--- @param e table Admitted entry.
--- @param id number Allocated event identity.
--- @return string
function _builders.kind_meta(statement, e, id)
	local meta = {}
	for key, value in pairs(e) do
		if key ~= "type" and key ~= "timestamp" and key ~= "app" then meta[key] = value end
	end
	return Queries.render(statement, "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		kind = e.type, app = tostring(e.app or "Unknown"),
		meta_json = _required_event_json(meta, statement .. " event"),
	})
end

function _builders.hotstring(e, id, kind)
	return _render_sealed("events.hotstring", "events_hotstring", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		app = tostring(e.app or "Unknown"), kind = tostring(kind),
		trigger = tostring(e.trigger or ""), replacement = tostring(e.replacement or ""),
		h_type = _opt_text(e.h_type), net_saved_chars = tonumber(e.net_saved_chars),
	})
end

function _builders.llm(e, id, kind)
	local values = {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		app = tostring(e.app or "Unknown"), kind = tostring(kind),
		context = _opt_text(e.context), prediction = _opt_text(e.prediction),
		predictions_json = e.predictions ~= nil and _required_event_json(e.predictions, "LLM predictions") or nil,
		all_predictions_json = e.all_predictions ~= nil and _required_event_json(e.all_predictions, "LLM all predictions") or nil,
		chosen_index = tonumber(e.chosen_index), deletes = tonumber(e.deletes),
		deleted_text = _opt_text(e.deleted_text), net_saved_chars = tonumber(e.net_saved_chars),
		count = tonumber(e.count),
	}
	for _, column in ipairs(LLM_ACCOUNTING_COLUMNS) do
		values[column[1]] = tonumber(e[column[1]])
	end
	return _render_sealed("events.llm", "events_llm", values)
end

function _builders.session(e, id, kind)
	return Queries.render("events.session", "native", {
		device_id = tostring(_device_id), id = id,
		ts = _utc_ts(e), date = e.timestamp:sub(1, 10), utc_offset_min = _utc_offset(e),
		kind = tostring(kind), duration_ms = tonumber(e.duration_ms),
	})
end


--- Translate a JSONL entry into 0+ INSERT statements (typed dispatch).
--- Returns an array of SQL strings. An event type with no builder is DATA LOSS,
--- never a deferral: ingest_once advances the today.log cursor past the line
--- regardless of what this returns, and Rotation.rollover deletes today.log at
--- the next day boundary, so the entry is gone forever.
--- @param entry table The decoded JSONL event entry.
--- @return table Array of SQL statement strings.
function M.build_inserts(entry)
	-- Guard: a missing or non-string timestamp raises inside every _builders
	-- call (e.timestamp:sub(1,10)), halting the ingest loop permanently because
	-- the throw escapes ingest_once and the offset never advances past the poison
	-- line. Coerce to the current wall-clock time so the entry is stored rather
	-- than causing a permanent stall.
	-- A string that names no instant would raise the same way in the UTC
	-- conversion (keystats.local_time), so it is coerced too.
	if type(entry.timestamp) ~= "string"
		or not entry.timestamp:match("^%d%d%d%d%-%d%d%-%d%d[ T]%d%d:%d%d:%d%d") then
		entry.timestamp = _now_ts()
	end
	local t = entry.type
	if t == "typing" then
		-- The typing builder returns nil when at-rest encryption is enabled but
		-- cannot run. An empty list drops the row, which is the intended
		-- outcome: storing the text the user asked to protect would be worse.
		local sql = _builders.typing(entry, _alloc_event_id())
		return sql and { sql } or {}
	elseif t == "app_switch" then
		return { _builders.app_switch(entry, _alloc_event_id()) }
	elseif t == "window_switch" then
		return { _builders.window_switch(entry, _alloc_event_id()) }
	elseif t == "shortcut" then
		return { _builders.shortcut(entry, _alloc_event_id()) }
	elseif t == "system_event" then
		return { _builders.system(entry, _alloc_event_id()) }
	elseif t == "roi_snapshot" or t == "new_trigger_candidate" or t == "trigger_halflife" then
		return { _builders.roi(entry, _alloc_event_id()) }
	elseif t == "clipboard_copy" or t == "clipboard_paste" or t == "paste_burst" then
		return { _builders.clipboard(entry, _alloc_event_id()) }
	elseif WindowTopology.KINDS[t] then
		return { _builders.kind_meta("events.window_topo", entry, _alloc_event_id()) }
	elseif CapturePresence.KINDS[t] then
		return { _builders.kind_meta("events.av", entry, _alloc_event_id()) }
	elseif NetworkTransitions.KINDS[t] then
		return { _builders.kind_meta("events.network", entry, _alloc_event_id()) }
	elseif t == "hotstring" then
		return { _builders.hotstring(entry, _alloc_event_id(), "fired") }
	elseif t == "hotstring_suggested" then
		return { _builders.hotstring(entry, _alloc_event_id(), "suggested") }
	elseif t == "hotstring_dismissed" then
		return { _builders.hotstring(entry, _alloc_event_id(), "dismissed") }
	elseif t == "llm_generation" then
		return { _builders.llm(entry, _alloc_event_id(), "generation") }
	elseif t == "llm_suggested" then
		return { _builders.llm(entry, _alloc_event_id(), "suggested") }
	elseif t == "llm_dismissed" then
		return { _builders.llm(entry, _alloc_event_id(), "dismissed") }
	elseif t == "llm_accepted" then
		return { _builders.llm(entry, _alloc_event_id(), "accepted") }
	elseif t == "llm_generation_failed" then
		return { _builders.system(entry, _alloc_event_id(), ACTION_LLM_GENERATION_FAILED) }
	elseif t == "sys_autocorrect" then
		return { _builders.system(entry, _alloc_event_id(), ACTION_SYS_AUTOCORRECT) }
	elseif t == "session_start" then
		return { _builders.session(entry, _alloc_event_id(), "session_start") }
	elseif t == "session_end" then
		return { _builders.session(entry, _alloc_event_id(), "session_end") }
	elseif t == "idle_start" then
		return { _builders.session(entry, _alloc_event_id(), "idle_start") }
	elseif t == "idle_end" then
		return { _builders.session(entry, _alloc_event_id(), "idle_end") }
	end

	-- An unhandled type is a producer/consumer contract break, not a no-op: the
	-- caller has already committed to advancing past this line, so staying silent
	-- here is exactly how llm_generation_failed events were written and then
	-- discarded without a single trace in the logs.
	Logger.warn(LOG, "build_inserts: no builder for event type '%s' — entry discarded.", tostring(t))
	return {}
end





-- ==============================
-- ==============================
-- ======= 7/ Initializer =======
-- ==============================
-- ==============================

--- Initialize the SQLite writer with resolved paths and device identity.
--- Must be called before open_db() or build_inserts().
--- @param deps table Must contain: paths (table), device_obj (table), device_id (string).
function M.init(deps)
	Logger.start(LOG, "Initializing…")
	if type(deps) ~= "table"
		or type(deps.paths)      ~= "table"
		or type(deps.device_obj) ~= "table"
		or type(deps.device_id)  ~= "string" then
		Logger.error(LOG, "M.init(): invalid deps — sqlite_writer non-functional.")
		return
	end
	if _initialized then
		Logger.warn(LOG, "M.init() called more than once — ignoring duplicate call.")
		return
	end
	_paths      = deps.paths
	_device_obj = deps.device_obj
	_device_id  = deps.device_id
	_initialized = true
	Logger.success(LOG, "Initialized.")
end




-- ======================================
-- ======================================
-- ======= 8/ At-Rest Migration =========
-- ======================================
-- ======================================

--- Row access for metrics/engine/privacy/text_migration.lua, which converts rows that
--- were already stored when the at-rest setting changed.
--- It lives HERE rather than in that module because this file already owns the
--- SQLite handle: keeping the OS-facing calls in one place is what stops the
--- driver's direct-API count from creeping up one module at a time.

--- Returns the device this writer stores rows for.
--- The migration must scope every statement to it: the key derives from the
--- machine id, so a row imported from another device could not be decrypted here
--- and must not be encrypted here either.
--- @return string|nil
function M.get_device_id()
	return _device_id
end

--- Counts the rows a migration may touch, for the progress fraction.
--- @param device_id string
--- @param table_name string One of the plan's sealed tables.
--- @return number
function M.count_sealed_rows(device_id, table_name)
	if not _db then return 0 end
	local total = 0
	for row in _db:nrows(Migration.count_sql(device_id, table_name)) do
		total = tonumber(row.row_count) or 0
	end
	return total
end

--- Reads one bounded batch of migratable rows.
--- @param device_id string
--- @param after_id  number Exclusive cursor over the primary key.
--- @param limit     number Maximum rows to return.
--- @param table_name string One of the plan's sealed tables.
--- @return table|nil Array of { id, values }, or nil when no database is open.
function M.fetch_sealed_batch(device_id, after_id, limit, table_name)
	if not _db then return nil end
	local rows, inexact = {}, false
	-- Drain the statement even after an inexact id so SQLite releases it.
	for row in _db:nrows(Migration.select_batch_sql(device_id, after_id, limit, { table = table_name })) do
		local values = {}
		for _, spec in ipairs(Migration.SEALED_TABLES[table_name].columns) do
			values[spec.name] = row[spec.name] or ""
		end
		local id = Migration.exact_id(row.id)
		if id == nil then inexact = true
		elseif not inexact then rows[#rows + 1] = { id = id, values = values } end
	end
	if inexact then return nil end
	return rows
end

--- Rewrites a batch of rows as ONE transaction: either every row of it is
--- converted or none is, so an interruption can never leave a row with one
--- column converted and the other still in its old state.
--- @param device_id string
--- @param updates   table Array of { id, assignments }.
--- @param table_name string One of the plan's sealed tables.
--- @return boolean True on success.
function M.apply_sealed_updates(device_id, updates, table_name)
	if not _db then return false end
	if type(updates) ~= "table" or #updates == 0 then return true end

	local statements, refused_id = Migration.update_statements(device_id, updates, table_name)
	if not statements then
		Logger.error(LOG, "Migration produced no statement for row %s — batch refused.",
			tostring(refused_id))
		return false
	end

	if _db:exec(Migration.SECURE_DELETE_SQL) ~= sqlite3.OK then
		Logger.warn(LOG, "The cache cannot overwrite replaced text: %s.", tostring(_db:errmsg()))
	end
	if _db:exec("BEGIN TRANSACTION;") ~= sqlite3.OK then
		Logger.error(LOG, "Cannot open the migration transaction: %s.", tostring(_db:errmsg()))
		return false
	end
	if _db:exec(table.concat(statements, "\n")) ~= sqlite3.OK then
		Logger.error(LOG, "Migration batch failed: %s.", tostring(_db:errmsg()))
		pcall(function() _db:exec("ROLLBACK;") end)
		return false
	end
	if _db:exec("COMMIT;") ~= sqlite3.OK then
		Logger.error(LOG, "Cannot commit the migration batch: %s.", tostring(_db:errmsg()))
		pcall(function() _db:exec("ROLLBACK;") end)
		return false
	end
	return true
end

--- Empties the formatted copy of the typed text for one device, the first
--- step of an encrypt pass (text_migration_core.clear_rich_text_sql).
--- @param device_id string
--- @return boolean True on success.
function M.clear_rich_text(device_id)
	if not _db then return false end
	if _db:exec(Migration.clear_rich_text_sql(device_id)) ~= sqlite3.OK then
		Logger.error(LOG, "Cannot clear the formatted typed text: %s.", tostring(_db:errmsg()))
		return false
	end
	return true
end

--- Changes one database in one transaction: all of it, or nothing.
--- @param target table { path = another database file, skipped when absent, record = its { key, value } in meta }
--- @param change function fn(db, run) -> integer: the rows changed; run(sql) raises on a refusal.
--- @return integer|nil changed Rows changed, nil when nothing was.
local function change_database(target, change)
	local db = _db
	if target.path then
		if fs.attributes(target.path) == nil then return 0 end
		db = sqlite3.open(target.path)
	end
	if not db then return nil end
	local function run(sql) assert(db:exec(sql) == sqlite3.OK) end
	local changed, begun = 0, false
	local done = pcall(function()
		run(Migration.SECURE_DELETE_SQL)
		run("BEGIN IMMEDIATE;")
		begun = true
		changed = change(db, run)
		if target.record then run(Queries.render("meta.set", "native", target.record)) end
		run("COMMIT;")
	end)
	if not done and begun then pcall(run, "ROLLBACK;") end
	if target.path then pcall(db.close, db) end
	return done and changed or nil
end

--- Changes the stored fields of every event of one action, in one transaction.
--- @param action string The events_system.action to change.
--- @param convert function As stored_row_changes.metadata takes it.
--- @param target table As change_database takes it.
--- @return integer|nil changed Rows changed, nil when nothing was.
function M.replace_event_metadata(action, convert, target)
	return change_database(target, function(db, run) return StoredRowChanges.metadata(db, run, action, convert) end)
end

--- Applies the filters to the stored rows of this device, in one transaction.
--- @param rule table What metrics.engine.journal.filtered_rows rule() answers.
--- @param target table As change_database takes it.
--- @return integer|nil changed Rows changed, nil when nothing was.
function M.erase_filtered_rows(rule, target)
	return change_database(target, function(db, run) return StoredRowChanges.filter(db, run, _device_id, rule) end)
end

--- Reads one meta key. The migration stores its resume cursor there so a restart
--- does not re-read every row of a year-long history.
--- @param key string
--- @return string|nil
function M.get_meta(key)
	if not _db or type(key) ~= "string" or key == "" then return nil end
	local value = nil
	for row in _db:nrows(Queries.render("meta.get", "native", { key = key })) do
		value = row.value
	end
	return value
end

--- Writes one meta key.
--- @param key   string
--- @param value string
--- @return boolean True on success.
function M.set_meta(key, value)
	if not _db or type(key) ~= "string" or key == "" then return false end
	return _db:exec(Queries.render("meta.set", "native", { key = key, value = tostring(value) })) == sqlite3.OK
end

return M
