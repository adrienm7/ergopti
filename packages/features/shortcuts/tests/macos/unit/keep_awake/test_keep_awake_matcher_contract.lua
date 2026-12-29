--- tests/unit/shortcuts/keep_awake/test_keep_awake_matcher_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Matcher Contract Tests (macOS)
--- DESCRIPTION:
--- Registers the shared contract on Lua 5.4, as Linux does on LuaJIT.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.keep_awake_matcher_contract").register(helpers, helpers.shared)
