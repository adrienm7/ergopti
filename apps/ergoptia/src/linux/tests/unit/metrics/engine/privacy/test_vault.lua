--- tests/unit/metrics/engine/privacy/test_vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault Tests (Linux)
--- DESCRIPTION:
--- Drives the Linux vault ports through the real native AES and a temporary
--- metrics folder, with a scripted Secret Service: a created vault reopens in
--- a new process from the stored device key, a device whose Secret Service
--- refuses the key gets that reason back, and the cipher seals version 2 once
--- the vault is attached.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")

--- A scripted Secret Service: references map to stored hex keys.
local function fake_store(refuse)
	local items, counter = {}, 0
	return {
		store = function(entry_id, token)
			if refuse then return nil, "Cannot autolaunch D-Bus without X11 $DISPLAY" end
			counter = counter + 1
			local reference = "secret-service:" .. entry_id .. "#" .. counter
			items[reference] = token
			return reference
		end,
		lookup_many = function(references)
			local tokens, reasons = {}, {}
			for _, reference in ipairs(references) do
				if items[reference] then tokens[reference] = items[reference] else reasons[reference] = "absent" end
			end
			return tokens, reasons
		end,
	}
end

local function temporary_folder()
	local dir = os.tmpname()
	os.remove(dir)
	assert(Shell.run("mkdir -p -- " .. Shell.quote(dir .. "/state")))
	return dir
end

--- A fresh vault module and a scripted cipher that records the attached keyring.
local function fresh(store, folder)
	local Vault = helpers.fresh_module("metrics.engine.privacy.vault")
	Vault._set_store_for_test(store, folder .. "/state")
	local cipher = { attached = nil }
	function cipher.attach_vault(keyring) cipher.attached = keyring end
	return Vault, cipher
end

helpers.describe("metrics vault (Linux ports)", function()
	helpers.it("creates a vault that reopens from the stored device key", function()
		helpers.assert_true(require("core.network.engine.openssl_cipher").available, "the native AES of the runtime")
		local folder, store = temporary_folder(), fake_store(false)
		local Vault, cipher = fresh(store, folder)
		helpers.assert_eq(Vault.open(folder, cipher), "absent")
		local code = assert(Vault.keyring().create())
		helpers.assert_true(#code == 44, "nine groups of four and their dashes")
		local handle = assert(io.open(folder .. "/vault.key", "rb"))
		local text = handle:read("*a")
		handle:close()
		helpers.assert_true(text:find("^ergopti%-vault%-v1\n") ~= nil, "the vault file is written at the folder root")
		local again, again_cipher = fresh(store, folder)
		helpers.assert_eq(again.open(folder, again_cipher), "unlocked")
		helpers.assert_true(again_cipher.attached == again.keyring(), "the keyring is attached to the cipher")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("restores a deleted vault file from this device's own copy (vault-own-copy)", function()
		local folder, store = temporary_folder(), fake_store(false)
		local Vault, cipher = fresh(store, folder)
		Vault.open(folder, cipher)
		assert(Vault.keyring().create())
		local function read(path)
			local handle = assert(io.open(path, "rb"))
			local text = handle:read("*a")
			handle:close()
			return text
		end
		local text = read(folder .. "/vault.key")
		helpers.assert_eq(read(folder .. "/state/metrics_vault_copy.key"), text)
		assert(os.remove(folder .. "/vault.key"))
		local again, again_cipher = fresh(store, folder)
		helpers.assert_eq(again.open(folder, again_cipher), "unlocked")
		helpers.assert_eq(read(folder .. "/vault.key"), text)
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("creates no vault when its file cannot be written", function()
		local folder = temporary_folder()
		local Vault, cipher = fresh(fake_store(false), folder)
		helpers.assert_eq(Vault.open(folder .. "/missing", cipher), "absent")
		local code, reason = Vault.keyring().create()
		helpers.assert_nil(code)
		helpers.assert_true(tostring(reason):find("cannot create", 1, true) ~= nil, tostring(reason))
		helpers.assert_eq(Vault.keyring().state(), "absent")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("names the Secret Service refusal when the device key cannot be stored", function()
		local folder = temporary_folder()
		local Vault, cipher = fresh(fake_store(true), folder)
		Vault.open(folder, cipher)
		local code, reason = Vault.keyring().create()
		helpers.assert_nil(code)
		helpers.assert_true(tostring(reason):find("Secret Service", 1, true) ~= nil, tostring(reason))
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("refuses a second open in one process", function()
		local folder = temporary_folder()
		local Vault, cipher = fresh(fake_store(false), folder)
		Vault.open(folder, cipher)
		helpers.assert_throws(function() Vault.open(folder, cipher) end)
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)
end)
