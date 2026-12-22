--- tests/meta/corpus/test_corpus_vault_commands.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands Contract (Linux)
--- DESCRIPTION:
--- Runs the shared vault menu contract with this driver's own AES. The
--- other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("core.network.engine.openssl_cipher")
local aes = {
	encrypt = function(key_hex, iv_hex, text) return Native.encode_base64(Native.encrypt(key_hex, iv_hex, text)) end,
	decrypt = function(key_hex, iv_hex, payload) return Native.decrypt(key_hex, iv_hex, Native.decode_base64(payload)) end,
}

local function random(count)
	local handle = assert(io.open("/dev/urandom", "rb"))
	local bytes = handle:read(count)
	handle:close()
	return bytes
end

require("tests.lua.metrics.vault_commands_contract").register(helpers,
	{ aes = aes, random = random })
