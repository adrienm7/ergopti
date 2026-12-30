--- metrics/engine/privacy/text_migration.lua

--- ==============================================================================
--- MODULE: Typed-Text At-Rest Migration (Hammerspoon)
--- DESCRIPTION:
--- macOS counterpart of linux/metrics/engine/privacy/text_migration.lua. Seals
--- the rows stored before the vault opened, in clear or under the former key:
--- the history of a former version, and what was typed while the Keychain did
--- not answer.
---
--- WHAT IS HERE AND WHAT IS SHARED:
--- The state machine — cursor discipline, the fail-closed rule, idempotence —
--- lives in _shared/metrics/engine/privacy/text_migration_runner.lua, because Linux runs
--- the identical algorithm and a second copy would be a second place for the
--- rule that protects the user's data to rot. What is here is the macOS half:
--- rows read and written through the SQLite handle sqlite_writer owns, and the
--- scheduler port that keeps the pass off the typing path (the public surface
--- and the slicing live in _shared/metrics/engine/privacy/text_migration_driver.lua).
---
--- WHY IT RUNS IN SLICES:
--- Hammerspoon is single-threaded, so a straight loop over a year of history
--- would block the same run loop that services the keyboard tap — for minutes.
--- Each slice converts rows for a few milliseconds and schedules the next through
--- adapters/timer_scheduler, which returns control to the run loop between them.
---
--- WHY A VAULT PASS ALSO REWRITES data.sql:
--- The rows live in a cache rebuilt from data.sql, which holds every row as it
--- was first written, in the folder the user may sync. Once the cached rows are
--- sealed, the same slices copy the ledger with its text sealed and replace it
--- (_shared/metrics/engine/journal/ledger_rewrite.lua). The copy resumes after a
--- restart, and the meta row that names the vault is written only at its end.
---
--- FEATURES & RATIONALE:
--- 1. Cancellable. The scheduled handle is kept so a stop can end a pass; the
---    stored cursor makes that a pause rather than a revert.
--- 2. No direct OS API. The SQLite calls live in sqlite_writer, which already
---    owns the handle, and the scheduling goes through the timer adapter — so
---    this module adds nothing to the driver's direct-API count.
--- 3. Local rows only. The key derives from this Mac's hardware UUID, so a row
---    imported from another device could not be decrypted here and must not be
---    encrypted here either.
--- ==============================================================================

local Logger       = require("core.logger.engine.logger")
local Scheduler    = require("core.events.timer_scheduler")
local SqliteWriter = require("metrics.engine.journal.sqlite_writer")
local TextCipher   = require("metrics.engine.privacy.text_cipher")
local Driver       = require("metrics.engine.privacy.text_migration_driver")
local Runner       = require("metrics.engine.privacy.text_migration_runner")
local VaultData    = require("metrics.engine.privacy.vault_data").migration
local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
local LedgerFiles  = require("core.fs.adapters.ledger_rewrite_files")
local Json         = require("core.text.engine.json")
local Queries      = require("metrics.engine.queries")

local LOG = "metrics.engine.privacy.text_migration_core"

--- Meta key naming the vault folder key data.sql was sealed for, as on Linux.
local LEDGER_VAULT_META = VaultData.ledger_meta

--- Meta key of the resume point of an unfinished ledger copy.
local LEDGER_REWRITE_META = VaultData.rewrite_meta





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

--- Pause between two batches. Long enough that the run loop gets the keyboard
--- tap, the menu and the ingest tick back between slices; short enough that a
--- large history still finishes in one sitting rather than one afternoon.
local SLICE_GAP_SEC = 0.05

--- Time one slice may hold the run loop, under the delay a key press notices.
local SLICE_BUDGET_MS = VaultData.slice_budget_ms

--- Ledger bytes copied between two saved resume points: each one is a durable
--- commit, and a restart only repeats the copy since the last.
local REWRITE_CHECKPOINT_BYTES = require("core.timing.engine.timings").count("limits", "ledger_rewrite_checkpoint_bytes")





-- ==========================
-- ==========================
-- ======= 2/ Backend =======
-- ==========================
-- ==========================

--- Row access through the writer that owns the SQLite handle. Every statement is
--- composed by the shared plan, so the columns, the device filter and the batch
--- bound cannot drift from the Linux side.
local RealBackend = {}

function RealBackend.available()
	return SqliteWriter.get_db() ~= nil
end

function RealBackend.count(device_id, table_name)
	return SqliteWriter.count_sealed_rows(device_id, table_name)
end

function RealBackend.fetch(device_id, after_id, limit, table_name)
	return SqliteWriter.fetch_sealed_batch(device_id, after_id, limit, table_name)
end

function RealBackend.apply(device_id, updates, table_name)
	return SqliteWriter.apply_sealed_updates(device_id, updates, table_name)
end

function RealBackend.clear_rich_text(device_id)
	return SqliteWriter.clear_rich_text(device_id)
end

function RealBackend.get_cursor()
	return SqliteWriter.get_meta(Runner.CURSOR_META_KEY)
end

function RealBackend.set_cursor(value)
	return SqliteWriter.set_meta(Runner.CURSOR_META_KEY, value)
end





-- ==================================
-- ==================================
-- ======= 3/ Ledger rewrite ========
-- ==================================
-- ==================================

local function now_ms() return Scheduler.now_ns() / 1e6 end

-- The cache and the data.sql of this Mac while the metrics are off, or nil.
local _closed_cache, _closed_ledger = nil, nil

-- The copy in flight: { vault_id, file, rewrite, saved } or nil.
local _copy = nil

--- Drops the copy in flight and its saved resume point.
local function forget_copy()
	_copy = nil
	return SqliteWriter.set_meta(LEDGER_REWRITE_META, "")
