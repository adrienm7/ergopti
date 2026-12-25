--- tests/unit/diagnostics/engine/reports/test_issue_link_behaviour_contract.lua

--- ==============================================================================
--- MODULE: GitHub Issue Link Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/issue_link_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.issue_link_behaviour_contract")(helpers)
