--- tests/unit/diagnostics/engine/reports/test_error_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Error Report Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/error_report_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.error_report_behaviour_contract")(helpers)
