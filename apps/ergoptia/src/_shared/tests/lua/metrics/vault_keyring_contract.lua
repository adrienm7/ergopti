--- _shared/tests/lua/metrics/vault_keyring_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keyring Contract
--- DESCRIPTION:
--- Drives the shared vault keyring and the version 2 path of the shared typed
--- text cipher over in-memory ports on both Lua drivers: creation shows one
--- recovery code, a second device opens the vault only with that code, a new
--- code retires the old one, a tampered file or value is refused, and a vault
--- that is locked here loses nothing: typed text is stored in clear until it opens.
--- ==============================================================================

local M = {}

local Quick = require("tests.lua.metrics.vault_quick")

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
--- The store also holds that device's own copy of the vault file and what the
--- keyring reported.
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
			if shared.write_refused then return nil, shared.write_refused end
			shared.text = shared.write_truncated and text:sub(1, 40) or text
			return true
		end,
		read_copy = function()
			if store.copy_unreadable then return false, store.copy_unreadable end
			return store.copy
		end,
		write_copy = function(text)
			store.copy = text
			return true
		end,
		warn = function(message)
			store.warnings = store.warnings or {}
			store.warnings[#store.warnings + 1] = message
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
	return cipher
end

-- Set by register().
local helpers, File, Wrap, Codec, digest

local function it(name, body)
	helpers.it(name, function() Quick.run(body) end)
end

--- The derivation of the recovery key.
local function derivation_cases()
	helpers.it("stores its derivation count with the recovery wrapping", function()
		local shared = {}
		local keyring = device(shared, "a")
		keyring.load()
		local code = assert(keyring.create())
		helpers.assert_eq(File.parse(shared.text).recovery.iterations, 2048)
		helpers.assert_true(device(shared, "b").unlock_with_recovery(code))
	end)

	helpers.it("derives PBKDF2-HMAC-SHA256 as RFC 7914 does", function()
		helpers.assert_eq(to_hex(Wrap.pbkdf2_sha256("passwd", "salt", 1, digest)),
			"55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc")
		helpers.assert_eq(to_hex(Wrap.pbkdf2_sha256("password", "salt", 4096, digest)),
			"c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
	end)
end

--- Creating a vault and opening it on two devices.
local function opening_cases()
	it("reports an absent vault and creates one with a recovery code", function()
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

	it("opens on a second device only with the recovery code", function()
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

	it("retires the previous recovery code when a new one is shown", function()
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
end

--- Files and writes the keyring refuses.
local function refusal_cases()
	it("stays locked and creates nothing when the vault file cannot be read", function()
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

	it("refuses a tampered vault file", function()
		local shared = {}
		local first, store = device(shared, "a")
		first.load()
		first.create()
		shared.text = shared.text:gsub("(device:%x+:[^\n]-)(%x)\n", function(head, last)
			return head .. (last == "0" and "1" or "0") .. "\n"
		end, 1)
		local copy = store.copy
		store.copy = nil
		local state, reason = device(shared, "a2", store).load()
		helpers.assert_eq(state, "locked")
		helpers.assert_eq(reason, "mac-mismatch")
		store.copy = copy
		helpers.assert_eq(device(shared, "a3", store).load(), "unlocked", "its own copy replaces the changed line")
		helpers.assert_eq(shared.text, copy)
	end)

	it("counts a write only once it reads back (vault-durable-write)", function()
		for _, fault in ipairs({ { "write_refused", "disk full", "disk full" }, { "write_truncated", true, "write-not-verified" } }) do
			local shared = { [fault[1]] = fault[2] }
			local keyring = device(shared, "a")
			keyring.load()
			local code, reason = keyring.create()
			helpers.assert_nil(code, "no code is shown for a vault that is not on disk")
			helpers.assert_eq(reason, fault[3])
			helpers.assert_eq(keyring.state(), "absent", "and nothing is sealed under its key")
		end
	end)
end

--- What a device restores from its own copy.
local function healing_cases()
	it("restores a lost, empty or damaged vault file from this device's copy (vault-own-copy)", function()
		local shared = {}
		local first, store = device(shared, "a")
		first.load()
		first.create()
		local key, whole = first.active(), shared.text
		for name, damaged in pairs({ lost = false, empty = "", truncated = whole:sub(1, 120), cut_at_a_line = whole:match("^(.-\n.-\n)") }) do
			shared.text = damaged or nil
			local again = device(shared, "a2", store)
			helpers.assert_eq(again.load(), "unlocked", name)
			helpers.assert_eq(again.active(), key, name)
			helpers.assert_eq(shared.text, whole, name)
		end
		shared.text = "ergopti-vault-v9\nfuture\n"
		local state, reason = device(shared, "a3", store).load()
		helpers.assert_eq(state, "locked")
		helpers.assert_eq(reason, "unknown-format")
		helpers.assert_eq(shared.text, "ergopti-vault-v9\nfuture\n", "a later format is left untouched")
	end)

	it("creates no second vault over a lost one", function()
		local shared = {}
		local first, store = device(shared, "a")
		first.load()
		first.create()
		shared.text = nil
		local code, reason = device(shared, "a2", store).create()
		helpers.assert_nil(code)
		helpers.assert_eq(reason, "exists")
	end)

	it("adds its line again when a sync kept the other device's file (vault-sync-conflict)", function()
		local shared = {}
		local first, first_store = device(shared, "a")
		first.load()
		local code = assert(first.create())
		local base = shared.text
		local second, second_store = device(shared, "b")
		second.load()
		assert(second.unlock_with_recovery(code))
		-- A third device joined from the same base, and its file won the sync
		shared.text = base
		local third, third_store = device(shared, "c")
		third.load()
		assert(third.unlock_with_recovery(code))
		helpers.assert_eq(device(shared, "b2", second_store).load(), "unlocked", "the dropped device heals")
		for name, store in pairs({ first = first_store, second = second_store, third = third_store }) do
			store.copy = nil
			helpers.assert_eq(device(shared, name, store).load(), "unlocked", name .. " is in the healed file")
		end
	end)
end

--- Two vaults over one folder, and a hostile file.
local function two_vault_cases()
	it("keeps both keys when two devices each created a vault (vault-two-creations)", function()
		local a_side, b_side = {}, {}
		local first = device(a_side, "a")
		first.load()
		local code = assert(first.create())
		local second, second_store = device(b_side, "b")
		second.load()
		second.create()
		local old_key, old_id = second.active()
		local old_row = assert(cipher_for(second).encrypt("b", 1, "typed before the sync"))
		-- The first device's file wins the sync
		b_side.text = a_side.text
		local synced = device(b_side, "b2", second_store)
		local state, reason = synced.load()
		helpers.assert_eq(state, "locked")
		helpers.assert_eq(reason, "needs-recovery")
		helpers.assert_true(synced.unlock_with_recovery(code))
		helpers.assert_eq(synced.active(), (first.active()), "new rows use the surviving vault")
		helpers.assert_eq(synced.key_hex_for(old_id), old_key, "the former key is kept")
		helpers.assert_eq(cipher_for(synced).decrypt(old_row), "typed before the sync")
		a_side.text = b_side.text
		local other = device(a_side, "x")
		other.load()
		helpers.assert_true(other.unlock_with_recovery(code))
		helpers.assert_eq(cipher_for(other).decrypt(old_row), "typed before the sync",
			"every device of the folder reads the former vault's rows")
	end)

	it("refuses a derivation count that would freeze the driver (vault-kdf-bound)", function()
		local shared = {}
		local first = device(shared, "a")
		first.load()
		first.create()
		local hostile = shared.text:gsub("(recovery:%x+:)%d+:", "%1999999999:")
		helpers.assert_true(hostile ~= shared.text)
		local _, reason = File.parse(hostile)
		helpers.assert_eq(reason, "malformed")
	end)
end

--- How values are sealed.
local function sealing_cases()
	it("seals every value under a fresh IV and separates its keys (vault-random-iv)", function()
		local keyring = device({}, "a")
		keyring.load()
		keyring.create()
		local cipher, seen = cipher_for(keyring), {}
		for _ = 1, 50 do
			local iv = Codec.unwrap(cipher.encrypt("dev", 7, "same row, same text"), keyring.mac_key_for, digest).iv_hex
			helpers.assert_nil(seen[iv], "an IV never repeats, even for one row written again")
			seen[iv] = true
		end
		local key_hex, key_id, mac_key = keyring.active()
		helpers.assert_true(key_hex ~= to_hex(mac_key))
		helpers.assert_nil(key_hex:find(key_id, 1, true), "the published id shows no part of the key")
	end)
end

--- A vault carried to a new computer.
local function transfer_cases()
	it("carries a vault to a new computer with its code (vault-transfer)", function()
		local old = device({}, "a")
		old.load()
		local code = assert(old.create())
		local row = assert(cipher_for(old).encrypt("a", 1, "typed on the old computer"))
		local text, sealed = assert(old.transfer_vault()), assert(old.seal_text("a short note"))
		helpers.assert_nil(text:find("device:", 1, true), "no device line travels")
		local shared = {}
		local fresh = device(shared, "b")
		fresh.load()
		local _, reason = fresh.open_transfer(text, code:sub(1, -2) .. (code:sub(-1) == "0" and "1" or "0"))
		helpers.assert_eq(reason, "check-mismatch")
		local transfer = assert(fresh.open_transfer(text, code))
		helpers.assert_eq(transfer.open_text(sealed), "a short note")
		helpers.assert_eq(fresh.state(), "absent", "opening changes nothing")
		helpers.assert_nil(shared.text)
		assert(transfer.adopt())
		helpers.assert_eq(cipher_for(fresh).decrypt(row), "typed on the old computer")
		helpers.assert_true(device({ text = shared.text }, "c").unlock_with_recovery(code), "the same code opens it again")
	end)

	it("joins a transferred vault to the one this computer already has (vault-transfer)", function()
		local old, shared = device({}, "a"), {}
		old.load()
		local old_code = assert(old.create())
		local old_row = assert(cipher_for(old).encrypt("a", 1, "old"))
		local text = assert(old.transfer_vault())
		local here, store = device(shared, "b")
		here.load()
		local code = assert(here.create())
		local own_key = here.active()
		assert(assert(here.open_transfer(text, old_code)).adopt())
		helpers.assert_eq((here.active()), own_key, "this computer keeps its own vault")
		helpers.assert_eq(cipher_for(here).decrypt(old_row), "old")
		local before = shared.text
		assert(assert(here.open_transfer(text, old_code)).adopt())
		helpers.assert_eq(shared.text, before, "a second import adds nothing")
		helpers.assert_eq(cipher_for((function() local again = device(shared, "b2", store) again.load() return again end)())
			.decrypt(old_row), "old")
		helpers.assert_true(device(shared, "d").unlock_with_recovery(code), "this computer's code still opens it")
		local locked = device(shared, "e")
		locked.load()
		local adopted, reason = assert(locked.open_transfer(text, old_code)).adopt()
		helpers.assert_nil(adopted)
		helpers.assert_eq(reason, "locked", "a locked vault is opened first")
	end)
end

--- The typed text cipher over the keyring.
local function cipher_cases()
	it("seals version 2, reads version 1 and refuses a tampered value", function()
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

	it("(vault-always) stores typed text in clear while the vault is locked", function()
		local shared = {}
		local first = device(shared, "a")
		first.load()
		first.create()
		local other = device(shared, "b")
		other.load()
		local cipher = cipher_for(other)
		helpers.assert_eq(cipher.encrypt("dev", 1, "typed"), "typed")
		helpers.assert_eq(cipher.is_enabled(), false)
	end)

	it("(vault-always) still reads its own rows when another vault took the folder", function()
		local shared = {}
		local keyring, store = device(shared, "a")
		keyring.load()
		keyring.create()
		local sealed = cipher_for(keyring).encrypt("dev", 1, "typed before")
		local elsewhere = {}
		local other = device(elsewhere, "b")
		other.load()
		local code = assert(other.create())
		shared.text = elsewhere.text
		local again = device(shared, "a2", store)
		helpers.assert_eq({ again.load() }, { "locked", "needs-recovery" })
		helpers.assert_eq(cipher_for(again).decrypt(sealed), "typed before")
		helpers.assert_true(again.unlock_with_recovery(code))
		helpers.assert_eq(cipher_for(again).decrypt(sealed), "typed before", "and after the code")
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	File = require("metrics.engine.privacy.vault_file")
	Wrap = require("metrics.engine.privacy.vault_wrap")
	Codec = require("metrics.engine.privacy.vault_codec")
	digest = require("core.crypto.engine.sha256").digest
	helpers.describe("metrics vault keyring", function()
		derivation_cases()
		opening_cases()
		refusal_cases()
		healing_cases()
		two_vault_cases()
		sealing_cases()
		transfer_cases()
		cipher_cases()
	end)
end

return M
