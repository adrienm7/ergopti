--- clipboard/engine/history_cipher.lua

--- ==============================================================================
--- MODULE: Clipboard History Cipher (macOS)
--- DESCRIPTION:
--- Encrypts one line of the clipboard history at a time, in the envelope of the
--- metrics vault: AES-256-CBC then HMAC-SHA256, both checked against the same
--- corpus on every system.
---
--- FEATURES & RATIONALE:
--- 1. In this process: a line is short, and starting a program per copy would
---    cost more than encrypting it. The longest text of the usual settings
---    (100,000 characters) takes some tens of milliseconds, a second after the
---    copy, never while a key is handled.
--- 2. The signature is checked before anything is decrypted.
--- ==============================================================================

local M = {}

local Aes = require("core.crypto.aes_cbc")
local Codec = require("metrics.engine.privacy.vault_codec")
local Crypto = require("core.crypto.crypto")
local Random = require("core.crypto.engine.random_source")

local INITIAL_BYTES = require("metrics.engine.privacy.vault_data").envelope.iv_bytes

--- SHA-256 of raw bytes.
--- @param bytes string
--- @return string digest 32 raw bytes.
function M.digest(bytes)
	local raw = Codec.from_hex(Crypto.sha256_bytes(bytes))
	if not raw or #raw ~= Codec.KEY_BYTES then error("the system gave no SHA-256 digest", 0) end
	return raw
end

--- The cipher of a key.
--- @param key string 32 raw bytes.
--- @return table cipher { seal(text) -> line, open(line) -> text|nil }
function M.new(key)
	local key_hex, mac_key, key_id = Codec.to_hex(key), Codec.mac_key(key, M.digest), Codec.key_id(key, M.digest)
	return {
		seal = function(text)
			local iv = Codec.to_hex(assert(Random.bytes(INITIAL_BYTES), "no random bytes for the clipboard history"))
			return Codec.wrap(key_id, iv, assert(Aes.encrypt(key_hex, iv, text)), mac_key, M.digest)
		end,
		open = function(line)
			local fields = Codec.unwrap(line, function(id) return id == key_id and mac_key or nil end, M.digest)
			return fields and Aes.decrypt(key_hex, fields.iv_hex, fields.ciphertext_b64) or nil
		end,
	}
end

return M
