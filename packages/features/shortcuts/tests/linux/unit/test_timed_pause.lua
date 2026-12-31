--- tests/unit/shortcuts/test_timed_pause.lua

--- ==============================================================================
--- MODULE: Timed Pause Test (Linux driver)
--- DESCRIPTION:
--- Holds the Linux driver to the timed pause the Lua drivers share
--- (common/tests/lua/shortcuts/timed_pause_contract.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.timed_pause_contract").register(helpers)
