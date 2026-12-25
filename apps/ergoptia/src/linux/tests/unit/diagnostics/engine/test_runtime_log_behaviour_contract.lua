--- tests/unit/diagnostics/engine/test_runtime_log_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Runtime Log Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/runtime_log_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.runtime_log_behaviour_contract")(helpers)
