--- tests/unit/metrics/engine/privacy/test_vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault Tests (macOS)
--- DESCRIPTION:
--- Drives the macOS vault ports over a temporary metrics folder, a reversible
--- stand-in for the openssl primitive and a scripted Keychain that answers when
--- the test says so: an existing vault stays locked until the Keychain answers,
--- a created vault reopens from the provisioned device key, and a vault is
--- never created before its device key is in the Keychain.
--- ==============================================================================

local helpers = require("tests.helpers")

local function to_hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

local function from_hex(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- A scripted Keychain whose reads wait until flush() delivers them.
local function fake_keychain()
	local items, pending = {}, {}
	local port = {}
	function port.encrypt_async(entry_id, cleartext, callback)
		items["keychain:" .. entry_id] = cleartext
		callback(true, "keychain:" .. entry_id)
	end
	function port.decrypt_async(reference, callback)
		pending[#pending + 1] = function()
			if items[reference] then callback(true, items[reference]) else callback(false, nil, "absent") end
		end
	end
	function port.flush()
		local queued = pending
		pending = {}
		for _, deliver in ipairs(queued) do deliver() end
	end
	return port
end

--- A cipher stand-in: reversible keyed AES and a recorded attachment.
local function fake_cipher()
	local cipher = {}
	cipher.vault_aes = {
		encrypt = function(key_hex, iv_hex, text) return key_hex:sub(1, 8) .. iv_hex:sub(1, 4) .. to_hex(text) end,
		decrypt = function(key_hex, iv_hex, payload)
			if payload:sub(1, 12) ~= key_hex:sub(1, 8) .. iv_hex:sub(1, 4) then return nil end
			return from_hex(payload:sub(13))
		end,
	}
	function cipher.attach_vault(keyring) cipher.attached = keyring end
	return cipher
end

local function temporary_folder()
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -- '" .. dir .. "'"))
	return dir
end

local function fresh(keychain)
	package.loaded["metrics.engine.privacy.vault"] = nil
	local Vault = require("metrics.engine.privacy.vault")
	Vault._reset_for_test()
	Vault._set_keychain_for_test(keychain)
	return Vault
end

helpers.describe("metrics vault (macOS ports)", function()
	helpers.it("refuses to create a vault before its device key is in the Keychain", function()
		local folder = temporary_folder()
		local Vault = fresh(fake_keychain())
		helpers.assert_eq(Vault.open(folder, fake_cipher()), "absent")
		local code, reason = Vault.keyring().create()
		helpers.assert_nil(code)
		helpers.assert_eq(reason, "keychain-pending", "the Keychain has not been asked yet")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)

	helpers.it("stays locked until the Keychain answers, then unlocks", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		local Vault = fresh(keychain)
		Vault.open(folder, fake_cipher())
		local provisioned = false
		Vault.provision(function(ok) provisioned = ok end)
		helpers.assert_true(provisioned, "the device key is stored first")
		helpers.assert_true(Vault.keyring().create() ~= nil, "then the vault is created")
		local again = fresh(keychain)
		local cipher = fake_cipher()
		local settled = nil
		helpers.assert_eq(again.open(folder, cipher, function(state) settled = state end), "locked")
		helpers.assert_eq(select(2, again.keyring().state()), "keychain-pending")
		helpers.assert_true(cipher.attached == again.keyring(), "the locked keyring is attached at once")
		keychain.flush()
		helpers.assert_eq(settled, "unlocked")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)
end)
