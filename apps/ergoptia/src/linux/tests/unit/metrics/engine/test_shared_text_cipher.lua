--- tests/unit/metrics/engine/test_shared_text_cipher.lua

--- ==============================================================================
--- MODULE: Shared Typed-Text Cipher Policy Tests (Linux)
--- DESCRIPTION:
--- Pins the policy both drivers' text ciphers share
--- (_shared/metrics/engine/privacy/text_cipher_core.lua) with a scripted primitive: an
--- open vault seals, raw text is sealed even when it already looks like an
--- envelope, a text that cannot be sealed is stored in clear rather than lost, a
--- failed derivation is latched and not retried, an unreadable envelope reads as
--- the empty string, and a value that is not an envelope reads as itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cipher = require("metrics.engine.privacy.text_cipher_core")
local TextCrypto = require("metrics.engine.privacy.text_crypto")

local OpenVault = require("tests.lua.metrics.open_vault")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local PENDING = require("metrics.engine.privacy.vault_keyring").PENDING

local KEY = string.rep("ab", 32)

local function to_hex(text) return (text:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
local function from_hex(text) return (text:gsub("%x%x", function(p) return string.char(tonumber(p, 16)) end)) end

local VERSION_1 = TextCrypto.wrap(string.rep("0", 32), "PAYLOAD" .. to_hex("secret"))

local function build(overrides)
	local calls = { derive = 0, encrypt = 0, decrypt = 0 }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "debug", "warn", "error" }) do logger[level] = function() end end
	local ports = {
		logger = logger, log = "test.cipher",
		sha256 = function(text) return string.rep("0", 56) .. string.format("%08x", #text) end,
		derive_key = function() calls.derive = calls.derive + 1; return KEY end,
		ready = function() return true end,
		encrypt = function(_, _, plaintext) calls.encrypt = calls.encrypt + 1; return "PAYLOAD" .. to_hex(plaintext) end,
		decrypt = function(_, _, payload) calls.decrypt = calls.decrypt + 1; return from_hex(payload:sub(#"PAYLOAD" + 1)) end,
	}
	for name, value in pairs(overrides or {}) do ports[name] = value end
	return Cipher.new(ports), calls
end

helpers.describe("shared typed-text cipher policy (Linux)", function()
	helpers.it("(vault-always) stores the text as it is without a vault, and starts nothing", function()
		local cipher, calls = build()
		helpers.assert_eq(cipher.encrypt("dev", 1, "secret"), "secret")
		helpers.assert_eq(cipher.is_enabled(), false)
		helpers.assert_eq(calls.derive + calls.encrypt, 0)
	end)

	helpers.it("(vault-always) seals under an open vault, and goes on in clear when it closes", function()
		local cipher, calls = build()
		local vault = OpenVault.attach(cipher)
		local envelope = cipher.encrypt("dev", 1, "secret")
		helpers.assert_true(VaultCodec.is_envelope(envelope))
		helpers.assert_eq(cipher.decrypt(envelope), "secret")
		for _, reason in ipairs({ "needs-recovery", "malformed", "the system's key store is locked" }) do
			vault.current.state, vault.current.reason = "locked", reason
			helpers.assert_eq(cipher.encrypt("dev", 2, "secret"), "secret", "nothing is lost: " .. reason)
			helpers.assert_eq(cipher.is_waiting(), false)
		end
		vault.current.reason = PENDING
		helpers.assert_eq(cipher.is_waiting(), true, "the key store may answer in a moment")
		helpers.assert_eq(calls.derive, 0, "version 1 is never written")
	end)

	helpers.it("seals raw text that copies an envelope and leaves empty or non-string values alone", function()
		local cipher, calls = build()
		OpenVault.attach(cipher)
		local envelope = cipher.encrypt("dev", 1, "secret")
		local sealed = cipher.encrypt("dev", 2, envelope)
		helpers.assert_true(sealed ~= envelope, "raw input is never trusted as a stored envelope")
		helpers.assert_eq(cipher.decrypt(sealed), envelope)
		helpers.assert_eq(cipher.encrypt("dev", 3, ""), "")
		helpers.assert_eq(cipher.encrypt("dev", 4, 7), 7)
		helpers.assert_eq(calls.encrypt, 2)
	end)

	helpers.it("(vault-always) stores a text in clear rather than lose it when it cannot be sealed", function()
		for _, overrides in ipairs({ { encrypt = function() return nil end }, { ready = function() return false end } }) do
			local refusing = build(overrides)
			OpenVault.attach(refusing)
			helpers.assert_eq(refusing.encrypt("dev", 1, "secret"), "secret")
		end
	end)

	helpers.it("reads version 1: the key is derived once, and a failed derivation is not retried", function()
		local cipher, calls = build()
		helpers.assert_eq(cipher.decrypt(VERSION_1), "secret")
		helpers.assert_eq(cipher.decrypt(VERSION_1), "secret")
		helpers.assert_eq(calls.derive, 1)
		local counted = 0
		local latched = build({ derive_key = function() counted = counted + 1; return nil end })
		helpers.assert_eq(latched.decrypt(VERSION_1), "")
		helpers.assert_eq(latched.legacy_available(), false)
		helpers.assert_eq(counted, 1)
		latched.reset_key()
		latched.decrypt(VERSION_1)
		helpers.assert_eq(counted, 2, "reset_key clears the latch")
	end)

	helpers.it("a plain value reads as itself, an unreadable envelope as empty", function()
		helpers.assert_eq(build().decrypt("plain text"), "plain text")
		helpers.assert_eq(build().decrypt(nil), nil)
		helpers.assert_eq(build({ decrypt = function() return nil end }).decrypt(VERSION_1), "")
		helpers.assert_eq(build({ ready = function() return false end }).decrypt(VERSION_1), "")
	end)

	helpers.it("refuses a cipher built without its ports", function()
		helpers.assert_contains(tostring(helpers.assert_throws(function() Cipher.new({}) end)), "needs a logger")
	end)
end)

require("tests.lua.metrics.never_clear_contract")

require("tests.lua.metrics.transfer.text_cipher_policy_contract").register(helpers)
