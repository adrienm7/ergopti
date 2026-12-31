--- metrics/engine/privacy/network_name_cleanup.lua

--- ==============================================================================
--- MODULE: One-Time Cleanup Of Stored Wi-Fi Names (macOS)
--- DESCRIPTION:
--- Replaces the readable Wi-Fi names this Mac stored until 2026-12-23 by the
--- hash the network adapter makes, in every file the driver itself keeps. How a
--- cleanup runs is in stored_rows_cleanup.lua. No message names a network.
--- ==============================================================================

local M = {}

local Logger        = require("core.logger.engine.logger")
local Crypto        = require("core.crypto.crypto")
local SqliteWriter  = require("metrics.engine.journal.sqlite_writer")
local NetworkName   = require("metrics.engine.privacy.network_name")

local LOG = "metrics.engine.privacy.network_name_cleanup"

local function convert(text) return NetworkName.scrub_text(text, Crypto.sha256) end

local _cleanup = require("metrics.engine.privacy.stored_rows_cleanup").new({
	record = NetworkName.CLEANED,
	stage_suffix = ".network-names",
	converter = function() return NetworkName.statement_converter(Crypto.sha256) end,
	change_database = function(target)
		return SqliteWriter.replace_event_metadata(NetworkName.ACTION, convert, target)
	end,
	on_start = function() Logger.start(LOG, "Looking for readable Wi-Fi names stored by earlier versions…") end,
	on_success = function(ledger, cache, copies)
		Logger.success(LOG, "Stored Wi-Fi names replaced by their hash: %d in the ledger, %d in the cache, %d in kept copies.",
			ledger, cache, copies)
	end,
	on_failure = function(reason)
		Logger.error(LOG, "The stored Wi-Fi names could not all be replaced: %s. The next start tries again.", reason)
	end,
})

--- Starts the cleanup unless this cache records that it is finished.
--- @return boolean True when a cleanup is in flight.
function M.start() return _cleanup:start() end

return M
