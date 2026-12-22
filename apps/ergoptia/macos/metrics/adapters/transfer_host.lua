--- metrics/adapters/transfer_host.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Host (macOS)
--- DESCRIPTION:
--- Supplies the macOS ports of the shared transfer service
--- (_shared/metrics/engine/transfer/transfer_service.lua): the system's own
--- programs, private files, a work folder in the app's cache, and native panels.
---
--- FEATURES & RATIONALE:
--- 1. The scripts are children, so a copy of gigabytes never holds the keyboard
---    tap. The panels are modal and open from a menu click, as everywhere else.
--- 2. Every program is named by its absolute system path.
--- 3. The recovery code reaches one in-process alert. When its button copies it,
---    clipboard managers are asked not to keep it.
--- 4. The chosen copy folder stays in the app's support folder: it is a path of
---    this Mac, and the configuration folder may be shared.
--- ==============================================================================

local M = {}

local hs = hs

local Logger = require("core.logger.engine.logger")
local AppDirs = require("core.fs.engine.app_dirs")
local FileSystem = require("core.fs.adapters.file_system")
local NativePath = require("core.fs.engine.native_path")
local Paths = require("settings.engine.paths")
local Shell = require("core.process.adapters.shell_runner")
local text_utils = require("core.text.engine.utils")

local LOG = "metrics.transfer"

--- Where the chosen copy folder and the time of its last copy are kept.
local STATE_FILE = "metrics_backup.json"

--- Where macOS keeps each program the shared scripts name.
M.PROGRAMS = {
	cat = "/bin/cat", cp = "/bin/cp", gzip = "/usr/bin/gzip", head = "/usr/bin/head", mkdir = "/bin/mkdir",
	mv = "/bin/mv", openssl = "/usr/bin/openssl", rm = "/bin/rm", tail = "/usr/bin/tail", tar = "/usr/bin/tar",
	wc = "/usr/bin/wc",
}

local _service = nil
local _on_changed = nil

local function home()
	local path = os.getenv("HOME")
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then error("the statistics transfer needs an absolute HOME") end
	return NativePath.with_trailing_separator(path)
end

local function state_path() return home() .. AppDirs.macos.support_relative .. "/" .. STATE_FILE end

--- A regular file's bytes, or nil.
local function size(path)
	local attributes = hs.fs.attributes(path)
	return type(attributes) == "table" and attributes.mode == "file" and attributes.size or nil
end

--- Reads the first bytes of a file.
local function read(path, count)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local bytes = handle:read(count or "*a")
	handle:close()
	return bytes or ""
end

local function write(path, text) return FileSystem.write(path, text) == true end

--- A new private folder of the app's cache.
--- @return string|nil
local function work_folder()
	local bytes = require("core.crypto.adapters.random_source").bytes(8)
	if not bytes then return nil end
	local path = Paths.cache_dir() .. "/transfer-" .. bytes:gsub(".", function(ch) return string.format("%02x", ch:byte()) end)
	local quoted = text_utils.shell_quote
	local made = Shell.exec_checked(M.PROGRAMS.mkdir .. " -p " .. quoted(Paths.cache_dir()) .. " && " .. M.PROGRAMS.mkdir
		.. " -m 700 " .. quoted(path))
	return made and path or nil
end

--- Removes a folder work_folder made, and no other.
local function remove_work(path)
	local prefix = Paths.cache_dir() .. "/transfer-"
	assert(path:sub(1, #prefix) == prefix, "not a transfer work folder")
	if not Shell.exec_checked(M.PROGRAMS.rm .. " -rf " .. text_utils.shell_quote(path)) then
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
			Logger.error(LOG, "A statistics copy step failed (status %s): %s", tostring(exit_code), tostring(stderr))
		end
		on_done(exit_code == 0, stdout)
	end)
	if task.start() == true then return end
	Logger.error(LOG, "A statistics copy step could not start.")
	on_done(false, "")
end

--- The dialogs of the vault commands.
local function dialogs()
	local Dialog = require("core.ui.engine.dialog_util")
	local Panel = require("core.ui.adapters.file_panel")
	local text = require("core.i18n.engine.i18n").get
	return {
		text = text,
		provision = function(on_done) require("metrics.engine.privacy.vault").provision(on_done) end,
		opened = function() require("metrics.engine").vault_opened() end,
		confirm = function(title, body, on_answer)
			local ok = text("common.ok")
			on_answer(Dialog.block_alert(title, body, ok, text("common.cancel")) == ok)
		end,
		show_code = function(title, body, copy_label, on_copy)
			if Dialog.block_alert(title, body, text("common.close"), copy_label) == copy_label then on_copy() end
		end,
		copy = function(value)
			if require("clipboard.adapters.clipboard").write_transient(value) ~= true then
				Logger.error(LOG, "The recovery code could not be put on the clipboard.")
			end
		end,
		ask = function(title, question, on_answer)
			local ok = text("common.ok")
			local button, answer = Dialog.text_prompt(title, question, "", ok, text("common.cancel"))
			on_answer(button == ok and answer or nil)
		end,
		inform = function(title, body) Dialog.block_alert(title, body, text("common.ok"), nil, "informational") end,
		refuse = function(title, body) Dialog.block_alert(title, body, text("common.ok"), nil, "warning") end,
		choose_save = function(title, name, on_answer) on_answer(Panel.save_file(title, name)) end,
		choose_open = function(title, on_answer) on_answer(Panel.choose_file(title, "statistics")) end,
		choose_folder = function(title, on_answer) on_answer(Panel.choose_folder(title)) end,
		changed = function() if _on_changed then _on_changed() end end,
	}
end

--- The service, built on its first use.
--- @return table { commands, backup }
function M.service()
	if _service then return _service end
	local Dir = require("core.fs.engine.dir")
	_service = require("metrics.engine.transfer.transfer_service").new({
		files = {
			keyring = function() return require("metrics.engine.privacy.vault").keyring() end,
			tool = function(name) return assert(M.PROGRAMS[name], "unknown program " .. tostring(name)) end,
			run = run, work_folder = work_folder, remove_work = remove_work, write = write, read = read,
			random = require("core.crypto.adapters.random_source").bytes,
			metrics_dir = Paths.metrics_dir,
			json = require("core.fs.adapters.json_codec"),
			log = function(message) Logger.warn(LOG, "%s", message) end,
		},
		dialogs = dialogs(),
		config_dir = Paths.get_config_dir,
		list = function(folder)
			if FileSystem.directory_status(folder) ~= "present" then return {} end
			return Dir.entries(folder)
		end,
		size = size,
		read_state = function() return read(state_path()) end,
		write_state = function(text) return write(state_path(), text) end,
		clock = os.time,
		is_sealed = function() return require("metrics.engine.privacy.text_migration").is_ledger_sealed() end,
		date = function() return os.date("%Y-%m-%d") end,
	})
	return _service
end

--- Sets what redraws the menu after a command changed the vault.
--- @param callback function
function M.set_on_changed(callback) _on_changed = callback end

--- Whether this Mac's metrics have no vault yet.
--- @return boolean
function M.vault_absent()
	local keyring = require("metrics.engine.privacy.vault").keyring()
	return keyring == nil or keyring.state() == "absent"
end

--- Makes the day's copy when it is due: the maintenance timer calls it.
function M.daily()
	if not M.vault_absent() then M.service().backup.daily() end
end

--- Forgets the service (test seam).
function M._reset_for_test()
	_service, _on_changed = nil, nil
end

return M