end

--- Opens the copy for this vault, from the saved resume point when it matches.
local function open_copy(vault_id)
	local ledger = require("metrics.engine.journal.log_manager").ledger_for_rewrite()
	if not ledger then return nil end
	local file = LedgerFiles.identity(ledger.path)
	if not file then return nil end
	local saved, state = SqliteWriter.get_meta(LEDGER_REWRITE_META), nil
	if type(saved) == "string" and saved ~= "" then
		local ok, decoded = pcall(Json.decode, saved)
		-- A ledger a sync tool replaced since is another file: its offsets differ
		if ok and type(decoded) == "table" and decoded.vault_id == vault_id and decoded.file == file then
			state = decoded.state
		end
	end
	Logger.start(LOG, "Sealing the metrics ledger with the vault, from byte %d…", state and state.source or 0)
	return { vault_id = vault_id, file = file, saved = state and state.source or 0, rewrite = LedgerRewrite.new({
		device_id = SqliteWriter.get_device_id(), cipher = TextCipher, state = state,
		files = LedgerFiles.new(ledger.path, ledger.is_idle), now_ms = now_ms, budget_ms = SLICE_BUDGET_MS,
	}) }
end

--- Runs one step of the ledger copy that follows a vault pass.
--- @return boolean True when there is more to do.
local function rewrite_ledger()
	-- A purge replaces data.sql first: the pass waits for it
	if require("metrics.engine.journal.purge_ledger").is_running() then return true end
	local keyring = require("metrics.engine.privacy.vault").keyring()
	local _, vault_id = keyring.active()
	if vault_id == nil or SqliteWriter.get_db() == nil then return false end
	if _copy == nil or _copy.vault_id ~= vault_id then
		if SqliteWriter.get_meta(LEDGER_VAULT_META) == vault_id then return false end
		_copy = open_copy(vault_id)
		if _copy == nil then return false end
	end
	local called, status, reason = pcall(_copy.rewrite.step)
	if not called then status, reason = "failed", status end
	local state = _copy.rewrite.state()
	if status == "failed" then
		Logger.error(LOG, "The metrics ledger could not be sealed: %s. data.sql is unchanged.", tostring(reason))
		_copy.rewrite.cancel()
		forget_copy()
		return false
	end
	if status == "done" then
		Logger.success(LOG, "Metrics ledger sealed by the vault: %d value(s), %d kept as they were.", state.changed, state.kept)
		forget_copy()
		SqliteWriter.set_meta(LEDGER_VAULT_META, vault_id)
		return false
	end
	if state.source - _copy.saved >= REWRITE_CHECKPOINT_BYTES
		and SqliteWriter.set_meta(LEDGER_REWRITE_META, Json.encode({ vault_id = vault_id, file = _copy.file, state = state })) then
		_copy.saved = state.source
	end
	return true
end





-- ===============================
-- ===============================
-- ======= 4/ Public API =========
-- ===============================
-- ===============================

--- Sliced here: the scheduler port arms each pass's next slice, and the device
--- defaults to the one the writer owns. The seam that swaps the backend lets a
--- test drive the algorithm over an in-memory table.
local module, err = Driver.new({
	logger = Logger, log_tag = LOG, cipher = TextCipher, backend = RealBackend,
	slice = { now_ms = now_ms, budget_ms = SLICE_BUDGET_MS }, follow_up = rewrite_ledger,
	scheduler = { after = Scheduler.after, cancel = Scheduler.cancel, gap_sec = SLICE_GAP_SEC },
	device_id = function() return SqliteWriter.get_device_id() end,
})
assert(module, err)

--- Whether a copy of data.sql is in flight. Another rewrite of the ledger waits
--- for its end (network_name_cleanup.lua).
--- @return boolean
function module.is_rewriting() return _copy ~= nil end

--- Drops the copy of data.sql in flight and its resume point, whose offsets a
--- replacement of the file makes false. The pass copies it again.
function module.forget_rewrite()
	if _copy then _copy.rewrite.cancel() end
	forget_copy()
end

--- Names the files that answer is_ledger_sealed() while no writer has them open.
--- @param path string db.sqlite of this Mac.
--- @param ledger string data.sql of this Mac.
function module.set_closed_cache(path, ledger) _closed_cache, _closed_ledger = path, ledger end

--- The vault data.sql was sealed for, as the cache records it.
--- @return string|nil
local function ledger_vault()
	if SqliteWriter.get_db() then return SqliteWriter.get_meta(LEDGER_VAULT_META) end
	local recorded = nil
	if _closed_cache then
		require("core.fs.adapters.ledger_scrub").with_database(_closed_cache, function(db)
			for row in db:nrows(Queries.render("meta.get", "native", { key = LEDGER_VAULT_META })) do recorded = row.value end
		end)
	end
	return recorded
end

--- Whether no stored row of this Mac is left outside the open vault, in the
--- cache and in data.sql alike. With the metrics off no row is added: what the
--- closed cache recorded stays true, and data.sql itself answers for a cache that
--- recorded nothing, is gone or cannot be read.
--- @return boolean
function module.is_ledger_sealed()
	local keyring = require("metrics.engine.privacy.vault").keyring()
	if not keyring then return false end
	local _, vault_id = keyring.active()
	if vault_id == nil then return false end
	local recorded = ledger_vault()
	if recorded ~= nil or not _closed_ledger or SqliteWriter.get_db() then return recorded == vault_id end
	return require("metrics.engine.privacy.ledger_seal").is_sealed(_closed_ledger,
		function() return SqliteWriter.get_db() == nil end)
end

return module
