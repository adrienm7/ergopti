--- tests/unit/diagnostics/engine/test_control_driver_control_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Driver Control Policy Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/control_driver_control_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.control_driver_control_behaviour_contract")(helpers, helpers.shared(""))
