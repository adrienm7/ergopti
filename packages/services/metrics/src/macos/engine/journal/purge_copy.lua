--- metrics/engine/journal/purge_copy.lua

--- ==============================================================================
--- MODULE: Safety Copy After A Purge (macOS)
--- DESCRIPTION:
--- Tells the safety copy kept in the folder the user chose that data.sql no
--- longer holds what a purge erased, and follows an owed refresh while the
--- metrics are off: the engine's maintenance timer is then stopped.
---
--- FEATURES & RATIONALE:
--- 1. The engine attaches the statistics transfer, which itself reads the ledger's
---    owners: the purge modules never require it back.
--- 2. What cannot be told is answered false, so its purge is not recorded.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Scheduler = require("core.events.timer_scheduler")

local LOG = "keystats.purge_copy"

--- The pause between two tries of an owed refresh.
local OWED_RETRY_SEC = require("metrics.engine.privacy.vault_data").backup.purge_retry_seconds

-- Answers the transfer's ports, once attached
local _ports = nil

-- The timer of the next try, or nil
local _timer = nil

--- Names what the purges tell the safety copy with.
--- @param ports function () -> { purged, owes_refresh, retry_refresh, set_closed_cache }
---   of transfer_host.lua's purge_ports(), read at each use.
function M.attach(ports) _ports = ports end

--- To call once data.sql holds nothing of what a purge erased, before the purge
--- is recorded as covered.
--- @param paths table { data_sql_path }
--- @return boolean recorded False when the refresh the copy needs could be lost.
function M.tell(paths)
	local called, recorded = pcall(function()
		return _ports().purged(paths.data_sql_path:match("([^/]+)/[^/]+$"))
	end)
	if called and recorded == true then return true end
	Logger.error(LOG, "The refresh a purge owes the safety copy could not be recorded.")
	return false
end

--- Names the cache no writer has open, which says whether data.sql is sealed, and
--- the data.sql that answers when it does not.
--- @param paths table { sqlite_path, data_sql_path }
function M.set_closed_cache(paths) _ports().set_closed_cache(paths.sqlite_path, paths.data_sql_path) end

--- Ends the tries: the engine's own maintenance makes them again.
function M.stop()
	if _timer then Scheduler.cancel(_timer) end
	_timer = nil
end

--- Tries the refresh still owed, then again later until it is made.
--- @param paths_of function () -> table|nil This Mac's paths, asked only when it is owed.
function M.follow(paths_of)
	M.stop()
	local called, owed = pcall(function()
		local ports = _ports()
		if not ports.owes_refresh() then return false end
		local paths = paths_of()
		if not paths then return false end
		M.set_closed_cache(paths)
		ports.retry_refresh()
		return ports.owes_refresh()
	end)
	if not called then
		Logger.error(LOG, "The safety copy's refresh could not be tried; the next start retries.")
	elseif owed then
		local handle, committed = Scheduler.after(OWED_RETRY_SEC, function() M.follow(paths_of) end)
		if committed == true then _timer = handle
		elseif handle ~= nil then Scheduler.cancel(handle) end
	end
end

return M
