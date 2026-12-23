--- tests/meta/corpus/test_corpus_vault_keyring.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keyring Contract (macOS)
--- DESCRIPTION:
--- Runs the shared metrics vault keyring contract. The other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.vault_keyring_contract").register(helpers)
