--- clipboard/adapters/history_cipher.lua

--- ==============================================================================
--- MODULE: Clipboard History Cipher (Linux)
--- DESCRIPTION:
--- Seals the copies and the copied pictures: AES-256 in CBC mode, then an
--- HMAC-SHA256 of what was encrypted, both by the system's OpenSSL
--- (core/network/engine), as the metrics vault does.
---
--- FEATURES & RATIONALE:
--- 1. Two keys derived from the one the key store holds: one encrypts, one
---    proves. What the proof refuses is never decrypted.
--- 2. A new random start for each text and each block of a picture.
--- 3. A picture is sealed block by block, so a heavy one never holds the loop that
---    reads the keyboard; the proof covers its number, every block and their order.
--- ==============================================================================

local M = {}

local Aes = require("core.network.engine.openssl_cipher")
local Digest = require("core.network.engine.openssl_digest")
local Codec = require("metrics.engine.privacy.vault_codec")
local VaultData = require("metrics.engine.privacy.vault_data")

local IV_BYTES, MAC_BYTES = VaultData.envelope.iv_bytes, VaultData.envelope.mac_bytes
-- One block of a picture takes a few milliseconds.
local PICTURE_BLOCK_BYTES = VaultData.transfer.slice_bytes
-- An encrypted block: its start, its bytes and the padding CBC always adds.
local SEALED_PICTURE_BLOCK_BYTES = IV_BYTES + PICTURE_BLOCK_BYTES + IV_BYTES
-- The first bytes of a picture's file, so that a later format can be told apart.
local PICTURE_HEADER = require("core.text._generated.identifiers").clipboard_history.picture_format .. "\n"

--- Whether the system's library offers what the cipher needs.
--- @return boolean
function M.available()
	return Aes.available == true and Digest.available == true and Digest.streaming == true
end

--- Random bytes of the system.
--- @param count integer
--- @return string|nil
function M.random_bytes(count)
	local source = io.open("/dev/urandom", "rb")
	if not source then return nil end
	local bytes = source:read(count)
	source:close()
	return type(bytes) == "string" and #bytes == count and bytes or nil
end

--- SHA-256 as raw bytes; a refusal of the library is an error, never an empty digest.
local function sha256(bytes)
	return Codec.from_hex(assert(Digest.sha256(bytes)))
end

--- Compares two proofs in a time that says nothing of where they differ.
local function same(a, b)
	if #a ~= #b then return false end
	local difference = 0
	for index = 1, #a do difference = difference + math.abs(a:byte(index) - b:byte(index)) end
	return difference == 0
end

--- Encrypts bytes after a new random start.
local function encrypt(key_hex, bytes)
	local iv = assert(M.random_bytes(IV_BYTES), "no random bytes")
	return iv .. assert(Aes.encrypt(key_hex, Codec.to_hex(iv), bytes))
end

--- Opens the cipher of one key.
--- @param key string 32 raw bytes.
--- @return table cipher { seal(text) -> line, open(line) -> text|nil,
---   sealing(id, bytes) and opening(id, sealed) -> see below }
function M.new(key)
	local key_hex = Codec.to_hex(Codec.hmac_sha256(key, VaultData.clipboard.encryption_context, sha256))
	local proof_key = Codec.hmac_sha256(key, VaultData.clipboard.proof_context, sha256)
	local function proof(bytes) return Codec.hmac_sha256(proof_key, bytes, sha256) end
	local cipher = {}

	--- Seals a text on one line.
	function cipher.seal(text)
		local sealed = encrypt(key_hex, text)
		return assert(Aes.encode_base64(sealed .. proof(sealed)))
	end

	--- Opens a line; nil when it was not sealed with this key, or was changed.
	function cipher.open(line)
		local bytes = Aes.decode_base64(line)
		if not bytes or #bytes <= IV_BYTES + MAC_BYTES then return nil end
		local sealed = bytes:sub(1, -MAC_BYTES - 1)
		if not same(proof(sealed), bytes:sub(-MAC_BYTES)) then return nil end
		return (Aes.decrypt(key_hex, Codec.to_hex(sealed:sub(1, IV_BYTES)), sealed:sub(IV_BYTES + 1)))
	end

	--- The proof of a picture: its number, and a digest of its encrypted blocks.
	local function picture_proof(id, stream)
		return proof(PICTURE_HEADER .. id .. "\n" .. assert(stream.digest()))
	end

	--- Seals a picture a block at a time.
	--- @param id number
	--- @param bytes string
	--- @return function step Each call returns the next piece of the file; nil at the end.
	function cipher.sealing(id, bytes)
		local stream, from, ended = assert(Digest.stream()), 0, false
		return function()
			if from == 0 then
				from = 1
				return PICTURE_HEADER
			end
			if from <= #bytes then
				local piece = encrypt(key_hex, bytes:sub(from, from + PICTURE_BLOCK_BYTES - 1))
				from = from + PICTURE_BLOCK_BYTES
				assert(stream.update(piece))
				return piece
			end
			if ended then return nil end
			ended = true
			return picture_proof(id, stream)
		end
	end

	--- Opens a picture a block at a time: the proof first, over the whole file.
	--- @param id number
	--- @param sealed string The file's bytes.
	--- @return function step Each call works on one block: true while some is left,
	---   then the picture's bytes, or nil when the file was not sealed so.
	function cipher.opening(id, sealed)
		local first, last = #PICTURE_HEADER + 1, #sealed - MAC_BYTES
		local at, stream, proven, parts = first, assert(Digest.stream()), false, {}
		if sealed:sub(1, #PICTURE_HEADER) ~= PICTURE_HEADER or last < first then return function() return nil end end
		return function()
			if at > last and not proven then
				if not same(picture_proof(id, stream), sealed:sub(last + 1)) then return nil end
				proven, at = true, first
				return true
			end
			if at > last then return table.concat(parts) end
			local piece = sealed:sub(at, math.min(at + SEALED_PICTURE_BLOCK_BYTES - 1, last))
			at = at + SEALED_PICTURE_BLOCK_BYTES
			if not proven then return assert(stream.update(piece)) end
			local opened = Aes.decrypt(key_hex, Codec.to_hex(piece:sub(1, IV_BYTES)), piece:sub(IV_BYTES + 1))
			if not opened then return nil end
			parts[#parts + 1] = opened
			return true
		end
	end

	return cipher
end

return M
