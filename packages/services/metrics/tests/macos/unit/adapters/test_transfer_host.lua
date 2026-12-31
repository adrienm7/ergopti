--- tests/unit/metrics/adapters/test_transfer_host.lua

--- ==============================================================================
--- MODULE: Statistics Vault and Backup Host (macOS)
--- DESCRIPTION:
--- Runs the backup service with this driver's own ports over a throw-away home
--- and scripted panels: a file saved on one Mac is restored on another, the daily
--- copy lands in the chosen folder, and the recovery code reaches the
--- clipboard only through its button, marked for clipboard managers to skip.
--- ==============================================================================

local helpers = require("tests.helpers")
local Quick = require("tests.lua.metrics.vault_quick")

local DEVICE = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"

local function quote(text) return "'" .. tostring(text):gsub("'", "'\\''") .. "'" end

local function shell(command) return assert(os.execute(command) == true, command) end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- One Mac: its folder, its answers and what it showed.
local function mac(root)
	shell("mkdir -p " .. quote(root .. "/config/metrics/by_device") .. " " .. quote(root .. "/cache") .. " "
		.. quote(root .. "/config/hotstrings"))
	return { root = root, shown = {}, log = {}, clipboard = nil, answers = {}, key = {}, words = {}, settings = "" }
end

local MODULES = { "core.logger.engine.logger", "core.fs.adapters.file_system", "core.process.adapters.shell_runner",
	"settings.engine.paths", "core.ui.engine.dialog_util", "core.ui.adapters.file_panel", "clipboard.adapters.clipboard", "core.ui.engine.notifications",
	"metrics.engine.privacy.vault", "metrics.engine.privacy.text_migration", "core.i18n.engine.i18n",
	"metrics.adapters.transfer_host", "core.fs.engine.dir", "core.fs.adapters.json_codec", "updater.engine",
	"updater.engine.config_backup", "dictionary.engine.learned_owner", "core.lifecycle.engine.shutdown.termination_coordinator" }

