--- metrics/engine/journal/id_repair.lua

--- ==============================================================================
--- MODULE: Repair Of This Device's History File (macOS)
--- DESCRIPTION:
--- Owns the repair of a data.sql whose row numbers restarted (id_restarts.lua):
--- reads the file once in the background, writes it again when it needs it, and
--- has the cache built again from the new one at the next start.
---
--- FEATURES & RATIONALE:
--- 1. The cache records the file found healthy, by its identity. A file replaced
---    since, or a cache lost, is read again.
--- 2. The next row's id goes above every id of the new file before it replaces the
---    old one: a stop in between leaves a gap, never the same id twice.
--- 3. The former file stays beside it until the new one was read back whole.
--- 4. The cache holds rows under ids that changed. It is told which file it was
---    built from; when another one is there at a start, it is built again.
--- 5. A purge goes first and drops the repair in flight. No message quotes an
---    error: it could hold typed text.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Scheduler = require("core.events.timer_scheduler")
local Queries = require("metrics.engine.queries")
local CacheMeta = require("metrics.adapters.cache_meta")
local KeptLedger = require("metrics.adapters.kept_ledger")
local Restarts = require("metrics.engine.journal.id_restarts")
local SqliteWriter = require("metrics.engine.journal.sqlite_writer")
local TextCipher = require("metrics.engine.privacy.text_cipher")
local VaultData = require("metrics.engine.privacy.vault_data").migration

local LOG = "keystats.id_repair"

--- Suffix of the stage; a purge removes it too (purge_sources.lua).
M.STAGE_SUFFIX = ".ids"

--- What this Mac's cache keeps of the repair: the last file found with one id per
--- row, and the file the cache was built from once a repair may replace it. That one
--- holds `replaced`, the identity of no file, once the replacement is done.
local Kept = { sound = "ledger_ids_checked", built_from = "ledger_before_id_repair", replaced = "replaced" }

--- The pause between two slices, and between two looks at a busy ledger.
local REPAIR_SLICE_GAP_SEC = require("core.timing.engine.timings").sec("keystats", "purge_rewrite_slice_gap_ms")
local REPAIR_BUSY_GAP_SEC = require("core.timing.engine.timings").sec("keystats", "purge_rewrite_busy_gap_ms")

-- The repair in flight { repair, files, writer, identity, handle, is_known }, the
-- file refused since this start with the vault's state then, and the one found sound
local _job, _refused, _sound = nil, nil, nil

local function ledger_files() return require("core.fs.adapters.ledger_rewrite_files") end

--- @return string|nil value
local function stored(db, key)
	local value
	for row in db:nrows(Queries.render("meta.get", "native", { key = key })) do value = row.value end
	return value
end

--- What a refusal depends on: the file, and the vault that opens its texts.
local function attempt_of(identity) return identity .. " " .. TextCipher.vault_state() end

--- Whether a cache was built from a file a repair replaced since.
--- @param path string Absolute path of data.sql.
local function is_outdated(db, path)
	local built_from = stored(db, Kept.built_from)
	return type(built_from) == "string" and built_from ~= "" and ledger_files().identity(path) ~= built_from
end

--- Drops the repair in flight; data.sql is left as it is.
function M.cancel()
	local job = _job
	_job = nil
	if not job then return end
	if job.handle then Scheduler.cancel(job.handle) end
	job.files.discard()
	KeptLedger.release_unused(job.writer.paths.data_sql_path)
end

local function refuse(reason)
	local job = _job
	_refused = attempt_of(job.identity)
	M.cancel()
	-- Still the file this cache was built from: nothing to build again
	pcall(function()
		if not is_outdated(job.writer.db, job.writer.paths.data_sql_path) then CacheMeta.replace(job.writer.db, Kept.built_from, "") end
	end)
	Logger.error(LOG, "The history file whose row numbers restarted could not be repaired (%s); the next start retries.",
		tostring(reason))
	return "refused"
end

--- Everything that must hold before the new file replaces the old one.
--- @return string|nil status
--- @return string|nil reason
local function publish(source_size, stage_size, highest)
	local job = _job
	local writer = job.writer
	SqliteWriter.set_next_event_id(math.max(SqliteWriter.get_next_event_id(), highest + 1))
	if not SqliteWriter.persist_next_event_id() then return "failed", "the next number could not be stored" end
	-- One built from an older file yet stays so
	if (is_outdated(writer.db, writer.paths.data_sql_path) ~= true and not CacheMeta.set(writer.db, Kept.built_from, job.identity))
		or not CacheMeta.replace(writer.db, VaultData.rewrite_meta, "") then
		return "failed", "the cache could not be changed"
	end
	if not KeptLedger.keep(writer.paths.data_sql_path) then return "failed", "the former file could not be kept" end
	local status, reason = job.files.publish(source_size, stage_size)
	if status == nil then return "failed", reason end
	return status
end

