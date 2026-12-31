--- metrics/engine/transfer/host.lua

--- ==============================================================================
--- MODULE: Statistics Vault and Backup Host (Linux)
--- DESCRIPTION:
--- Supplies the Linux ports of the shared transfer service
--- (common/metrics/engine/transfer/transfer_service.lua): trusted programs,
--- private files, a work folder in the cache, and the app's own dialogs.
---
--- FEATURES & RATIONALE:
--- 1. Nothing here blocks the daemon: the scripts and the dialogs are children
---    the loop watches, so typing goes on during a copy of gigabytes.
--- 2. openssl is the package's own program, every other tool a root-owned one
---    of the system: a program found on PATH could read the statistics.
--- 3. The chosen copy folder stays in the driver's state folder: it is a path of
---    this computer, and the configuration folder may be shared.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Paths = require("settings.engine.paths")
local PrivateFile = require("core.fs.engine.private_file")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local Codec = require("metrics.engine.privacy.vault_codec")
local FileHead = require("core.fs.engine.file_head")
local Random = require("core.crypto.engine.random_source")
local Service = require("metrics.engine.transfer.transfer_service")

local LOG = "metrics.engine.transfer"

--- Where the chosen copy folder and the time of its last copy are kept.
local STATE_FILE = require("metrics.engine.privacy.vault_data").backup.state_file

-- Longest a step may take: a year of statistics on a slow disk or share.
local STEP_TIMEOUT_MS = 6 * 60 * 60 * 1000

-- What starts the daemon again, given by ergopti_hotstrings.lua. (reason) -> boolean
local _restart = nil

-- What the metrics engine answers for, attached by keystats.lua: it requires
-- this module for the daily copy, so this module never requires it back.
local _engine = nil

--- A new private folder of the cache.
--- @return string|nil
local function work_folder()
	local name = Random.bytes(8)
	if not name then return nil end
	-- Named after this process, so a start removes the folder of a killed daemon
	local path = Paths.cache(require("metrics.engine.left_files").work_folder_name(Codec.to_hex(name)))
	local made = Shell.exec_checked(SystemCommands.path("mkdir") .. " -p " .. Shell.quote(Paths.cache()) .. " && "
		.. SystemCommands.path("mkdir") .. " -m 700 " .. Shell.quote(path))
	return made == true and path or nil
end

--- A folder inside one work_folder made.
local function make_folder(path)
	return Shell.exec_checked(SystemCommands.path("mkdir") .. " -m 700 " .. Shell.quote(path)) == true
end

