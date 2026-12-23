--- _shared/metrics/engine/privacy/vault_wrap.lua

--- ==============================================================================
--- MODULE: Metrics Vault Key Wrapping (Shared)
--- DESCRIPTION:
--- Wraps the folder key of the metrics vault under another key and opens it again:
--- under the key of a recovery code, under a device's own key, and under the
--- folder key that replaced it. Pure over the ports of vault_keyring.lua.
---
--- FEATURES & RATIONALE:
--- 1. The recovery code carries 160 random bits, so its wrapping key needs no
---    slow derivation to resist guessing; PBKDF2-HMAC-SHA256 with a modest,
---    stored count only separates it from any other use of the secret and lets
---    a later version raise the count without losing old files.
--- 2. Every wrapped copy is a version 2 envelope (vault_codec.lua) under its
---    wrapping key, so a tampered file is refused by its MAC before the AES
---    port runs, and the unwrapped folder key must also match the key id the
---    file names: a wrong recovery code can never yield a wrong key.
--- 3. The folder key is wrapped as its 64 hex characters, never as raw bytes,
---    so every AES port (native EVP, openssl over stdin, CNG) carries text.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("metrics.engine.privacy.vault_data")
local File = require("metrics.engine.privacy.vault_file")

--- PBKDF2 count of a new recovery wrapping (see FEATURES & RATIONALE 1).
M.RECOVERY_ITERATIONS = Data.recovery.iterations

--- Context string of the key that seals former folder keys, so a folder key
--- never seals a key directly.
local FORMER_CONTEXT = Data.file.former_context

--- Bytes of an AES block, the length of an IV.
local IV_BYTES = Data.envelope.iv_bytes

local HEX_KEY_LENGTH = Codec.KEY_BYTES * 2





-- =============================
-- =============================
-- ======= 1/ Primitives =======
-- =============================
-- =============================

--- Raw bytes of the random port, or nil when it gave less.
--- @return string|nil raw
function M.random_bytes(ports, count)
	local raw = ports.random(count)
	if type(raw) ~= "string" or #raw ~= count then return nil end
	return raw
end

--- A fresh random IV for one value.
--- @return string|nil iv_hex 32 hex characters, nil when the random source failed.
function M.random_iv(ports)
	local iv = M.random_bytes(ports, IV_BYTES)
	return iv and Codec.to_hex(iv)
end

local function xor_bytes(a, b)
	local out = {}
	for index = 1, #a do
		local x, y, value, bit = a:byte(index), b:byte(index), 0, 1
		for _ = 1, 8 do
			if (x % 2) ~= (y % 2) then value = value + bit end
			x, y, bit = math.floor(x / 2), math.floor(y / 2), bit * 2
		end
		out[index] = string.char(value)
	end
	return table.concat(out)
end