--- Starts reading the ledger.
local function start(writer, identity)
	local path = writer.paths.data_sql_path
	local files = ledger_files().new(path, writer.is_idle, M.STAGE_SUFFIX)
	files.discard()
	_job = { files = files, writer = writer, identity = identity }
	_job.repair = Restarts.new({ device_id = writer.device_id, is_idle = writer.is_idle,
		now_ms = function() return Scheduler.now_ns() / 1e6 end, budget_ms = VaultData.slice_budget_ms,
		cipher = { decrypt = TextCipher.decrypt, is_locked = function() return TextCipher.vault_state() == "locked" end },
		files = { read = files.read, read_stage = files.read_stage, write = files.write, publish = publish } })
end

local run_slice

--- Arms the next slice; a refused timer leaves the work to the next ingest.
local function arm(delay_sec)
	if _job.handle then return end
	local handle, committed = Scheduler.after(delay_sec, run_slice)
	if committed == true then _job.handle = handle
	elseif handle ~= nil then Scheduler.cancel(handle) end
end

--- Records a file that needs nothing, and lets the former one go.
local function settle_healthy()
	local job = _job
	M.cancel()
	-- Read once in a session, whatever the disk or the cache refuses below
	_sound = job.identity
	if not KeptLedger.release(job.writer.paths.data_sql_path) then
		Logger.warn(LOG, "The former history file could not be removed yet; the next start retries.")
		return
	end
	-- A cache closed meanwhile only means that the file is read again
	pcall(CacheMeta.set, job.writer.db, Kept.sound, job.identity)
end

--- The new file is there: it is read back from the disk before the old one goes.
local function settle_done()
	local job = _job
	local renumbered, dropped = job.repair.counts()
	_job = nil
	-- Marked while the former file still holds its number on the disk: once it is
	-- gone, the file of a later purge may be given that number
	if not CacheMeta.replace(job.writer.db, Kept.built_from, Kept.replaced) then
		Logger.warn(LOG, "The statistics could not be marked as older than the history file.")
	end
	local migration = package.loaded["metrics.engine.privacy.text_migration"]
	if migration then migration.forget_rewrite() end
	Logger.success(LOG, "The history file has one number per row again: %d row(s) renumbered, %d row(s) counted twice removed.",
		renumbered, dropped)
	Logger.info(LOG, "The next start counts the statistics again from it.")
	local identity = ledger_files().identity(job.writer.paths.data_sql_path)
	if identity then start(job.writer, identity) end
end

--- Runs one slice of the repair in flight.
--- @return string status "running", "done" or "refused"
local function slice()
	local job = _job
	-- A purge or the vault replaced the file: what was read is no longer it
	if ledger_files().identity(job.writer.paths.data_sql_path) ~= job.identity then
		M.cancel()
		return "running"
	end
	local ran, status, reason = pcall(job.repair.step)
	if not ran then return refuse("a step raised an error") end
	if status == "failed" then return refuse(reason) end
	if not job.is_known and job.repair.has_started() then
		job.is_known = true
		Logger.start(LOG, "Repairing the history file: its row numbers restarted…")
	end
	if status == "healthy" then
		settle_healthy()
		return "done"
	end
	if status == "done" then settle_done() end
	if _job then arm(status == "wait" and REPAIR_BUSY_GAP_SEC or REPAIR_SLICE_GAP_SEC) end
	return "running"
end

run_slice = function()
	if not _job then return end
	_job.handle = nil
	slice()
end

--- Reads the history file, and repairs it when its row numbers restarted.
--- @param db userdata The writer's cache.
--- @param paths table { data_sql_path }
--- @param device_id string
--- @param is_idle function Whether no batch waits to be appended to data.sql.
--- @return string status "done", "running" or "refused"
function M.advance(db, paths, device_id, is_idle)
	if not _job then
		local writer = { db = db, paths = paths, device_id = device_id, is_idle = is_idle }
		local identity = ledger_files().identity(writer.paths.data_sql_path)
		if not identity or _sound == identity or stored(writer.db, Kept.sound) == identity then return "done" end
		if _refused == attempt_of(identity) then return "refused" end
		start(writer, identity)
	end
	return slice()
end

--- @return boolean running While a repair reads or writes data.sql.
function M.is_running() return _job ~= nil end

--- At a start: opens a new cache when a repair replaced the ledger the open one was
--- built from. No batch may wait in it for data.sql.
--- @param db userdata The writer's cache.
--- @param paths table { data_sql_path, sqlite_path }
--- @return userdata db The cache to go on with.
function M.renewed_cache(db, paths)
	if not is_outdated(db, paths.data_sql_path) then return db end
	Logger.info(LOG, "The history file was repaired: the statistics are counted again from it.")
	if SqliteWriter.close_db() == false or not KeptLedger.retire_cache(paths.sqlite_path) or not SqliteWriter.open_db() then
		error("the cache built from the former history file could not be replaced", 0)
	end
	return SqliteWriter.get_db()
end

--- At a start: removes the stage a kill left and forgets the refusals.
--- @param path string Absolute path of data.sql.
function M.sweep(path)
	M.cancel()
	_refused, _sound = nil, nil
	KeptLedger.release_unused(path)
	require("core.fs.adapters.ledger_scrub").remove(path .. M.STAGE_SUFFIX)
end

return M
