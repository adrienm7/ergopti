--- tests/unit/shortcuts/keep_awake/test_keep_awake_window_contract.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Window Contract Tests (macOS)
--- DESCRIPTION:
--- Registers the shared contract on Lua 5.4, as Linux does on LuaJIT.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.keep_awake_window_contract").register(helpers, helpers.shared)
