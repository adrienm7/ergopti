--- tests/unit/diagnostics/engine/reports/test_issue_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Bug Report Text Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/issue_report_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.issue_report_behaviour_contract")(helpers)
