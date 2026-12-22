--- tests/meta/corpus/test_corpus_vault_commands.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands Contract (Linux)
--- DESCRIPTION:
--- Runs the shared vault menu contract with this driver's own AES. The
--- other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local aes = require("tests.support.metrics.native_aes")

require("tests.lua.metrics.vault_commands_contract").register(helpers,
	{ aes = aes, random = require("core.crypto.engine.random_source").bytes })
