--- tests/unit/shortcuts/keep_awake/test_keep_awake_matcher_work_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Matcher Work Contract Tests (Linux)
--- DESCRIPTION:
--- Registers the shared contract on LuaJIT, as macOS does on Lua 5.4.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.keep_awake_matcher_work_contract").register(helpers)
