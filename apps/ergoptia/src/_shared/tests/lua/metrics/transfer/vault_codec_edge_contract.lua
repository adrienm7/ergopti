--- _shared/tests/lua/metrics/transfer/vault_codec_edge_contract.lua

--- ==============================================================================
--- MODULE: Vault Codec Edge Contract
--- DESCRIPTION:
--- What the codec refuses beyond the shared vectors: values of the wrong kind or
--- length, an envelope altered at its first MAC character, a recovery code with
--- a character that is no digit of its alphabet.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")

--- A stand-in digest: 32 bytes that differ with their input.
local function digest(bytes)
	local sum, out = #bytes, {}
	for index = 1, #bytes do sum = (sum * 31 + bytes:byte(index)) % 2147483647 end
	for index = 1, 32 do out[index] = string.char((math.floor(sum / (index % 24 + 1)) + index) % 256) end
	return table.concat(out)
end

local KEY_ID = string.rep("0f", 8)
local IV = string.rep("cd", 16)
local MAC_KEY = string.rep("k", 32)
local SECRET = string.rep("\1", 20)

local function refused(helpers, why, operation, ...)
	local ok, failure = pcall(operation, ...)
	helpers.assert_eq(ok, false, why)
	helpers.assert_contains(tostring(failure), why)
end

local function other_character(c) return c == "0" and "1" or "0" end

--- How the codec reads and derives what it is given.
local function reading_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_codec: edges", function()
		helpers.it("reads bytes only from whole hex", function()
			helpers.assert_eq(Codec.from_hex("6869"), "hi")
			for _, bad in ipairs({ "6", "zz", "68 9", 12, {} }) do helpers.assert_nil(Codec.from_hex(bad), tostring(bad)) end
			helpers.assert_nil(Codec.from_hex(nil))
		end)

		helpers.it("hashes a key only when it is longer than one block", function()
			local function calls(length)
				local count = 0
				Codec.hmac_sha256(string.rep("k", length), "m", function(bytes) count = count + 1 return digest(bytes) end)
				return count
			end
			helpers.assert_eq({ calls(64), calls(65) }, { 2, 3 })
		end)

		helpers.it("says which argument it refuses", function()
			local bytes = "vault_codec.hmac_sha256: key and message must be strings"
			refused(helpers, bytes, Codec.hmac_sha256, 1, "m", digest)
			refused(helpers, bytes, Codec.hmac_sha256, "k", 1, digest)
			refused(helpers, "a sha256 digest port is required", Codec.hmac_sha256, "k", "m", "digest")
			for _, operation in ipairs({ { Codec.mac_key, "mac_key" }, { Codec.key_id, "key_id" } }) do
				for _, key in ipairs({ string.rep("k", 31), 32 }) do
					refused(helpers, "vault_codec." .. operation[2] .. ": a data key is 32 bytes", operation[1], key, digest)
				end
			end
			for _, id in ipairs({ 12, "xy" .. KEY_ID:sub(3), KEY_ID:sub(2) }) do
				refused(helpers, "vault_codec.wrap: invalid key id", Codec.wrap, id, IV, "AAAA", MAC_KEY, digest)
			end
			for _, iv in ipairs({ 12, "xy" .. IV:sub(3), IV:sub(2) }) do
				refused(helpers, "vault_codec.wrap: invalid IV", Codec.wrap, KEY_ID, iv, "AAAA", MAC_KEY, digest)
			end
			refused(helpers, "vault_codec.wrap: invalid ciphertext", Codec.wrap, KEY_ID, IV, "!", MAC_KEY, digest)
			for _, secret in ipairs({ string.rep("s", 19), 20 }) do
				refused(helpers, "a secret is 20 bytes", Codec.recovery_code, secret, digest)
			end
		end)
	end)
end

--- How the codec refuses what was altered.
local function refusal_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_codec: edges", function()
		helpers.it("takes the four fields only of a whole envelope", function()
			local envelope = Codec.wrap(KEY_ID, IV, "AAAA", MAC_KEY, digest)
			local mac = envelope:sub(-64)
			helpers.assert_eq({ Codec.fields(envelope) }, { KEY_ID, IV, "AAAA", mac })
			local function built(id, iv, tag) return table.concat({ Codec.MARKER, id, iv, "AAAA", tag }, ":") end
			for _, bad in ipairs({ "x" .. envelope, built(KEY_ID:sub(2), IV, mac), built(KEY_ID, IV:sub(2), mac),
				built(KEY_ID, IV, mac:sub(2)), 12 }) do
				helpers.assert_nil(Codec.fields(bad), tostring(bad))
			end
		end)

		helpers.it("refuses a MAC that differs in its first character", function()
			local envelope = Codec.wrap(KEY_ID, IV, "AAAA", MAC_KEY, digest)
			local first = #envelope - 63
			local altered = envelope:sub(1, first - 1) .. other_character(envelope:sub(first, first)) .. envelope:sub(first + 1)
			local fields, reason = Codec.unwrap(altered, function() return MAC_KEY end, digest)
			helpers.assert_nil(fields)
			helpers.assert_eq(reason, "mac-mismatch")
		end)

		helpers.it("reads back its own code, and no character outside the alphabet", function()
			local code = Codec.recovery_code(SECRET, digest)
			helpers.assert_eq(Codec.parse_recovery_code(code, digest), SECRET)
			local at = assert(code:find("0", 1, true), "this secret's code holds a zero")
			for _, odd in ipairs({ ".", "%", "U" }) do
				local secret, reason = Codec.parse_recovery_code(code:sub(1, at - 1) .. odd .. code:sub(at + 1), digest)
				helpers.assert_nil(secret, odd)
				helpers.assert_eq(reason, "malformed", odd)
			end
			for _, typed in ipairs({ "i", "L" }) do
				helpers.assert_eq(Codec.parse_recovery_code((code:gsub("1", typed)), digest), SECRET, typed)
			end
			helpers.assert_eq({ Codec.parse_recovery_code(12, digest) }, { nil, "malformed" })
		end)

		helpers.it("authenticates nothing with a digest that gives no bytes", function()
			local function silent() return "" end
			local envelope = Codec.wrap(KEY_ID, IV, "AAAA", MAC_KEY, digest)
			helpers.assert_eq({ Codec.unwrap(envelope, function() return MAC_KEY end, silent) }, { nil, "mac-mismatch" })
			helpers.assert_eq({ Codec.parse_recovery_code(Codec.recovery_code(SECRET, digest), silent) },
				{ nil, "check-mismatch" })
		end)

		helpers.it("refuses a code whose check group starts wrong", function()
			local code = Codec.recovery_code(SECRET, digest)
			local at = #code - 3
			local altered = code:sub(1, at - 1) .. other_character(code:sub(at, at)) .. code:sub(at + 1)
			helpers.assert_eq({ Codec.parse_recovery_code(altered, digest) }, { nil, "check-mismatch" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	reading_cases(helpers)
	refusal_cases(helpers)
end

return M
