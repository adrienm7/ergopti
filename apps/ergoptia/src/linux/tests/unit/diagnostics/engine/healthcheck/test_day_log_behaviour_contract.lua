--- tests/unit/diagnostics/engine/healthcheck/test_day_log_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics day log host Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_day_log_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_day_log_behaviour_contract")(helpers)
