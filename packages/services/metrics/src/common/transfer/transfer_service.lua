--- _shared/metrics/engine/transfer/transfer_service.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Service (Shared)
--- DESCRIPTION:
--- Joins the vault keeper, the transfer job, the backup job and the vault commands
--- of the metrics menu over one driver's ports, on macOS and Linux. Each driver
--- supplies its programs, files and dialogs; what they are used for is written
--- here once.
--- ==============================================================================

local M = {}

local HOST_PORTS = {
	"keyring", "tool", "run", "work_folder", "remove_work", "write", "metrics_dir", "log", "config_dir", "list",
	"size", "read_state", "write_state", "clock", "is_sealed", "is_sealing", "date", "wanted", "reload", "read_mark", "write_mark",
	"now_ms",
}

--- Builds the service.
--- @param host table {
---   keyring, tool, run, work_folder, remove_work, write, metrics_dir, log, json = the ports of transfer_job.lua,
---   dialogs = the ports of vault_commands.lua without `jobs`, `backup`, `keeper`, `keyring`, `is_sealed`,
---     `is_sealing`, `today` and `log`, with `remind` and
---     warn = function(title, body): tells without waiting for the user, as nobody asked for it now,
---   wanted, reload, read_mark, write_mark, now_ms = the ports of vault_keeper.lua,
---   config_dir = function() -> string,
---   list = function(folder) -> table, listed: the names in a folder, none when it does not exist, and
---   listed false when it exists but the disk refused to list it,
---   size = function(path) -> number|nil: a regular file's bytes,
---   read_state, write_state, clock = the ports of backup_job.lua,
---   is_sealed = function() -> boolean: every stored row is, is_sealing = function() -> boolean: the next one is, date = function() -> "YYYY-MM-DD" }
--- @return table service { commands, backup, keeper }
function M.new(host)
	for _, name in ipairs(HOST_PORTS) do
		assert(type(host[name]) == "function", "the transfer service needs the port " .. name)
	end
	local Backup = require("metrics.engine.transfer.backup_job")
	local Commands = require("metrics.engine.view.vault_commands")
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local Transfer = require("metrics.engine.transfer.transfer_job")
	local FileHead = require("core.fs.engine.file_head")
	local Random = require("core.crypto.engine.random_source")
	local dialogs = host.dialogs
	assert(type(dialogs.warn) == "function", "the transfer service needs the dialog warn")
	local function metrics_dir() return (host.metrics_dir():gsub("/+$", "")) end

	--- Every device folder that holds a ledger, this device's included, and
	--- whether the disk let all of them be listed.
	local function devices()
		local found = {}
		local ids, listed = host.list(metrics_dir() .. "/by_device")
		for _, id in ipairs(ids) do
			local folder = metrics_dir() .. "/by_device/" .. id
			local bytes = host.size(folder .. "/data.sql")
			if bytes and host.size(folder .. "/device.json") then
				found[#found + 1] = { id = id, folder = folder, bytes = bytes }
			end
		end
		return found, listed
	end

	--- The user's own hotstring files, and whether the disk let them be listed.
	local function hotstrings()
		local folder, found = (host.config_dir():gsub("/+$", "")) .. "/hotstrings", {}
		local names, listed = host.list(folder)
		for _, name in ipairs(names) do
			if name:sub(-5) == ".toml" and name:sub(1, 1) ~= "." and not name:find("%c") and host.size(folder .. "/" .. name) then
				found[#found + 1] = { name = name, path = folder .. "/" .. name }
			end
		end
		return found, listed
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
		tell_stale = function()
			dialogs.warn(dialogs.text("dialog.metrics.vault_title"), dialogs.text("dialog.metrics.backup_purge_pending"))
		end,
	})
	local jobs = Transfer.new({
		keyring = host.keyring, tool = host.tool, run = host.run, work_folder = host.work_folder,
		remove_work = host.remove_work, write = host.write, read = FileHead.read, random = Random.bytes,
		metrics_dir = host.metrics_dir, json = host.json, log = host.log, devices = devices,
	})
	local keeper = require("metrics.engine.privacy.vault_keeper").new({
		keyring = host.keyring, wanted = host.wanted, provision = dialogs.provision, reload = host.reload,
		opened = function()
			dialogs.opened()
			dialogs.changed()
		end,
		remind = dialogs.remind, read_mark = host.read_mark, write_mark = host.write_mark, now_ms = host.now_ms,
		retry_ms = require("core.timing.engine.timings").ms("keystats", "vault_retry_interval_ms"), log = host.log,
	})
	dialogs.jobs, dialogs.backup, dialogs.keeper = jobs, backup, keeper
	dialogs.keyring, dialogs.is_sealed, dialogs.is_sealing = host.keyring, host.is_sealed, host.is_sealing
	dialogs.today, dialogs.log = host.date, host.log
	return { commands = Commands.new(dialogs), backup = backup, keeper = keeper }
end

--- What is still to be done about the vault; each has its declared row (metrics_vault_notice_rows).
local NOTICES = { "code", "recovery", "clear", "former" }

--- The one service of a driver, built on its first use, and what its menu asks.
--- @param build function (changed) -> the host of new() without `keyring`; changed() redraws the menu.
--- @param keyring function () -> the open keyring or nil.
--- @return table owner { service, set_on_changed, vault_absent, notice_rows, _reset_for_test }
function M.owner(build, keyring)
	local service, on_changed = nil, nil
	--- @return table { commands, backup, keeper }
	local function service_of()
		if service then return service end
		local host = build(function() if on_changed then on_changed() end end)
		host.keyring = keyring
		service = M.new(host)
		return service
	end
	return {
		service = service_of,
		--- Sets what redraws the menu after a command changed the vault.
		set_on_changed = function(callback) on_changed = callback end,
		--- Whether this device's metrics have no vault yet.
		vault_absent = function()
			local open = keyring()
			return open == nil or open.state() == "absent"
		end,
		--- The menu row that says what is still to be done about the vault.
		--- @param declared_rows function (commands, getters) -> the declared rows whose getter is true.
		--- @return table rows One row, or none.
		notice_rows = function(declared_rows)
			local commands = service_of().commands
			local notice = commands.notice()
			if not notice then return {} end
			local getters = {}
			for _, name in ipairs(NOTICES) do
				getters["vault_notice_is_" .. name] = function() return name == notice end
			end
			return declared_rows({ vault_notice = commands.answer_notice }, getters) or {}
		end,
		_reset_for_test = function() service, on_changed = nil, nil end,
	}
end

return M
