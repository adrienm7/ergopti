--- metrics/engine/journal/device_ledger.lua

--- ==============================================================================
--- MODULE: Device Ledger (Linux)
--- DESCRIPTION:
--- Owns this device's data.sql and the import of the other devices' for the
--- keystats module: which by_device/ folder is this host's, when committed rows
--- are exported, when a finished text migration regenerates the file, and the
--- day's statistics copy once the file is up to date.
---
--- FEATURES & RATIONALE:
--- 1. keystats.lua keeps the store and its flush, and pumps this module only
---    between flushes: the export reads committed rows and must not race the
---    flush owner's transaction.
--- 2. A refusal keeps the metrics on this device only; it never blocks capture.
--- ==============================================================================

local M = {}

local InputActivity = require("core.events.input_activity")
local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local Ledger = require("metrics.engine.ledger")
local LedgerReasons = require("metrics.engine.journal.ledger_reasons")
local Queries = require("metrics.engine.queries")
local TextCipher = require("metrics.engine.privacy.text_cipher")
local TextMigration = require("metrics.engine.privacy.text_migration")
local Timings = require("core.timing.engine.timings")
local TransferHost = require("metrics.engine.transfer.host")
local VaultPass = require("metrics.engine.privacy.vault_pass")

local LOG = "metrics.engine.journal.device_ledger"

--- `exporter` (nil when refused, with `refusal`), `saw_migration` (the at-rest
--- migration ran at the previous pump) and `pending` (committed rows may await
--- export; no query is spawned otherwise). `importer` replays the other devices'
--- ledgers once this one is exported; `import_after` is the monotonic instant of
--- the next scan while all are caught up. `retry_at` is the instant a refused
--- export is started again. `restoring` is what start() was given while the store
--- takes its lost rows back from data.sql, with no exporter yet.
local _state = { exporter = nil, refusal = nil, saw_migration = false, pending = false, importer = nil, import_after = 0,
	retry_at = nil }

--- The metrics database the keystats module opened (metrics.engine.journal.sqlite_writer).
local _store = nil

--- Removes the collector's saved copies of the statistics (reset gives it).
local _on_purge = nil





-- ========================
-- ========================
-- ======= 1/ Setup =======
-- ========================
-- ========================

--- Takes the store just opened, and forgets the ledger of the former one.
--- @param store table metrics.engine.journal.sqlite_writer, as keystats.lua holds it.
--- @param on_purge fun():boolean|nil Removes the saved copies after a purge.
function M.reset(store, on_purge)
	_store, _on_purge = store, on_purge
	_state.exporter, _state.refusal, _state.retry_at, _state.erased, _state.rewritten = nil, nil, nil, nil, nil
	_state.restoring = nil
	VaultPass.reset()
end

--- Records why this device has no ledger.
--- @param reason any
function M.refuse(reason)
	_state.refusal = tostring(reason)
	Logger.error(LOG, "Metrics ledger refused (%s); metrics stay on this device only.", _state.refusal)
end

