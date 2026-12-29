--- tests/unit/shortcuts/sequences/test_sequence_engine_order.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Hook Order Tests (macOS)
--- DESCRIPTION:
--- Registers the shared contract on Lua 5.4, as Linux does on LuaJIT.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.sequence_engine_order_contract").register(helpers)
