--- tests/meta/corpus/test_corpus_vault_codec.lua

--- ==============================================================================
--- MODULE: Metrics Vault Codec Corpus (Linux)
--- DESCRIPTION:
--- Runs the shared metrics vault codec contract. The macOS suite replays the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/keystats/vault_vectors.json", "rb"))
local vectors = assert(Json.decode(handle:read("*a")), "the vault vectors must decode")
handle:close()

local Native = require("core.network.engine.openssl_cipher")
local aes = {
	encrypt = function(key_hex, iv_hex, text) return Native.encode_base64(Native.encrypt(key_hex, iv_hex, text)) end,
	decrypt = function(key_hex, iv_hex, payload) return Native.decrypt(key_hex, iv_hex, Native.decode_base64(payload)) end,
}

require("tests.lua.metrics.vault_codec_contract").register(helpers, { vectors = vectors, aes = aes, decode_base64 = Native.decode_base64 })
