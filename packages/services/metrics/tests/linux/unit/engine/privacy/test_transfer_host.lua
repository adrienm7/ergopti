--- tests/unit/metrics/engine/privacy/test_transfer_host.lua

--- ==============================================================================
--- MODULE: Statistics Vault and Backup Host (Linux)
--- DESCRIPTION:
--- Runs the real backup service of this driver over a throw-away home: its trusted
--- programs, its children and its private files write the encrypted copy into a chosen
--- folder, then save a file and restore it on a second home. The dialogs and the
--- learned words alone are scripted.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Shell = require("core.process.adapters.shell_runner")

local WORDS_OWNER = "dictionary.engine.learned_owner"
local PASSWORD = "a long password"
local DEVICE = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"

--- Waits for a child's answer on the loop the daemon would run.
local function wait(start)
	local got
	start(function(...) got = { ... } end)
	local deadline = uv.hrtime() + 60e9
	while not got and uv.hrtime() < deadline do uv.run("nowait") end
	return assert(got, "the job answers")
end

--- Runs a case over one home, with its own keyring and service.
local function at_home(root, body)
	local Paths = require("settings.engine.paths")
	local saved = {}
	for _, name in ipairs({ "config", "cache", "state", "home" }) do
		saved[name] = Paths[name]
		Paths[name] = function(rel)
			local base = root .. "/" .. name
			return rel and rel ~= "" and base .. "/" .. rel or base
		end
	end
	-- The settings are read from the folder the driver resolves, never from the account's own
	saved.get_config_dir = Paths.get_config_dir
	Paths.get_config_dir = function() return root .. "/config" end
	assert(Shell.exec_checked("mkdir -p " .. Shell.quote(root) .. "/config/metrics/by_device " .. Shell.quote(root) .. "/state "
		.. Shell.quote(root) .. "/home"))
	local Vault = require("metrics.engine.privacy.vault")
	Vault._reset_for_test()
	local kept = {}
	Vault._set_store_for_test({
		probe_lock_async = function(_, on_answer) on_answer("unlocked") end,
		store_async = function(_, token, _, on_answer) kept.ref = token on_answer("ref") end,
		lookup_many = function() return { ref = kept.ref }, {} end,
	}, root .. "/state")
	Vault.open(root .. "/config/metrics", { attach_vault = function() end }, function() end)
	Vault.provision(function(ready, reason) assert(ready, reason) end)
	local Host = require("metrics.engine.transfer.host")
	Host._reset_for_test()
	Host.attach({ vault_opened = function() end, is_vault_sealed = function() return true end,
		is_enabled = function() return true end })
	local words, former = { brought = {} }, package.loaded[WORDS_OWNER]
	package.loaded[WORDS_OWNER] = {
		is_ready = function() return true end, text = function() return "ergoptique\n" end,
		bring = function(text) words.brought[#words.brought + 1] = text return "", { added = 1 } end,
	}
	local ok, failure = pcall(body, Host, Vault, words)
	package.loaded[WORDS_OWNER] = former
	Host._reset_for_test()
	Vault._reset_for_test()
	Vault._set_store_for_test(nil, nil)
	for name, value in pairs(saved) do Paths[name] = value end
	if not ok then error(failure, 0) end
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- The names in a folder.
local function names_in(folder)
	local names, scan = {}, assert(uv.fs_scandir(folder))
	for name in function() return uv.fs_scandir_next(scan) end do names[#names + 1] = name end
	return names
end

helpers.describe("vault and backup host over an unreadable folder (vault-transfer-linux)", function()
	helpers.it("(vault-transfer-linux) calls no copy complete while it cannot list the statistics", function()
		local root = os.tmpname()
		os.remove(root)
		local ok, failure = pcall(at_home, root, function(Host, Vault)
			assert(Vault.keyring().create())
			local devices = root .. "/config/metrics/by_device"
			assert(Shell.exec_checked("mkdir " .. Shell.quote(root .. "/cloud") .. " && rmdir " .. Shell.quote(devices)))
			local backup = Host.service().backup
			helpers.assert_true(backup.set_folder(root .. "/cloud"))
			helpers.assert_eq(wait(backup.now)[1].ok, true, "a computer without statistics yet")
			-- What stands at the folder's place is there and cannot be listed
			write(devices, "")
			local result = wait(backup.now)[1]
			helpers.assert_eq({ result.ok, result.reason }, { false, "copy-failed:unreadable-folder" })
		end)
		Shell.exec_checked("rm -rf " .. Shell.quote(root))
		if not ok then error(failure, 0) end
	end)
end)

--- A purge while the copy's folder is away: the driver says it once, and nothing waits.
local function warns_of_an_unreachable_copy(root, backup)
	-- The copy cannot be reached: the warning opens beside the daemon
	local Dialog = require("core.ui.ui.async_dialog")
	local message, shown = Dialog.message, {}
	Dialog.message = function(...) shown[#shown + 1] = { ... } end
	assert(os.rename(root .. "/cloud", root .. "/away"))
	local warned, warning = pcall(function()
		helpers.assert_eq(backup.purged(DEVICE), true)
		wait(function(done)
			local timer = uv.new_timer()
			timer:start(0, 5, function()
				if #shown > 0 then timer:stop() timer:close() done() end
			end)
		end)
	end)
	Dialog.message = message
	if not warned then error(warning, 0) end
	local text = require("core.i18n.engine.i18n").get
	helpers.assert_eq(shown, { { "warning", text("dialog.metrics.vault_title"),
		text("dialog.metrics.backup_purge_pending") } })
	assert(os.rename(root .. "/away", root .. "/cloud"))
end

helpers.describe("vault and backup host (vault-transfer-linux)", function()
	helpers.it("(vault-transfer-linux) copies, saves and restores with the driver's own programs", function()
		local root = os.tmpname()
		os.remove(root)
		root = root .. " é"
		local TransferService = require("metrics.engine.transfer.transfer_service")
		local new, jobs = TransferService.new, nil
		TransferService.new = function(host)
			local service = new(host)
			jobs = host.dialogs.jobs
			return service
		end
		local ok, failure = pcall(function()
			local code
			at_home(root .. "/old", function(Host, Vault)
				helpers.assert_true(Host.vault_absent())
				code = assert(Vault.keyring().create())
				helpers.assert_eq(Host.vault_absent(), false)
				local folder = root .. "/old/config/metrics/by_device/" .. DEVICE
				assert(Shell.exec_checked("mkdir -p " .. Shell.quote(folder) .. " " .. Shell.quote(root .. "/cloud") .. " "
					.. Shell.quote(root .. "/old/config/hotstrings")))
				write(folder .. "/data.sql", "sealed rows\n")
				write(folder .. "/device.json", '{"device_id":"' .. DEVICE .. '","host_signature":"h"}')
				write(root .. "/old/config/hotstrings/perso.toml", "a = 1\n")
				write(root .. "/old/config/config.toml", "b = 2\n[gesture_parameters]\ntap_3__run_program = \"x\"\n")
				write(root .. "/old/config/mine.lua", "code\n")
				local backup = Host.service().backup
				helpers.assert_true(backup.set_folder(root .. "/cloud"))
				local result = wait(backup.now)[1]
				helpers.assert_true(result.ok, tostring(result.reason))
				local copy = names_in(root .. "/cloud")
				helpers.assert_eq(#copy, 1, "one file, whatever is in it")
				local bytes = read(root .. "/cloud/" .. copy[1])
				for _, clear in ipairs({ "sealed rows", "ergoptique", DEVICE }) do
					helpers.assert_nil(bytes:find(clear, 1, true), "nothing leaves in clear")
				end
				local opened = wait(function(done) jobs.open(root .. "/cloud/" .. copy[1], code, done) end)[1]
				helpers.assert_eq({ opened.note.computers, opened.note.system }, { 1, "linux" }, "the recovery code opens it")
				warns_of_an_unreachable_copy(root, backup)
				local request = { path = root .. "/file", password = PASSWORD, statistics = true }
				local saved = wait(function(done) jobs.save(request, done) end)
				helpers.assert_eq(assert(saved[1], tostring(saved[2])).computers, 1)
				local mode = uv.fs_stat(root .. "/old/state/metrics_backup.json").mode % 512
				helpers.assert_eq(mode, 384, "the state file is private")
			end)
			at_home(root .. "/new", function(Host, Vault, words)
				Host.service()
				local opened = wait(function(done) jobs.open(root .. "/file", PASSWORD, done) end)
				local asked = wait(function(done) jobs.restore(assert(opened[1], tostring(opened[2])), done) end)
				helpers.assert_eq(asked[1], { asks_code = { code = true, elsewhere = {}, launchers = 1 } }, tostring(asked[2]))
				helpers.assert_eq(words.brought, {}, "nothing changes before the answer about the code")
				local answer = wait(function(done) jobs.restore(assert(opened[1], tostring(opened[2])), done, false) end)
				helpers.assert_true(answer[1] ~= nil, tostring(answer[2]))
				helpers.assert_eq(answer[1].computers, { added = 1, kept = 0 })
				helpers.assert_eq(words.brought, { "ergoptique\n" })
				helpers.assert_eq(Vault.keyring().state(), "unlocked")
				local config = root .. "/new/config/"
				helpers.assert_eq(read(config .. "metrics/by_device/" .. DEVICE .. "/data.sql"), "sealed rows\n")
				helpers.assert_eq({ read(config .. "config.toml"), read(config .. "hotstrings/perso.toml") }, { "b = 2\n[gesture_parameters]\n", "a = 1\n" })
				helpers.assert_nil(io.open(config .. "mine.lua", "rb"), "the refused code stays out")
				answer = wait(function(done) jobs.restore(opened[1], done, true) end)
				helpers.assert_true(answer[1] ~= nil, tostring(answer[2]))
				helpers.assert_eq(read(config .. "mine.lua"), "code\n")
				helpers.assert_eq(uv.fs_scandir_next(assert(uv.fs_scandir(root .. "/new/cache"))), nil, "no work folder is left")
			end)
		end)
		TransferService.new = new
		Shell.exec_checked("rm -rf " .. Shell.quote(root))
		if not ok then error(failure, 0) end
	end)
end)
