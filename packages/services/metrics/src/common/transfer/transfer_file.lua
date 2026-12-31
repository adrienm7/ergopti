--- common/metrics/engine/transfer/transfer_file.lua

--- ==============================================================================
--- MODULE: Statistics of Other Computers (Shared)
--- DESCRIPTION:
--- What the sealed archive (transfer_steps.lua), the backup file and the daily copy
--- agree on about the device folders of the metrics folder. The Windows mirror is
--- windows/metrics/engine/transfer/transfer.ahk.
--- ==============================================================================

local M = {}

local Data = require("metrics.engine.privacy.vault_data").transfer

--- Longest device.json a reader accepts. Read when asked, not while loading.
--- @return integer bytes
function M.max_device_bytes()
	return require("core.timing.engine.timings").count("limits", "transfer_header_bytes")
end

--- Why a copy or a transfer that misses what the disk refused to list is refused.
M.UNREADABLE_FOLDER = Data.unreadable_folder

--- Whether a folder name is one device's: a UUID, or an id Linux gave before the
--- ledger existed. Nothing that could leave the folder passes.
--- @param name any
--- @return boolean
function M.is_device_folder(name)
	return type(name) == "string" and #name <= 128 and name:find("^[%w][%w%._%-]*$") ~= nil and not name:find("..", 1, true)
end

return M