--- The files, folders and programs of that Mac.
local function replace_system(machine)
	package.loaded["core.fs.adapters.file_system"] = {
		write = function(path, text)
			shell("mkdir -p " .. quote(path:match("^(.*)/")))
			write(path, text)
			return true
		end,
		directory_status = function(path)
			return os.execute("test -d " .. quote(path)) == true and "present" or "absent"
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		exec_checked = function(command)
			local pipe = io.popen(command, "r")
			local output = pipe:read("*a")
			return pipe:close() and output or nil
		end,
		spawn = function(executable, args, on_done)
			local command = executable
			for _, value in ipairs(args) do command = command .. " " .. quote(value) end
			return { start = function()
				local pipe = io.popen(command .. " 2>/dev/null", "r")
				local output = pipe:read("*a")
				on_done(pipe:close() and 0 or 1, output, "")
				return true
			end }
		end,
	}
	package.loaded["settings.engine.paths"] = {
		cache_dir = function() return machine.root .. "/cache" end,
		metrics_dir = function() return machine.root .. "/config/metrics" end,
		get_config_dir = function() return machine.root .. "/config/" end,
	}
	local function entries(folder)
		local names = {}
		local pipe = io.popen("ls -a " .. quote(folder))
		for name in pipe:lines() do names[#names + 1] = name end
		pipe:close()
		return names, true
	end
	package.loaded["core.fs.engine.dir"] = { entries = entries, try_entries = entries }
	package.loaded["core.fs.adapters.json_codec"] = require("core.text.engine.json")
end

--- Its panels, alerts and clipboard, answering from machine.answers.
local function replace_dialogs(machine)
	package.loaded["core.i18n.engine.i18n"] = { get = function(key)
		local filled = { ["dialog.metrics.vault_code"] = " {1}", ["dialog.backup.copied"] = " {folder}",
			["dialog.backup.saved"] = " {file}", ["dialog.backup.restored"] = " {words}" }
		return key .. (filled[key] or "")
	end }
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(_, body, first, second)
			machine.shown[#machine.shown + 1] = body
			if second == "dialog.metrics.vault_copy_code" then
				machine.code = body:match("(%S+)$")
				return machine.answers.copy and second or first
			end
			return first
		end,
		choose = function(_, body, choices, cancel)
			machine.shown[#machine.shown + 1] = table.concat({ body, choices[1], choices[2], cancel }, "|")
			return machine.answers.among
		end,
		text_prompt = function(_, _, _, ok, _, hidden)
			return ok, hidden and machine.answers.secret or machine.answers.code
		end,
	}
	package.loaded["core.ui.adapters.file_panel"] = {
		save_file = function(_, name) machine.name = name return machine.answers.path end,
		choose_file = function() return machine.answers.path end,
		choose_folder = function() return machine.answers.folder end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(_, body, kind)
			machine.reminders = (machine.reminders or 0) + 1
			machine.notice = { body, kind }
			return true
		end,
	}
	package.loaded["clipboard.adapters.clipboard"] = {
		write = function() error("a private text is written as one") end,
		write_transient = function(text) machine.clipboard = text return true end,
	}
end

--- Its settings, its learned words and what starts it again.
local function replace_app(machine)
	package.loaded["updater.engine"] = { current_version = function() return "2.0.0" end }
	package.loaded["updater.engine.config_backup"] = { owner = function()
		return {
			copy_out = function(folder)
				shell("mkdir -p " .. quote(folder))
				write(folder .. "/config.toml", machine.settings)
				return true
			end,
			holds_code = function() return machine.code_held or false end,
			bring_in = function(folder, with_code)
				machine.settings, machine.with_code = read(folder .. "/config.toml"), with_code
				return true
			end,
		}
	end }
	package.loaded["dictionary.engine.learned_owner"] = {
		is_ready = function() return true end, text = function() return table.concat(machine.words, "\n") end,
		bring = function(text) machine.words[#machine.words + 1] = text return "", { added = 1 } end,
	}
	package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
		request_reload_owned = function(reason) machine.restarted = reason return true end,
	}
end

--- Its vault, whose device key machine.key holds.
local function replace_vault(machine)
	local aes = require("core.crypto.aes_cbc")
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local vault_path = machine.root .. "/config/metrics/vault.key"
	local cipher = { digest = require("core.crypto.engine.sha256").digest, random = require("core.crypto.engine.random_source").bytes,
		aes_encrypt = aes.encrypt, aes_decrypt = aes.decrypt }
	machine.keyring = machine.keyring or Keyring.new({
		digest = cipher.digest, random = cipher.random, aes_encrypt = aes.encrypt, aes_decrypt = aes.decrypt,
		store_get = function() return machine.key.raw end, store_put = function(_, raw) machine.key.raw = raw return true end,
		read_file = function() return read(vault_path) end, write_file = function(text) write(vault_path, text) return true end,
		read_copy = function() return nil end, write_copy = function() return true end, warn = function() end,
	})
	machine.keyring.load()
	package.loaded["metrics.engine.privacy.vault"] = {
		cipher = function() return cipher end, keyring = function() return machine.keyring end, provision = function(on_done) on_done(true) end,
		reload = function(on_done) on_done(machine.keyring.load()) end,
		read_mark = function() return machine.mark end, write_mark = function(id) machine.mark = id return true end,
	}
	package.loaded["metrics.engine.privacy.text_migration"] = { is_ledger_sealed = function() return true end }
end

--- Runs a case as that Mac, everything native replaced.
local function as(machine, body)
	-- Loaded before the file ports are replaced: they read the shared tree
	for _, name in ipairs({ "core.timing.engine.timings", "metrics.engine.transfer.backup_job", "metrics.engine.view.vault_commands",
		"settings.engine.backup.backup_job", "settings.engine.backup.backup_commands" }) do require(name) end
	local saved, getenv, attributes = {}, os.getenv, hs.fs.attributes
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name] end
	local function record(_, format, ...) machine.log[#machine.log + 1] = string.format(format, ...) end
	package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function() return record end })
	replace_system(machine)
	replace_dialogs(machine)
	replace_vault(machine)
	replace_app(machine)
	hs.fs.attributes = function(path)
		if os.execute("test -f " .. quote(path)) ~= true then return nil end
		return { mode = "file", size = #assert(read(path)) }
	end
	os.getenv = function(name) return name == "HOME" and machine.root or getenv(name) end
	package.loaded["metrics.adapters.transfer_host"] = nil
	local Host = require("metrics.adapters.transfer_host")
	Host.attach({ vault_opened = function() machine.opened = true end, is_enabled = function() return machine.enabled ~= false end })
	local ok, failure = pcall(Quick.run, body, Host)
	hs.fs.attributes, os.getenv = attributes, getenv
	for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
	-- Named as well, for the check that reads every file for this restoration
	package.loaded["core.process.adapters.shell_runner"] = saved["core.process.adapters.shell_runner"]
	if not ok then error(failure, 0) end
end

--- The names in a folder.
local function names_in(folder)
	local names, pipe = {}, assert(io.popen("ls -A " .. quote(folder)))
	for name in pipe:lines() do names[#names + 1] = name end
	pipe:close()
	return names
end

helpers.describe("vault and backup host (vault-transfer-macos)", function()
	helpers.it("(vault-transfer-macos) creates, copies, saves and restores through the menu's commands", function()
		local root = os.tmpname()
		os.remove(root)
		root = root .. " é"
		local ok, failure = pcall(function()
			local old = mac(root .. "/old")
			as(old, function(Host)
				old.enabled = false
				Host.maintain()
				helpers.assert_true(Host.vault_absent(), "nothing is made while statistics are off")
				old.enabled = true
				Host.maintain()
				helpers.assert_true(old.opened, "statistics on, the vault is there without a question")
				helpers.assert_eq({ #old.shown, old.reminders }, { 0, 1 }, "a notification reminds of the code, no dialog")
				helpers.assert_eq(require("tests.lua.metrics.open_vault").notices(Host), { "code" })
				local redrawn = 0
				Host.set_on_changed(function() redrawn = redrawn + 1 end)
				local commands = Host.service().commands
				commands.show_code()
				helpers.assert_true(redrawn > 0)
				helpers.assert_eq(require("tests.lua.metrics.open_vault").notices(Host), {}, "the code is noted")
				helpers.assert_nil(old.clipboard, "nothing is copied unasked")
				helpers.assert_eq(old.shown[#old.shown], "dialog.backup.copy_offer", "the daily copy is offered once the code is noted")
				local first = old.code
				old.answers.copy = true
				commands.show_code()
				helpers.assert_eq(old.clipboard, old.code)
				for _, line in ipairs(old.log) do
					helpers.assert_nil(line:find(first, 1, true), "the code is never logged")
					helpers.assert_nil(line:find(old.code, 1, true), "the code is never logged")
				end
				local folder = root .. "/old/config/metrics/by_device/" .. DEVICE
				shell("mkdir -p " .. quote(folder) .. " " .. quote(root .. "/cloud"))
				write(folder .. "/data.sql", "sealed rows\n")
				write(folder .. "/device.json", '{"device_id":"' .. DEVICE .. '","host_signature":"h"}')
				old.settings, old.words = "a = 1\n", { "ergoptique" }
				old.answers.folder = root .. "/cloud"
				local saves = Host.service().saves
				saves.keep_copy()
				helpers.assert_eq(old.shown[#old.shown], "dialog.backup.copied " .. root .. "/cloud", table.concat(old.log, "\n"))
				local copy = names_in(root .. "/cloud")
				helpers.assert_eq(#copy, 1, "one file, whatever is in it")
				local bytes = read(root .. "/cloud/" .. copy[1])
				for _, clear in ipairs({ "sealed rows", "ergoptique", DEVICE }) do
					helpers.assert_nil(bytes:find(clear, 1, true), "nothing leaves in clear")
				end
				os.remove(root .. "/cloud/" .. copy[1])
				Host.maintain()
				helpers.assert_eq(names_in(root .. "/cloud"), {}, "today's copy is made")
				old.answers.path, old.answers.secret = root .. "/file", "a long password"
				saves.save()
				helpers.assert_eq(old.shown[#old.shown], "dialog.backup.saved " .. root .. "/file")
				for _, line in ipairs(old.log) do helpers.assert_nil(line:find(old.answers.secret, 1, true), "nor is the password") end
			end)
			local new = mac(root .. "/new")
			as(new, function(Host)
				new.enabled = false
				new.answers.path, new.answers.secret = root .. "/file", "a long password"
				new.code_held = { code = true, elsewhere = {}, launchers = 0 }
				Host.service().saves.restore()
				helpers.assert_eq(new.shown[#new.shown], "dialog.backup.asks_code|dialog.backup.without_code|dialog.backup.with_code|common.cancel")
				helpers.assert_eq({ new.settings, new.words, new.restarted }, { "", {} }, "a canceled question changes nothing")
				new.answers.among = 1
				Host.service().saves.restore()
				helpers.assert_eq(new.with_code, false)
				helpers.assert_eq(new.shown[#new.shown], "dialog.backup.restored 1")
				helpers.assert_eq(new.restarted, "config_restore")
				helpers.assert_eq({ new.settings, new.words }, { "a = 1\n", { "ergoptique" } })
				helpers.assert_eq(read(root .. "/new/config/metrics/by_device/" .. DEVICE .. "/data.sql"), "sealed rows\n")
				helpers.assert_eq(new.keyring.state(), "unlocked")
			end)
			helpers.assert_eq(os.execute("test -z \"$(ls -A " .. quote(root .. "/old/cache") .. ")\""), true, "no work folder is left")
		end)
		os.execute("rm -rf " .. quote(root))
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("vault and backup host after a purge (vault-transfer-macos)", function()
	helpers.it("(vault-transfer-macos) says without a dialog that the copy still holds a purged history", function()
		local root = os.tmpname()
		os.remove(root)
		local ok, failure = pcall(function()
			local machine = mac(root)
			as(machine, function(Host)
				local folder = root .. "/config/metrics/by_device/" .. DEVICE
				shell("mkdir -p " .. quote(folder) .. " " .. quote(root .. "/cloud"))
				write(folder .. "/data.sql", "typed\n")
				write(folder .. "/device.json", '{"device_id":"' .. DEVICE .. '","host_signature":"h"}')
				assert(machine.keyring.create())
				machine.answers.folder = root .. "/cloud"
				Host.service().saves.keep_copy()
				helpers.assert_eq(#names_in(root .. "/cloud"), 1)
				write(folder .. "/data.sql", "\n")
				shell("mv " .. quote(root .. "/cloud") .. " " .. quote(root .. "/away"))
				machine.shown, machine.reminders = {}, 0
				helpers.assert_eq(Host.service().backup.purged(DEVICE), true)
				helpers.assert_eq(machine.shown, {}, "a modal alert would hold every key until it is closed")
				helpers.assert_eq({ machine.reminders, machine.notice },
					{ 1, { "dialog.metrics.backup_purge_pending", "warning" } })
			end)
		end)
		os.execute("rm -rf " .. quote(root))
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("vault and backup programs (vault-transfer-macos)", function()
	helpers.it("(vault-transfer-macos) names every program the shared scripts use by its absolute path", function()
		local Host = require("metrics.adapters.transfer_host")
		for _, name in ipairs(require("settings.engine.backup.backup_job").TOOLS) do
			helpers.assert_true(tostring(Host.PROGRAMS[name]):match("^/usr/bin/%l+$") ~= nil
				or tostring(Host.PROGRAMS[name]):match("^/bin/%l+$") ~= nil, name)
		end
	end)
end)
