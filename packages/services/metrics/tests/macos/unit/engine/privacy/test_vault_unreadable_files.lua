--- tests/unit/metrics/engine/privacy/test_vault_unreadable_files.lua

--- ==============================================================================
--- MODULE: A Vault File The Disk Refuses (macOS)
--- DESCRIPTION:
--- The vault file holds the only key of the sealed statistics. Taken for absent
--- while the disk merely refuses it, it would be replaced and the history lost:
--- only a file or a folder that is truly not there may count as no vault.
--- ==============================================================================

local helpers = require("tests.helpers")

local VAULT = "metrics.engine.privacy.vault"
local FILE, COPY = "/metrics/vault.key", "/support/metrics_vault_copy.key"
local OWNED = { VAULT, "core.logger.engine.logger", "core.fs.adapters.file_system", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner" }

--- A disk whose paths answer what `disk.answers` scripts, absent by default.
local function scripted_disk()
	local disk = { answers = {}, folders = {}, writes = 0 }
	disk.port = {
		read_with_status = function(path)
			local answer = disk.answers[path] or { nil, "absent" }
			return answer[1], answer[2], answer[3]
		end,
		directory_status = function(folder) return disk.folders[folder] or "present" end,
		write = function(path, text)
			if disk.refusal then return false, disk.refusal end
			disk.writes, disk.answers[path] = disk.writes + 1, { text, "ok" }
			return true
		end,
	}
	return disk
end

--- A Keychain that holds this device's key and answers at once.
local KEYCHAIN = { decrypt_async = function(_, on_answer) on_answer(true, string.rep("6b", 32)) end }

--- Runs a case over an opened vault whose device key is in the Keychain.
--- @param prepare function fn(disk), before the vault opens
--- @param body function fn(keyring, disk, state, logs)
local function with_opened(prepare, body)
	helpers.with_fresh_modules(OWNED, function()
		local disk, logs = scripted_disk(), {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "info", "warn" }) do
			logger[level] = function(tag, text, ...) logs[#logs + 1] = level .. " " .. tag .. " " .. text:format(...) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = disk.port
		package.loaded["core.process.adapters.shell_runner"] = { exec_checked = function() return "" end }
		package.loaded["core.events.timer_scheduler"] = { after = function() return {}, true end }
		local Vault = require(VAULT)
		Vault._set_keychain_for_test(KEYCHAIN, "/support")
		prepare(disk)
		local state = Vault.open("/metrics", { attach_vault = function() end }, function() end)
		Vault.provision(function(ok) helpers.assert_eq(ok, true) end)
		body(Vault.keyring(), disk, state, logs)
	end)
end

local function no_preparation() end

helpers.describe("the ciphers of the vault", function()
	helpers.it("are lent to the backup file, those that seal the vault itself", function()
		with_opened(no_preparation, function()
			local cipher = require(VAULT).cipher()
			helpers.assert_eq((cipher.digest("abc"):gsub(".", function(sign) return ("%02x"):format(sign:byte()) end)),
				"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
			local Aes = require("core.crypto.aes_cbc")
			helpers.assert_true(rawequal(cipher.aes_encrypt, Aes.encrypt) and rawequal(cipher.aes_decrypt, Aes.decrypt))
			helpers.assert_eq({ #cipher.random(32), cipher.random(32) == cipher.random(32) }, { 32, false })
		end)
	end)
end)

helpers.describe("a vault file the disk refuses", function()
	helpers.it("is a locked vault with the disk's reason, never replaced by a new one", function()
		with_opened(function(disk) disk.answers[FILE] = { nil, "error", "Permission denied" } end,
			function(keyring, disk, state)
				helpers.assert_eq({ state, select(2, keyring.state()) }, { "locked", "Permission denied" })
				helpers.assert_eq({ keyring.create() }, { nil, "Permission denied" })
				helpers.assert_eq(disk.writes, 0)
			end)
	end)

	helpers.it("is no vault only when its folder does not exist yet", function()
		with_opened(function(disk)
			disk.answers[FILE] = { nil, "error", "No such folder" }
			disk.folders["/metrics"] = "absent"
		end, function(_, _, state, logs)
			helpers.assert_eq(state, "absent")
			helpers.assert_eq(logs, { "start " .. VAULT .. " Opening the metrics vault…",
				"success " .. VAULT .. " Metrics vault absent." })
		end)
	end)

	helpers.it("keeps a new vault from being made while this device's copy cannot be read", function()
		with_opened(function(disk) disk.answers[COPY] = { nil, "error", "Input/output error" } end,
			function(keyring, disk)
				local code, reason = keyring.create()
				helpers.assert_nil(code)
				helpers.assert_contains(tostring(reason), "Input/output error")
				helpers.assert_eq(disk.writes, 0)
			end)
	end)
end)

helpers.describe("a vault file the disk does not take", function()
	helpers.it("gives no recovery code, and names the reason", function()
		with_opened(function(disk) disk.refusal = "No space left on device" end, function(keyring, disk)
			local code, reason = keyring.create()
			helpers.assert_nil(code, "a code for a key nothing holds")
			helpers.assert_contains(tostring(reason), "No space left on device")
			helpers.assert_nil(disk.answers[FILE])
		end)
	end)

	helpers.it("is given a code once it is written, with its copy", function()
		with_opened(no_preparation, function(keyring, disk)
			helpers.assert_true(type(keyring.create()) == "string")
			helpers.assert_eq(disk.answers[COPY], disk.answers[FILE])
		end)
	end)
end)
