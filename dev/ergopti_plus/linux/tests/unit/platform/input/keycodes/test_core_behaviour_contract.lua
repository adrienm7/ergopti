--- tests/unit/platform/input/keycodes/test_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: macOS Keycode Registry Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/platform/keycodes_core_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.platform.keycodes_core_behaviour_contract")(helpers)
