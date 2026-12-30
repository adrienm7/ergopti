--- metrics/engine/privacy/vault_pass.lua

--- ==============================================================================
--- MODULE: Vault Pass Bookkeeping (Linux)
--- DESCRIPTION:
--- Follows the pass that seals the rows stored before the metrics vault, from the
--- opening of the vault to the moment this device's data.sql holds them in their
--- new form too. keystats.lua drives it from its periodic tick.
---
--- FEATURES & RATIONALE:
--- 1. The id of the folder key whose pass is over is stored with the rows, so a
---    daemon stopped between the database and data.sql regenerates the file at
---    its next start.
--- 2. A row stored in clear while the vault is not open takes that id away, so the
---    next opening regenerates data.sql too.
--- 3. A flush in flight owns the store: a pass asked for meanwhile stays due.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local MetricsLedger = require("metrics.engine.ledger")
local SqliteWriter = require("metrics.engine.journal.sqlite_writer")
local Vault = require("metrics.engine.privacy.vault")

local LOG = "metrics.engine.privacy.vault_pass"

--- due: the pass could not start yet; rebuilding: the folder key id data.sql is
--- being regenerated for; sealed: the one whose rows are all sealed; unsealed: the
--- stored id was already taken away.
local _state = { due = false, rebuilding = nil, sealed = nil, unsealed = false }

--- The id of the open folder key, or nil.
local function open_folder_id()
	local keyring = Vault.keyring()
	if not keyring then return nil end
	return (select(2, keyring.active()))
end

--- Forgets the former ledger's progress: a new one was opened.
function M.reset()
	_state = { due = false, rebuilding = nil, sealed = nil, unsealed = false }
end

--- Takes note that rows are about to be stored in clear. The database must be available.
function M.recording_in_clear()
	if _state.unsealed then return end
	local stored = SqliteWriter.get_meta(MetricsLedger.VAULT_META)
	if stored and stored ~= "" and SqliteWriter.set_meta(MetricsLedger.VAULT_META, "") ~= true then return end
	_state.sealed, _state.unsealed = nil, true
end

--- Starts the pass now, or as soon as retry() can.
--- @param start function () -> boolean: whether the pass started.
function M.request(start)
	_state.unsealed = false
	_state.due = not start()
end

--- Starts a pass that is still due.
--- @param start function As request() takes it.
function M.retry(start)
	if _state.due then M.request(start) end
end

--- Whether no stored row of this device is left outside the vault, in the
--- database and in data.sql alike. The database must be available.
--- @return boolean
function M.is_sealed()
	local folder_id = open_folder_id()
	return folder_id ~= nil and SqliteWriter.get_meta(MetricsLedger.VAULT_META) == folder_id
end

--- Whether a finished pass rewrote stored rows that data.sql still holds in their
--- old form. The caller regenerates the file and answers with ledger_written().
--- @param completed boolean Whether the last migration reached its end.
--- @return boolean
function M.take_rebuild(completed)
	if _state.rebuilding ~= nil or not completed then return false end
	local folder_id = open_folder_id()
	if folder_id == nil or _state.sealed == folder_id then return false end
	if M.is_sealed() then
		_state.sealed = folder_id
		return false
	end
	_state.rebuilding = folder_id
	return true
end

--- Records that data.sql is up to date with the database.
function M.ledger_written()
	if _state.rebuilding == nil then return end
	if SqliteWriter.set_meta(MetricsLedger.VAULT_META, _state.rebuilding) ~= true then return end
	_state.sealed, _state.rebuilding = _state.rebuilding, nil
	Logger.info(LOG, "Every stored row and the metrics ledger are sealed by the vault.")
end

--- Whether this run has seen every row sealed: the day's copy may be made.
--- @return boolean
function M.is_settled() return _state.sealed ~= nil end

return M
