--- tests/unit/shortcuts/keep_awake/test_keep_awake_matcher_search_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Matcher Search Contract Tests (Linux)
--- DESCRIPTION:
--- Registers the shared contract on LuaJIT, as macOS does on Lua 5.4.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.keep_awake_matcher_search_contract").register(helpers, function(relative) return require("core.fs.engine.paths").shared(relative) end)
