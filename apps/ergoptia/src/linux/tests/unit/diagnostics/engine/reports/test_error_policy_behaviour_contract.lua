--- tests/unit/diagnostics/engine/reports/test_error_policy_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Error Window Policy Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/error_policy_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.error_policy_behaviour_contract")(helpers)
