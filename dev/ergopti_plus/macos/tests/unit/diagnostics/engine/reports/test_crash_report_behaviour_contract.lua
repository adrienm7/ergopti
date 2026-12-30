--- tests/unit/diagnostics/engine/reports/test_crash_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Crash Report Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/crash_report_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.crash_report_behaviour_contract")(helpers)
