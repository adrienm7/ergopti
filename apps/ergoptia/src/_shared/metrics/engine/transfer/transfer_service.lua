--- _shared/metrics/engine/transfer/transfer_service.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Service (Shared)
--- DESCRIPTION:
--- Joins the transfer job, the backup job and the vault commands of the metrics
--- menu over one driver's ports, on macOS and Linux. Each driver supplies its
--- programs, files and dialogs; what they are used for is written here once.
--- ==============================================================================

local M = {}

local HOST_PORTS = {
	"keyring", "tool", "run", "work_folder", "remove_work", "write", "metrics_dir", "log", "config_dir", "list",
	"size", "read_state", "write_state", "clock", "is_sealed", "date",
}

--- Builds the service.
--- @param host table {
---   keyring, tool, run, work_folder, remove_work, write, metrics_dir, log, json = the ports of transfer_job.lua,
---   dialogs = the ports of vault_commands.lua without `jobs`, `backup`, `keyring`, `is_sealed`, `today` and `log`,
---   config_dir = function() -> string,
---   list = function(folder) -> table: the names in a folder, empty when it does not exist,
---   size = function(path) -> number|nil: a regular file's bytes,
---   read_state, write_state, clock = the ports of backup_job.lua,
---   is_sealed = function() -> boolean, date = function() -> "YYYY-MM-DD" }
--- @return table service { commands, backup }
function M.new(host)
	for _, name in ipairs(HOST_PORTS) do
		assert(type(host[name]) == "function", "the transfer service needs the port " .. name)
	end
	-- Loaded by the first command: drawing the menu only asks whether a vault exists
	local Backup = require("metrics.engine.transfer.backup_job")
	local Commands = require("metrics.engine.view.vault_commands")
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local Transfer = require("metrics.engine.transfer.transfer_job")
	local FileHead = require("core.fs.engine.file_head")
	local Random = require("core.crypto.engine.random_source")
	local dialogs = host.dialogs
	local function metrics_dir() return (host.metrics_dir():gsub("/+$", "")) end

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

	local backup = Backup.new({
		read_state = host.read_state, write_state = host.write_state, json = host.json, clock = host.clock,
		vault_state = function()
			local keyring = host.keyring()
			return keyring and keyring.state() or "locked"
		end,
		is_sealed = host.is_sealed,
		vault_path = function() return metrics_dir() .. "/" .. Keyring.FILE_NAME end,
		devices = devices, hotstrings = hotstrings,
		tool = host.tool, run = host.run, log = host.log,
	})
	local jobs = Transfer.new({
		keyring = host.keyring, tool = host.tool, run = host.run, work_folder = host.work_folder,
		remove_work = host.remove_work, write = host.write, read = FileHead.read, random = Random.bytes,
		metrics_dir = host.metrics_dir, json = host.json, log = host.log, devices = devices,
	})
	dialogs.jobs, dialogs.backup = jobs, backup
	dialogs.keyring, dialogs.is_sealed, dialogs.today, dialogs.log = host.keyring, host.is_sealed, host.date, host.log
	return { commands = Commands.new(dialogs), backup = backup }
end

--- The one service of a driver, built on its first use, and what its menu asks.
--- @param build function (changed) -> the host of new() without `keyring`; changed() redraws the menu.
--- @param keyring function () -> the open keyring or nil.
--- @return table owner { service, set_on_changed, vault_absent, _reset_for_test }
function M.owner(build, keyring)
	local service, on_changed = nil, nil
	return {
		--- @return table { commands, backup }
		service = function()
			if service then return service end
			local host = build(function() if on_changed then on_changed() end end)
			host.keyring = keyring
			service = M.new(host)
			return service
		end,
		--- Sets what redraws the menu after a command changed the vault.
		set_on_changed = function(callback) on_changed = callback end,
		--- Whether this device's metrics have no vault yet.
		vault_absent = function()
			local open = keyring()
			return open == nil or open.state() == "absent"
		end,
		_reset_for_test = function() service, on_changed = nil, nil end,
	}
end

return M