--- Reads one line of a kernel or system identity file.
--- @param path string
--- @return string|nil
local function read_identity_line(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local line = handle:read("*l")
	handle:close()
	line = type(line) == "string" and line:gsub("%s+", "") or ""
	return line ~= "" and line or nil
end

--- Resolves this host's ledger identity (ledger.resolve_identity).
--- @param hostname string Kernel nodename.
--- @param metrics_dir string|nil Override of <config>/metrics (tests).
--- @return table|string identity, or the refusal.
function M.resolve(hostname, metrics_dir)
	local ConfigPaths = require("settings.engine.paths")
	local ports = Ledger.native_ports()
	local identity, reason = Ledger.resolve_identity({
		metrics_dir = metrics_dir or ConfigPaths.config("metrics"),
		-- The systemd machine id, the stable per-installation identity the
		-- dbus copy mirrors on hosts without systemd.
		host_signature = read_identity_line("/etc/machine-id") or read_identity_line("/var/lib/dbus/machine-id"),
		hostname = hostname, os_version = read_identity_line("/proc/sys/kernel/osrelease") or "",
		legacy_registered = function(id)
			local rows = _store.query_rows("SELECT count(*) FROM devices WHERE device_id='"
				.. require("metrics.engine.journal.sqlite_command").escape_literal(id) .. "';")
			return rows ~= nil and rows[1] ~= nil and rows[1] ~= "0"
		end,
		recorded_id = function(signature)
			local rows = _store.query_rows(Queries.render("devices.recorded_for_host", "cli_json",
				{ os = "linux", host_signature = signature }))
			return rows and rows[1]
		end,
		random_bytes = function(count)
			local handle = io.open("/dev/urandom", "rb")
			if not handle then return nil end
			local bytes = handle:read(count)
			handle:close()
			return bytes
		end,
		now_ts = os.date("%Y-%m-%d %H:%M:%S") .. ".000",
		list = ports.list, read = ports.read,
	})
	if not identity then return reason end
	return identity
end

--- Creates the importer of the other devices' ledgers (ledger_import).
--- @param identity table This device's identity.
--- @param metrics_dir string|nil Override of <config>/metrics (tests).
--- @return boolean ready
local function start_import(identity, metrics_dir)
	local LedgerImport = require("metrics.engine.ledger_import")
	local LedgerRebuild = require("metrics.engine.ledger_rebuild")
	local Paths = require("core.fs.engine.paths")
	local schema_path = Paths.shared("metrics/data/db/schema.sql")
	local schema = schema_path and require("core.fs.adapters.file_system").read(schema_path)
	local Digest = require("core.network.engine.openssl_digest")
	if type(schema) ~= "string" or not Digest.streaming then
		Logger.error(LOG, "Foreign metrics import refused (%s); other devices' metrics are not shown.",
			type(schema) ~= "string" and "schema.sql is unreadable" or "no streaming SHA-256")
		return false
	end
	local store = { query_rows = _store.query_rows, exec_sql = _store.exec_sql }
	_state.importer = LedgerImport.new({
		metrics_dir = metrics_dir or require("settings.engine.paths").config("metrics"),
		local_device_id = identity.device_id, schema = schema, store = store,
		fs = LedgerImport.native_ports(), digest_stream = Digest.stream,
		rebuild = function(device_id, up_to)
			return LedgerRebuild.render({ store = store, device_id = device_id, schema = schema, up_to = up_to,
				decrypt = TextCipher.decrypt,
				statement = _store.derived_statement })
		end,
		media_rebuild = function(device_id)
			return require("metrics.engine.media.store").rebuild_sql(device_id, Timings.ms("keystats", "hold_threshold_ms"))
		end,
		readable_keys = TextCipher.readable_keys,
		now_ts = function() return os.date("%Y-%m-%d %H:%M:%S") .. ".000" end,
		logger = Logger,
	})
	_state.import_after = 0
	Logger.info(LOG, "Foreign metrics import ready.")
	return true
end

--- Creates and prepares the exporter of this device's ledger.
--- @param identity table Resolved identity.
--- @param metrics_dir string|nil Override of <config>/metrics (tests).
--- @param read_back boolean|nil True once the lost rows were read back: not twice.
function M.start(identity, metrics_dir, read_back)
	local ledger = Ledger.new({
		metrics_dir = metrics_dir or require("settings.engine.paths").config("metrics"),
		identity = identity,
		store = { query_rows = _store.query_rows, get_meta = _store.get_meta, exec_sql = _store.exec_sql },
		fs = Ledger.native_ports(), digest_stream = require("core.network.engine.openssl_digest").stream,
		now_ts = function() return os.date("%Y-%m-%d %H:%M:%S") .. ".000" end,
		logger = Logger,
		-- The safety copy still holds what was erased until it gets this file
		after_purge = function() return TransferHost.service().backup.purged(identity.device_id) end,
	})
	local prepared, reason, lost = ledger:prepare()
	if not prepared then
		if not lost or read_back or not start_import(identity, metrics_dir) then return M.refuse(reason) end
		_state.restoring = { identity = identity, metrics_dir = metrics_dir }
		_state.refusal = LedgerReasons.read_back
		Logger.info(LOG, "The metrics store lost the rows of data.sql; reading them back.")
		return
	end
	_state.exporter, _state.pending = ledger, true
	Logger.info(LOG, "Metrics ledger ready: %s.", ledger.path)
	start_import(identity, metrics_dir)
end





-- ====================================
-- ====================================
-- ======= 2/ Export and import =======
-- ====================================
-- ====================================

--- A vault was opened: rows no key opened before may be read now.
function M.vault_opened() _state.reread = true end

--- Asks for an export: rows were committed.
function M.request_export() _state.pending = true end

--- Runs one step of the export and reports a refusal once. A refused export is
--- started again at the pace of the foreign scan, never at every tick. A step that
--- raises is a refusal too, or a purge waiting for it would never be answered.
local function export_step()
	if _state.retry_at and Monotonic.now_ms() >= _state.retry_at then
		_state.retry_at = nil
		_state.exporter:retry()
	end
	local called, status, reason = pcall(_state.exporter.step, _state.exporter)
	if not called then status, reason = "failed", status end
	if status ~= "failed" then
		_state.retry_at = nil
	elseif not _state.retry_at then
		_state.retry_at = Monotonic.now_ms() + Timings.ms("keystats", "ledger_import_interval_ms")
	end
	if status == "idle" then
		_state.pending = false
		VaultPass.ledger_written()
	end
	if status == "failed" and reason ~= _state.refusal then
		_state.refusal = reason
		Logger.error(LOG, "Metrics ledger export failed: %s.", tostring(reason))
	elseif status ~= "failed" and _state.refusal ~= nil then
		_state.refusal = nil
	end
	return status
end

--- Erases from data.sql what a purge removed from the store: the file is
--- regenerated, then replaced, over the erase_step() calls that follow.
--- @param done fun(erased:boolean) Called once, when the file holds none of it or
---   its replacement was refused (it is tried again, at the latest at the next start).
function M.erase(done)
	if not _state.exporter then return done(_state.refusal == nil) end
	_state.exporter:retry()
	_state.exporter:request_rebuild()
	_state.retry_at, _state.pending, _state.erased = nil, true, done
	M.erase_step()
end

--- Takes the erasure a purge waits for one step further. It does not wait for a
--- quiet keyboard: the user asked for it.
function M.erase_step()
	if not _state.erased or TextMigration.is_running() then return end
	local status, done = export_step(), _state.erased
	if status == "more" then return end
	_state.erased = nil
	done(status == "idle")
end

--- Purge rows in the store; nil when it cannot be read.
local function purge_rows()
	local rows = _store.query_rows(string.format("SELECT count(*) FROM events_system WHERE action='%s';",
		require("metrics.engine.maintenance").TOMBSTONE_ACTION))
	return rows and tonumber(rows[1])
end

--- Once the copies of a purge are gone: truncates a write-ahead log still holding
--- the deleted pages (nothing to do in the canonical journal mode), then records
--- the purge rows as swept.
--- @param count integer|nil Purge rows, read now when absent.
function M.purge_swept(count)
	count = count or purge_rows()
	if not count then return end
	if _store.exec_sql("PRAGMA wal_checkpoint(TRUNCATE);") then _store.set_meta("purges_swept", count) end
end

--- A purge asked on another computer reaches this store through its ledger,
--- and the copies saved beside it must go too. Each purge removes them once, and
--- again at the next scan or start while one refuses to go.
local function forget_purged()
	if not _on_purge then return end
	local count = purge_rows()
	if not count or count == 0 or _store.get_meta("purges_swept") == tostring(count) then return end
	-- This device's own file holds the erased text too
	if _state.rewritten ~= count then
		_state.exporter:request_rebuild()
		_state.pending, _state.rewritten = true, count
	end
	if _on_purge() then M.purge_swept(count) end
end

--- Imports the next bounded slice of the other devices' ledgers. Runs only
--- while the keyboard is quiet and once this device's own export is idle; while
--- every device is caught up it rescans every ledger_import_interval_ms (a scan
--- lists and stats <config>/metrics).
local function import_step()
	-- A sealed row waits for the key store, which answers in a moment
	if not _state.importer or TextCipher.is_waiting() then return end
	if _state.reread then
		if not _state.importer:reread() then return end
		_state.reread, _state.import_after = false, 0
	end
	local now = Monotonic.now_ms()
	if now < _state.import_after then return end
	local status = _state.importer:step()
	forget_purged()
	_state.import_after = status == "more" and 0 or now + Timings.ms("keystats", "ledger_import_interval_ms")
end

--- Takes the lost rows back from data.sql, one bounded slice at a time, then starts
--- the exporter. A refusal is tried again at the pace of the foreign scan.
local function restore_step()
	if TextMigration.is_running() or TextCipher.is_waiting() or not InputActivity.config_folder_quiet() then return end
	local now, given = Monotonic.now_ms(), _state.restoring
	if now < _state.import_after then return end
	local state = _state.importer:restore(given.identity)
	if state == "failed" then _state.import_after = now + Timings.ms("keystats", "ledger_import_interval_ms") end
	if state ~= "done" then return end
	_state.restoring, _state.refusal = nil, nil
	M.start(given.identity, given.metrics_dir, true)
end

--- One tick of the export, then of the import. The store must be available and
--- hold no flush in flight.
function M.pump()
	if _state.restoring then return restore_step() end
	if not _state.exporter then return end
	if TextMigration.is_running() then _state.saw_migration = true; return end
	if _state.erased then return M.erase_step() end
	-- After the migration check, so a migration that ends while keys arrive
	-- still requests its rebuild at the first quiet tick.
	if not InputActivity.config_folder_quiet() then return end
	local progress = TextMigration.get_progress()
	-- A vault pass that converted nothing leaves the file as it is
	if VaultPass.take_rebuild(progress.completed) or (_state.saw_migration and progress.converted > 0) then
		_state.exporter:request_rebuild()
		_state.pending = true
	end
	_state.saw_migration = false
	if _state.pending then return export_step() end
	-- The day's copy, once this device's own file is up to date
	if VaultPass.is_settled() then TransferHost.service().backup.daily() end
	import_step()
end

--- The ledger's state, for diagnostics.
--- @param device_id string This device's id.
--- @return table { available, path?, device_id, refusal? }
function M.status(device_id)
	if not _state.exporter then return { available = false, device_id = device_id, refusal = _state.refusal } end
	local status = _state.exporter:status()
	status.available = true
	status.refusal = _state.refusal
	return status
end

return M
