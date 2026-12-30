--- tests/unit/diagnostics/engine/healthcheck/test_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics action runner, every effect and receipt Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_report_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_report_behaviour_contract")(helpers, helpers.driver_root() .. "/../_shared")
