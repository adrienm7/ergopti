--- common/metrics/engine/transfer/transfer_service.lua

--- ==============================================================================
--- MODULE: Statistics Vault and Backup Service (Shared)
--- DESCRIPTION:
--- Joins the vault keeper, the backup file, the daily copy and the commands of the
--- menus over one driver's ports, on macOS and Linux. Each driver supplies its
--- programs, files and dialogs; what they are used for is written here once.
--- ==============================================================================

local M = {}

local HOST_PORTS = {
	"keyring", "tool", "run", "work_folder", "remove_work", "make_folder", "write", "metrics_dir", "log", "list", "size",
	"read_state", "write_state", "clock", "is_sealed", "is_sealing", "date", "now", "copy_out", "holds_code", "bring_in", "wanted",
	"reload", "read_mark", "write_mark", "now_ms", "cipher", "app_version",
}

local NAME_BYTES = require("metrics.engine.privacy.vault_data").backup.name_bytes

--- The copy of each day: a backup file of this computer, in the chosen folder.
--- @param host table The host of M.new().
--- @param jobs table { save } of settings/engine/backup/backup_job.lua.
--- @param vault_state function () -> string
local function daily_copy(host, jobs, vault_state)
	local BackupFile = require("settings.engine.backup.backup_file")
	local Codec = require("metrics.engine.privacy.vault_codec")
	local Random = require("core.crypto.engine.random_source")
	local dialogs = host.dialogs
	return require("metrics.engine.transfer.backup_job").new({
		read_state = host.read_state, write_state = host.write_state, json = host.json, clock = host.clock,
		vault_state = vault_state, is_sealed = host.is_sealed, log = host.log,
		-- Without a password: the recovery code alone opens it
		save_copy = function(path, on_done) jobs.save({ path = path, statistics = true }, on_done) end,
		holds = function(path) return host.size(path) ~= nil end,
		new_name = function()
			local bytes = Random.bytes(NAME_BYTES)
			if not bytes then return nil end
			return table.concat({ host.app_name:lower(), host.system, Codec.to_hex(bytes) }, "-") .. "." .. BackupFile.EXTENSION
		end,
		tell_stale = function()
			dialogs.warn(dialogs.text("dialog.metrics.vault_title"), dialogs.text("dialog.metrics.backup_purge_pending"))
		end,
	})
end

--- Builds the service.
--- @param host table {
---   keyring, tool, run, work_folder, remove_work, make_folder, write, metrics_dir, log, json, now, system, app_version,
---     old_openssl = the ports of settings/engine/backup/backup_job.lua, app_name = string,
---   dialogs = the dialogs of vault_commands.lua and of backup_commands.lua, with `remind` and
---     warn = function(title, body): tells without waiting for the user, as nobody asked for it now,
---   wanted, reload, read_mark, write_mark, now_ms = the ports of vault_keeper.lua,
---   copy_out = function(folder) -> count|nil, reason, holds_code = function(folder) -> table|false|nil, reason,
---   bring_in = function(folder, with_code) -> boolean, reason, { path }: the settings,
---     as updater/engine/config_backup/core.lua gives them,
---   list = function(folder) -> table, listed: the names in a folder, none when it does not exist, and
---   listed false when it exists but the disk refused to list it,
---   size = function(path) -> number|nil: a regular file's bytes,
---   read_state, write_state, clock = the ports of backup_job.lua beside this file,
---   is_sealed = function() -> boolean: every stored row is, is_sealing = function() -> boolean: the next one is, date = function() -> "YYYY-MM-DD" }
--- @return table service { commands, backup, saves, keeper } `backup` is the daily copy, `saves` the backup rows
function M.new(host)
	for _, name in ipairs(HOST_PORTS) do
		assert(type(host[name]) == "function", "the transfer service needs the port " .. name)
	end
	local FileHead = require("core.fs.engine.file_head")
	local dialogs = host.dialogs
	-- Asked for at each use: the words are read after this service is built
	local function learned() return require("dictionary.engine.learned_owner") end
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

	local function vault_state()
		local keyring = host.keyring()
		return keyring and keyring.state() or "locked"
	end

	local jobs = require("settings.engine.backup.backup_job").new({
		keyring = host.keyring, tool = host.tool, run = host.run, work_folder = host.work_folder,
		remove_work = host.remove_work, make_folder = host.make_folder, write = host.write, read = FileHead.read,
		metrics_dir = host.metrics_dir, json = host.json, log = host.log, devices = devices, cipher = host.cipher,
		system = host.system, app_version = host.app_version, old_openssl = host.old_openssl, now = host.now,
		save_settings = host.copy_out, holds_code = host.holds_code,
		restore_settings = function(folder, _, with_code) return host.bring_in(folder, with_code) end,
		words_ready = function() return learned().is_ready() end,
		words = function() return learned().text() end,
		bring_words = function(text)
			local refusal, brought = learned().bring(text)
			if refusal ~= "" then return nil, refusal end
			return brought
		end,
	})
	local backup = daily_copy(host, jobs, vault_state)
	local keeper = require("metrics.engine.privacy.vault_keeper").new({
		keyring = host.keyring, wanted = host.wanted, provision = dialogs.provision, reload = host.reload,
		opened = function()
			dialogs.opened()
			dialogs.changed()
		end,
		remind = dialogs.remind, read_mark = host.read_mark, write_mark = host.write_mark, now_ms = host.now_ms,
		retry_ms = require("core.timing.engine.timings").ms("keystats", "vault_retry_interval_ms"), log = host.log,
	})
	local saves
	dialogs.keeper, dialogs.keyring, dialogs.is_sealing, dialogs.log = keeper, host.keyring, host.is_sealing, host.log
	dialogs.offer_copy = function() return saves.offer_copy() end
	local commands = require("metrics.engine.view.vault_commands").new(dialogs)
	dialogs.jobs, dialogs.copy_job, dialogs.app_name, dialogs.today = jobs, backup, host.app_name, host.date
	dialogs.vault_state, dialogs.is_sealed, dialogs.with_code = vault_state, host.is_sealed, commands.with_code
	dialogs.words_ready = function() return learned().is_ready() end
	dialogs.statistics_bytes = function()
		local total = 0
		for _, device in ipairs((devices())) do total = total + device.bytes end
		return total
	end
	saves = require("settings.engine.backup.backup_commands").new(dialogs)
	return { commands = commands, backup = backup, saves = saves, keeper = keeper }
end

--- What is still to be done about the vault; each has its declared row (metrics_vault_notice_rows).
local NOTICES = { "code", "recovery", "clear", "former" }

--- The one service of a driver, built on its first use, and what its menu asks.
--- @param build function (changed) -> the host of new() without `keyring`; changed() redraws the menu.
--- @param keyring function () -> the open keyring or nil.
--- @return table owner { service, set_on_changed, vault_absent, notice_rows, backup_command, keeps_copy, _reset_for_test }
function M.owner(build, keyring)
	local service, on_changed = nil, nil
	--- @return table { commands, backup, saves, keeper }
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
		--- What a backup row of the Configuration menu runs. Drawing the row builds nothing.
		--- @param name string A command of backup_commands.lua: "save", "restore" or "keep_copy".
		backup_command = function(name) return function() service_of().saves[name]() end end,
		--- Whether a copy is made each day: the tick of its row.
		keeps_copy = function() return service_of().saves.keeps_copy() end,
		_reset_for_test = function() service, on_changed = nil, nil end,
	}
end

return M
