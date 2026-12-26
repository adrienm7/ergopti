--- tests/unit/metrics/engine/privacy/test_vault_codec_corpus.lua

--- ==============================================================================
--- MODULE: Metrics Vault Codec Corpus (macOS)
--- DESCRIPTION:
--- Runs the shared metrics vault codec contract. The Linux suite replays the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.shared("tests/corpus/keystats/vault_vectors.json"), "rb"))
local vectors = assert(Json.decode(handle:read("*a")), "the vault vectors must decode")
handle:close()

require("tests.lua.metrics.vault_codec_contract").register(helpers,
	{ vectors = vectors, aes = require("core.crypto.aes_cbc"),
		decode_base64 = require("core.crypto.aes_cbc").decode_base64 })
require("tests.lua.metrics.transfer.vault_codec_edge_contract").register(helpers)
require("tests.lua.metrics.transfer.vault_wrap_edge_contract").register(helpers)
