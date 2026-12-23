--- _shared/tests/lua/metrics/vault_codec_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Codec Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/keystats/vault_vectors.json, computed by an
--- independent implementation, on the shared vault codec for both Lua drivers:
--- HMAC-SHA256, the derived MAC key and key id, the version 2 envelope and its
--- refusals, and the recovery code with the typing it forgives.
--- ==============================================================================

local M = {}

--- Raw bytes of a hex string.
local function unhex(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- Lowercase hex of raw bytes.
local function hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

-- Set by register().
local helpers, env, Vault, digest, vectors

--- Envelopes and keys.
local function envelope_cases()
	helpers.it("runs the corpus envelope version", function()
		helpers.assert_eq(Vault.MARKER, vectors.marker)
	end)

	helpers.it("computes HMAC-SHA256 as the reference does", function()
		for _, vector in ipairs(vectors.hmac) do
			helpers.assert_eq(hex(Vault.hmac_sha256(unhex(vector.key), unhex(vector.message), digest)), vector.mac)
		end
	end)

	helpers.it("derives each key's MAC key and identifier", function()
		for _, vector in ipairs(vectors.keys) do
			local key = unhex(vector.data_key)
			helpers.assert_eq(hex(Vault.mac_key(key, digest)), vector.mac_key)
			helpers.assert_eq(Vault.key_id(key, digest), vector.key_id)
		end
	end)

	helpers.it("seals and opens every corpus envelope", function()
		for _, vector in ipairs(vectors.envelopes) do
			local mac_key = Vault.mac_key(unhex(vector.data_key), digest)
			helpers.assert_eq(Vault.wrap(vector.key_id, vector.iv_hex, vector.ciphertext_b64, mac_key, digest),
				vector.envelope)
			local fields = Vault.unwrap(vector.envelope, function(id)
				return id == vector.key_id and mac_key or nil
			end, digest)
			helpers.assert_eq(fields and fields.ciphertext_b64, vector.ciphertext_b64)
		end
	end)

	helpers.it("refuses a tampered, unknown-key or version 1 value", function()
		local vector = vectors.envelopes[1]
		local mac_key = Vault.mac_key(unhex(vector.data_key), digest)
		local function known(id) return id == vector.key_id and mac_key or nil end
		local last = vector.envelope:sub(-1)
		local _, reason = Vault.unwrap(vector.envelope:sub(1, -2) .. (last == "0" and "1" or "0"), known, digest)
		helpers.assert_eq(reason, "mac-mismatch", "a changed MAC is refused")
		local body_changed = vector.envelope:gsub(vector.iv_hex, ("0"):rep(32), 1)
		_, reason = Vault.unwrap(body_changed, known, digest)
		helpers.assert_eq(reason, "mac-mismatch", "a changed IV is refused")
		_, reason = Vault.unwrap(vector.envelope, function() return nil end, digest)
		helpers.assert_eq(reason, "unknown-key")
		_, reason = Vault.unwrap("ergopti-enc-v1:00:AA==", known, digest)
		helpers.assert_eq(reason, "not-envelope")
	end)
end

--- Real values and files with the driver's own AES.
local function file_cases()
	helpers.it("seals and opens real values with the driver's own AES", function()
		for _, vector in ipairs(vectors.sealed) do
			local key = unhex(vector.data_key)
			local mac_key = Vault.mac_key(key, digest)
			local fields = assert(Vault.unwrap(vector.envelope, function() return mac_key end, digest))
			helpers.assert_eq(env.aes.decrypt(vector.data_key, fields.iv_hex, fields.ciphertext_b64), vector.plaintext)
			helpers.assert_eq(Vault.wrap(Vault.key_id(key, digest), vector.iv_hex,
				env.aes.encrypt(vector.data_key, vector.iv_hex, vector.plaintext), mac_key, digest), vector.envelope)
		end
	end)

	helpers.it("opens the corpus vault file with its code and with its device key", function()
		local Keyring = require("metrics.engine.privacy.vault_keyring")
		local file = vectors.vault_file
		for _, device_key in ipairs({ unhex(file.device_key), ("n"):rep(32) }) do
			local text, copy = file.text, nil
			local keyring = Keyring.new({
				digest = digest, random = function(count) return ("r"):rep(count) end,
				aes_encrypt = env.aes.encrypt, aes_decrypt = env.aes.decrypt,
				store_get = function() return device_key end,
				store_put = function() error("the device key exists") end,
				read_file = function() return text end,
				write_file = function(value) text = value return true end,
				read_copy = function() return copy end,
				write_copy = function(value) copy = value return true end,
				warn = error,
			})
			if keyring.load() == "locked" then
				helpers.assert_true(keyring.unlock_with_recovery(file.recovery_code))
			end
			helpers.assert_eq((keyring.active()), file.folder_key)
			helpers.assert_eq(keyring.key_hex_for(Vault.key_id(unhex(file.former_key), digest)), file.former_key)
		end
	end)

	helpers.it("opens the corpus transfer file with its recovery code (vault-transfer)", function()
		local Keyring = require("metrics.engine.privacy.vault_keyring")
		local Transfer = require("metrics.engine.transfer.transfer_file")
		local file = env.decode_base64(vectors.transfer.file_base64)
		local head = assert(Transfer.parse_header(file:sub(1, Transfer.MAX_HEADER_BYTES)))
		local nothing = function() return nil end
		local keyring = Keyring.new({
			digest = digest, random = function(count) return ("r"):rep(count) end,
			aes_encrypt = env.aes.encrypt, aes_decrypt = env.aes.decrypt,
			store_get = nothing, store_put = nothing, read_file = nothing, write_file = nothing,
			read_copy = nothing, write_copy = nothing, warn = error,
		})
		local opened = assert(keyring.open_transfer(head.vault_text, vectors.transfer.recovery_code))
		local note = assert(Transfer.parse_note(opened.open_text(head.envelope)))
		local payload = file:sub(head.size + 1)
		helpers.assert_eq(note.bytes, #payload)
		helpers.assert_eq(note.sha256, hex(digest(payload)))
		helpers.assert_eq(Transfer.build_header(head.vault_text, head.envelope), file:sub(1, head.size))
		for _, damaged in ipairs({ "", "x", Transfer.HEADER .. "\n", file:sub(1, head.size - 2) }) do
			helpers.assert_nil((Transfer.parse_header(damaged)))
		end
	end)
end

--- Recovery codes.
local function code_cases()
	helpers.it("formats and reads back every recovery code", function()
		for _, vector in ipairs(vectors.recovery) do
			helpers.assert_eq(Vault.recovery_code(unhex(vector.secret), digest), vector.code)
			helpers.assert_eq(hex(assert(Vault.parse_recovery_code(vector.code, digest))), vector.secret)
			helpers.assert_eq(hex(assert(Vault.parse_recovery_code(vector.typed, digest))), vector.secret,
				"case, spaces and look-alike letters are forgiven")
		end
		for _, vector in ipairs(vectors.recovery_refused) do
			local secret, reason = Vault.parse_recovery_code(vector.code, digest)
			helpers.assert_nil(secret)
			helpers.assert_eq(reason, vector.reason, vector.code)
		end
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { vectors = decoded vault_vectors.json, aes = the driver's
---   AES primitive { encrypt(key_hex, iv_hex, text) -> base64, decrypt },
---   decode_base64 = function(text) -> bytes }
function M.register(test_helpers, test_env)
	helpers = test_helpers
	env = test_env
	Vault = require("metrics.engine.privacy.vault_codec")
	digest = require("core.crypto.engine.sha256").digest
	vectors = env.vectors
	helpers.describe("metrics vault codec", function()
		envelope_cases()
		file_cases()
		code_cases()
	end)
end

return M
