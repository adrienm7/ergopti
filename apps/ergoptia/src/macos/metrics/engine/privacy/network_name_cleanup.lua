--- metrics/engine/privacy/network_name_cleanup.lua

--- ==============================================================================
--- MODULE: One-Time Cleanup Of Stored Wi-Fi Names (macOS)
--- DESCRIPTION:
--- Replaces the readable Wi-Fi names this Mac stored until 2026-12-23 by the
--- hash the network adapter makes, in every file the driver itself keeps: the
--- ledger data.sql, the SQLite cache and the copies kept beside it.
---
--- FEATURES & RATIONALE:
--- 1. The ledger first: the cache is rebuilt from it, so a cleaned cache over an
---    old ledger would get the names back. It is copied and replaced in one move
---    (_shared/metrics/engine/journal/ledger_rewrite.lua).
--- 2. Each database changes in one transaction, and the cache's also records the
---    end of the cleanup: a failure or a quit anywhere leaves no record, so the
---    next start runs it again. A file that is already clean stays as it is.
--- 3. The record lives in the cache. A cache rebuilt from another ledger is
---    checked again, once.
--- 4. Never beside a vault pass: both replace the same ledger. This one makes
---    no step while a pass runs, then starts its copy again if the file changed.
--- 5. Runs in short slices, for the reason text_migration.lua gives.
--- 6. No message names a network, nor quotes an error that could.
--- ==============================================================================

local M = {}

local Logger        = require("core.logger.engine.logger")
local Scheduler     = require("core.events.timer_scheduler")
local Crypto        = require("core.crypto.crypto")
local SqliteWriter  = require("metrics.engine.journal.sqlite_writer")
local NetworkName   = require("metrics.engine.privacy.network_name")
local VaultData     = require("metrics.engine.privacy.vault_data").migration

local LOG = "metrics.engine.privacy.network_name_cleanup"

--- Stage of the ledger copy, apart from the vault pass's own.
local STAGE_SUFFIX = ".network-names"

--- The pause between two slices, and between two looks at a busy ledger.
local SLICE_GAP_SEC, BUSY_GAP_SEC = 0.05, 5

--- Time one slice may hold the run loop.
local SLICE_BUDGET_MS = VaultData.slice_budget_ms

-- The cleanup in flight: { rewrite, file, ledger_done, handle } or nil.
local _job = nil

local function now_ms() return Scheduler.now_ns() / 1e6 end

--- Ends the cleanup in flight; the record is written by the cache's transaction only.
local function finish()
	if _job and _job.rewrite then _job.rewrite.cancel() end
	_job = nil
end

--- @param reason string Fixed words only.
local function fail(reason)
	Logger.error(LOG, "The stored Wi-Fi names could not all be replaced: %s. The next start tries again.", reason)
	finish()
end

--- Copies the ledger with its names replaced, one bounded step at a time.
--- @param ledger table What log_manager.ledger_for_rewrite gives.
--- @return string status "more", "done" or "failed"
--- @return string|nil reason
local function step_ledger(ledger)
	-- Loaded here: every start but the first after the update stops at the record.
	local LedgerFiles = require("core.fs.adapters.ledger_rewrite_files")
	local file = LedgerFiles.identity(ledger.path)
	if not file then return "failed", "the ledger is missing" end
	-- A ledger a sync tool replaced since is another file: its offsets differ
	if _job.rewrite and _job.file ~= file then
		_job.rewrite.cancel()
		_job.rewrite = nil
	end
	if not _job.rewrite then
		local files = LedgerFiles.new(ledger.path, ledger.is_idle, STAGE_SUFFIX)
		files.discard()
		_job.file = file
		_job.rewrite = require("metrics.engine.journal.ledger_rewrite").new({
			convert = NetworkName.statement_converter(Crypto.sha256),
			files = files, now_ms = now_ms, budget_ms = SLICE_BUDGET_MS,
		})
	end
	local status, reason = _job.rewrite.step()
	if status == "done" then
		_job.replaced = _job.rewrite.state().changed
		_job.rewrite, _job.ledger_done = nil, true
	end
	return status, reason
end

--- Replaces the names of the kept copies, then those of the cache with the record.
--- @return boolean done
local function clean_databases()
	local function convert(text) return NetworkName.scrub_text(text, Crypto.sha256) end
	local copies = 0
	for _, path in ipairs(require("metrics.engine.journal.log_manager").kept_cache_copies()) do
		local changed = SqliteWriter.replace_event_metadata(NetworkName.ACTION, convert, { path = path })
		if not changed then return false end
		copies = copies + changed
	end
	local cached = SqliteWriter.replace_event_metadata(NetworkName.ACTION, convert,
		{ record = NetworkName.CLEANED })
	if not cached then return false end
	Logger.success(LOG, "Stored Wi-Fi names replaced by their hash: %d in the ledger, %d in the cache, %d in kept copies.",
		_job.replaced, cached, copies)
	return true
end

--- Runs one step.
--- @return number|nil delay Seconds before the next one, nil at the end.
local function step()
	if SqliteWriter.get_db() == nil then
		finish()
		return nil
	end
	local TextMigration = require("metrics.engine.privacy.text_migration")
	local ledger = require("metrics.engine.journal.log_manager").ledger_for_rewrite()
	if not ledger or TextMigration.is_running() or TextMigration.is_rewriting() or not ledger.is_idle() then
		return BUSY_GAP_SEC
	end
	if not _job.ledger_done then
		local status, reason = step_ledger(ledger)
		if status == "failed" then
			fail(reason or "the ledger could not be copied")
			return nil
		end
		return SLICE_GAP_SEC
	end
	if clean_databases() then finish() else fail("a database refused the change") end
	return nil
end

local run_slice

--- Arms the next slice; a refused timer leaves the work to the next start.
local function arm(delay_sec)
	local handle, committed = Scheduler.after(delay_sec, run_slice)
	if committed == true then
		_job.handle = handle
		return true
	end
	if handle ~= nil then Scheduler.cancel(handle) end
	fail("the next step could not be scheduled")
	return false
end

run_slice = function()
	if not _job then return end
	_job.handle = nil
	local ran, delay = pcall(step)
	if not ran then
		-- The message may quote what it was reading
		fail("a step raised an error")
	elseif delay and _job then
		arm(delay)
	end
end

--- Starts the cleanup unless this cache records that it is finished.
--- @return boolean True when a cleanup is in flight.
function M.start()
	if _job then return true end
	if SqliteWriter.get_db() == nil or SqliteWriter.get_meta(NetworkName.CLEANED.key) == NetworkName.CLEANED.value then return false end
	_job = { replaced = 0 }
	Logger.start(LOG, "Looking for readable Wi-Fi names stored by earlier versions…")
	return arm(SLICE_GAP_SEC)
end

return M
