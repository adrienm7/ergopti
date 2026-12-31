--- metrics/adapters/transfer_host.lua

--- ==============================================================================
--- MODULE: Statistics Vault and Backup Host (macOS)
--- DESCRIPTION:
--- Supplies the macOS ports of the shared transfer service
--- (common/metrics/engine/transfer/transfer_service.lua): the system's own
--- programs, private files, a work folder in the app's cache, and native panels.
---
--- FEATURES & RATIONALE:
--- 1. The scripts are children, so a copy of gigabytes never holds the keyboard
---    tap. The panels are modal and open from a menu click, as everywhere else;
---    what no click asked for is a notification.
--- 2. Every program is named by its absolute system path.
--- 3. The recovery code reaches one in-process alert. When its button copies it,
---    clipboard managers are asked not to keep it.
--- 4. The chosen copy folder stays in the app's support folder: it is a path of
---    this Mac, and the configuration folder may be shared.
--- ==============================================================================

local hs = hs

local Logger = require("core.logger.engine.logger")
local AppDirs = require("core.fs._generated.app_dirs")
local FileSystem = require("core.fs.adapters.file_system")
local NativePath = require("core.fs.engine.native_path")
local Paths = require("settings.engine.paths")
local Shell = require("core.process.adapters.shell_runner")
local text_utils = require("core.text.engine.utils")
local Codec = require("metrics.engine.privacy.vault_codec")
local FileHead = require("core.fs.engine.file_head")
local Random = require("core.crypto.engine.random_source")
local Service = require("metrics.engine.transfer.transfer_service")

local LOG = "metrics.transfer"

--- Where the chosen copy folder and the time of its last copy are kept.
local STATE_FILE = require("metrics.engine.privacy.vault_data").backup.state_file

--- Where macOS keeps each program the shared scripts name.
local PROGRAMS = {
	cat = "/bin/cat", cp = "/bin/cp", find = "/usr/bin/find", gzip = "/usr/bin/gzip", head = "/usr/bin/head",
	mkdir = "/bin/mkdir", mv = "/bin/mv", openssl = "/usr/bin/openssl", perl = "/usr/bin/perl", rm = "/bin/rm", tail = "/usr/bin/tail", tar = "/usr/bin/tar",
	wc = "/usr/bin/wc",
}

-- What the metrics engine answers for, attached by metrics/engine/init.lua: it
-- requires this module for the daily copy, so this module never requires it back.
local _engine = nil

local function home()
	local path = os.getenv("HOME")
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then error("the backup needs an absolute HOME") end
	return NativePath.with_trailing_separator(path)
end

local function state_path() return home() .. AppDirs.macos.support_relative .. "/" .. STATE_FILE end

--- A regular file's bytes, or nil.
local function size(path)
	local attributes = hs.fs.attributes(path)
	return type(attributes) == "table" and attributes.mode == "file" and attributes.size or nil
end

local function write(path, text) return FileSystem.write(path, text) == true end

--- A new private folder of the app's cache.
--- @return string|nil
local function work_folder()
	local bytes = Random.bytes(8)
	if not bytes then return nil end
	local path = Paths.cache_dir() .. "/transfer-" .. Codec.to_hex(bytes)
	local quoted = text_utils.shell_quote
	local made = Shell.exec_checked(PROGRAMS.mkdir .. " -p " .. quoted(Paths.cache_dir()) .. " && " .. PROGRAMS.mkdir
		.. " -m 700 " .. quoted(path))
	return made and path or nil
end

--- A folder inside one work_folder made.
local function make_folder(path)
	return Shell.exec_checked(PROGRAMS.mkdir .. " -m 700 " .. text_utils.shell_quote(path)) ~= nil
end

