--- _shared/tests/lua/metrics/vault_keyring_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keyring Contract
--- DESCRIPTION:
--- Drives the shared vault keyring and the version 2 path of the shared typed
--- text cipher over in-memory ports on both Lua drivers: creation shows one
--- recovery code, a second device opens the vault only with that code, a new
--- code retires the old one, a tampered file or value is refused, and a vault
--- that is locked here refuses to store typed text instead of writing version 1.
--- ==============================================================================

local M = {}

local function to_hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

local function from_hex(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- A reversible keyed stand-in for AES: the payload names the key it was made
--- with, so a wrong key fails exactly as the real primitive's padding check does.
local function fake_aes()
	local aes = {}
	function aes.encrypt(key_hex, iv_hex, text)
		return key_hex:sub(1, 16) .. iv_hex:sub(1, 4) .. to_hex(text)
	end
	function aes.decrypt(key_hex, iv_hex, payload)
		if payload:sub(1, 20) ~= key_hex:sub(1, 16) .. iv_hex:sub(1, 4) then return nil end
		return from_hex(payload:sub(21))
	end
	return aes
end

--- One device: its own secure store over a vault file shared with other devices.
--- Passing a previous device's store reopens that same device.
local function device(shared, seed, store)
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local digest = require("core.crypto.engine.sha256").digest
	local aes, counter = fake_aes(), 0
	store = store or {}
	return Keyring.new({
		digest = digest,
		random = function(count)
			counter = counter + 1
			local out = ""
			while #out < count do out = out .. digest(seed .. ":" .. counter .. ":" .. #out) end
			return out:sub(1, count)
		end,
		aes_encrypt = aes.encrypt,
		aes_decrypt = aes.decrypt,
		store_get = function(name) return store[name] end,
		store_put = function(name, raw)
			store[name] = raw
			return true
		end,
		read_file = function()
			if shared.unreadable then return false, shared.unreadable end
			return shared.text
		end,
		write_file = function(text)
			shared.text = text
			return true
		end,
	}), store
end

local function silent_logger()
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "debug", "warn", "error" }) do logger[level] = function() end end
	return logger
end

--- The shared cipher over the stand-in AES, with the keyring attached.
local function cipher_for(keyring)
	local aes = fake_aes()
	local cipher = require("metrics.engine.privacy.text_cipher_core").new({
		logger = silent_logger(), log = "test.vault",
		sha256 = function(text) return require("core.crypto.engine.sha256").hex(text) end,
		derive_key = function() return string.rep("ab", 32) end,
		ready = function() return true end,
		encrypt = aes.encrypt,
		decrypt = aes.decrypt,
	})
	cipher.attach_vault(keyring)
	cipher.set_enabled(true)
	return cipher
end

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
function M.register(helpers)
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local Codec = require("metrics.engine.privacy.vault_codec")
	local digest = require("core.crypto.engine.sha256").digest

	helpers.describe("metrics vault keyring", function()
		helpers.it("derives PBKDF2-HMAC-SHA256 as RFC 7914 does", function()
			helpers.assert_eq(to_hex(Keyring.pbkdf2_sha256("passwd", "salt", 1, digest)),
				"55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc")
			helpers.assert_eq(to_hex(Keyring.pbkdf2_sha256("password", "salt", 4096, digest)),
				"c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
		end)

		helpers.it("reports an absent vault and creates one with a recovery code", function()
			local shared = {}
			local keyring, store = device(shared, "a")
			helpers.assert_eq(keyring.load(), "absent")
			local code = assert(keyring.create())
			helpers.assert_true(Codec.parse_recovery_code(code, digest) ~= nil, "the code reads back")
			helpers.assert_eq(keyring.state(), "unlocked")
			local again, reason = keyring.create()
			helpers.assert_nil(again)
			helpers.assert_eq(reason, "exists")
			helpers.assert_eq(device(shared, "a2", store).load(), "unlocked", "the same device reopens it")
		end)

		helpers.it("opens on a second device only with the recovery code", function()
			local shared = {}
			local first = device(shared, "a")
			first.load()
			local code = assert(first.create())
			local second, second_store = device(shared, "b")
			local state, reason = second.load()
			helpers.assert_eq(state, "locked")
			helpers.assert_eq(reason, "needs-recovery")
			local _, typo = second.unlock_with_recovery(code:sub(1, -2) .. (code:sub(-1) == "0" and "1" or "0"))
			helpers.assert_eq(typo, "check-mismatch")
			helpers.assert_true(second.unlock_with_recovery(code:lower()))
			local key_a, id_a = first.active()
			local key_b, id_b = second.active()
			helpers.assert_eq(key_b, key_a)
			helpers.assert_eq(id_b, id_a)
			helpers.assert_eq(device(shared, "b2", second_store).load(), "unlocked",
				"the second device now has its own copy")
		end)

		helpers.it("retires the previous recovery code when a new one is shown", function()
			local shared = {}
			local first = device(shared, "a")
			first.load()
			local old = assert(first.create())
			local new = assert(first.renew_recovery())
			helpers.assert_true(new ~= old)
			local _, reason = device(shared, "c").unlock_with_recovery(old)
			helpers.assert_eq(reason, "wrong-code")
			helpers.assert_true(device(shared, "d").unlock_with_recovery(new))
		end)

		helpers.it("stays locked and creates nothing when the vault file cannot be read", function()
			local shared = { unreadable = "permission denied" }
			local keyring = device(shared, "a")
			local state, reason = keyring.load()
			helpers.assert_eq(state, "locked", "an unreadable file is not an absent one")
			helpers.assert_eq(reason, "permission denied")
			local code, create_reason = keyring.create()
			helpers.assert_nil(code)
			helpers.assert_eq(create_reason, "permission denied")
			helpers.assert_nil(shared.text, "no vault replaced the unreadable one")
		end)

		helpers.it("refuses a tampered vault file", function()
			local shared = {}
			local first, store = device(shared, "a")
			first.load()
			first.create()
			shared.text = shared.text:gsub("(device:%x+:[^\n]-)(%x)\n", function(head, last)
				return head .. (last == "0" and "1" or "0") .. "\n"
			end, 1)
			local state, reason = device(shared, "a2", store).load()
			helpers.assert_eq(state, "locked")
			helpers.assert_eq(reason, "mac-mismatch")
		end)

		helpers.it("seals version 2, reads version 1 and refuses a tampered value", function()
			local shared = {}
			local keyring = device(shared, "a")
			keyring.load()
			keyring.create()
			local cipher = cipher_for(keyring)
			local sealed = assert(cipher.encrypt("dev", 7, "secret text"))
			helpers.assert_true(Codec.is_envelope(sealed), "a vault seals version 2")
			helpers.assert_eq(cipher.decrypt(sealed), "secret text")
			local last = sealed:sub(-1)
			helpers.assert_eq(cipher.decrypt(sealed:sub(1, -2) .. (last == "0" and "1" or "0")), "",
				"a MAC mismatch is refused")
			helpers.assert_eq(cipher.decrypt("plain"), "plain")
		end)

		helpers.it("refuses to store typed text while the vault is locked", function()
			local shared = {}
			local first = device(shared, "a")
			first.load()
			first.create()
			local other = device(shared, "b")
			other.load()
			local cipher = cipher_for(other)
			helpers.assert_nil(cipher.encrypt("dev", 1, "typed"), "no version 1 fallback")
			helpers.assert_true(not cipher.is_available(), "a locked vault is not available")
		end)
	end)
end

return M
