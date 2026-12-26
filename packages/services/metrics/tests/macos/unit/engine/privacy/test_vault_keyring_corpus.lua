--- tests/unit/metrics/engine/privacy/test_vault_keyring_corpus.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keyring Contract (macOS)
--- DESCRIPTION:
--- Runs the shared metrics vault keyring contract. The other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.vault_keyring_contract").register(helpers)
require("tests.lua.metrics.transfer.vault_custody_contract").register(helpers)
require("tests.lua.metrics.transfer.vault_file_edge_contract").register(helpers)
require("tests.lua.metrics.transfer.vault_keeper_contract").register(helpers)
require("tests.lua.metrics.transfer.vault_keyring_edge_contract").register(helpers)

require("tests.lua.metrics.transfer.vault_transfer_contract").register(helpers,
	{ aes = require("core.crypto.aes_cbc"), random = require("core.crypto.engine.random_source").bytes })