--- Removes a folder work_folder made, and no other.
local function remove_work(path)
	local prefix = Paths.cache_dir() .. "/transfer-"
	assert(path:sub(1, #prefix) == prefix, "not a transfer work folder")
	if not Shell.exec_checked(PROGRAMS.rm .. " -rf " .. text_utils.shell_quote(path)) then
		Logger.warn(LOG, "The transfer work folder could not be removed: %s.", path)
	end
end

--- Runs one of the shared scripts in a child.
local function run(script, args, on_done)
	local argv = { "-c", script, "sh" }
	for _, value in ipairs(args) do argv[#argv + 1] = value end
	local task = Shell.spawn("/bin/sh", argv, function(exit_code, stdout, stderr)
		-- The program's own words name the cause; the scripts print no secret
		if exit_code ~= 0 then
			Logger.error(LOG, "A backup step failed (status %s): %s", tostring(exit_code), tostring(stderr))
		end
		on_done(exit_code == 0, stdout)
	end)
	if task.start() == true then return end
	Logger.error(LOG, "A backup step could not start.")
	on_done(false, "")
end

--- The metrics engine's answers: a command only reaches them with an open keyring,
--- which the engine opened after attaching.
local function engine() return assert(_engine, "the metrics engine attached nothing to the backup") end

--- The settings, as the updater backs them up.
local function settings()
	return assert(require("updater.engine.config_backup").owner(), "the configuration backup is unavailable")
end

--- Starts the app again with the settings that came in.
--- @param on_refused function Called when it cannot, now or later in the handoff.
local function restart(on_refused)
	local function refused(detail)
		Logger.error(LOG, "The backup is restored but the reload was refused: %s.", tostring(detail))
		on_refused()
	end
	local coordinator = require("core.lifecycle.engine.shutdown.termination_coordinator")
	local called, accepted = pcall(coordinator.request_reload_owned, "config_restore", refused)
	if not called or accepted ~= true then refused(accepted) end
end

--- The dialogs of the vault and backup commands.
--- @param changed function The menu must be read again.
local function dialogs(changed)
	--- A notification: an alert opened by a timer would hold the keyboard tap.
	local function warn(title, body) require("core.ui.engine.notifications").notify(title, body, "warning") end
	local Dialog = require("core.ui.engine.dialog_util")
	local Panel = require("core.ui.adapters.file_panel")
	local text = require("core.i18n.engine.i18n").get
	--- One line of text, or nil when the question is canceled.
	local function ask(title, question, hidden)
		local ok = text("common.ok")
		local button, answer = Dialog.text_prompt(title, question, "", ok, text("common.cancel"), hidden)
		return button == ok and answer or nil
	end
	local function choose(title, body, yes, no) return Dialog.block_alert(title, body, yes, no) == yes end
	local function inform(title, body) Dialog.block_alert(title, body, text("common.ok"), nil, "informational") end
	return {
		text = text,
		provision = function(on_done, asked) require("metrics.engine.privacy.vault").provision(on_done, asked) end,
		opened = function() engine().vault_opened() end,
		remind = function() warn(text("dialog.metrics.vault_title"), text("dialog.metrics.vault_reminder")) end,
		warn = warn,
		confirm = function(title, body, on_answer)
			on_answer(choose(title, body, text("common.ok"), text("common.cancel")))
		end,
		show_code = function(title, body, copy_label, on_copy, on_closed)
			if Dialog.block_alert(title, body, text("common.close"), copy_label) == copy_label then on_copy() end
			on_closed()
		end,
		copy = function(value)
			if require("clipboard.adapters.clipboard").write_transient(value) ~= true then
				Logger.error(LOG, "The recovery code could not be put on the clipboard.")
			end
		end,
		ask = function(title, question, on_answer) on_answer(ask(title, question, false)) end,
		ask_secret = function(title, question, on_answer) on_answer(ask(title, question, true)) end,
		choose = function(title, body, yes, no, on_answer) on_answer(choose(title, body, yes, no)) end,
		choose_among = function(title, body, choices, cancel, on_answer)
			on_answer(Dialog.choose(title, body, choices, cancel, text("common.ok")))
		end,
		inform = inform,
		busy = function(title, body) require("core.ui.engine.notifications").notify(title, body, "info") end,
		restart = function(title, body, on_refused)
			inform(title, body)
			restart(on_refused)
		end,
		refuse = function(title, body) Dialog.block_alert(title, body, text("common.ok"), nil, "warning") end,
		choose_save = function(title, name, on_answer) on_answer(Panel.save_file(title, name)) end,
		choose_open = function(title, on_answer) on_answer(Panel.choose_file(title, "backup")) end,
		choose_folder = function(title, on_answer) on_answer(Panel.choose_folder(title)) end,
		changed = changed,
	}
end

local function keyring() return require("metrics.engine.privacy.vault").keyring() end

--- Whether every stored row is sealed, also with the metrics off: no writer then has
--- the cache open, so it is named first. Before the engine attached anything only a purge
--- asks, which named it itself (purge_ports).
local function is_sealed()
	local Migration = require("metrics.engine.privacy.text_migration")
	if _engine and not _engine.is_enabled() then
		local paths = _engine.local_paths()
		if not paths then return false end
		Migration.set_closed_cache(paths.sqlite_path, paths.data_sql_path)
	end
	return Migration.is_ledger_sealed()
end

--- The host of the shared transfer service.
local function build(changed)
	local Dir = require("core.fs.engine.dir")
	return {
		tool = function(name) return assert(PROGRAMS[name], "unknown program " .. tostring(name)) end,
		run = run, work_folder = work_folder, remove_work = remove_work, make_folder = make_folder, write = write,
		metrics_dir = Paths.metrics_dir,
		json = require("core.fs.adapters.json_codec"),
		log = function(message) Logger.warn(LOG, "%s", message) end,
		dialogs = dialogs(changed),
		app_name = require("core.text._generated.identifiers").app.name,
		app_version = function() return require("updater.engine").current_version() end,
		system = "macos",
		-- macOS 12 and older ship LibreSSL 2, which cannot derive a password
		old_openssl = true,
		cipher = function() return require("metrics.engine.privacy.vault").cipher() end,
		copy_out = function(folder) return settings().copy_out(folder) end,
		holds_code = function(folder) return settings().holds_code(folder) end,
		bring_in = function(folder, with_code) return settings().bring_in(folder, with_code) end,
		list = function(folder)
			local status = FileSystem.directory_status(folder)
			if status ~= "present" then return {}, status == "absent" end
			local names, listed = Dir.try_entries(folder)
			return names, listed
		end,
		size = size,
		read_state = function() return FileHead.read(state_path()) end,
		write_state = function(text) return write(state_path(), text) end,
		wanted = function() return engine().is_enabled() end,
		reload = function(on_done, asked) require("metrics.engine.privacy.vault").reload(on_done, asked) end,
		read_mark = function() return require("metrics.engine.privacy.vault").read_mark() end,
		write_mark = function(id) return require("metrics.engine.privacy.vault").write_mark(id) end,
		now_ms = function() return hs.timer.absoluteTime() / 1e6 end,
		clock = os.time,
		now = function() return os.date("!%Y-%m-%dT%H:%M:%SZ") end,
		is_sealed = is_sealed,
		is_sealing = function() return require("metrics.engine.privacy.text_cipher").is_sealing() end,
		date = function() return os.date("%Y-%m-%d") end,
	}
end

--- { service, set_on_changed, vault_absent, _reset_for_test } of transfer_service.lua.
local M = Service.owner(build, keyring)

--- The programs, for the test that checks their paths.
M.PROGRAMS = PROGRAMS

--- Removes the work folders a killed process left: each may hold a copy of the
--- ledger and the password file. Only one instance runs, so none is in use when
--- the engine first attaches. A cache the disk refuses is still asked, so that the
--- listing logs why those private files may stay.
local function remove_left_work()
	local folder = Paths.cache_dir()
	if FileSystem.directory_status(folder) == "absent" then return end
	for _, name in ipairs(require("core.fs.engine.dir").entries(folder)) do
		if name:sub(1, 9) == "transfer-" then remove_work(Paths.cache_dir() .. "/" .. name) end
	end
end

--- Names what the metrics engine answers for.
--- @param engine_ports table { vault_opened = function(), is_enabled = function() -> boolean,
---   local_paths = function() -> table|nil: this Mac's files, { sqlite_path, data_sql_path } }
function M.attach(engine_ports)
	if not _engine then remove_left_work() end
	_engine = engine_ports
end

--- What a purge of data.sql tells the safety copy with (purge_copy.lua), also with
--- the metrics off, before the engine attached anything.
--- @return table ports { purged, owes_refresh, retry_refresh, set_closed_cache }
function M.purge_ports()
	local backup = M.service().backup
	return { purged = backup.purged, owes_refresh = backup.owes_refresh, retry_refresh = backup.retry_refresh,
		set_closed_cache = require("metrics.engine.privacy.text_migration").set_closed_cache }
end

--- What the maintenance timer asks: the vault everyone with statistics on has, and
--- the day's copy when it is due.
function M.maintain()
	M.service().keeper.tick()
	if not M.vault_absent() then M.service().backup.daily() end
end

return M
