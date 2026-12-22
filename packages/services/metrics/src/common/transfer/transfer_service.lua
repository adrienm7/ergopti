--- _shared/metrics/engine/transfer/transfer_service.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Service (Shared)
--- DESCRIPTION:
--- Joins the transfer job, the backup job and the vault commands of the metrics
--- menu over one driver's ports, on macOS and Linux. Each driver supplies its
--- programs, files and dialogs; what they are used for is written here once.
--- ==============================================================================

local M = {}

local Backup = require("metrics.engine.transfer.backup_job")
local Commands = require("metrics.engine.view.vault_commands")
local Keyring = require("metrics.engine.privacy.vault_keyring")
local Transfer = require("metrics.engine.transfer.transfer_job")

--- Builds the service.
--- @param host table {
---   files = the ports of transfer_job.lua without `devices`,
---   dialogs = the ports of vault_commands.lua without `jobs`, `backup`, `keyring`, `is_sealed`, `today` and `log`,
---   config_dir = function() -> string,
---   list = function(folder) -> table: the names in a folder, empty when it does not exist,
---   size = function(path) -> number|nil: a regular file's bytes,
---   read_state, write_state, clock = the ports of backup_job.lua,
---   is_sealed = function() -> boolean, date = function() -> "YYYY-MM-DD" }
--- @return table service { commands, backup }
function M.new(host)
	for _, name in ipairs({ "config_dir", "list", "size", "read_state", "write_state", "clock", "is_sealed", "date" }) do
		assert(type(host[name]) == "function", "the transfer service needs the port " .. name)
	end
	local files, dialogs = host.files, host.dialogs
	local function metrics_dir() return (files.metrics_dir():gsub("/+$", "")) end

	--- Every device folder that holds a ledger, this device's included.
	local function devices()
		local found = {}
		for _, id in ipairs(host.list(metrics_dir() .. "/by_device")) do
			local folder = metrics_dir() .. "/by_device/" .. id
			local bytes = host.size(folder .. "/data.sql")
			if bytes and host.size(folder .. "/device.json") then
				found[#found + 1] = { id = id, folder = folder, bytes = bytes }
			end
		end
		return found
	end

	--- The user's own hotstring files.
	local function hotstrings()
		local folder, found = (host.config_dir():gsub("/+$", "")) .. "/hotstrings", {}
		for _, name in ipairs(host.list(folder)) do
			if name:sub(-5) == ".toml" and name:sub(1, 1) ~= "." and not name:find("%c") and host.size(folder .. "/" .. name) then
				found[#found + 1] = { name = name, path = folder .. "/" .. name }
			end
		end
		return found
	end

	files.devices = devices
	local backup = Backup.new({
		read_state = host.read_state, write_state = host.write_state, json = files.json, clock = host.clock,
		vault_state = function()
			local keyring = files.keyring()
			return keyring and keyring.state() or "locked"
		end,
		is_sealed = host.is_sealed,
		vault_path = function() return metrics_dir() .. "/" .. Keyring.FILE_NAME end,
		devices = devices, hotstrings = hotstrings,
		tool = files.tool, run = files.run, log = files.log,
	})
	dialogs.jobs, dialogs.backup = Transfer.new(files), backup
	dialogs.keyring, dialogs.is_sealed, dialogs.today, dialogs.log = files.keyring, host.is_sealed, host.date, files.log
	return { commands = Commands.new(dialogs), backup = backup }
end

return M
