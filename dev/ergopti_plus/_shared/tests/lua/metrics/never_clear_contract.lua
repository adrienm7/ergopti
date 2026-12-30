--- _shared/tests/lua/metrics/never_clear_contract.lua

--- ==============================================================================
--- MODULE: Never In Clear Contract
--- DESCRIPTION:
--- Whoever had turned encryption on before the metrics vault existed never ends up
--- in clear (orchestrator's rule of 2026-12-24): while the vault cannot open, what
--- they type is sealed under the former key, and without that key the driver keeps
--- its rows. Both Lua drivers run it over the shared cipher with a scripted
--- primitive.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cipher = require("metrics.engine.privacy.text_cipher_core")
local Journal = require("metrics.engine.journal.seal")
local OpenVault = require("tests.lua.metrics.open_vault")
local Plan = require("metrics.engine.privacy.text_migration_core")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

local SECRET = "secret"

--- A cipher over a primitive that reverses the text, its vault locked.
--- @param key string|nil The former key; nil when this computer has none.
local function build(key)
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "debug", "warn", "error" }) do logger[level] = function() end end
	local cipher = Cipher.new({
		logger = logger, log = "test.cipher",
		sha256 = function(text) return ("0"):rep(56) .. string.format("%08x", #text) end,
		derive_key = function() return key end, ready = function() return true end,
		encrypt = function(_, _, plaintext) return "P" .. plaintext:reverse() end,
		decrypt = function(_, _, payload) return (payload:sub(2):reverse()) end,
	})
	local vault = OpenVault.attach(cipher).current
	vault.state, vault.reason = "locked", "the key store is not there"
	return cipher, vault
end

local function journal(cipher)
	return Journal.seal({ type = "typing", text = SECRET }, { cipher = cipher, encode = tostring, iv_id = tostring })
end

helpers.describe("typed text that may never be written in clear (never-clear)", function()
	helpers.it("(never-clear) is sealed under the former key until the vault opens", function()
		local cipher, vault = build(("ab"):rep(32))
		helpers.assert_eq(cipher.encrypt("dev", 1, SECRET), SECRET, "nobody asked for it")
		cipher.set_never_clear(true)
		helpers.assert_eq(cipher.is_enabled(), false, "the vault is still closed: the ledger waits for its pass")
		helpers.assert_true(cipher.is_sealing())
		helpers.assert_eq(cipher.is_waiting(), false, "the statistics go on")
		local stored, again = cipher.encrypt("dev", 1, SECRET), cipher.encrypt("dev", 1, SECRET)
		helpers.assert_true(TextCrypto.unwrap(stored) ~= nil)
		helpers.assert_true(stored ~= again, "each value has its own random IV")
		helpers.assert_eq(cipher.decrypt(stored), SECRET)
		helpers.assert_true(Plan.needs_seal(stored), "the vault seals it again once it opens")
		helpers.assert_true(TextCrypto.unwrap(journal(cipher).text) ~= nil, "the journal too")
		vault.state = "unlocked"
		helpers.assert_true(VaultCodec.is_envelope(cipher.encrypt("dev", 1, SECRET)))
	end)

	helpers.it("(never-clear) waits in memory when nothing can seal it, even for the last write", function()
		local cipher, vault = build(nil)
		helpers.assert_eq(cipher.is_waiting(), false)
		cipher.set_never_clear(true)
		helpers.assert_true(cipher.is_waiting())
		helpers.assert_true(cipher.is_waiting(true), "a stopping driver writes no clear text either")
		helpers.assert_nil(cipher.encrypt("dev", 1, SECRET))
		vault.state = "unlocked"
		helpers.assert_eq(cipher.is_waiting(true), false)
	end)
end)
