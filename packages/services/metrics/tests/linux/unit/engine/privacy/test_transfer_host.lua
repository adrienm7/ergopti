--- tests/unit/metrics/engine/privacy/test_transfer_host.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Host (Linux)
--- DESCRIPTION:
--- Runs the real transfer service of this driver over a throw-away home: its
--- trusted programs, its children and its private files copy the statistics into
--- a chosen folder, then export and import them on a second home. The dialogs
--- alone are scripted.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Shell = require("core.process.adapters.shell_runner")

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
	local ok, failure = pcall(body, Host, Vault)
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

helpers.describe("statistics transfer host over an unreadable folder (vault-transfer-linux)", function()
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

helpers.describe("statistics transfer host (vault-transfer-linux)", function()
	helpers.it("(vault-transfer-linux) copies, exports and imports with the driver's own programs", function()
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
				write(root .. "/old/config/hotstrings/perso.toml", "a\n")
				write(root .. "/old/config/hotstrings/notes.txt", "b\n")
				local backup = Host.service().backup
				helpers.assert_true(backup.set_folder(root .. "/cloud"))
				local result = wait(backup.now)[1]
				helpers.assert_true(result.ok, tostring(result.reason))
				helpers.assert_eq(result.copied,
					{ "metrics/vault.key", "metrics/by_device/" .. DEVICE .. "/data.sql", "hotstrings/perso.toml" })
				helpers.assert_eq(read(root .. "/cloud/metrics/vault.key"), read(root .. "/old/config/metrics/vault.key"))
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
				helpers.assert_eq(wait(function(done) jobs.export(root .. "/file", done) end)[1], 1)
				local mode = uv.fs_stat(root .. "/old/state/metrics_backup.json").mode % 512
				helpers.assert_eq(mode, 384, "the state file is private")
			end)
			at_home(root .. "/new", function(Host, Vault)
				Host.service()
				local opened = assert(jobs.open(root .. "/file", code))
				local answer = wait(function(done) jobs.import(opened, done) end)
				helpers.assert_true(answer[1] ~= nil, tostring(answer[2]))
				helpers.assert_eq(answer[1].added, 1)
				helpers.assert_eq(Vault.keyring().state(), "unlocked")
				helpers.assert_eq(read(root .. "/new/config/metrics/by_device/" .. DEVICE .. "/data.sql"), "sealed rows\n")
				helpers.assert_eq(uv.fs_scandir_next(assert(uv.fs_scandir(root .. "/new/cache"))), nil, "no work folder is left")
			end)
		end)
		TransferService.new = new
		Shell.exec_checked("rm -rf " .. Shell.quote(root))
		if not ok then error(failure, 0) end
	end)
end)
