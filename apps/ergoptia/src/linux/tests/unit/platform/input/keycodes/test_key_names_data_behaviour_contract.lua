--- tests/unit/platform/input/keycodes/test_key_names_data_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Key Name Table Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/platform/keycodes_key_names_data_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.platform.keycodes_key_names_data_behaviour_contract")(helpers)
