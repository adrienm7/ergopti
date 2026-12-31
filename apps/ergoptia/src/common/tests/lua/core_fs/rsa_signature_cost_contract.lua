--- common/tests/lua/core_fs/rsa_signature_cost_contract.lua

--- ==============================================================================
--- MODULE: RSA Signature Cost Contract
--- DESCRIPTION:
--- Bounds the work of one RS256 signature. The signer runs on the thread that
--- handles the keys, so a reduction that walks limbs its value does not have
--- still signs right, and freezes the keyboard for seconds.
--- ==============================================================================

local M = {}

local InstructionCount = require("tests.lua.core.instruction_count")
local Json = require("core.text.engine.json")
local Rsa = require("core.crypto.engine.rsa_pkcs1")

-- A 2048-bit signature runs 111 million instructions on Lua 5.4, 148 on LuaJIT.
local MOST_INSTRUCTIONS = 300 * 1000 * 1000
-- The columns of an armored key.
local PEM_COLUMNS = 64

--- Reads the 2048-bit test key of the shared corpus.
--- @param path string The RS256 corpus.
--- @return table key
local function corpus_key(path)
	local handle = assert(io.open(path, "r"))
	local corpus = assert(Json.decode(handle:read("*a")))
	handle:close()
	local spec = corpus.keys.rsa2048_pkcs8
	local lines = { "-----BEGIN " .. spec.label .. "-----" }
	for first = 1, #spec.body, PEM_COLUMNS do
		lines[#lines + 1] = spec.body:sub(first, first + PEM_COLUMNS - 1)
	end
	lines[#lines + 1] = "-----END " .. spec.label .. "-----"
	return assert(Rsa.read_private_key(table.concat(lines, "\n")))
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("RS256 signature cost", function()
		helpers.it("signs with a 2048-bit key within its share of instructions", function()
			local key = corpus_key(helpers.driver_root() .. "/../common/tests/corpus/crypto/rs256_vectors.json")
			local instructions = InstructionCount.of(function() assert(Rsa.sign_sha256(key, "abc")) end)
			helpers.assert_true(instructions > 0, "the signature was counted")
			helpers.assert_true(instructions <= MOST_INSTRUCTIONS, instructions .. " instructions")
		end)
	end)
end

return M