--- Removes a folder work_folder made, and no other.
local function remove_work(path)
	assert(path:sub(1, #Paths.cache("transfer-")) == Paths.cache("transfer-"), "not a transfer work folder")
	if Shell.exec_checked(SystemCommands.path("rm") .. " -rf " .. Shell.quote(path)) ~= true then
		Logger.warn(LOG, "The transfer work folder could not be removed: %s.", path)
	end
end

--- Runs one of the shared scripts in a child.
local function run(script, args, on_done)
	local argv = { "-c", script, "sh" }
	for _, value in ipairs(args) do argv[#argv + 1] = value end
	local handle, refusal = Shell.run_async(SystemCommands.path("sh"), argv, { timeout_ms = STEP_TIMEOUT_MS }, function(result)
		-- The program's own words name the cause; the scripts print no secret
		if result.ok ~= true then
			Logger.error(LOG, "A backup step failed (%s): %s", tostring(result.error), tostring(result.stderr))
		end
		on_done(result.ok == true, result.stdout)
	end)
	if handle then return end
	Logger.error(LOG, "A backup step could not start: %s.", tostring(refusal))
	on_done(false, "")
end

--- A program of the scripts as a shell word.
local function tool(name)
	if name == "openssl" then return Shell.quote(require("settings.engine.preferences.owned_programs").path(name)) end
	return Shell.quote(SystemCommands.path(name))
end

--- The metrics engine's answers. A command only reaches them with an open
--- keyring, which the engine opened after attaching.
local function engine() return assert(_engine, "the metrics engine attached nothing to the backup") end

--- The settings, as the updater backs them up.
local function settings()
	return assert(require("updater.engine.config_backup").owner(), "the configuration backup is unavailable")
end

--- Tells without waiting for anyone.
local function notify(title, body, level)
	require("platform.system.notifier").send(body, { title = title, level = level })
end

--- The dialogs of the vault and backup commands.
--- @param changed function The menu must be read again.
local function dialogs(changed)
	local Dialog = require("core.ui.ui.async_dialog")
	local TextPrompt = require("core.ui.ui.text_prompt")
	local text = require("core.i18n.engine.i18n").get
	local BackupFile = require("settings.engine.backup.backup_file")
	-- The dialog is a child: it opens beside the daemon and nothing waits for it
	local function warn(title, body) Dialog.message("warning", title, body) end
	local function home(name) return Paths.home():gsub("/+$", "") .. "/" .. name end
	return {
		text = text,
		provision = function(on_done, asked) require("metrics.engine.privacy.vault").provision(on_done, asked) end,
		remind = function()
			notify(text("dialog.metrics.vault_title"), text("dialog.metrics.vault_reminder"), "warning")
		end,
		opened = function() engine().vault_opened() end,
		confirm = function(title, body, on_answer)
			Dialog.confirm(title, body, text("common.ok"), text("common.cancel"), on_answer)
		end,
		show_code = function(title, body, copy_label, on_copy, on_closed)
			Dialog.confirm_secret(title, body, copy_label, text("common.close"), function(copy)
				if copy then on_copy() end
				on_closed()
			end)
		end,
		copy = function(value)
			if require("clipboard.adapters.clipboard").write_transient(value) ~= true then
				Logger.error(LOG, "The recovery code could not be put on the clipboard.")
			end
		end,
		ask = function(title, question, on_answer) TextPrompt.ask_async(title, question, "", false, nil, on_answer) end,
		ask_secret = function(title, question, on_answer) TextPrompt.ask_async(title, question, "", true, nil, on_answer) end,
		choose = Dialog.confirm,
		choose_among = Dialog.choose_among,
		inform = function(title, body) Dialog.message("info", title, body) end,
		busy = function(title, body) notify(title, body, "info") end,
		-- The daemon starts again once the message is closed: a restart could take it away
		restart = function(title, body, on_refused)
			Dialog.message("info", title, body, function()
				if not _restart or _restart("config_restore") ~= true then on_refused() end
			end)
		end,
		refuse = warn,
		warn = warn,
		choose_save = function(title, name, on_answer)
			Dialog.choose_path(title, { save = true, start = home(name) }, on_answer)
		end,
		choose_open = function(title, on_answer)
			Dialog.choose_path(title, { filter = "*." .. BackupFile.EXTENSION, start = home("") }, on_answer)
		end,
		choose_folder = function(title, on_answer)
			Dialog.choose_path(title, { folder = true, start = home("") }, on_answer)
		end,
		changed = changed,
	}
end

local function keyring() return require("metrics.engine.privacy.vault").keyring() end

--- The host of the shared transfer service.
local function build(changed)
	local ledger_ports = require("metrics.engine.ledger").native_ports()
	return {
		tool = tool, run = run, work_folder = work_folder, remove_work = remove_work, make_folder = make_folder,
		write = function(path, text) return PrivateFile.replace(path, text) == true end,
		metrics_dir = function() return Paths.config("metrics") end,
		json = require("core.text.engine.json"),
		log = function(message) Logger.warn(LOG, "%s", message) end,
		dialogs = dialogs(changed),
		app_name = require("core.text._generated.identifiers").app.name,
		app_version = function() return require("updater.engine.manager").current_version() end,
		system = "linux",
		old_openssl = false,
		cipher = function() return require("metrics.engine.privacy.vault").cipher() end,
		copy_out = function(folder) return settings().copy_out(folder) end,
		holds_code = function(folder) return settings().holds_code(folder) end,
		bring_in = function(folder, with_code) return settings().bring_in(folder, with_code) end,
		list = function(folder)
			local names, entries = {}, ledger_ports.list(folder)
			for _, entry in ipairs(entries or {}) do names[#names + 1] = entry.name end
			return names, entries ~= nil
		end,
		size = ledger_ports.size,
		read_state = function() return FileHead.read(Paths.state(STATE_FILE)) end,
		write_state = function(text) return PrivateFile.replace(Paths.state(STATE_FILE), text) == true end,
		wanted = function() return engine().is_enabled() end,
		reload = function(on_done) require("metrics.engine.privacy.vault").reload(on_done) end,
		read_mark = function() return require("metrics.engine.privacy.vault").read_mark() end,
		write_mark = function(id) return require("metrics.engine.privacy.vault").write_mark(id) end,
		now_ms = require("core.logger.engine.monotonic").now_ms,
		clock = os.time,
		now = function() return os.date("!%Y-%m-%dT%H:%M:%SZ") end,
		is_sealed = function() return engine().is_vault_sealed() end,
		is_sealing = function() return require("metrics.engine.privacy.text_cipher").is_sealing() end,
		date = function() return os.date("%Y-%m-%d") end,
	}
end

--- { service, set_on_changed, vault_absent, _reset_for_test } of transfer_service.lua.
local M = Service.owner(build, keyring)

--- Names what the metrics engine answers for.
--- @param engine_ports table { vault_opened = function(), is_vault_sealed = function() -> boolean,
---   is_enabled = function() -> boolean }
function M.attach(engine_ports) _engine = engine_ports end

--- Names what starts the daemon again after a restore.
--- @param restart function (reason) -> boolean: false when it cannot now.
function M.set_restart(restart) _restart = restart end

return M
