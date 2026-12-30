--- tests/unit/diagnostics/engine/test_operation_reporter_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Operation Reporter Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/operation_reporter_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.operation_reporter_behaviour_contract")(helpers)
