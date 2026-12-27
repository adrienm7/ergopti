--- metrics/engine/journal/purge_ledger.lua

--- ==============================================================================
--- MODULE: Purge Of This Device's History File (macOS)
--- DESCRIPTION:
--- Owns the rewrite of data.sql a purge requires: once for each tombstone the
--- cache newly holds, whether this Mac asked for it or another device's ledger
--- carried it.
---
--- FEATURES & RATIONALE:
--- 1. The cache records the purges a finished rewrite covered. A stop, a refusal
---    or a lost cache leaves no record, so the next start rewrites again.
--- 2. The sources are cleaned before data.sql (purge_sources.lua).
--- 3. A refused rewrite is not retried before the next start or the next purge.
--- 4. The safety copy is told before the purge is recorded, also when data.sql had
---    nothing left to erase: a stop after the last replacement told nobody.
--- 5. No message quotes an error: it could hold typed text.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Scheduler = require("core.events.timer_scheduler")
local sqlite3 = require("hs.sqlite3")
local Json = require("core.text.engine.json")
local Literal = require("core.fs.engine.sqlite.literal")
local Queries = require("metrics.engine.queries")
local Maintenance = require("metrics.engine.maintenance")
local PurgeCopy = require("metrics.engine.journal.purge_copy")
local Rewrite = require("metrics.engine.journal.purge_rewrite")
local Sources = require("metrics.engine.journal.purge_sources")
local LedgerReplay = require("metrics.engine.reader.ledger_replay")
local VaultData = require("metrics.engine.privacy.vault_data").migration

local LOG = "keystats.purge_ledger"

--- Meta key of the purges data.sql no longer holds anything of.
local REWRITTEN_KEY = Maintenance.TOMBSTONE_ACTION .. "_ledger_rewritten"

local STAGE_SUFFIX = ".purge"

--- The pause between two slices, and between two looks at a busy ledger.
local PURGE_SLICE_GAP_SEC = require("core.timing.engine.timings").sec("keystats", "purge_rewrite_slice_gap_ms")
local BUSY_GAP_SEC = require("core.timing.engine.timings").sec("keystats", "purge_rewrite_busy_gap_ms")

-- The rewrite in flight { rewrite, files, owner, mark, handle }, and the purges
-- whose rewrite was refused since this start
local _job, _refused = nil, nil

local function stored(db, sql, field)
	local value
	for row in db:nrows(sql) do value = row[field] end
	return value
end

--- Identifies the set of tombstones the cache holds.
local function purge_mark(db)
	return stored(db, "SELECT COUNT(*) || ':' || MAX(rowid) AS mark FROM events_system WHERE action='"
		.. Literal.escape(Maintenance.TOMBSTONE_ACTION) .. "'", "mark")
end

--- Whether a finished rewrite covered this set of tombstones.
local function is_recorded(db, mark)
	return type(mark) == "string"
		and stored(db, Queries.render("meta.get", "native", { key = REWRITTEN_KEY }), "value") == mark
end

