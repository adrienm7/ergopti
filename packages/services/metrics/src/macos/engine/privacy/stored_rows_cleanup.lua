--- metrics/engine/privacy/stored_rows_cleanup.lua

--- ==============================================================================
--- MODULE: One-Time Cleanup Of Stored Rows (macOS)
--- DESCRIPTION:
--- Runs a correction of what an earlier version stored and should not have, in
--- every file the driver itself keeps: the ledger data.sql, the SQLite cache and
--- the copies kept beside it. Each cleanup says what it changes and how it
--- reports it (network_name_cleanup.lua, filtered_rows_cleanup.lua).
---
--- FEATURES & RATIONALE:
--- 1. The ledger first: the cache is rebuilt from it, so a cleaned cache over an
---    old ledger would get the text back. It is copied and replaced in one move
---    (common/metrics/engine/journal/ledger_rewrite.lua).
--- 2. Each database changes in one transaction, and the cache's also records the
---    end of the cleanup: a failure or a quit anywhere leaves no record, so the
---    next start runs it again. A file that is already clean stays as it is.
--- 3. The record lives in the cache. A cache rebuilt from another ledger is
---    checked again, once.
--- 4. Never beside a vault pass or another cleanup: they replace the same ledger.
---    A cleanup makes no step meanwhile, then starts its copy again if the file
---    changed.
--- 5. Runs in short slices, for the reason text_migration.lua gives.
--- 6. Reasons are fixed words: an error's own message could quote what it read.
--- ==============================================================================

local M = {}

local Scheduler     = require("core.events.timer_scheduler")
local SqliteWriter  = require("metrics.engine.journal.sqlite_writer")
local VaultData     = require("metrics.engine.privacy.vault_data").migration

--- The pause between two slices, and between two looks at a busy ledger.
local SLICE_GAP_SEC, BUSY_GAP_SEC = 0.05, 5

-- The cleanup that copies the ledger now, or nil.
local _copying = nil

local function now_ms() return Scheduler.now_ns() / 1e6 end

local Cleanup = {}
Cleanup.__index = Cleanup

--- Ends the cleanup in flight; the record is written by the cache's transaction only.
function Cleanup:finish()
	if self.job and self.job.rewrite then self.job.rewrite.cancel() end
	if _copying == self then _copying = nil end
	self.job = nil
end

--- @param reason string Fixed words only.
function Cleanup:fail(reason)
	self.options.on_failure(reason)
	self:finish()
end

--- Copies the ledger with its rows changed, one bounded step at a time.
--- @param ledger table What log_manager.ledger_for_rewrite gives.
--- @return string status "more", "done" or "failed"
--- @return string|nil reason
function Cleanup:step_ledger(ledger)
	-- Loaded here: every start but the first after the update stops at the record.
	local LedgerFiles = require("core.fs.adapters.ledger_rewrite_files")
	local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
	local job = self.job
	local file = LedgerFiles.identity(ledger.path)
	if not file then return "failed", LedgerRewrite.NO_LEDGER end
	-- A ledger a sync tool replaced since is another file: its offsets differ
	if job.rewrite and job.file ~= file then
		job.rewrite.cancel()
		job.rewrite = nil
	end
	if not job.rewrite then
		local files = LedgerFiles.new(ledger.path, ledger.is_idle, self.options.stage_suffix)
		files.discard()
		job.file, _copying = file, self
		job.rewrite = LedgerRewrite.new({
			convert = self.options.converter(),
			files = files, now_ms = now_ms, budget_ms = VaultData.slice_budget_ms,
		})
	end
	local status, reason = job.rewrite.step()
	if status == "done" then
		job.replaced = job.rewrite.state().changed
		job.rewrite, job.ledger_done, _copying = nil, true, nil
	end
	return status, reason
end

--- Changes the kept copies, then the cache with the record.
--- @return boolean done
function Cleanup:clean_databases()
	local copies = 0
	for _, path in ipairs(require("metrics.engine.journal.log_manager").kept_cache_copies()) do
		local changed = self.options.change_database({ path = path })
		if not changed then return false end
		copies = copies + changed
	end
	local cached = self.options.change_database({ record = self.options.record })
	if not cached then return false end
	self.options.on_success(self.job.replaced, cached, copies)
	return true
end

--- Runs one step.
--- @return number|nil delay Seconds before the next one, nil at the end.
function Cleanup:step()
	if SqliteWriter.get_db() == nil then
		self:finish()
		return nil
	end
	local TextMigration = require("metrics.engine.privacy.text_migration")
	local ledger = require("metrics.engine.journal.log_manager").ledger_for_rewrite()
	if not ledger or TextMigration.is_running() or TextMigration.is_rewriting() or not ledger.is_idle()
		or (_copying and _copying ~= self) then
		return BUSY_GAP_SEC
	end
	-- What feeds the ledger goes first: read later, it would put the rows back
	if not self.job.sources_done then
		if self.options.clean_sources and not self.options.clean_sources(ledger) then
			self:fail("a journal file could not be cleaned")
			return nil
		end
		self.job.sources_done = true
	end
	if not self.job.ledger_done then
		local status, reason = self:step_ledger(ledger)
		if status == "failed" then
			self:fail(reason or "the ledger could not be copied")
			return nil
		end
		return SLICE_GAP_SEC
	end
	if self:clean_databases() then
		self:finish()
	else
		self:fail("a database refused the change")
	end
	return nil
end

--- Runs the armed slice.
function Cleanup:run_slice()
	if not self.job then return end
	self.job.handle = nil
	local ran, delay = pcall(self.step, self)
	if not ran then
		self:fail("a step raised an error")
	elseif delay and self.job then
		self:arm(delay)
	end
end

--- Arms the next slice; a refused timer leaves the work to the next start.
--- @return boolean armed
function Cleanup:arm(delay_sec)
	local handle, committed = Scheduler.after(delay_sec, function() self:run_slice() end)
	if committed == true then
		self.job.handle = handle
		return true
	end
	if handle ~= nil then Scheduler.cancel(handle) end
	self:fail("the next step could not be scheduled")
	return false
end

--- Starts the cleanup unless this cache records that it is finished.
--- @return boolean True when a cleanup is in flight.
function Cleanup:start()
	if self.job then return true end
	local record = self.options.record
	if SqliteWriter.get_db() == nil or SqliteWriter.get_meta(record.key) == record.value then return false end
	self.job = { replaced = 0 }
	self.options.on_start()
	return self:arm(SLICE_GAP_SEC)
end

--- @param options table {
---   record = { key, value }: the meta row that says it is finished,
---   stage_suffix = string: the stage of its ledger copy, apart from every other,
---   converter = function() -> fn(sql) as ledger_rewrite.lua takes it,
---   change_database = function(target) -> integer|nil rows changed; target is
---     { path } for a kept copy or { record } for the cache,
---   clean_sources = function(ledger) -> boolean, or nil; ledger as step_ledger takes it,
---   on_start = function(), on_success = function(ledger, cache, copies),
---   on_failure = function(reason) }
--- @return table cleanup { start }
function M.new(options)
	return setmetatable({ options = options, job = nil }, Cleanup)
end

return M
