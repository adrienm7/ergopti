--- _shared/metrics/engine/privacy/vault_codec.lua

--- ==============================================================================
--- MODULE: Metrics Vault Codec (Shared)
--- DESCRIPTION:
--- The pure part of the metrics vault (option « Coffre + code »): the version 2
--- envelope that names its key and carries an HMAC, the key identifiers, and
--- the recovery code shown to the user once. The AES primitive, the random
--- source and the operating system's secure store stay platform ports; this
--- module only builds and checks strings, so the three drivers can replay one
--- corpus (_shared/tests/corpus/keystats/vault_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. Version 1 envelopes derive their key from the machine id: they protect no
---    stolen disk and are lost on a reinstall. Version 2 names the random key
---    it was sealed with (key id), so a folder key, a device key and a future
---    rotated key can coexist and a reader knows which one to ask the store for.
--- 2. Encrypt-then-MAC: the HMAC-SHA256 covers the marker, the key id, the IV
---    and the ciphertext, under a MAC key derived from the data key, so a
---    tampered or truncated value is refused before any decryption runs.
--- 3. The recovery code carries 160 random bits in Crockford base32 with a
---    check group, so a mistyped code is refused locally instead of failing as
---    a wrong key; reading forgives case, spaces, dashes and the letters that
---    look like digits (O, I, L).
--- ==============================================================================

local M = {}

local Data = require("metrics.engine.privacy.vault_data")
local ENVELOPE, RECOVERY = Data.envelope, Data.recovery






-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

--- Envelope prefix of version 2. Version 1 (text_crypto.lua) stays readable.
M.MARKER = ENVELOPE.marker

--- Field separator. The fields are hex, base64 or the marker: none holds it.
M.SEPARATOR = ":"

--- Context strings that separate the keys derived from one data key.
local MAC_CONTEXT = ENVELOPE.mac_context
local KEY_ID_CONTEXT = ENVELOPE.key_id_context

--- Key identifier length, in hex characters (64 bits of a SHA-256).
M.KEY_ID_HEX_LENGTH = ENVELOPE.key_id_hex_length

--- A data key is 32 raw bytes (AES-256); a recovery code carries 20.
M.KEY_BYTES = ENVELOPE.key_bytes
M.RECOVERY_BYTES = RECOVERY.bytes

--- Crockford base32 alphabet, and the letters read as the digit they resemble.
local ALPHABET = RECOVERY.alphabet
local CONFUSABLE = { O = "0", I = "1", L = "1" }

local HMAC_BLOCK = 64





-- =============================
-- =============================
-- ======= 2/ Primitives =======
-- =============================
-- =============================

--- Lowercase hex of raw bytes.
--- @param raw string
--- @return string hex
function M.to_hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

--- Raw bytes of a hex text.
--- @param hex any
--- @return string|nil raw nil when it is not even-length hex.
function M.from_hex(hex)
	if type(hex) ~= "string" or #hex % 2 ~= 0 or hex:find("[^%x]") then return nil end
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- XORs every byte of a string with one byte value.
local function xor_pad(raw, byte)
	return (raw:gsub(".", function(ch)
		local a, b, out, bit = ch:byte(), byte, 0, 1
		for _ = 1, 8 do
			if (a % 2) ~= (b % 2) then out = out + bit end
			a, b, bit = math.floor(a / 2), math.floor(b / 2), bit * 2
		end
		return string.char(out)
	end))
end

--- Compares two strings in time independent of where they first differ.
local function same(a, b)
	if type(a) ~= "string" or type(b) ~= "string" or #a ~= #b then return false end
	local differs = 0
	for index = 1, #a do
		if a:byte(index) ~= b:byte(index) then differs = differs + 1 end
	end
	return differs == 0
end

--- HMAC-SHA256 (RFC 2104).
--- @param key string Raw key bytes.
--- @param message string Raw message bytes.
--- @param digest function sha256 digest: string -> 32 raw bytes.
--- @return string mac 32 raw bytes.
function M.hmac_sha256(key, message, digest)
	assert(type(key) == "string" and type(message) == "string", "vault_codec.hmac_sha256: key and message must be strings")
	assert(type(digest) == "function", "vault_codec.hmac_sha256: a sha256 digest port is required")
	if #key > HMAC_BLOCK then key = digest(key) end
	key = key .. string.rep("\0", HMAC_BLOCK - #key)
	return digest(xor_pad(key, 0x5c) .. digest(xor_pad(key, 0x36) .. message))
end

--- The MAC key of a data key.
--- @param data_key string 32 raw bytes.
--- @param digest function sha256 digest port.
--- @return string mac_key 32 raw bytes.
function M.mac_key(data_key, digest)
	assert(type(data_key) == "string" and #data_key == M.KEY_BYTES, "vault_codec.mac_key: a data key is 32 bytes")
	return M.hmac_sha256(data_key, MAC_CONTEXT, digest)
end

--- The identifier a data key is stored and named under. It reveals 64 bits of
--- a keyed hash of the key, never the key.
--- @param data_key string 32 raw bytes.
--- @param digest function sha256 digest port.
--- @return string key_id 16 hex characters.
function M.key_id(data_key, digest)
	assert(type(data_key) == "string" and #data_key == M.KEY_BYTES, "vault_codec.key_id: a data key is 32 bytes")
	return M.to_hex(M.hmac_sha256(data_key, KEY_ID_CONTEXT, digest)):sub(1, M.KEY_ID_HEX_LENGTH)
end





-- ===========================
-- ===========================
-- ======= 3/ Envelope =======
-- ===========================
-- ===========================

--- Whether a stored value is a version 2 envelope (by its marker only).
--- @param value any
--- @return boolean
function M.is_envelope(value)
	return type(value) == "string" and value:sub(1, #M.MARKER + 1) == M.MARKER .. M.SEPARATOR
end

--- The four fields of a whole envelope, or nil when one is missing, cut or of
--- the wrong length. Nothing is authenticated here.
--- @param value any
--- @return string|nil key_id, string iv_hex, string ciphertext_b64, string mac_hex
function M.fields(value)
	if type(value) ~= "string" then return nil end
	local key_id, iv_hex, ciphertext_b64, mac_hex =
		value:match("^" .. M.MARKER:gsub("%-", "%%-") .. ":(%x+):(%x+):([%w+/]+=*):(%x+)$")
	if not key_id or #key_id ~= M.KEY_ID_HEX_LENGTH or #iv_hex ~= 32 or #mac_hex ~= 64 then return nil end
	return key_id, iv_hex, ciphertext_b64, mac_hex
end

--- Seals the fields of one encrypted value into its envelope.
--- @param key_id string The data key's identifier.
--- @param iv_hex string 32 hex characters.
--- @param ciphertext_b64 string The AES output, base64.
--- @param mac_key string The data key's MAC key.
--- @param digest function sha256 digest port.
--- @return string envelope
function M.wrap(key_id, iv_hex, ciphertext_b64, mac_key, digest)
	assert(type(key_id) == "string" and key_id:match("^%x+$") and #key_id == M.KEY_ID_HEX_LENGTH,
		"vault_codec.wrap: invalid key id")
	assert(type(iv_hex) == "string" and iv_hex:match("^%x+$") and #iv_hex == 32, "vault_codec.wrap: invalid IV")
	assert(type(ciphertext_b64) == "string" and ciphertext_b64:match("^[%w+/]+=*$"),
		"vault_codec.wrap: invalid ciphertext")
	local body = table.concat({ M.MARKER, key_id, iv_hex, ciphertext_b64 }, M.SEPARATOR)
	return body .. M.SEPARATOR .. M.to_hex(M.hmac_sha256(mac_key, body, digest))
end

--- Opens an envelope's fields after checking its MAC.
--- @param value string A stored value.
--- @param mac_key_for function key_id -> MAC key, or nil when the key is unknown.
--- @param digest function sha256 digest port.
--- @return table|nil fields { key_id, iv_hex, ciphertext_b64 } when the MAC holds.
--- @return string|nil reason "not-envelope", "malformed", "unknown-key" or "mac-mismatch".
function M.unwrap(value, mac_key_for, digest)
	if not M.is_envelope(value) then return nil, "not-envelope" end
	local key_id, iv_hex, ciphertext_b64, mac_hex = M.fields(value)
	if not key_id then return nil, "malformed" end
	local mac_key = mac_key_for(key_id)
	if type(mac_key) ~= "string" then return nil, "unknown-key" end
	local body = table.concat({ M.MARKER, key_id, iv_hex, ciphertext_b64 }, M.SEPARATOR)
	if not same(M.to_hex(M.hmac_sha256(mac_key, body, digest)), mac_hex:lower()) then return nil, "mac-mismatch" end
	return { key_id = key_id, iv_hex = iv_hex, ciphertext_b64 = ciphertext_b64 }
end





-- ================================
-- ================================
-- ======= 4/ Recovery code =======
-- ================================
-- ================================

--- Crockford base32 of raw bytes, most significant bit first, unpadded.
local function base32(raw)
	local out, buffer, bits = {}, 0, 0
	for index = 1, #raw do
		buffer, bits = buffer * 256 + raw:byte(index), bits + 8
		while bits >= 5 do
			bits = bits - 5
			local value = math.floor(buffer / 2 ^ bits)
			buffer = buffer - value * 2 ^ bits
			out[#out + 1] = ALPHABET:sub(value + 1, value + 1)
		end
	end
	if bits > 0 then
		local value = buffer * 2 ^ (5 - bits)
		out[#out + 1] = ALPHABET:sub(value + 1, value + 1)
	end
	return table.concat(out)
end

--- Raw bytes of exactly `length` bytes back from Crockford base32.
local function unbase32(text, length)
	local out, buffer, bits = {}, 0, 0
	for index = 1, #text do
		local position = ALPHABET:find(text:sub(index, index), 1, true)
		if not position then return nil end
		buffer, bits = buffer * 32 + (position - 1), bits + 5
		if bits >= 8 then
			bits = bits - 8
			local value = math.floor(buffer / 2 ^ bits)
			buffer = buffer - value * 2 ^ bits
			out[#out + 1] = string.char(value)
		end
	end
	if #out ~= length or buffer ~= 0 then return nil end
	return table.concat(out)
end

--- The check group of a recovery secret: 20 bits of its SHA-256.
local function check_group(secret, digest)
	return base32(digest(RECOVERY.check_context .. secret):sub(1, 3)):sub(1, 4)
end

--- Formats a recovery secret as the code the user writes down.
--- @param secret string 20 raw random bytes.
--- @param digest function sha256 digest port.
--- @return string code Nine groups of four characters joined by dashes.
function M.recovery_code(secret, digest)
	assert(type(secret) == "string" and #secret == M.RECOVERY_BYTES, "vault_codec.recovery_code: a secret is 20 bytes")
	local text = base32(secret) .. check_group(secret, digest)
	local groups = {}
	for index = 1, #text, 4 do groups[#groups + 1] = text:sub(index, index + 3) end
	return table.concat(groups, "-")
end

--- Reads a recovery code as typed back.
--- @param code string What the user typed.
--- @param digest function sha256 digest port.
--- @return string|nil secret 20 raw bytes.
--- @return string|nil reason "malformed" or "check-mismatch".
function M.parse_recovery_code(code, digest)
	if type(code) ~= "string" then return nil, "malformed" end
	local text = code:upper():gsub("[%s%-]", ""):gsub("[OIL]", CONFUSABLE)
	if #text ~= 36 then return nil, "malformed" end
	local secret = unbase32(text:sub(1, 32), M.RECOVERY_BYTES)
	if not secret then return nil, "malformed" end
	if not same(check_group(secret, digest), text:sub(33, 36)) then return nil, "check-mismatch" end
	return secret
end

return M
