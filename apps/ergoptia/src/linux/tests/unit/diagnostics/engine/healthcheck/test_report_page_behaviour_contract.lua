--- tests/unit/diagnostics/engine/healthcheck/test_report_page_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Windowless diagnostics report page Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_report_page_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_report_page_behaviour_contract")(helpers)
