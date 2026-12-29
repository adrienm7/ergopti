--- tests/unit/shortcuts/sequences/test_sequence_engine_order.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Hook Order Tests (Linux)
--- DESCRIPTION:
--- Registers the shared contract on LuaJIT, as macOS does on Lua 5.4.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.sequence_engine_order_contract").register(helpers)
