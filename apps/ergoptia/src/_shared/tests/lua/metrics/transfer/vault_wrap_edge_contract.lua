--- _shared/tests/lua/metrics/transfer/vault_wrap_edge_contract.lua

--- ==============================================================================
--- MODULE: Vault Key Wrapping Edge Contract
--- DESCRIPTION:
--- The derivation at its block boundary and its argument checks, and the reason
--- given by each step of a wrapping that fails.
--- ==============================================================================

local M = {}

local Wrap = require("metrics.engine.privacy.vault_wrap")
local Codec = require("metrics.engine.privacy.vault_codec")

local KEY, FOLDER = string.rep("w", 32), string.rep("f", 32)

local function ports(over)
	local result = {
		digest = require("core.crypto.engine.sha256").digest,
		random = function(count) return string.rep("r", count) end,
		aes_encrypt = function(_, _, text) return "A" .. Codec.to_hex(text) end,
		aes_decrypt = function(_, _, payload) return Codec.from_hex(payload:sub(2)) end,
	}
	for name, port in pairs(over or {}) do result[name] = port end
	return result
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local digest = ports().digest

	helpers.describe("metrics.engine.privacy.vault_wrap: derivation", function()
		-- One iteration is one HMAC of the salt and the block number (RFC 8018).
		helpers.it("is HMAC-SHA256 for a secret of any length around the block size", function()
			for _, length in ipairs({ 0, 63, 64, 65, 200 }) do
				local secret = string.rep("s", length)
				helpers.assert_eq(Codec.to_hex(Wrap.pbkdf2_sha256(secret, "salt", 1, digest)),
					Codec.to_hex(Codec.hmac_sha256(secret, "salt\0\0\0\1", digest)), tostring(length))
			end
		end)

		helpers.it("hashes a secret only past one block", function()
			local function lengths(length)
				local seen = {}
				Wrap.pbkdf2_sha256(string.rep("s", length), "salt", 1, function(bytes)
					seen[#seen + 1] = #bytes
					return digest(bytes)
				end)
				return #seen
			end
			helpers.assert_eq({ lengths(64), lengths(65) }, { 2, 3 })
		end)

		helpers.it("takes texts and a positive whole count", function()
			local function refused(why, ...)
				local ok, failure = pcall(Wrap.pbkdf2_sha256, ...)
				helpers.assert_eq(ok, false, why)
				helpers.assert_contains(tostring(failure), why)
			end
			refused("secret and salt are strings", 1, "salt", 1, digest)
			refused("secret and salt are strings", "s", 1, 1, digest)
			for _, count in ipairs({ 0, -1, 1.5, "2" }) do
				refused("the count is a positive integer", "s", "salt", count, digest)
			end
		end)
	end)

	helpers.describe("metrics.engine.privacy.vault_wrap: refusals", function()
		helpers.it("says which step of a wrapping failed", function()
			local function no_random() return nil end
			helpers.assert_eq({ Wrap.seal_key(ports({ random = no_random }), KEY, FOLDER) }, { nil, "random-failed" })
			helpers.assert_eq({ Wrap.new_recovery(ports({ random = no_random }), FOLDER) }, { nil, "random-failed" })
			for _, failing in ipairs({ 1, 2 }) do
				local calls = 0
				local given = ports({ random = function(count)
					calls = calls + 1
					if calls == failing then return nil end
					return string.rep("r", count)
				end })
				helpers.assert_eq({ Wrap.new_recovery(given, FOLDER) }, { nil, "random-failed" }, failing)
			end
			helpers.assert_eq({ Wrap.new_recovery(ports({ aes_encrypt = no_random }), FOLDER) }, { nil, "encrypt-failed" })
		end)

		helpers.it("says why a wrapped key does not open", function()
			local good = assert(Wrap.seal_key(ports(), KEY, FOLDER))
			local id = Codec.key_id(FOLDER, digest)
			helpers.assert_eq(Wrap.open_key(ports(), KEY, good, id), FOLDER)
			local function opened(given, envelope, folder) return { Wrap.open_key(given, KEY, envelope or good, folder or id) } end
			helpers.assert_eq(opened(ports({ aes_decrypt = function() return nil end })), { nil, "decrypt-failed" })
			for _, plain in ipairs({ "ab", string.rep("z", 64) }) do
				helpers.assert_eq(opened(ports({ aes_decrypt = function() return plain end })), { nil, "decrypt-failed" })
			end
			helpers.assert_eq(opened(ports(), nil, string.rep("0", 16)), { nil, "key-mismatch" })
			helpers.assert_eq(opened(ports(), "junk"), { nil, "not-envelope" })
		end)
	end)
end

return M