--- PBKDF2-HMAC-SHA256 producing one 32-byte block (RFC 8018).
--- @param secret string Raw password bytes.
--- @param salt string Raw salt bytes.
--- @param iterations integer At least 1.
--- @param digest function sha256 digest port.
--- @return string key 32 raw bytes.
function M.pbkdf2_sha256(secret, salt, iterations, digest)
	assert(type(secret) == "string" and type(salt) == "string", "vault_wrap.pbkdf2_sha256: secret and salt are strings")
	assert(type(iterations) == "number" and iterations % 1 == 0 and iterations >= 1,
		"vault_wrap.pbkdf2_sha256: the count is a positive integer")
	-- The HMAC key is fixed across the iterations, so its padded blocks are
	-- built once: rebuilding them per iteration would triple the cost.
	local key = #secret > 64 and digest(secret) or secret
	key = key .. string.rep("\0", 64 - #key)
	local inner, outer = xor_bytes(key, string.rep("\54", 64)), xor_bytes(key, string.rep("\92", 64))
	local function mac(message) return digest(outer .. digest(inner .. message)) end
	local block = mac(salt .. "\0\0\0\1")
	local result = block
	for _ = 2, iterations do
		block = mac(block)
		result = xor_bytes(result, block)
	end
	return result
end





-- ===========================
-- ===========================
-- ======= 2/ Wrapping =======
-- ===========================
-- ===========================

--- Seals a text under a raw key as one version 2 envelope.
--- @return string|nil envelope, string|nil reason
function M.seal_text(ports, key, text)
	local iv = M.random_iv(ports)
	if not iv then return nil, "random-failed" end
	local payload = ports.aes_encrypt(Codec.to_hex(key), iv, text)
	if type(payload) ~= "string" or payload == "" then return nil, "encrypt-failed" end
	return Codec.wrap(Codec.key_id(key, ports.digest), iv, payload, Codec.mac_key(key, ports.digest), ports.digest)
end

--- Opens what seal_text() sealed under the same key.
--- @return string|nil text, string|nil reason
function M.open_text(ports, key, envelope)
	local key_id, mac_key = Codec.key_id(key, ports.digest), Codec.mac_key(key, ports.digest)
	local fields, reason = Codec.unwrap(envelope, function(id) return id == key_id and mac_key or nil end, ports.digest)
	if not fields then return nil, reason end
	local plain = ports.aes_decrypt(Codec.to_hex(key), fields.iv_hex, fields.ciphertext_b64)
	if type(plain) ~= "string" then return nil, "decrypt-failed" end
	return plain
end

--- Wraps a folder key under a wrapping key.
--- @return string|nil envelope, string|nil reason
function M.seal_key(ports, wrap_key, folder_key)
	return M.seal_text(ports, wrap_key, Codec.to_hex(folder_key))
end

--- Opens one wrapped copy of the folder key `folder_id` names.
--- @return string|nil folder_key 32 raw bytes, string|nil reason
function M.open_key(ports, wrap_key, envelope, folder_id)
	local plain, reason = M.open_text(ports, wrap_key, envelope)
	if not plain then return nil, reason end
	local folder_key = #plain == HEX_KEY_LENGTH and Codec.from_hex(plain) or nil
	if not folder_key then return nil, "decrypt-failed" end
	if Codec.key_id(folder_key, ports.digest) ~= folder_id then return nil, "key-mismatch" end
	return folder_key
end

--- The key that seals former folder keys under the current one.
function M.former_key(ports, folder_key)
	return Codec.hmac_sha256(folder_key, FORMER_CONTEXT, ports.digest)
end





-- ================================
-- ================================
-- ======= 3/ Recovery code =======
-- ================================
-- ================================

--- Wraps the folder key under a fresh recovery secret.
--- @return table|nil recovery { salt, iterations, envelope } of vault_file.lua.
--- @return string code The code to show once, or the reason of a refusal.
function M.new_recovery(ports, folder_key)
	local secret, salt = M.random_bytes(ports, Codec.RECOVERY_BYTES), M.random_bytes(ports, File.SALT_BYTES)
	if not secret or not salt then return nil, "random-failed" end
	local wrap_key = M.pbkdf2_sha256(secret, salt, M.RECOVERY_ITERATIONS, ports.digest)
	local envelope, reason = M.seal_key(ports, wrap_key, folder_key)
	if not envelope then return nil, reason end
	return { salt = Codec.to_hex(salt), iterations = M.RECOVERY_ITERATIONS, envelope = envelope },
		Codec.recovery_code(secret, ports.digest)
end

--- The folder key of a parsed file, opened with a recovery code.
--- @param code string As typed by the user.
--- @return string|nil folder_key, string|nil reason "malformed", "check-mismatch", "wrong-code", …
function M.recover(ports, file, code)
	local secret, code_reason = Codec.parse_recovery_code(code, ports.digest)
	if not secret then return nil, code_reason end
	local wrap_key = M.pbkdf2_sha256(secret, Codec.from_hex(file.recovery.salt), file.recovery.iterations, ports.digest)
	local key, reason = M.open_key(ports, wrap_key, file.recovery.envelope, file.folder_id)
	if not key then return nil, reason == "unknown-key" and "wrong-code" or reason end
	return key
end

return M
