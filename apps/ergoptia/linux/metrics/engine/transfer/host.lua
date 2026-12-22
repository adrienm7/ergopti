--- metrics/engine/transfer/host.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Host (Linux)
--- DESCRIPTION:
--- Supplies the Linux ports of the shared transfer service
--- (_shared/metrics/engine/transfer/transfer_service.lua): trusted programs,
--- private files, a work folder in the cache, and Ergopti's own dialogs.
---
--- FEATURES & RATIONALE:
--- 1. Nothing here blocks the daemon: the scripts and the dialogs are children
---    the loop watches, so typing goes on during a copy of gigabytes.
--- 2. openssl is the package's own program, every other tool a root-owned one
---    of the system: a program found on PATH could read the statistics.
--- 3. The chosen copy folder stays in the driver's state folder: it is a path of
---    this computer, and the configuration folder may be shared.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Paths = require("settings.engine.paths")
local PrivateFile = require("core.fs.engine.private_file")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "metrics.engine.transfer"

--- Where the chosen copy folder and the time of its last copy are kept.
local STATE_FILE = "metrics_backup.json"

-- Longest a step may take: a year of statistics on a slow disk or share.
local STEP_TIMEOUT_MS = 6 * 60 * 60 * 1000

local _service = nil
local _on_changed = nil

--- Reads the first bytes of a file.
local function read(path, count)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local bytes = handle:read(count or "*a")
	handle:close()
	return bytes or ""
end

local function random(count)
	local bytes = read("/dev/urandom", count)
	return bytes and #bytes == count and bytes or nil
end

--- A new private folder of the cache.
--- @return string|nil
local function work_folder()
	local name = random(8)
	if not name then return nil end
	local path = Paths.cache("transfer-" .. name:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
	local made = Shell.exec_checked(SystemCommands.path("mkdir") .. " -p " .. Shell.quote(Paths.cache()) .. " && "
		.. SystemCommands.path("mkdir") .. " -m 700 " .. Shell.quote(path))
	return made == true and path or nil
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
			Logger.error(LOG, "A statistics copy step failed (%s): %s", tostring(result.error), tostring(result.stderr))
		end
		on_done(result.ok == true, result.stdout)
	end)
	if handle then return end
	Logger.error(LOG, "A statistics copy step could not start: %s.", tostring(refusal))
	on_done(false, "")
end

--- A program of the scripts as a shell word.
local function tool(name)
	if name == "openssl" then return Shell.quote(require("settings.engine.preferences.owned_programs").path(name)) end
	return Shell.quote(SystemCommands.path(name))
end

--- The dialogs of the vault commands.
--- @param changed function The menu must be read again.
local function dialogs(changed)
	local Dialog = require("core.ui.ui.async_dialog")
	local TextPrompt = require("core.ui.ui.text_prompt")
	local text = require("core.i18n.engine.i18n").get
	local Transfer = require("metrics.engine.transfer.transfer_file")
	local function home(name) return Paths.home():gsub("/+$", "") .. "/" .. name end
	return {
		text = text,
		-- The keyring creates this device's key itself, on the first use
		provision = function(on_done)
			local reason = require("metrics.engine.privacy.vault").unavailable()
			on_done(reason == nil, reason)
		end,
		opened = function() require("metrics.engine.keystats").vault_opened() end,
		confirm = function(title, body, on_answer)
			Dialog.confirm(title, body, text("common.ok"), text("common.cancel"), on_answer)
		end,
		show_code = function(title, body, copy_label, on_copy)
			Dialog.confirm_secret(title, body, copy_label, text("common.close"), function(copy) if copy then on_copy() end end)
		end,
		copy = function(value)
			if require("clipboard.adapters.clipboard").write_transient(value) ~= true then
				Logger.error(LOG, "The recovery code could not be put on the clipboard.")
			end
		end,
		ask = function(title, question, on_answer) TextPrompt.ask_async(title, question, "", false, nil, on_answer) end,
		inform = function(title, body) Dialog.message("info", title, body) end,
		refuse = function(title, body) Dialog.message("warning", title, body) end,
		choose_save = function(title, name, on_answer)
			Dialog.choose_path(title, { save = true, start = home(name) }, on_answer)
		end,
		choose_open = function(title, on_answer)
			Dialog.choose_path(title, { filter = "*." .. Transfer.EXTENSION, start = home("") }, on_answer)
		end,
		choose_folder = function(title, on_answer)
			Dialog.choose_path(title, { folder = true, start = home("") }, on_answer)
		end,
		changed = changed,
	}
end

--- The service, built on its first use.
--- @return table { commands, backup }
function M.service()
	if _service then return _service end
	local ledger_ports = require("metrics.engine.ledger").native_ports()
	_service = require("metrics.engine.transfer.transfer_service").new({
		files = {
			keyring = function() return require("metrics.engine.privacy.vault").keyring() end,
			tool = tool, run = run, work_folder = work_folder, remove_work = remove_work,
			write = function(path, text) return PrivateFile.replace(path, text) == true end,
			read = read, random = random,
			metrics_dir = function() return Paths.config("metrics") end,
			json = require("core.text.engine.json"),
			log = function(message) Logger.warn(LOG, "%s", message) end,
		},
		dialogs = dialogs(function() if _on_changed then _on_changed() end end),
		config_dir = Paths.config,
		list = function(folder)
			local names = {}
			for _, entry in ipairs(ledger_ports.list(folder) or {}) do names[#names + 1] = entry.name end
			return names
		end,
		size = ledger_ports.size,
		read_state = function() return read(Paths.state(STATE_FILE)) end,
		write_state = function(text) return PrivateFile.replace(Paths.state(STATE_FILE), text) == true end,
		clock = os.time,
		is_sealed = function() return require("metrics.engine.keystats").is_vault_sealed() end,
		date = function() return os.date("%Y-%m-%d") end,
	})
	return _service
end

--- Sets what redraws the menu after a command changed the vault.
--- @param callback function|nil
function M.set_on_changed(callback) _on_changed = callback end

--- Whether this device's metrics have no vault yet.
--- @return boolean
function M.vault_absent()
	local keyring = require("metrics.engine.privacy.vault").keyring()
	return keyring == nil or keyring.state() == "absent"
end

--- Forgets the service (test seam).
function M._reset_for_test()
	_service, _on_changed = nil, nil
end

return M
