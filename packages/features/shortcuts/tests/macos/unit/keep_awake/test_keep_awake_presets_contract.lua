--- tests/unit/shortcuts/keep_awake/test_keep_awake_presets_contract.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Presets Contract Tests (macOS)
--- DESCRIPTION:
--- Registers the shared contract on Lua 5.4, as Linux does on LuaJIT.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.keep_awake_presets_contract").register(helpers, helpers.shared)