local function known_purges(db)
	local purges = {}
	for row in db:nrows("SELECT ts, utc_offset_min, json_extract(metadata_json, '$.utc') AS utc FROM events_system"
		.. " WHERE action='" .. Literal.escape(Maintenance.TOMBSTONE_ACTION) .. "'") do
		if type(row.ts) == "string" and type(row.utc) == "string" then
			purges[#purges + 1] = { ts = row.ts, utc = row.utc, utc_offset_min = tonumber(row.utc_offset_min) }
		end
	end
	return purges
end

local function set_meta(db, key, value)
	return db:exec("INSERT OR REPLACE INTO meta(key, value) VALUES('" .. Literal.escape(key) .. "', '"
		.. Literal.escape(value) .. "');")
end

--- Whether a cache that refused a change holds no value a later start could read:
--- it is no database, a start was stopped before its meta table, or its damage
--- covers the row itself. A busy, full or read-only database holds it still.
--- @param code integer What the refused change answered.
--- @return boolean
local function holds_nothing(db, code, key)
	if code == sqlite3.NOTADB then return true end
	if code == sqlite3.CORRUPT then
		return db:exec("SELECT value FROM meta WHERE key='" .. Literal.escape(key) .. "';") == sqlite3.CORRUPT
	end
	return code == sqlite3.ERROR
		and stored(db, "SELECT COUNT(*) AS tables FROM sqlite_master WHERE type='table' AND name='meta'", "tables") == 0
end

--- Changes a meta row the cache may hold, or raises: over a refusal the old
--- value would outlive the file it speaks of. An absent row is not created.
local function change_meta(db, key, value)
	local code = db:exec("UPDATE meta SET value='" .. Literal.escape(value) .. "' WHERE key='" .. Literal.escape(key) .. "';")
	-- The refusal is not quoted: the caller names it in fixed words
	if code ~= sqlite3.OK and not holds_nothing(db, code, key) then error("the cache refused a change", 0) end
end

--- A replay resumed at an old byte of a replaced file would skip rows: it starts
--- again from the first one, which imports nothing twice. Only rows already there
--- change: without a pending replay none is created.
local function reset_replay(db)
	change_meta(db, "local_ledger_replay", Json.encode(LedgerReplay.new_state()))
	change_meta(db, "last_applied_data_sql_off", "0")
end

local function forget_resume(db) change_meta(db, VaultData.rewrite_meta, "") end

--- Ends the rewrite in flight and removes its stage.
--- @param status string "done" or "refused"
--- @param reason string|nil Fixed words only.
local function settle(status, reason)
	local job = _job
	_job = nil
	if job.handle then Scheduler.cancel(job.handle) end
	if job.files then job.files.discard() end
	if status == "done" and not PurgeCopy.tell(job.owner.paths) then
		status, reason = "refused", "the safety copy was not told"
	end
	if status == "done" then
		job.owner.record(job.mark)
		Logger.success(LOG, "The history file holds nothing of the purged text.")
	else
		_refused = job.mark
		Logger.error(LOG, "The purged text could not be erased from the history files (%s); the next start retries.",
			tostring(reason))
	end
	return status
end

--- Cleans the files that feed data.sql. An error raised there is a refusal: it
--- would leave a rewrite half prepared, which every later ingest trips over.
--- @return boolean cleaned
local function clean_sources(owner, purges)
	local ran, cleaned = pcall(Sources.clean, owner.paths, purges, require("core.timing.host_zone"))
	return ran and cleaned
end

--- Prepares the rewrite: the sources first, then the copy of the ledger.
--- @return boolean started False when there is nothing left to do or it was refused.
--- @return string|nil status
local function start(owner, mark, purges)
	_job = { owner = owner, mark = mark }
	local migration = package.loaded["metrics.engine.privacy.text_migration"]
	if migration then migration.forget_rewrite() end
	if not clean_sources(owner, purges) then
		return false, settle("refused", "a journal file could not be cleaned")
	end
	if not owner.cache(forget_resume) then return false, settle("refused", "the cache could not be changed") end
	local LedgerFiles = require("core.fs.adapters.ledger_rewrite_files")
	-- Without a history file there is nothing to rewrite, and nothing to record
	if not LedgerFiles.identity(owner.paths.data_sql_path) then
		_job = nil
		return false, "done"
	end
	local files = LedgerFiles.new(owner.paths.data_sql_path, owner.is_idle, STAGE_SUFFIX)
	files.discard()
	_job.files = files
	_job.rewrite = Rewrite.new({ purges = purges, is_idle = owner.is_idle,
		now_ms = function() return Scheduler.now_ns() / 1e6 end, budget_ms = VaultData.slice_budget_ms,
		files = { read = files.read, write = files.write, discard = files.discard,
			publish = function(source_size, stage_size)
				if not owner.cache(reset_replay) then return nil, "the cache could not be changed" end
				return files.publish(source_size, stage_size)
			end },
	})
	Logger.start(LOG, "Erasing the purged text from the history files…")
	return true
end

local run_slice

--- Arms the next slice; a refused timer leaves the work to the next tick.
local function arm(delay_sec)
	if _job.handle then return end
	local handle, committed = Scheduler.after(delay_sec, run_slice)
	if committed == true then _job.handle = handle
	elseif handle ~= nil then Scheduler.cancel(handle) end
end

--- Runs one slice of the rewrite in flight.
--- @return string status "running", "done" or "refused"
local function slice()
	local ran, status, reason = pcall(_job.rewrite.step)
	if not ran then return settle("refused", "a step raised an error") end
	if status == "failed" then return settle("refused", reason) end
	if status == "done" or status == "unchanged" then return settle("done") end
	arm(status == "wait" and BUSY_GAP_SEC or PURGE_SLICE_GAP_SEC)
	return "running"
end

run_slice = function()
	if not _job then return end
	_job.handle = nil
	local owner = _job.owner
	if slice() ~= "running" then owner.settled() end
end

--- Brings the history files up to the purges the cache holds.
--- @param writer table { db, paths, is_idle = function, settled = function } The
---   writer's handle, files and idleness; settled runs when a later slice ends.
--- @return string status "done", "running" or "refused"
function M.advance(writer)
	if _job and slice() == "running" then return "running" end
	-- A purge that arrived since that rewrite started has its own to wait for
	local mark = purge_mark(writer.db)
	if type(mark) ~= "string" or is_recorded(writer.db, mark) then return "done" end
	if _refused == mark then return "refused" end
	local owner = { paths = writer.paths, is_idle = writer.is_idle, settled = writer.settled,
		cache = function(change) return (pcall(change, writer.db)) end,
		record = function(covered) set_meta(writer.db, REWRITTEN_KEY, covered) end }
	local started, status = start(owner, mark, known_purges(writer.db))
	if not started then return status end
	return slice()
end

--- Whether a finished rewrite covered every given purge.
--- @param db userdata The cache.
--- @param purges table Tombstones { utc }.
--- @return boolean
function M.covers(db, purges)
	if not is_recorded(db, purge_mark(db)) then return false end
	local known = {}
	for _, purge in ipairs(known_purges(db)) do known[purge.utc] = true end
	for _, purge in ipairs(purges) do
		if not known[purge.utc] then return false end
	end
	return true
end

--- Rewrites the history file when no writer runs (purge_offline.lua).
--- @param owner table { paths, is_idle, settled, record = function,
---   cache = function(change) -> boolean: false when the change raised }
--- @param purges table Every known tombstone.
function M.rewrite(owner, purges)
	M.cancel()
	if start(owner, "off", purges) then slice() end
end

--- Before the journal is read at a start: a pending purge cleans it first.
--- @param owner table As advance takes it.
function M.clean_pending_sources(owner)
	local mark = purge_mark(owner.db)
	if _job or type(mark) ~= "string" or _refused == mark or is_recorded(owner.db, mark) then return end
	if not clean_sources(owner, known_purges(owner.db)) then
		Logger.warn(LOG, "A journal file keeps purged text; the rewrite of the history file retries.")
	end
end

--- @return boolean running While a rewrite owns data.sql.
function M.is_running() return _job ~= nil end

--- Drops the rewrite in flight; data.sql is left as it is and no record is made.
function M.cancel()
	if not _job then return end
	if _job.handle then Scheduler.cancel(_job.handle) end
	if _job.files then _job.files.discard() end
	_job = nil
end

--- At a start: removes the stage a kill left and forgets the refusals.
--- @param data_sql_path string
function M.sweep(data_sql_path)
	M.cancel()
	_refused = nil
	require("core.fs.adapters.ledger_scrub").remove(data_sql_path .. STAGE_SUFFIX)
end

return M
